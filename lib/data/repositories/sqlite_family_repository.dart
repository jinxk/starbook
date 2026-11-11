import 'dart:convert';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:fpdart/fpdart.dart'
    show Either, Left, Right, Unit, left, right, unit;
import 'package:sqflite/sqflite.dart';

import '../../domain/failure.dart';
import '../../domain/family.dart';
import '../../domain/progress/progress.dart'
    show habitsDoneTask, ownHabitPictures, ownHabitTextMax;
import '../../domain/repositories.dart';
import '../db/journal.dart';
import '../db/store_db.dart';
import '../pack/pack_validator.dart';

const _entry = 'starbook-family.json';
const _version = 1;

typedef _File = ({
  String phone,
  Map<String, int> has,
  List<Map<String, Object?>> events,
});

/// The phone's own marks of what the child has seen, which name awards and
/// weeks by row id. A merge numbers the rows again, so they are read before
/// it and written back by event and week start after it.
class _Marks {
  _Marks._(this._weeks, this._awards, this._settings);

  final Map<int, String> _weeks;
  final Map<int, String> _awards;
  final Map<String, String> _settings;

  static Future<_Marks> read(Transaction txn) async => _Marks._(
    {
      for (final r in await txn.query('weeks'))
        r['id']! as int: r['week_start']! as String,
    },
    {
      for (final r in await txn.query('awards'))
        r['id']! as int: r['event']! as String,
    },
    {
      for (final r in await txn.query(
        'settings',
        where: "key IN ('seenAward', 'allDoneMoment', 'seenWeek', 'seenDays')",
      ))
        r['key']! as String: r['value']! as String,
    },
  );

  Future<void> write(Transaction txn) async {
    final weeks = {
      for (final r in await txn.query('weeks'))
        r['week_start']! as String: r['id']! as int,
    };
    final awards = {
      for (final r in await txn.query('awards'))
        r['event']! as String: r['id']! as int,
    };
    int? week(String old) => weeks[_weeks[int.tryParse(old)]];
    Future<void> put(String key, Object? value) => value == null
        ? txn.delete('settings', where: 'key = ?', whereArgs: [key])
        : txn.insert('settings', {
            'key': key,
            'value': '$value',
          }, conflictAlgorithm: ConflictAlgorithm.replace);

    if (_settings['seenAward'] case final seen?) {
      // The awards not seen yet stay unseen; the other phone's awards before
      // the first of them count as seen.
      final unseen = [
        for (final MapEntry(:key, :value) in _awards.entries)
          if (key > int.parse(seen) && awards[value] != null) awards[value]!,
      ];
      final newest = awards.values.fold(0, (a, b) => a > b ? a : b);
      await put(
        'seenAward',
        unseen.isEmpty ? newest : unseen.reduce((a, b) => a < b ? a : b) - 1,
      );
    }
    if (_settings['allDoneMoment'] case final id?) {
      await put('allDoneMoment', awards[_awards[int.tryParse(id)]]);
    }
    if (_settings['seenWeek'] case final id?) {
      await put('seenWeek', week(id));
    }
    if (_settings['seenDays'] case final marks?) {
      await put(
        'seenDays',
        jsonEncode([
          for (final mark in (jsonDecode(marks) as List).cast<String>())
            if (week(mark.split('/').first) case final id?)
              '$id/${mark.split('/').skip(1).join('/')}',
        ]),
      );
    }
  }
}

const wrongWords = Failure(
  'These words do not match. Check them and try again.',
);
const otherFamily = Failure(
  'This file is from a phone with other words. Pair the phones again.',
);
const notPaired = Failure('Pair this phone first, then open the file again.');
const unreadable = Failure(
  'This file could not be read. Ask the other phone to send it again.',
);
const ownFile = Failure(
  'This file came from this phone. Open it on the other phone.',
);
const unreachable = Failure(
  'Starbook cannot reach that folder. Choose it again.',
);

const _folderKeys =
    "key IN ('folderUri', 'folderName', 'folderSynced', 'folderFailed', "
    "'folderSeen', 'folderFile')";

class SqliteFamilyRepository implements FamilyRepository {
  SqliteFamilyRepository(this._db, {DateTime Function()? now, this._folder})
    : _now = now ?? DateTime.now;

  final Database _db;
  final DateTime Function() _now;
  final SharedFolder? _folder;
  Future<Either<Failure, bool>>? _syncing;

  Future<String?> _setting(DatabaseExecutor e, String key) async {
    final rows = await e.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.single['value']! as String;
  }

  /// The family code, or null when there is none or it is not eight words
  /// (a six-word code from a test build): the phone is paired again.
  Future<String?> _code(DatabaseExecutor e) async {
    final code = await _setting(e, 'familyCode');
    return code != null && readFamilyCode(code) != null ? code : null;
  }

