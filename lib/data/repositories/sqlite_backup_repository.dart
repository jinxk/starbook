import 'dart:convert';

import 'package:fpdart/fpdart.dart'
    show Either, Left, Right, Unit, left, right, unit;
import 'package:sqflite/sqflite.dart';

import '../../domain/failure.dart';
import '../../domain/pack/pack.dart' show Weekday;
import '../../domain/progress/progress.dart'
    show ownHabitPictures, ownHabitTextMax;
import '../../domain/repositories.dart';
import '../db/journal.dart';
import '../db/store_db.dart';
import '../pack/pack_parser.dart';
import '../pack/pack_validator.dart';

// Every table but voices, whose clips live in files, with each column's type;
// a ? allows null.
const _columns = <String, Map<String, String>>{
  'packs': {
    'id': 'String',
    'revision': 'int',
    'title': 'String',
    'json': 'String',
    'installed_at': 'int',
  },
  'child': {'id': 'int', 'name': 'String?', 'picture': 'String?'},
  'weeks': {
    'id': 'int',
    'week_start': 'String',
    'sheet_ref': 'String',
    'sheet_json': 'String',
    'special_reward': 'String?',
  },
  'awards': {
    'id': 'int',
    'week_id': 'int',
    'weekday': 'String',
    'task_id': 'String',
    'award_ref': 'String',
    'stars': 'int',
    'sticker': 'String?',
    'given_at': 'int',
    'undone_at': 'int?',
    'event': 'String?',
    // Missing in a backup from before version 5.
    'extra': 'int?',
  },
  'trophies': {'milestone_ref': 'String', 'earned_at': 'int'},
  'finished': {'kind': 'String', 'ref': 'String', 'finished_at': 'int'},
  'habit_ticks': {'day': 'String', 'habit_id': 'String'},
  'settings': {'key': 'String', 'value': 'String'},
  'own_habits': {
    'id': 'int',
    'text': 'String',
    'picture': 'String',
    'days': 'int',
    'removed_at': 'int?',
  },
  'journal': {
    'seq': 'int',
    'id': 'String',
    'phone': 'String',
    'at': 'int',
    'kind': 'String',
    'data': 'String',
  },
};

// A table with the schema version that added it; a backup from before that
// version has no such key and restores it empty.
const _addedIn = {'own_habits': 3, 'journal': 4};

const _notBackup = Failure('the file is not a Starbook backup');
const _newer = Failure('the backup is from a newer Starbook');
const _damaged = Failure('the backup is damaged');

typedef _Backup = ({
  BackupInfo info,
  int version,
  Map<String, List<Map<String, Object?>>> rows,
});

class SqliteBackupRepository implements BackupRepository {
  SqliteBackupRepository(
    this._db,
    this._packs,
    this._voices, {
    this._defaultPacks = const [],
    this._now = DateTime.now,
  });

  final Database _db;
  final PackRepository _packs;
  final VoiceRepository _voices;
  final List<String> _defaultPacks;
  final DateTime Function() _now;

  @override
  Future<Either<Failure, String>> export() => guard(() async {
    final backup = <String, Object?>{
      'starbookBackup': storeVersion,
      'made': _now().toIso8601String(),
      for (final table in _columns.keys)
        table: await _db.query(table, orderBy: 'rowid'),
    };
    return right(jsonEncode(backup));
  });

  @override
  Either<Failure, BackupInfo> check(String json) =>
      _read(json).map((backup) => backup.info);

  @override
  Future<Either<Failure, Unit>> restore(String json) async {
    final _Backup backup;
    switch (_read(json)) {
      case Left(:final value):
        return left(value);
      case Right(:final value):
        backup = value;
    }
    try {
      await _db.transaction((txn) async {
        for (final table in _columns.keys) {
          await txn.delete(table);
          for (final row in backup.rows[table]!) {
            await txn.insert(table, row);
          }
        }
        // A new phone id, so the numbers of events this phone made after the
        // backup, which another phone may hold, are never used again.
        await txn.delete('settings', where: "key = 'phone'");
        await phoneId(txn);
        if (backup.version < _addedIn['journal']!) {
          await convertToJournal(txn, _now());
        } else {
          await rebuild(txn);
          // Before version 5 a second sticker for a job was undone, so an
          // older backup's awards can differ in whether they are undone.
          await _matchRows(
            txn,
            backup.rows,
            undone: backup.version >= extraAdded,
          );
        }
      });
    } catch (_) {
      return left(_damaged);
    }
    final packs = await _packs.start(_defaultPacks);
    if (packs case Left(:final value)) return left(value);
    final voices = await _voices.start(const []);
    if (voices case Left(:final value)) return left(value);
    return right(unit);
  }

