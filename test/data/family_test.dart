import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:starbook/data/db/journal.dart' show rebuild;
import 'package:starbook/data/db/store_db.dart';
import 'package:starbook/data/repositories/sqlite_backup_repository.dart';
import 'package:starbook/data/repositories/sqlite_family_repository.dart';
import 'package:starbook/data/repositories/sqlite_pack_repository.dart';
import 'package:starbook/data/repositories/sqlite_progress_repository.dart';
import 'package:starbook/data/repositories/sqlite_voice_repository.dart';
import 'package:starbook/domain/family.dart';
import 'package:starbook/domain/pack/pack.dart';
import 'package:starbook/domain/progress/progress.dart';
import 'package:starbook/domain/repositories.dart';

import 'store_test.dart' show beforeExtra, builtRows, ok, packJson, seenFrom;

/// One folder both phones see, as their sync app would keep it.
class _Folder implements SharedFolder {
  final files = <String, ({Uint8List bytes, int modified})>{};
  var reachable = true;
  var reads = 0;
  final busy = <String>{};
  var _clock = 0;

  void _check() {
    if (!reachable) throw const FileSystemException('gone');
  }

  @override
  Future<({String uri, String name})?> pick() async =>
      (uri: 'content://tree/family', name: 'Family');

  @override
  Future<List<FolderFile>> list(String uri) async {
    _check();
    return [
      for (final MapEntry(:key, :value) in files.entries)
        (name: key, modified: value.modified),
    ];
  }

  @override
  Future<Uint8List> read(String uri, String name) async {
    _check();
    if (busy.contains(name)) throw const FileSystemException('busy');
    reads++;
    return files[name]!.bytes;
  }

  @override
  Future<void> write(String uri, String name, Uint8List bytes) async {
    _check();
    files[name] = (bytes: bytes, modified: ++_clock);
  }

  @override
  Future<void> delete(String uri, String name) async {
    _check();
    files.remove(name);
  }

  @override
  Future<void> forget(String uri) async {}
}

typedef Phone = ({
  Database db,
  SqliteProgressRepository progress,
  SqliteFamilyRepository family,
  SqliteBackupRepository backup,
  int week,
});