  Future<void> _put(DatabaseExecutor e, String key, String value) => e.insert(
    'settings',
    {'key': key, 'value': value},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  DateTime? _time(String? millis) => millis == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(int.parse(millis));

  @override
  Future<Either<Failure, FamilyState>> state() => guard(() async {
    final code = await _code(_db);
    return right((
      code: code?.split(' '),
      lastSent: _time(await _setting(_db, 'familySent')),
      lastReceived: _time(await _setting(_db, 'familyReceived')),
      folder: await _setting(_db, 'folderName'),
      lastSynced: _time(await _setting(_db, 'folderSynced')),
      folderFailed: await _setting(_db, 'folderFailed') != null,
    ));
  });

  @override
  Future<Either<Failure, List<String>>> showCode() => guard(
    () => _db.transaction((txn) async {
      final had = await _code(txn);
      if (had != null) return right(had.split(' '));
      final code = makeFamilyCode(Random.secure());
      await _put(txn, 'familyCode', code.join(' '));
      return right(code);
    }),
  );

  @override
  Future<Either<Failure, Unit>> pair(String typed) async {
    final code = readFamilyCode(typed);
    if (code == null) return left(wrongWords);
    return guard(
      () => _db.transaction((txn) async {
        if (await _code(txn) == code.join(' ')) {
          return right(unit);
        }
        // Another family: nothing is known about what its phones hold.
        await txn.delete(
          'settings',
          where: "key IN ('familyHas', 'familySent', 'familyReceived')",
        );
        await _put(txn, 'familyCode', code.join(' '));
        return right(unit);
      }),
    );
  }

  @override
  Future<Either<Failure, Uint8List>> send() => guard(
    () => _db.transaction((txn) async {
      final code = await _code(txn);
      if (code == null) return left(notPaired);
      final has = await _setting(txn, 'familyHas');
      final held = has == null
          ? const <String, int>{}
          : (jsonDecode(has) as Map).cast<String, int>();
      final body = jsonEncode({
        'starbookFamily': _version,
        'phone': await phoneId(txn),
        'made': _now().toIso8601String(),
        'has': await heldNumbers(txn),
        'events': await eventsBeyond(txn, held),
      });
      final zip = Archive()..add(ArchiveFile.string(_entry, body));
      return right(ZipEncoder(password: code).encodeBytes(zip));
    }),
  );

  @override
  Future<Either<Failure, Unit>> sent() => guard(() async {
    await _put(_db, 'familySent', '${_now().millisecondsSinceEpoch}');
    return right(unit);
  });

  @override
  bool isFamilyFile(Uint8List bytes) {
    try {
      return ZipDecoder().decodeBytes(bytes).find(_entry) != null;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Either<Failure, Unit>> receive(Uint8List bytes) async {
    final code = switch (await state()) {
      Right(:final value) => value.code?.join(' '),
      _ => null,
    };
    if (code == null) return left(notPaired);
    // An entry that opens without the words was not made by [send].
    try {
      ZipDecoder().decodeBytes(bytes).find(_entry)?.readBytes();
      return left(unreadable);
    } catch (_) {}
    final String text;
    try {
      final file = ZipDecoder().decodeBytes(bytes, password: code).find(_entry);
      if (file == null) return left(unreadable);
      text = utf8.decode(file.readBytes()!);
    } on ArchiveException catch (e) {
      return left(
        e.message.contains('Wrong password') ? otherFamily : unreadable,
      );
    } catch (_) {
      return left(unreadable);
    }
    final _File file;
    try {
      file = _read(text);
    } catch (_) {
      return left(unreadable);
    }
    try {
      if (file.phone == await phoneId(_db)) return left(ownFile);
      await _db.transaction((txn) async {
        final marks = await _Marks.read(txn);
        final both = await merge(txn, file.events);
        await _check(txn);
        await marks.write(txn);
        // Jobs where both phones gave a sticker, for parent today to tell once.
        final jobs = [
          for (final (week, day, task) in both)
            if (task != habitsDoneTask) '$week/$day/$task',
        ];
        if (jobs.isNotEmpty) {
          final told = await _setting(txn, 'bothGiven');
          await _put(
            txn,
            'bothGiven',
            jsonEncode(
              {
                if (told != null) ...(jsonDecode(told) as List).cast<String>(),
                ...jobs,
              }.toList(),
            ),
          );
        }
        await _put(txn, 'familyHas', jsonEncode(file.has));
        await _put(txn, 'familyReceived', '${_now().millisecondsSinceEpoch}');
      });
    } catch (_) {
      return left(unreadable);
    }
    return right(unit);
  }

  @override
  Future<Either<Failure, Unit>> chooseFolder() => guard(() async {
    final folder = _folder;
    final ({String uri, String name})? picked;
    try {
      picked = await folder?.pick();
    } catch (_) {
      return left(unreachable);
    }
    if (picked case (:final uri, :final name)) {
      await _syncing;
      final old = await _setting(_db, 'folderUri');
      await _db.transaction((txn) async {
        // The same folder again keeps what is known about its files.
        await txn.delete(
          'settings',
          where: old == uri ? "key = 'folderFailed'" : _folderKeys,
        );
        await _put(txn, 'folderUri', uri);
        await _put(txn, 'folderName', name);
      });
      if (old != null && old != uri) await _forget(old);
    }
    return right(unit);
  });

  @override
  Future<Either<Failure, Unit>> stopFolder() => guard(() async {
    await _syncing;
    final old = await _setting(_db, 'folderUri');
    await _db.delete('settings', where: _folderKeys);
    if (old != null) await _forget(old);
    return right(unit);
  });

  Future<void> _forget(String uri) async {
    try {
      await _folder?.forget(uri);
    } catch (_) {}
  }

  @override
  Future<Either<Failure, bool>> syncFolder() =>
      _syncing ??= guard(_sync).whenComplete(() => _syncing = null);

  Future<Either<Failure, bool>> _sync() async {
    final folder = _folder;
    final uri = await _setting(_db, 'folderUri');
    if (folder == null || uri == null || await _code(_db) == null) {
      return right(false);
    }
    final own = 'starbook-${await phoneId(_db)}.starbook-family';
    // A restore gives the phone a new id; the file under its old id is its
    // own and would otherwise be read as the other phone's.
    final before = await _setting(_db, 'folderFile');
    final seenText = await _setting(_db, 'folderSeen');
    final seen = seenText == null
        ? const <String, int>{}
        : (jsonDecode(seenText) as Map).cast<String, int>();
    final now = <String, int>{};
    var merged = false;
    try {
      if (before != null && before != own) await folder.delete(uri, before);
      final files = [
        for (final f in await folder.list(uri))
          if (f.name.endsWith('.starbook-family') &&
              f.name != own &&
              f.name != before)
            f,
      ]..sort((a, b) => a.modified.compareTo(b.modified));
      for (final f in files) {
        // A provider with no modified time gives 0, so such a file is read
        // each time.
        if (f.modified != 0 && seen[f.name] == f.modified) {
          now[f.name] = f.modified;
          continue;
        }
        final Uint8List bytes;
        try {
          bytes = await folder.read(uri, f.name);
        } catch (_) {
          // Still being written or not downloaded yet: tried again next time.
          continue;
        }
        now[f.name] = f.modified;
        if ((await receive(bytes)).isRight()) merged = true;
      }
      switch (await send()) {
        case Left(:final value):
          return left(value);
        case Right(:final value):
          await folder.write(uri, own, value);
      }
    } catch (_) {
      if (await _setting(_db, 'folderUri') == uri) {
        await _put(_db, 'folderFailed', '1');
      }
      return left(unreachable);
    }
    if (await _setting(_db, 'folderUri') != uri) return right(merged);
    await _db.transaction((txn) async {
      await _put(txn, 'folderSeen', jsonEncode(now));
      await _put(txn, 'folderFile', own);
      await _put(txn, 'folderSynced', '${_now().millisecondsSinceEpoch}');
      await txn.delete('settings', where: "key = 'folderFailed'");
    });
    return right(merged);
  }

  _File _read(String text) {
    final json = jsonDecode(text) as Map;
    if (json['starbookFamily'] != _version) throw const FormatException();
    final phone = json['phone'] as String;
    final has = {
      for (final MapEntry(:key, :value) in (json['has'] as Map).entries)
        key as String: value as int,
    };
    final events = [
      for (final raw in json['events'] as List)
        Map<String, Object?>.from(raw as Map),
    ];
    for (final e in events) {
      final phone = e['phone'] as String;
      final id = e['id'] as String;
      final n = int.parse(id.substring(phone.length + 1));
      if (phone.isEmpty ||
          phone.contains(':') ||
          id != '$phone:$n' ||
          n < 1 ||
          e['at'] is! int ||
          !eventKinds.contains(e['kind'])) {
        throw const FormatException();
      }
      jsonDecode(e['data'] as String) as Map;
    }
    return (phone: phone, has: has, events: events);
  }

  /// Throws when the merged rows hold a week sheet or an own habit this app
  /// would not make.
  Future<void> _check(Transaction txn) async {
    for (final row in await txn.query('weeks')) {
      final sheet = jsonDecode(row['sheet_json']! as String);
      if (validateSheet(sheet).isNotEmpty) throw const FormatException();
    }
    for (final row in await txn.query('own_habits')) {
      final text = (row['text']! as String).trim();
      final days = row['days']! as int;
      if (text.isEmpty ||
          text.length > ownHabitTextMax ||
          days < 1 ||
          days > 127 ||
          !ownHabitPictures.contains(row['picture'])) {
        throw const FormatException();
      }
    }
  }
}
