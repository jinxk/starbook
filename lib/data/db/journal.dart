import 'dart:convert';
import 'dart:math' show Random, max;

import 'package:sqflite/sqflite.dart';

/// The tables and settings worked out from the journal. Every other setting
/// belongs to the phone.
const builtTables = [
  'child',
  'weeks',
  'awards',
  'trophies',
  'finished',
  'habit_ticks',
  'own_habits',
];
const builtSettings = ['activeSheet', 'habitsAnswered', 'habitStickersOff'];

/// Every kind of event this version applies.
const eventKinds = {
  'week',
  'sheet',
  'reward',
  'task-add',
  'task-edit',
  'task-remove',
  'give',
  'undo',
  'child',
  'finished',
  'trophy',
  'tick',
  'untick',
  'habit-prefs',
  'own',
  'own-remove',
};

/// This phone's id, made at random the first time it is asked for.
Future<String> phoneId(DatabaseExecutor e) async {
  final rows = await e.query('settings', where: "key = 'phone'");
  if (rows.isNotEmpty) return rows.single['value']! as String;
  final random = Random.secure();
  final id = [
    for (var i = 0; i < 8; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
  await e.insert('settings', {'key': 'phone', 'value': id});
  return id;
}

/// Adds an event of this phone to the journal and applies it; returns the
/// event's id. The event is timed after every event from another phone, so
/// it wins over them whatever the two clocks say.
Future<String> record(
  DatabaseExecutor e,
  String kind,
  Map<String, Object?> data,
  DateTime at,
) async {
  final other = Sqflite.firstIntValue(
    await e.rawQuery('SELECT MAX(at) FROM journal WHERE phone != ?', [
      await phoneId(e),
    ]),
  );
  var millis = at.millisecondsSinceEpoch;
  if (other != null && millis <= other) millis = other + 1;
  final row = await _event(e, kind, data, millis);
  await _apply(e, row);
  return row['id']! as String;
}

/// For each phone, the highest event number held with every number below it
/// held too. A phone restored from an older backup can hold a later event
/// without an earlier one, and the other phone has to send it again.
Future<Map<String, int>> heldNumbers(DatabaseExecutor e) async {
  final numbers = <String, Set<int>>{};
  for (final r in await e.query('journal', columns: ['id'])) {
    final (phone, n) = _split(r['id']! as String);
    (numbers[phone] ??= {}).add(n);
  }
  final held = <String, int>{};
  for (final MapEntry(key: phone, value: ns) in numbers.entries) {
    var n = 0;
    while (ns.contains(n + 1)) {
      n++;
    }
    if (n > 0) held[phone] = n;
  }
  return held;
}

/// The events, in journal order, numbered above what [held] gives for their
/// phone, and with them every event of each week those events use. A phone
/// restored from an older backup can lack a whole week, and an award for it
/// cannot be added without the week.
Future<List<Map<String, Object?>>> eventsBeyond(
  DatabaseExecutor e,
  Map<String, int> held,
) async {
  final rows = [
    for (final r in await e.query(
      'journal',
      columns: ['id', 'phone', 'at', 'kind', 'data'],
      orderBy: 'seq',
    ))
      (row: r, d: jsonDecode(r['data']! as String) as Map<String, Object?>),
  ];
  final starts = [
    for (final r in rows)
      if (r.row['kind'] == 'week') r.d['start']! as String,
  ];
  String? weekOf(DateTime t) {
    for (final start in starts) {
      final s = DateTime.parse(start);
      if (!t.isBefore(s) && t.isBefore(DateTime(s.year, s.month, s.day + 7))) {
        return start;
      }
    }
    return null;
  }

  final giveWeeks = {
    for (final r in rows)
      if (r.row['kind'] == 'give') r.row['id']: r.d['week'],
  };
  // Ticks are named by their day, undos by their award, trophies and
  // finished books by their time.
  Object? weekUsed(({Map<String, Object?> row, Map<String, Object?> d}) r) =>
      switch (r.row['kind']) {
        'week' => r.d['start'],
        'undo' => giveWeeks[r.d['award']] ?? giveWeeks[r.d['restore']],
        'tick' || 'untick' => weekOf(DateTime.parse(r.d['day']! as String)),
        'trophy' || 'finished' => weekOf(
          DateTime.fromMillisecondsSinceEpoch(r.row['at']! as int),
        ),
        _ => r.d['week'],
      };
  bool beyond(Map<String, Object?> r) =>
      _split(r['id']! as String).$2 > (held[r['phone']] ?? 0);
  // Only the events that cannot be added without their week pull it in, so a
  // file with only ticks stays small.
  final weeks = {
    for (final r in rows)
      if (beyond(r.row))
        if (r.d['week'] case final String week) week,
  };
  // The own habits ticked in those weeks.
  final owns = {
    for (final r in rows)
      if ((r.row['kind'] == 'tick' || r.row['kind'] == 'untick') &&
          weeks.contains(weekUsed(r)))
        if (r.d['habit'] case final String h when h.startsWith('own:'))
          int.tryParse(h.substring(4)),
  };
  bool inWeek(({Map<String, Object?> row, Map<String, Object?> d}) r) =>
      switch (r.row['kind']) {
        'own' || 'own-remove' => owns.contains(r.d['id']),
        _ => weeks.contains(weekUsed(r)),
      };

  return [
    for (final r in rows)
      if (beyond(r.row) || inWeek(r)) r.row,
  ];
}

/// Adds the [events] this phone does not hold yet, then works the tables out
/// again. Returns the jobs (week start, day, task) where a second sticker came
/// to stay in this merge. Throws when an event cannot be applied.
Future<Set<(String, String, String)>> merge(
  DatabaseExecutor e,
  List<Map<String, Object?>> events,
) async {
  final before = await _extras(e);
  for (final row in events) {
    await e.insert('journal', {
      'id': row['id'],
      'phone': row['phone'],
      'at': row['at'],
      'kind': row['kind'],
      'data': row['data'],
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }
  await rebuild(e);
  final after = await _extras(e);
  return {
    for (final MapEntry(:key, :value) in after.entries)
      if (!before.containsKey(key)) value,
  };
}

/// The live awards that do not count, by event, with their job.
Future<Map<String, (String, String, String)>> _extras(
  DatabaseExecutor e,
) async => {
  for (final r in await e.rawQuery(
    'SELECT a.event, w.week_start, a.weekday, a.task_id FROM awards a '
    'JOIN weeks w ON w.id = a.week_id '
    'WHERE a.extra = 1 AND a.undone_at IS NULL',
  ))
    r['event']! as String: (
      r['week_start']! as String,
      r['weekday']! as String,
      r['task_id']! as String,
    ),
};

(String, int) _split(String id) {
  final i = id.lastIndexOf(':');
  return (id.substring(0, i), int.parse(id.substring(i + 1)));
}

/// The events in the order every phone that holds them agrees on. Each event
/// gets the latest time among its phone's events up to it, so one phone's
/// events keep the order that phone made them in whatever its clock did; then
/// by that time, phone id and number.
List<Map<String, Object?>> _ordered(List<Map<String, Object?>> events) {
  final keyed = [
    for (final row in events)
      (row: row, id: _split(row['id']! as String), at: row['at']! as int),
  ]..sort((a, b) => a.id.$2.compareTo(b.id.$2));
  final latest = <String, int>{};
  final timed = <({Map<String, Object?> row, String phone, int n, int at})>[];
  for (final e in keyed) {
    final (phone, n) = e.id;
    final at = max(e.at, latest[phone] ?? e.at);
    latest[phone] = at;
    timed.add((row: e.row, phone: phone, n: n, at: at));
  }
  timed.sort(
    (a, b) => a.at != b.at
        ? a.at.compareTo(b.at)
        : a.phone != b.phone
        ? a.phone.compareTo(b.phone)
        : a.n.compareTo(b.n),
  );
  return [for (final e in timed) e.row];
}

/// What an event sets, for the events where only one counts: the latest edit
/// of words or a setting, and the earliest start of a week.
String? _slot(String kind, Map<String, Object?> d) => switch (kind) {
  'sheet' || 'habit-prefs' || 'child' => kind,
  'reward' => 'reward ${d['week']}',
  'task-edit' => 'task-edit ${d['week']} ${d['task']}',
  'own' => 'own ${d['id']}',
  'tick' || 'untick' => 'tick ${d['day']} ${d['habit']}',
  'week' => 'week ${d['start']}',
  _ => null,
};

Future<Map<String, Object?>> _event(
  DatabaseExecutor e,
  String kind,
  Map<String, Object?> data,
  int at,
) async {
  final phone = await phoneId(e);
  final last = Sqflite.firstIntValue(
    await e.rawQuery(
      'SELECT MAX(CAST(substr(id, ?) AS INTEGER)) FROM journal '
      'WHERE phone = ?',
      [phone.length + 2, phone],
    ),
  );
  final row = <String, Object?>{
    'id': '$phone:${(last ?? 0) + 1}',
    'phone': phone,
    'at': at,
    'kind': kind,
    'data': jsonEncode(data),
  };
  await e.insert('journal', row);
  return row;
}

/// Clears the rows worked out from the journal and applies every event again,
/// in the order of [_ordered], which is `seq` order on a phone that never
/// added another phone's events. Where only one event counts for the same
/// thing (the latest edit, the earliest week start), the others are left out;
/// the weeks and own habits come first, as an event can use a week or habit
/// whose counting event comes later.
Future<void> rebuild(DatabaseExecutor e) async {
  for (final table in builtTables) {
    await e.delete(table);
  }
  await e.delete(
    'settings',
    where: 'key IN (${builtSettings.map((_) => '?').join(', ')})',
    whereArgs: builtSettings,
  );
  final events = _ordered([...await e.query('journal', orderBy: 'seq')]);
  final winner = <String, Map<String, Object?>>{};
  final slots = Map<Map<String, Object?>, String>.identity();
  for (final row in events) {
    final kind = row['kind']! as String;
    final slot = _slot(
      kind,
      jsonDecode(row['data']! as String) as Map<String, Object?>,
    );
    if (slot == null) continue;
    slots[row] = slot;
    if (kind != 'week' || !winner.containsKey(slot)) winner[slot] = row;
  }
  bool counts(Map<String, Object?> row) =>
      slots[row] == null || identical(winner[slots[row]], row);
  bool early(Map<String, Object?> row) =>
      row['kind'] == 'week' || row['kind'] == 'own';
  for (final row in events) {
    if (early(row) && counts(row)) await _apply(e, row);
  }
  for (final row in events) {
    if (!early(row) && counts(row)) await _apply(e, row);
  }
}

/// Writes one event for each row of a store that has no journal yet; the rows
/// stay as they are. A row with no time of its own gets [now].
Future<void> convertToJournal(DatabaseExecutor e, DateTime now) async {
  Future<String> add(String kind, Map<String, Object?> data, [int? at]) async {
    final row = await _event(e, kind, data, at ?? now.millisecondsSinceEpoch);
    return row['id']! as String;
  }

  Future<String?> setting(String key) async {
    final rows = await e.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.single['value']! as String;
  }

  final active = await setting('activeSheet');
  if (active != null) await add('sheet', {'ref': active});
  final answered = await setting('habitsAnswered');
  final off = await setting('habitStickersOff');
  if (answered != null || off != null) {
    await add('habit-prefs', {
      'answered': answered == null ? const [] : jsonDecode(answered),
      'stickerOff': off == null ? const [] : jsonDecode(off),
    });
  }
  for (final r in await e.query('child')) {
    await add('child', {'name': r['name'], 'picture': r['picture']});
  }
  for (final r in await e.query('weeks', orderBy: 'id')) {
    final start = r['week_start']! as String;
    await add('week', {
      'start': start,
      'sheetRef': r['sheet_ref'],
      'sheet': jsonDecode(r['sheet_json']! as String),
    }, DateTime.parse(start).millisecondsSinceEpoch);
    if (r['special_reward'] != null) {
      await add('reward', {'week': start, 'text': r['special_reward']});
    }
  }
  for (final r in await e.query('own_habits', orderBy: 'id')) {
    await add('own', {
      'id': r['id'],
      'text': r['text'],
      'picture': r['picture'],
      'days': r['days'],
    });
    if (r['removed_at'] != null) {
      await add('own-remove', {'id': r['id']}, r['removed_at']! as int);
    }
  }
  for (final r in await e.rawQuery(
    'SELECT a.*, w.week_start FROM awards a JOIN weeks w ON w.id = a.week_id '
    'ORDER BY a.id',
  )) {
    final id = await add('give', {
      'week': r['week_start'],
      'day': r['weekday'],
      'task': r['task_id'],
      'award': r['award_ref'],
      'stars': r['stars'],
      'sticker': r['sticker'],
      'undone': r['undone_at'],
    }, r['given_at']! as int);
    await e.update(
      'awards',
      {'event': id},
      where: 'id = ?',
      whereArgs: [r['id']],
    );
  }
  for (final r in await e.query('habit_ticks', orderBy: 'rowid')) {
    final day = r['day']! as String;
    await add('tick', {
      'day': day,
      'habit': r['habit_id'],
    }, DateTime.parse(day).millisecondsSinceEpoch);
  }
  for (final r in await e.query('finished', orderBy: 'rowid')) {
    await add('finished', {
      'kind': r['kind'],
      'ref': r['ref'],
    }, r['finished_at']! as int);
  }
  for (final r in await e.query('trophies', orderBy: 'rowid')) {
    await add('trophy', {'ref': r['milestone_ref']}, r['earned_at']! as int);
  }
}

Future<void> _apply(DatabaseExecutor e, Map<String, Object?> event) async {
  final at = event['at']! as int;
  final d = jsonDecode(event['data']! as String) as Map<String, Object?>;
  switch (event['kind']) {
    case 'week':
      await e.insert('weeks', {
        'week_start': d['start']! as String,
        'sheet_ref': d['sheetRef']! as String,
        'sheet_json': jsonEncode(d['sheet']! as Map),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    case 'sheet':
      await _put(e, 'activeSheet', d['ref']! as String);
    case 'reward':
      await e.update(
        'weeks',
        {'special_reward': d['text'] as String?},
        where: 'id = ?',
        whereArgs: [await _weekId(e, d['week'])],
      );
    case 'task-add':
      await _changeSheet(
        e,
        d['week'],
        (s) => addTaskTo(
          s,
          d['day']! as String,
          d['id']! as String,
          d['text']! as String,
        ),
      );
    case 'task-edit':
      await _changeSheet(
        e,
        d['week'],
        (s) => editTaskIn(s, d['task']! as String, d['text']! as String),
      );
    case 'task-remove':
      // Two phones can each remove another task of one day; the remove that
      // would leave a day with nothing to do is skipped, so its task stays. A
      // sheet that already broke the rule (from before it) is not held to it.
      await _changeSheet(e, d['week'], (s) {
        final after = jsonDecode(jsonEncode(s)) as Map<String, Object?>;
        removeTaskFrom(after, d['task']! as String);
        if (_everyDayHasATask(after) || !_everyDayHasATask(s)) {
          removeTaskFrom(s, d['task']! as String);
        }
      });
    case 'give':
      final week = await _weekId(e, d['week']);
      if (d['replaces'] != null) {
        await e.update(
          'awards',
          {'undone_at': at},
          where:
              'event = ? AND week_id = ? AND weekday = ? AND task_id = ? '
              'AND undone_at IS NULL',
          whereArgs: [d['replaces'], week, d['day'], d['task']],
        );
      }
      var undone = d['undone'] as int?;
      final live = undone != null
          ? null
          : (await e.query(
              'awards',
              columns: ['id', 'given_at', 'event'],
              where: _liveIn,
              whereArgs: [week, d['day'], d['task']],
            )).firstOrNull;
      // An award already holds the place (two phones gave one, or an undo on
      // the other phone brought one back): the one applied first, the earlier
      // in the shared order, counts. A sticker the child was shown stays in
      // the book as an extra that counts for nothing; any other award is
      // undone. give() refuses a second give on one phone.
      final sticker = d['sticker'] as String?;
      final extra = live != null && sticker != null;
      if (live != null && sticker == null) undone = at;
      await e.insert('awards', {
        'week_id': week,
        'weekday': d['day']! as String,
        'task_id': d['task']! as String,
        'award_ref': d['award']! as String,
        'stars': d['stars']! as int,
        'sticker': sticker,
        'given_at': at,
        'undone_at': undone,
        'event': event['id']! as String,
        'extra': extra ? 1 : 0,
      });
    case 'undo':
      final job = (await e.query(
        'awards',
        columns: ['week_id', 'weekday', 'task_id'],
        where: 'event = ? AND undone_at IS NULL',
        whereArgs: [d['award']],
      )).firstOrNull;
      await e.update(
        'awards',
        {'undone_at': at},
        where: 'event = ? AND undone_at IS NULL',
        whereArgs: [d['award']],
      );
      final back = d['restore'] == null
          ? null
          : (await e.query(
              'awards',
              where: 'event = ? AND undone_at IS NOT NULL',
              whereArgs: [d['restore']],
            )).firstOrNull;
      if (back != null) {
        // When an award from the other phone holds the place, a sticker comes
        // back as an extra and any other award stays undone.
        final held = (await e.query(
          'awards',
          columns: ['id'],
          where: _liveIn,
          whereArgs: [back['week_id'], back['weekday'], back['task_id']],
        )).isNotEmpty;
        if (!held || back['sticker'] != null) {
          await e.update(
            'awards',
            {'undone_at': null, 'extra': held ? 1 : 0},
            where: 'id = ?',
            whereArgs: [back['id']],
          );
        }
      }
      // The award that counted is gone: the job's first extra counts now.
      if (job != null) {
        final whereJob = [job['week_id'], job['weekday'], job['task_id']];
        if ((await e.query(
          'awards',
          columns: ['id'],
          where: _liveIn,
          whereArgs: whereJob,
        )).isEmpty) {
          await e.rawUpdate(
            'UPDATE awards SET extra = 0 WHERE id = (SELECT MIN(id) FROM awards '
            'WHERE week_id = ? AND weekday = ? AND task_id = ? '
            'AND undone_at IS NULL AND extra = 1)',
            whereJob,
          );
        }
      }
    case 'child':
      await e.insert('child', {
        'id': 1,
        'name': d['name'] as String?,
        'picture': d['picture'] as String?,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    case 'finished':
      await e.insert('finished', {
        'kind': d['kind']! as String,
        'ref': d['ref']! as String,
        'finished_at': at,
      });
    case 'trophy':
      await e.insert('trophies', {
        'milestone_ref': d['ref']! as String,
        'earned_at': at,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      // Earned on both phones: the earlier time counts.
      await e.update(
        'trophies',
        {'earned_at': at},
        where: 'milestone_ref = ? AND earned_at > ?',
        whereArgs: [d['ref'], at],
      );
    case 'tick':
      await e.insert('habit_ticks', {
        'day': d['day']! as String,
        'habit_id': d['habit']! as String,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    case 'untick':
      await e.delete(
        'habit_ticks',
        where: 'day = ? AND habit_id = ?',
        whereArgs: [d['day'], d['habit']],
      );
    case 'habit-prefs':
      await _put(
        e,
        'habitsAnswered',
        jsonEncode((d['answered']! as List).cast<String>()),
      );
      await _put(
        e,
        'habitStickersOff',
        jsonEncode((d['stickerOff']! as List).cast<String>()),
      );
    case 'own':
      final row = {
        'text': d['text']! as String,
        'picture': d['picture']! as String,
        'days': d['days']! as int,
      };
      final changed = await e.update(
        'own_habits',
        row,
        where: 'id = ?',
        whereArgs: [d['id']],
      );
      if (changed == 0) {
        await e.insert('own_habits', {'id': d['id']! as int, ...row});
      }
    case 'own-remove':
      await e.update(
        'own_habits',
        {'removed_at': at},
        where: 'id = ? AND removed_at IS NULL',
        whereArgs: [d['id']],
      );
    default:
      throw FormatException('unknown event ${event['kind']}');
  }
}

// The award that counts for a job.
const _liveIn =
    'week_id = ? AND weekday = ? AND task_id = ? AND undone_at IS NULL '
    'AND extra = 0';

Future<int> _weekId(DatabaseExecutor e, Object? start) async {
  final rows = await e.query(
    'weeks',
    columns: ['id'],
    where: 'week_start = ?',
    whereArgs: [start],
  );
  if (rows.isEmpty) throw FormatException('no week $start');
  return rows.single['id']! as int;
}

Future<void> _changeSheet(
  DatabaseExecutor e,
  Object? start,
  void Function(Map<String, Object?> sheet) change,
) async {
  final id = await _weekId(e, start);
  final rows = await e.query(
    'weeks',
    columns: ['sheet_json'],
    where: 'id = ?',
    whereArgs: [id],
  );
  final sheet =
      jsonDecode(rows.single['sheet_json']! as String) as Map<String, Object?>;
  change(sheet);
  await e.update(
    'weeks',
    {'sheet_json': jsonEncode(sheet)},
    where: 'id = ?',
    whereArgs: [id],
  );
}

Future<void> _put(DatabaseExecutor e, String key, String value) => e.insert(
  'settings',
  {'key': key, 'value': value},
  conflictAlgorithm: ConflictAlgorithm.replace,
);

List<Map<String, Object?>> _days(Map<String, Object?> sheet) =>
    ((sheet['days'] as List?) ?? const []).cast<Map<String, Object?>>();

/// The task lists of a raw sheet: every day's tasks, then the every-day ones.
List<List<Object?>> taskLists(Map<String, Object?> sheet) => [
  for (final d in _days(sheet))
    if (d['tasks'] != null) d['tasks']! as List<Object?>,
  if (sheet['everyDay'] != null) sheet['everyDay']! as List<Object?>,
];

/// True when no day's own list is empty and every day has a task that is not
/// a bonus, its own or an every-day one; removeTask keeps the same rule.
bool _everyDayHasATask(Map<String, Object?> sheet) {
  final everyDay = (sheet['everyDay'] as List?) ?? const [];
  return _days(sheet).every((d) {
    final tasks = d['tasks'] as List?;
    if (tasks != null && tasks.isEmpty) return false;
    return [...?tasks, ...everyDay].any((t) => (t as Map)['bonus'] != true);
  });
}

/// Adds task [id] to [weekday]'s list of a raw sheet; nothing when the day is
/// not on it.
void addTaskTo(
  Map<String, Object?> sheet,
  String weekday,
  String id,
  String text,
) {
  final day = _days(sheet).where((d) => d['weekday'] == weekday).firstOrNull;
  if (day == null) return;
  ((day['tasks'] ??= <Object?>[]) as List<Object?>).add({
    'id': id,
    'text': text,
  });
}

/// Gives task [id] of a raw sheet new words and drops the words written for
/// the old ones.
void editTaskIn(Map<String, Object?> sheet, String id, String text) {
  final task = [
    for (final list in taskLists(sheet))
      ...list.cast<Map<String, Object?>>().where((t) => t['id'] == id),
  ].firstOrNull;
  if (task == null) return;
  task['text'] = text;
  task.remove('say');
  task.remove('cheer');
  task.remove('tip');
}

/// Removes task [id] from every list of a raw sheet; false when it was on none.
bool removeTaskFrom(Map<String, Object?> sheet, String id) {
  var found = false;
  for (final list in taskLists(sheet)) {
    final before = list.length;
    list.removeWhere((t) => (t as Map)['id'] == id);
    found = found || list.length != before;
  }
  return found;
}