  /// Throws unless the rows rebuilt from the journal are the backup's rows,
  /// which passed the checks of [_read]; without [undone], awards are
  /// compared leaving out `undone_at` and `extra`.
  Future<void> _matchRows(
    Transaction txn,
    Map<String, List<Map<String, Object?>>> rows, {
    required bool undone,
  }) async {
    Object? value(String column, Object? v) =>
        column == 'sheet_json' ? jsonEncode(jsonDecode(v! as String)) : v;
    Map<String, Object?> kept(String table, Map<String, Object?> row) =>
        undone || table != 'awards'
        ? row
        : ({...row}..removeWhere((k, _) => k == 'undone_at' || k == 'extra'));
    bool same(
      String table,
      Map<String, Object?> mine,
      Map<String, Object?> theirs,
    ) {
      final a = kept(table, mine);
      final b = kept(table, theirs);
      return a.length == b.length &&
          a.keys.every(
            (k) => b.containsKey(k) && value(k, a[k]) == value(k, b[k]),
          );
    }

    final built = {
      for (final table in builtTables)
        table: await txn.query(table, orderBy: 'rowid'),
      'settings': await txn.query(
        'settings',
        where: 'key IN (${builtSettings.map((_) => '?').join(', ')})',
        whereArgs: builtSettings,
        orderBy: 'key',
      ),
    };
    final held = {
      for (final table in builtTables) table: rows[table]!,
      'settings': [
        for (final r in rows['settings']!)
          if (builtSettings.contains(r['key'])) r,
      ]..sort((a, b) => (a['key']! as String).compareTo(b['key']! as String)),
    };
    for (final MapEntry(key: table, value: mine) in built.entries) {
      final theirs = held[table]!;
      if (mine.length != theirs.length) throw FormatException(table);
      for (var i = 0; i < mine.length; i++) {
        if (!same(table, mine[i], theirs[i])) throw FormatException(table);
      }
    }
  }

  bool _typed(Map<String, String> columns, Map<String, Object?> row) =>
      row.keys.every(columns.containsKey) &&
      columns.entries.every((c) {
        final value = row[c.key];
        if (value == null) return c.value.endsWith('?');
        return switch (value) {
          int() => c.value.startsWith('int'),
          String() => c.value.startsWith('String'),
          _ => false,
        };
      });

  Either<Failure, _Backup> _read(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return left(_notBackup);
    }
    if (json is! Map) return left(_notBackup);
    final version = json['starbookBackup'];
    if (version is! int || version < 1) return left(_notBackup);
    if (version > storeVersion) return left(_newer);
    try {
      final rows = {
        for (final table in _columns.keys)
          table: [
            if (version >= (_addedIn[table] ?? 1))
              for (final row in json[table] as List)
                Map<String, Object?>.from(row as Map),
          ],
      };
      for (final MapEntry(key: table, value: columns) in _columns.entries) {
        if (rows[table]!.any((row) => !_typed(columns, row))) {
          return left(_damaged);
        }
      }
      for (final row in rows['settings']!) {
        final value = row['value'] as String;
        switch (row['key']) {
          case 'seenAward' || 'allDoneMoment':
            int.parse(value);
          case 'seenTrophies' ||
              'defaultsOffered' ||
              'seenDays' ||
              'habitsAnswered' ||
              'habitStickersOff' ||
              'bothGiven':
            (jsonDecode(value) as List).cast<String>().toList();
        }
      }
      for (final row in rows['own_habits']!) {
        final text = (row['text'] as String).trim();
        final days = row['days'] as int;
        if (text.isEmpty ||
            text.length > ownHabitTextMax ||
            days < 1 ||
            days > 127 ||
            !ownHabitPictures.contains(row['picture'])) {
          return left(_damaged);
        }
      }
      for (final row in rows['awards']!) {
        Weekday.values.byName(row['weekday'] as String);
      }
      for (final row in rows['weeks']!) {
        DateTime.parse(row['week_start'] as String);
      }
      for (final row in rows['packs']!) {
        final pack = parsePack(row['json'] as String);
        if (pack case Right(:final value) when value.id == row['id']) continue;
        return left(_damaged);
      }
      for (final row in rows['weeks']!) {
        final sheet = jsonDecode(row['sheet_json'] as String);
        if (validateSheet(sheet).isNotEmpty) return left(_damaged);
        parseSheet(row['sheet_json'] as String);
      }
      for (final row in rows['journal']!) {
        jsonDecode(row['data'] as String) as Map;
      }
      return right((
        info: (
          made: DateTime.parse(json['made'] as String),
          child: rows['child']!.firstOrNull?['name'] as String?,
          stars: rows['awards']!
              .where((r) => r['undone_at'] == null && r['extra'] != 1)
              .fold(0, (sum, r) => sum + ((r['stars'] as int?) ?? 0)),
          packs: rows['packs']!.length,
        ),
        version: version,
        rows: rows,
      ));
    } catch (_) {
      return left(_damaged);
    }
  }
}