void main() {
  late Directory dir;
  final m = mondayOf(DateTime.now());
  var now = DateTime(m.year, m.month, m.day, 8);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('starbook_family');
    now = DateTime(m.year, m.month, m.day, 8);
  });

  tearDown(() => dir.delete(recursive: true));

  Future<Phone> phone(String name, {SharedFolder? folder}) async {
    final db = ok(
      await openStore(
        databaseFactoryFfi,
        '${dir.path}${Platform.pathSeparator}$name.db',
      ),
    );
    addTearDown(db.close);
    final packs = SqlitePackRepository(db);
    ok(await packs.start(const []));
    await packs.install(packJson());
    final progress = SqliteProgressRepository(db, packs, now: () => now);
    return (
      db: db,
      progress: progress,
      family: SqliteFamilyRepository(db, now: () => now, folder: folder),
      backup: SqliteBackupRepository(
        db,
        packs,
        SqliteVoiceRepository(db, dir.path),
      ),
      week: ok(await progress.currentWeek())!.id,
    );
  }

  void at(int minute) => now = DateTime(m.year, m.month, m.day, 8, minute);

  test('two paired phones that send each other a file show the same week: '
      'an award or tick given on both counts once, the earlier award and the '
      'latest edit count, a file opened twice changes nothing, and a backup '
      'made after it restores', () async {
    final a = await phone('a');
    final b = await phone('b');
    final code = ok(await a.family.showCode());
    expect(ok(await a.family.showCode()), code);
    ok(await b.family.pair('  ${code.join('   ').toUpperCase()} '));

    Future<void> give(Phone p, String task, String award) async => ok(
      await p.progress.give(
        weekId: p.week,
        weekday: Weekday.monday,
        taskId: task,
        awardRef: 'test.pack/$award',
      ),
    );
    at(1);
    await give(a, 't1', 'star');
    at(2);
    await give(b, 't1', 'sticker');
    at(3);
    await give(b, 't2', 'star');
    at(4);
    ok(await a.progress.tickHabit(a.week, 'teeth'));
    at(5);
    ok(await b.progress.tickHabit(b.week, 'teeth'));
    at(6);
    ok(await b.progress.editTask(b.week, 't1', 'Write C'));
    at(7);
    ok(await a.progress.editTask(a.week, 't1', 'Write B'));
    at(8);
    ok(await a.progress.setChild(const Child(name: 'Asha', picture: 'lion')));
    ok(await b.progress.addOwnHabit('I swam', 'water', {Weekday.monday}));

    at(10);
    final fromA = ok(await a.family.send());
    ok(await a.family.sent());
    expect(a.family.isFamilyFile(fromA), isTrue);
    ok(await b.family.receive(fromA));
    at(12);
    ok(await a.family.receive(ok(await b.family.send())));

    expect(await seenFrom(a.db), await seenFrom(b.db));
    Future<List<Object?>> live(Database db) async => [
      for (final r in await db.query(
        'awards',
        where: 'undone_at IS NULL AND extra = 0',
        orderBy: 'task_id',
      ))
        (r['task_id'], r['award_ref']),
    ];
    expect(await live(a.db), [
      ('t1', 'test.pack/star'),
      ('t2', 'test.pack/star'),
    ]);
    expect(await live(b.db), await live(a.db));
    expect(await a.db.query('habit_ticks'), hasLength(1));
    final weekA = (await a.db.query('weeks')).single['sheet_json']! as String;
    expect(weekA, contains('Write B'));
    expect(weekA, isNot(contains('Write C')));
    expect((await b.db.query('weeks')).single['sheet_json'], weekA);
    expect((await b.db.query('child')).single['name'], 'Asha');
    expect(await a.db.query('own_habits'), hasLength(1));

    final state = ok(await a.family.state());
    expect(state.code, code);
    expect(state.lastSent, DateTime(m.year, m.month, m.day, 8, 10));
    expect(state.lastReceived, DateTime(m.year, m.month, m.day, 8, 12));

    final rowsA = await builtRows(a.db);
    final fromB = ok(await b.family.send());
    ok(await a.family.receive(fromB));
    ok(await a.family.receive(fromB));
    expect(await builtRows(a.db), rowsA);

    // A phone that has heard back sends only what the other phone lacks.
    at(20);
    ok(await a.progress.tickHabit(a.week, 'bath'));
    final small = ok(await a.family.send());
    expect(small.length, lessThan(fromA.length));
    ok(await b.family.receive(small));
    expect(await seenFrom(b.db), await seenFrom(a.db));

    ok(await a.backup.restore(ok(await b.backup.export())));
    expect(await seenFrom(a.db), await seenFrom(b.db));
  });

  test('two phones that each gave a sticker for one job before they swap '
      'both keep both stickers in the book, count the job once and tell the '
      'parent once; a further swap doubles nothing, and a store or backup '
      'from before keeps both stickers too', () async {
    final a = await phone('a');
    final b = await phone('b');
    ok(await b.family.pair(ok(await a.family.showCode()).join(' ')));
    Future<GivenAward> give(Phone p) async => ok(
      await p.progress.give(
        weekId: p.week,
        weekday: Weekday.monday,
        taskId: 't1',
        awardRef: 'test.pack/sticker',
      ),
    );
    at(1);
    final fromA = await give(a);
    at(2);
    final fromB = await give(b);
    Future<void> swap() async {
      ok(await b.family.receive(ok(await a.family.send())));
      ok(await a.family.receive(ok(await b.family.send())));
    }

    at(10);
    await swap();
    final job = (day: DateTime(m.year, m.month, m.day), taskId: 't1');
    for (final p in [a, b]) {
      expect(
        ok(await p.progress.album()),
        unorderedEquals([fromA.sticker, fromB.sticker]),
      );
      expect(ok(await p.progress.counters()).stickers, 1);
      final counted = [
        for (final g in ok(await p.progress.awardsFor(p.week)))
          if (g.undoneAt == null) g.sticker,
      ];
      expect(counted, [fromA.sticker]);
      expect(ok(await p.progress.bothGiven()), {job});
      ok(await p.progress.toldBothGiven({job}));
      expect(ok(await p.progress.bothGiven()), isEmpty);
    }
    expect(await seenFrom(a.db), await seenFrom(b.db));

    final rows = await builtRows(a.db);
    await swap();
    expect(await builtRows(a.db), rows);
    expect(ok(await a.progress.album()), hasLength(2));
    expect(ok(await a.progress.bothGiven()), isEmpty);
    expect(ok(await b.progress.bothGiven()), isEmpty);

    // A replace takes the award that counts and Undo brings it back; B's
    // sticker stays in the book.
    final counted = ok(
      await a.progress.awardsFor(a.week),
    ).firstWhere((g) => g.undoneAt == null);
    at(30);
    final star = ok(
      await a.progress.give(
        weekId: a.week,
        weekday: Weekday.monday,
        taskId: 't1',
        awardRef: 'test.pack/star',
        replaces: counted.id,
      ),
    );
    expect(ok(await a.progress.album()), [fromB.sticker]);
    ok(await a.progress.undo(star.id, restore: counted.id));
    expect(
      ok(await a.progress.album()),
      unorderedEquals([fromA.sticker, fromB.sticker]),
    );
    expect(
      [
        for (final g in ok(await a.progress.awardsFor(a.week)))
          if (g.undoneAt == null) g.sticker,
      ],
      [fromA.sticker],
    );

    // Before version 5 the merge undid B's sticker.
    void undoExtra(Map<String, Object?> r) {
      if (r.remove('extra') == 1) r['undone_at'] = r['given_at'];
    }

    final backup = jsonDecode(ok(await b.backup.export())) as Map;
    backup['starbookBackup'] = 4;
    for (final r in backup['awards'] as List) {
      undoExtra(r as Map<String, Object?>);
    }
    ok(await a.backup.restore(jsonEncode(backup)));
    expect(await seenFrom(a.db), await seenFrom(b.db));

    final path = '${dir.path}${Platform.pathSeparator}old.db';
    await b.db.execute('VACUUM INTO ?', [path]);
    final old = await databaseFactoryFfi.openDatabase(path);
    await old.execute(
      'UPDATE awards SET undone_at = given_at WHERE extra = 1 '
      'AND undone_at IS NULL',
    );
    await beforeExtra(old);
    await old.close();
    final upgraded = ok(await openStore(databaseFactoryFfi, path));
    addTearDown(upgraded.close);
    expect(await seenFrom(upgraded), await seenFrom(b.db));
  });

  test('a phone restored from a backup older than an award it had received '
      'gets the award back from the other phone', () async {
    final a = await phone('a');
    final b = await phone('b');
    ok(await b.family.pair(ok(await a.family.showCode()).join(' ')));
    final old = ok(await b.backup.export());
    at(1);
    ok(
      await a.progress.give(
        weekId: a.week,
        weekday: Weekday.monday,
        taskId: 't1',
        awardRef: 'test.pack/star',
      ),
    );
    at(2);
    ok(await b.family.receive(ok(await a.family.send())));
    ok(await a.family.receive(ok(await b.family.send())));
    at(3);
    ok(await a.progress.editTask(a.week, 't1', 'Write B'));
    ok(await b.backup.restore(old));

    // A sends first and, going by B's last file, sends only the edit.
    at(4);
    ok(await b.family.receive(ok(await a.family.send())));
    ok(await a.family.receive(ok(await b.family.send())));
    ok(await b.family.receive(ok(await a.family.send())));
    expect(
      await b.db.query('awards', where: 'undone_at IS NULL'),
      hasLength(1),
    );
    expect(await seenFrom(b.db), await seenFrom(a.db));
  });

  test(
    'a phone restored from a backup older than a week takes a file that '
    'holds only a later award for that week, and the week catches up',
    () async {
      now = DateTime(m.year, m.month, m.day - 7, 8);
      final a = await phone('a');
      final b = await phone('b');
      ok(await b.family.pair(ok(await a.family.showCode()).join(' ')));
      final old = ok(await b.backup.export());
      Future<void> give(String task) async => ok(
        await a.progress.give(
          weekId: ok(await a.progress.currentWeek())!.id,
          weekday: Weekday.monday,
          taskId: task,
          awardRef: 'test.pack/star',
        ),
      );
      at(1);
      ok(await b.progress.currentWeek());
      await give('t1');
      ok(await a.progress.addOwnHabit('I swam', 'water', {Weekday.monday}));
      ok(
        await a.progress.tickHabit(
          ok(await a.progress.currentWeek())!.id,
          ok(await a.progress.ownHabits()).single.habitId,
        ),
      );
      at(2);
      ok(await b.family.receive(ok(await a.family.send())));
      ok(await a.family.receive(ok(await b.family.send())));
      ok(await b.backup.restore(old));

      at(3);
      await give('t2');
      at(4);
      ok(await b.family.receive(ok(await a.family.send())));
      expect(
        await b.db.query('awards', where: 'undone_at IS NULL'),
        hasLength(2),
      );
      expect(await seenFrom(b.db), await seenFrom(a.db));
      expect(ok(await b.family.state()).lastReceived, now);
    },
  );

  test('two phones that each add their first own habit before they pair keep '
      'both habits after they swap files', () async {
    final a = await phone('a');
    final b = await phone('b');
    at(1);
    ok(await a.progress.addOwnHabit('I swam', 'water', {Weekday.monday}));
    ok(
      await b.progress.addOwnHabit('I fed the cat', 'water', {Weekday.monday}),
    );
    ok(await b.family.pair(ok(await a.family.showCode()).join(' ')));
    at(2);
    ok(await b.family.receive(ok(await a.family.send())));
    ok(await a.family.receive(ok(await b.family.send())));

    Future<List<String>> words(Phone p) async =>
        [for (final h in ok(await p.progress.ownHabits())) h.text]..sort();
    expect(await words(a), ['I fed the cat', 'I swam']);
    expect(await words(b), await words(a));

    final habitsA = await a.db.query('own_habits', orderBy: 'id');
    final habitsB = await b.db.query('own_habits', orderBy: 'id');
    at(3);
    ok(await b.family.receive(ok(await a.family.send())));
    ok(await a.family.receive(ok(await b.family.send())));
    expect(await a.db.query('own_habits', orderBy: 'id'), habitsA);
    expect(await b.db.query('own_habits', orderBy: 'id'), habitsB);
  });

  test('an award given and undone on one phone and given later on the other '
      'counts the same on both, tasks added on both are listed in the same '
      'order, and an untick made with the clock set back still wins on both '
      'and a backup restores', () async {
    final a = await phone('a');
    final b = await phone('b');
    ok(await b.family.pair(ok(await a.family.showCode()).join(' ')));
    at(1);
    final given = ok(
      await a.progress.give(
        weekId: a.week,
        weekday: Weekday.monday,
        taskId: 't1',
        awardRef: 'test.pack/star',
      ),
    );
    at(5);
    ok(await a.progress.undo(given.id));
    at(30);
    ok(await a.progress.tickHabit(a.week, 'teeth'));
    at(28);
    ok(await a.progress.undoHabit('teeth'));
    at(20);
    ok(
      await b.progress.give(
        weekId: b.week,
        weekday: Weekday.monday,
        taskId: 't1',
        awardRef: 'test.pack/sticker',
      ),
    );
    at(22);
    ok(await a.progress.addTask(a.week, Weekday.monday, 'From A'));
    at(23);
    ok(await b.progress.addTask(b.week, Weekday.monday, 'From B'));
    at(40);
    ok(await b.family.receive(ok(await a.family.send())));
    ok(await a.family.receive(ok(await b.family.send())));
    expect(await seenFrom(a.db), await seenFrom(b.db));

    Future<List<Object?>> live(Database db) async => [
      for (final r in await db.query('awards', where: 'undone_at IS NULL'))
        (r['task_id'], r['award_ref']),
    ];
    expect(await live(a.db), [('t1', 'test.pack/sticker')]);
    expect(await live(b.db), await live(a.db));
    expect(await a.db.query('habit_ticks'), isEmpty);
    expect(await b.db.query('habit_ticks'), isEmpty);
    ok(await a.backup.restore(ok(await a.backup.export())));
    expect(await live(a.db), [('t1', 'test.pack/sticker')]);
  });

  test('a replace on one phone and an undo of the same award with its old one '
      'brought back on the other both merge, and the two phones then show '
      'the same award', () async {
    final a = await phone('a');
    final b = await phone('b');
    ok(await b.family.pair(ok(await a.family.showCode()).join(' ')));
    Future<GivenAward> give(String award, {int? replaces}) async => ok(
      await a.progress.give(
        weekId: a.week,
        weekday: Weekday.monday,
        taskId: 't1',
        awardRef: 'test.pack/$award',
        replaces: replaces,
      ),
    );
    at(1);
    final first = await give('star');
    at(2);
    final second = await give('sticker', replaces: first.id);
    ok(await b.family.receive(ok(await a.family.send())));
    final [firstB, secondB] = [
      for (final r in await b.db.query('awards', orderBy: 'id'))
        r['id']! as int,
    ];
    at(3);
    ok(await b.progress.undo(secondB, restore: firstB));
    at(4);
    await give('star', replaces: second.id);

    at(10);
    ok(await b.family.receive(ok(await a.family.send())));
    ok(await a.family.receive(ok(await b.family.send())));
    expect(await seenFrom(a.db), await seenFrom(b.db));
    final live = await a.db.query('awards', where: 'undone_at IS NULL');
    expect(live.single['id'], first.id);
  });

  test('an undo on one phone that brings back an award the other phone '
      'already took back and gave again still merges on both', () async {
    final a = await phone('a');
    final b = await phone('b');
    ok(await b.family.pair(ok(await a.family.showCode()).join(' ')));
    Future<GivenAward> give(Phone p, String award, {int? replaces}) async => ok(
      await p.progress.give(
        weekId: p.week,
        weekday: Weekday.monday,
        taskId: 't1',
        awardRef: 'test.pack/$award',
        replaces: replaces,
      ),
    );
    Future<List<int>> ids(Phone p) async => [
      for (final r in await p.db.query('awards', orderBy: 'id'))
        r['id']! as int,
    ];
    at(1);
    final p1 = await give(a, 'star');
    ok(await b.family.receive(ok(await a.family.send())));
    final [p1OnB] = await ids(b);
    at(2);
    final q2 = await give(b, 'sticker', replaces: p1OnB);
    ok(await a.family.receive(ok(await b.family.send())));
    final [_, q2OnA] = await ids(a);
    at(3);
    ok(await a.progress.undo(q2OnA, restore: p1.id));
    at(4);
    ok(await a.progress.undo(p1.id));
    at(6);
    await give(a, 'star');
    // In the shared order this undo comes between the two above and brings
    // the first award back before the new one.
    at(5);
    ok(await b.progress.undo(q2.id, restore: p1OnB));

    at(10);
    ok(await b.family.receive(ok(await a.family.send())));
    ok(await a.family.receive(ok(await b.family.send())));
    expect(await seenFrom(a.db), await seenFrom(b.db));
    Future<List<Object?>> live(Database db) async => [
      for (final r in await db.query('awards', where: 'undone_at IS NULL'))
        (r['task_id'], r['award_ref']),
    ];
    expect(await live(a.db), hasLength(1));
    expect(await live(b.db), await live(a.db));
  });

  test('two phones that remove the other tasks of one day both merge and keep '
      'the day with one task, and later files still merge', () async {
    final a = await phone('a');
    final b = await phone('b');
    ok(await b.family.pair(ok(await a.family.showCode()).join(' ')));
    at(1);
    ok(await a.progress.removeTask(a.week, 't1'));
    at(2);
    ok(await b.progress.removeTask(b.week, 't2'));
    at(3);
    ok(await b.progress.removeTask(b.week, 'e1'));

    final fromA = ok(await a.family.send());
    ok(await b.family.receive(fromA));
    ok(await a.family.receive(ok(await b.family.send())));

    Future<List<Object?>> tasks(Phone p) async {
      final sheet = ok(await p.progress.currentWeek())!.sheet;
      return [
        for (final t in [...sheet.days.single.tasks, ...sheet.everyDay]) t.id,
      ];
    }

    expect(await tasks(a), ['t2']);
    expect(await tasks(b), ['t2']);
    final rows = await builtRows(a.db);
    await a.db.transaction(rebuild);
    expect(await builtRows(a.db), rows);

    at(4);
    ok(
      await a.progress.give(
        weekId: a.week,
        weekday: Weekday.monday,
        taskId: 't2',
        awardRef: 'test.pack/star',
      ),
    );
    ok(await b.family.receive(ok(await a.family.send())));
    expect(await b.db.query('awards'), hasLength(1));
  });

  test(
    'after a merge an award the child has not seen on this phone is still '
    'new, and the other phone\'s awards given before it count as seen',
    () async {
      final a = await phone('a');
      final b = await phone('b');
      ok(await b.family.pair(ok(await a.family.showCode()).join(' ')));
      Future<void> give(Phone p, String task) async => ok(
        await p.progress.give(
          weekId: p.week,
          weekday: Weekday.monday,
          taskId: task,
          awardRef: 'test.pack/star',
        ),
      );
      at(1);
      await give(a, 't1');
      ok(await a.progress.takeUnseen(a.week));
      at(2);
      await give(b, 't2');
      at(3);
      await give(a, 'e1');
      ok(await a.family.receive(ok(await b.family.send())));

      final unseen = ok(await a.progress.takeUnseen(a.week));
      final tasks = [
        for (final id in unseen)
          (await a.db.query(
            'awards',
            where: 'id = ?',
            whereArgs: [id],
          )).single['task_id'],
      ];
      expect(tasks, ['e1']);
    },
  );

  test('a file made with other words, a damaged file and a file on a phone '
      'that is not paired change nothing, a six-word code from a test build '
      'is not a pairing; six words, words not from the list and nine words '
      'are not kept', () async {
    expect(familyWords.toSet(), hasLength(256));
    final a = await phone('a');
    final b = await phone('b');
    final code = ok(await a.family.showCode());
    ok(
      await a.progress.give(
        weekId: a.week,
        weekday: Weekday.monday,
        taskId: 't1',
        awardRef: 'test.pack/star',
      ),
    );
    final file = ok(await a.family.send());
    final rows = await builtRows(b.db);
    Future<String?> refused(Uint8List bytes) async =>
        (await b.family.receive(bytes)).fold((f) => f.message, (_) => null);

    expect(await refused(file), notPaired.message);
    // A six-word code kept by a test build is not a pairing.
    await b.db.insert('settings', {
      'key': 'familyCode',
      'value': code.take(6).join(' '),
    });
    expect(ok(await b.family.state()).code, isNull);
    expect(await refused(file), notPaired.message);
    expect(ok(await b.family.showCode()), hasLength(8));
    await b.db.delete('settings', where: "key = 'familyCode'");
    // The phone that sent it, opening it again.
    expect(
      (await a.family.receive(file)).fold((f) => f.message, (_) => null),
      ownFile.message,
    );
    expect(ok(await a.family.state()).lastReceived, isNull);
    for (final typed in [
      code.take(6).join(' '),
      code.take(7).join(' '),
      [...code.take(7), 'spaceship'].join(' '),
      [...code, code.first].join(' '),
    ]) {
      expect(
        (await b.family.pair(typed)).fold((f) => f.message, (_) => null),
        wrongWords.message,
      );
    }
    expect(ok(await b.family.state()).code, isNull);

    final other = code.map((w) => w == 'tiger' ? 'lion' : 'tiger').toList();
    ok(await b.family.pair(other.join(' ')));
    expect(await refused(file), otherFamily.message);

    ok(await b.family.pair(code.join(' ')));
    expect(
      await refused(Uint8List.sublistView(file, 0, file.length - 30)),
      unreadable.message,
    );
    expect(await refused(Uint8List.fromList([1, 2, 3])), unreadable.message);
    // A zip anyone could make without the words.
    final plain = ZipEncoder().encodeBytes(
      Archive()..add(
        ArchiveFile.string(
          'starbook-family.json',
          jsonEncode({'starbookFamily': 1, 'has': {}, 'events': []}),
        ),
      ),
    );
    expect(b.family.isFamilyFile(plain), isTrue);
    expect(await refused(plain), unreadable.message);
    expect(b.family.isFamilyFile(Uint8List.fromList([1, 2, 3])), isFalse);
    expect(ok(await b.family.state()).lastReceived, isNull);
    final after = await builtRows(b.db);
    expect(after['awards'], rows['awards']);
    expect(after['weeks'], rows['weeks']);

    ok(await b.family.receive(file));
    expect(await b.db.query('awards'), hasLength(1));
  });

  test('two paired phones with one shared folder show the same week after '
      'each opens, skip a file they cannot read or use, read an unchanged '
      'file once, '
      'and stop when told', () async {
    final folder = _Folder();
    final a = await phone('a', folder: folder);
    final b = await phone('b', folder: folder);
    ok(await b.family.pair(ok(await a.family.showCode()).join(' ')));
    // Nothing happens before a folder is chosen.
    expect(ok(await a.family.syncFolder()), isFalse);
    expect(folder.files, isEmpty);
    ok(await a.family.chooseFolder());
    ok(await b.family.chooseFolder());
    folder.files['old.starbook-family'] = (
      bytes: Uint8List.fromList([1, 2, 3]),
      modified: 1,
    );
    // A file the sync app is still writing.
    folder.files['busy.starbook-family'] = (bytes: Uint8List(0), modified: 1);
    folder.busy.add('busy.starbook-family');

    at(1);
    ok(
      await a.progress.give(
        weekId: a.week,
        weekday: Weekday.monday,
        taskId: 't1',
        awardRef: 'test.pack/star',
      ),
    );
    at(2);
    ok(await b.progress.tickHabit(b.week, 'teeth'));
    at(3);
    expect(ok(await a.family.syncFolder()), isFalse);
    at(4);
    expect(ok(await b.family.syncFolder()), isTrue);
    at(5);
    expect(ok(await a.family.syncFolder()), isTrue);
    expect(await seenFrom(a.db), await seenFrom(b.db));
    expect(await a.db.query('awards'), hasLength(1));
    expect(await a.db.query('habit_ticks'), hasLength(1));
    final state = ok(await a.family.state());
    expect(state.folder, 'Family');
    expect(state.lastSynced, DateTime(m.year, m.month, m.day, 8, 5));
    expect(state.folderFailed, isFalse);

    final reads = folder.reads;
    expect(ok(await a.family.syncFolder()), isFalse);
    expect(folder.reads, reads);

    ok(await a.family.stopFolder());
    final files = {...folder.files};
    at(9);
    expect(ok(await a.family.syncFolder()), isFalse);
    expect(folder.files, files);
    expect(ok(await a.family.state()).folder, isNull);
  });

  test('a folder that cannot be reached changes nothing and says so until '
      'it can be reached again', () async {
    final folder = _Folder();
    final a = await phone('a', folder: folder);
    ok(await a.family.showCode());
    ok(await a.family.chooseFolder());
    ok(await a.family.syncFolder());
    final rows = await builtRows(a.db);
    final synced = ok(await a.family.state()).lastSynced;

    folder.reachable = false;
    at(30);
    expect(
      (await a.family.syncFolder()).fold((f) => f.message, (_) => null),
      unreachable.message,
    );
    final state = ok(await a.family.state());
    expect(state.folderFailed, isTrue);
    expect(state.lastSynced, synced);
    expect(
      (await builtRows(a.db))..remove('settings'),
      rows..remove('settings'),
    );

    folder.reachable = true;
    ok(await a.family.syncFolder());
    expect(ok(await a.family.state()).folderFailed, isFalse);
  });
}
