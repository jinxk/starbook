import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:starbook/data/pack/default_packs.dart';
import 'package:starbook/data/pack/pack_parser.dart';
import 'package:starbook/data/pack/pack_validator.dart';
import 'package:starbook/domain/pack/pack.dart';
import 'package:starbook/domain/progress/progress.dart';

Map<String, dynamic> validPack() =>
    jsonDecode('''
{"starbook": 1, "id": "test.pack", "revision": 1, "title": "Test",
 "sheets": [{"id": "week", "title": "Week",
   "days": [{"weekday": "monday", "title": "Mon", "tasks": [{"id": "t1", "text": "Write A"}]}],
   "everyDay": [{"id": "t2", "text": "Read", "bonus": true}]}],
 "awards": [{"id": "star", "kind": "star", "label": "Star"}]}
''')
        as Map<String, dynamic>;

void main() {
  group('validatePack rejects', () {
    test('a pack without an id', () {
      final p = validPack()..remove('id');
      expect(validatePack(p), ['id is missing']);
    });

    test('a day with a weekday that does not exist', () {
      final p = validPack();
      p['sheets'][0]['days'][0]['weekday'] = 'funday';
      expect(validatePack(p), [
        'sheets[0].days[0].weekday: "funday" is not one of monday, tuesday, '
            'wednesday, thursday, friday, saturday, sunday',
      ]);
    });

    test('an id used twice in a list, and a task id used twice in a sheet', () {
      final p = validPack();
      p['awards'].add({'id': 'star', 'kind': 'stamp', 'label': 'Good'});
      expect(validatePack(p), ['awards[1].id: "star" is already used']);

      final q = validPack();
      q['sheets'][0]['everyDay'][0]['id'] = 't1';
      expect(validatePack(q), [
        'sheets[0].everyDay[0].id: "t1" is already used',
      ]);
    });

    test('an award of an unknown kind', () {
      final p = validPack();
      p['awards'][0]['kind'] = 'badge';
      expect(validatePack(p), [
        'awards[0].kind: "badge" is not one of star, stamp, sticker',
      ]);
    });

    test('an award whose retired is not true or false', () {
      final p = validPack();
      p['awards'][0]['retired'] = 'yes';
      expect(validatePack(p), ['awards[0].retired: must be true or false']);
    });

    test('a revision that is not a whole number, but takes 2.0 as 2', () {
      final p = validPack()..['revision'] = 1.5;
      expect(validatePack(p), ['revision: must be a whole number']);

      p['revision'] = 2.0;
      expect(validatePack(p), isEmpty);
      final parsed = parsePack(jsonEncode(p));
      expect(parsed.isRight(), isTrue);
      expect((parsed as Right).value.revision, 2);
    });

    test('a task cheer that is empty or over 40 characters, and loads one of '
        '40', () {
      final p = validPack();
      p['sheets'][0]['days'][0]['tasks'][0]['cheer'] = 'x' * 40;
      expect(validatePack(p), isEmpty);
      final parsed = parsePack(jsonEncode(p));
      expect(
        (parsed as Right).value.sheets[0].days[0].tasks[0].cheer,
        'x' * 40,
      );

      p['sheets'][0]['days'][0]['tasks'][0]['cheer'] = '';
      expect(validatePack(p), [
        'sheets[0].days[0].tasks[0].cheer: must not be empty',
      ]);

      p['sheets'][0]['days'][0]['tasks'][0]['cheer'] = 'x' * 41;
      expect(validatePack(p), [
        'sheets[0].days[0].tasks[0].cheer: must be 40 characters or fewer',
      ]);
    });

    test('a task tip that is not text, blank, on two lines or over 80 '
        'characters, and loads one of 80 trimmed', () {
      final p = validPack();
      final task = p['sheets'][0]['days'][0]['tasks'][0];
      task['tip'] = ' ${'x' * 80} ';
      expect(validatePack(p), isEmpty);
      expect(
        (parsePack(jsonEncode(p)) as Right)
            .value
            .sheets[0]
            .days[0]
            .tasks[0]
            .tip,
        'x' * 80,
      );

      for (final (value, reason) in [
        (5, 'must be text'),
        ('   ', 'must not be empty'),
        ('Ask.\nWait.', 'must not have line breaks'),
        ('x' * 81, 'must be 80 characters or fewer'),
      ]) {
        task['tip'] = value;
        expect(validatePack(p), ['sheets[0].days[0].tasks[0].tip: $reason']);
      }
    });

    test('a story page ask that is not text, blank, on two lines or over 45 '
        'characters, and loads one of 45 trimmed', () {
      final p = validPack();
      final page = <String, dynamic>{'text': 'I see a cat.'};
      p['stories'] = [
        {
          'id': 's',
          'title': 'S',
          'level': 1,
          'pages': [page],
        },
      ];
      page['ask'] = ' ${'x' * 45} ';
      expect(validatePack(p), isEmpty);
      expect(
        (parsePack(jsonEncode(p)) as Right).value.stories[0].pages[0].ask,
        'x' * 45,
      );

      for (final (value, reason) in [
        (5, 'must be text'),
        ('   ', 'must not be empty'),
        ('Ask.\nWait.', 'must not have line breaks'),
        ('x' * 46, 'must be 45 characters or fewer'),
      ]) {
        page['ask'] = value;
        expect(validatePack(p), ['stories[0].pages[0].ask: $reason']);
      }
    });

    test('a card count that is not a whole number from 1 to 10, or has no '
        'picture, and loads a count of 10', () {
      final p = validPack();
      final card = <String, dynamic>{
        'word': 'ten',
        'picture': 'banana',
        'count': 10,
      };
      p['wordbooks'] = [
        {
          'id': 'count',
          'title': 'Count',
          'cards': [card],
        },
      ];
      expect(validatePack(p), isEmpty);
      final parsed = parsePack(jsonEncode(p));
      expect((parsed as Right).value.wordBooks[0].cards[0].count, 10);

      for (final n in [11, 0]) {
        card['count'] = n;
        expect(validatePack(p), [
          'wordbooks[0].cards[0].count: must be from 1 to 10',
        ]);
      }

      card['count'] = 2.5;
      expect(validatePack(p), [
        'wordbooks[0].cards[0].count: must be a whole number',
      ]);

      card
        ..['count'] = 3
        ..remove('picture')
        ..['big'] = '3';
      expect(validatePack(p), ['wordbooks[0].cards[0]: count needs a picture']);
    });

    test('a habit list with a missing id, a missing text, a repeated id, a '
        'bad picture or a bad sticker', () {
      final p = validPack();
      p['sheets'][0]['habits'] = [
        {'text': 'Bath', 'picture': 'soap'},
        {'id': 'teeth', 'picture': 'toothbrush'},
        {'id': 'teeth', 'text': 'Teeth at night', 'picture': 'moon'},
        {'id': 'lunch', 'text': 'Lunch', 'picture': 'Rice Bowl'},
        {'id': 'bath', 'text': 'Bath', 'picture': 'soap', 'sticker': 'bubbles'},
        {'id': 'play', 'text': 'Play', 'picture': 'ball', 'sticker': 'bubble'},
      ];
      expect(validatePack(p), [
        'sheets[0].habits[0]: id is missing',
        'sheets[0].habits[1]: text is missing',
        'sheets[0].habits[2].id: "teeth" is already used',
        'sheets[0].habits[3].picture: "Rice Bowl" is not a valid picture',
        'sheets[0].habits[5].sticker: "bubble" is not a sticker',
      ]);
    });

    test('sheet letters that are not 2 or 3 different letters a to z, and '
        'takes 2 or 3', () {
      List<String> check(Object letters) {
        final p = validPack();
        p['sheets'][0]['letters'] = letters;
        return validatePack(p);
      }

      expect(check(['m', 's']), isEmpty);
      expect(check(['m', 's', 't']), isEmpty);
      expect(check('mst'), ['sheets[0].letters: must be a list']);
      expect(check(['m']), ['sheets[0].letters: must have 2 or 3 letters']);
      expect(check(['a', 'm', 's', 't']), [
        'sheets[0].letters: must have 2 or 3 letters',
      ]);
      expect(check(['M', 'st', 1]), [
        'sheets[0].letters[0]: "M" is not a valid letter',
        'sheets[0].letters[1]: "st" is not a valid letter',
        'sheets[0].letters[2]: must be text',
      ]);
      expect(check(['m', 'm']), ['sheets[0].letters[1]: "m" is already used']);
    });

    test('a next sheet that is not in the pack, and takes one that is, an '
        'earlier one or the sheet itself', () {
      final first = validPack()['sheets'][0] as Map<String, dynamic>;
      List<String> check(Object next) {
        final p = validPack();
        p['sheets'] = [
          {...first, 'next': 'second'},
          {...first, 'id': 'second', 'next': next},
        ];
        return validatePack(p);
      }

      expect(check(first['id'] as Object), isEmpty);
      expect(check('second'), isEmpty);
      expect(check('week-9'), [
        'sheets[1].next: "week-9" is not a sheet in this pack',
      ]);
      expect(check(1), ['sheets[1].next: must be text']);
    });

    test('a course whose sheets break the next chain, are not in the pack or '
        'sit in two courses, or whose then is not a course, and takes a last '
        'sheet that loops or has no next', () {
      final first = validPack()['sheets'][0] as Map<String, dynamic>;
      List<String> check(
        List<Map<String, dynamic>> courses, {
        Object? lastNext = 'a',
      }) {
        final p = validPack();
        p['sheets'] = [
          {...first, 'id': 'a', 'next': 'b'},
          {...first, 'id': 'b', 'next': 'c'},
          {...first, 'id': 'c', 'next': ?lastNext},
          {...first, 'id': 'd'},
        ];
        p['courses'] = courses;
        return validatePack(p);
      }

      Map<String, dynamic> course(List<String> sheets, [Object? then]) => {
        'id': 'one',
        'title': 'One',
        'sheets': sheets,
        'then': ?then,
      };

      expect(
        check([
          course(['a', 'b', 'c']),
        ]),
        isEmpty,
      );
      expect(
        check([
          course(['a', 'b', 'c']),
        ], lastNext: null),
        isEmpty,
      );
      expect(
        check([
          course(['a', 'b', 'c'], 'two'),
          {
            'id': 'two',
            'title': 'Two',
            'about': 'Four.',
            'sheets': ['d'],
            'then': 'other.pack/x',
          },
        ]),
        isEmpty,
      );
      expect(
        check([
          course(['a', 'c']),
        ]),
        ['courses[0].sheets[0]: next is not c'],
      );
      expect(
        check([
          course(['a', 'b', 'c']),
        ], lastNext: 'b'),
        ['courses[0].sheets[2]: next is not a'],
      );
      expect(
        check([
          course(['a', 'week-9']),
        ]),
        ['courses[0].sheets[1]: "week-9" is not a sheet in this pack'],
      );
      expect(
        check([
          course(['d']),
          {
            ...course(['d']),
            'id': 'two',
          },
        ]),
        ['courses[1].sheets[0]: "d" is already in courses[0]'],
      );
      expect(
        check([
          course(['a', 'b', 'c'], 'two'),
        ]),
        ['courses[0].then: "two" is not a course in this pack'],
      );
      expect(
        check([
          course(['a', 'b', 'c'], 'Two'),
        ]),
        ['courses[0].then: "Two" is not a valid reference'],
      );
      expect(check([course([])]), ['courses[0].sheets: must not be empty']);
      expect(
        check([
          {
            ...course(['d']),
            'about': 'x' * 81,
          },
        ]),
        ['courses[0].about: must be 80 characters or fewer'],
      );
    });
  });

  test('courses are ordered along then chains from a course nothing points '
      'to, across packs, then the rest in pack order, each once', () {
    Course c(String id, [String? then]) =>
        Course(id: id, title: id, sheets: ['s'], then: then);
    Pack p(String id, List<Course> courses) => Pack(
      id: id,
      revision: 1,
      title: id,
      language: 'en-IN',
      courses: courses,
    );
    final order = courseOrder([
      p('a', [c('two', 'b/three'), c('one', 'two'), c('loop', 'loop')]),
      p('b', [c('three'), c('lone')]),
    ]);
    expect(
      [for (final (pack, c) in order) '${pack.id}/${c.id}'],
      ['a/one', 'a/two', 'b/three', 'b/lone', 'a/loop'],
    );
  });

  test(
    'parsePack gives a failure, never throws, for text that is not a pack',
    () {
      expect(
        (parsePack('{') as Left).value.message,
        'the file is not valid JSON',
      );
      expect(
        (parsePack('[]') as Left).value.message,
        'the file is not a Starbook pack',
      );
      expect(parsePack('\uFEFF${jsonEncode(validPack())}').isRight(), isTrue);
    },
  );

  test('every default pack loads from the app bundle and passes', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final result = await loadDefaultPacks();
    if (result.isLeft()) fail((result as Left).value.message);
    final files = Directory(
      'packs',
    ).listSync().where((f) => f.path.endsWith('.json')).length;
    expect((result as Right).value.length, files);
  });

  test('every task on the Little learner week sheet has a tip', () {
    final Pack pack =
        (parsePack(File('packs/sample-week.json').readAsStringSync()) as Right)
            .value;
    final sheet = pack.sheets.firstWhere((s) => s.id == 'little-learner');
    expect([
      for (final t in [
        for (final d in sheet.days) ...d.tasks,
        ...sheet.everyDay,
      ])
        if (t.tip == null) t.id,
    ], isEmpty);
  });

  test('an opens of number-board passes the pack check and opens the board; an '
      'opens this app does not know passes and opens nothing', () {
    final p = validPack();
    final sheet = (p['sheets'] as List).first as Map<String, dynamic>;
    final days = sheet['days'] as List;
    final everyDay = sheet['everyDay'] as List;
    ((days.first as Map)['tasks'] as List).first['opens'] = 'number-board';
    (everyDay.first as Map)['opens'] = 'clock-game';
    expect(validatePack(p), isEmpty);
    final Pack pack = (parsePack(jsonEncode(p)) as Right).value;
    expect(
      bookKindOf([pack], 'test.pack/week', 'number-board'),
      BookKind.board,
    );
    expect(bookKindOf([pack], 'test.pack/week', 'clock-game'), isNull);
  });

  test('the Little learner week names m, s and t, each in its writing tasks, '
      'and each says its Letter sounds line, which has a Heart clip; the school '
      'sheet names none', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final packs = [
      for (final text in (await loadDefaultPacks() as Right).value as List)
        (parsePack(text as String) as Right).value as Pack,
    ];
    final sheets = packs
        .firstWhere((p) => p.id == 'starbook.sample-week')
        .sheets;
    final sheet = sheets.firstWhere((s) => s.id == 'little-learner');
    expect(sheet.letters, ['m', 's', 't']);
    expect(sheets.firstWhere((s) => s.id == 'superstar-week').letters, isEmpty);
    final writing = [
      for (final d in sheet.days)
        for (final t in d.tasks)
          if (t.icon == 'pencil') t.text,
    ].join(' ');
    final clips = {
      for (final c
          in ((jsonDecode(
                        utf8.decode(
                          ZipDecoder()
                                  .decodeBytes(
                                    File(
                                      'assets/voices/heart.starbook-voice',
                                    ).readAsBytesSync(),
                                  )
                                  .find('voice.json')!
                                  .content
                              as List<int>,
                        ),
                      )
                      as Map<String, dynamic>)['clips']
                  as List)
              .cast<Map<String, dynamic>>())
        c['text'] as String,
    };
    for (final l in sheet.letters) {
      expect(writing, matches(RegExp('\\b$l\\b')), reason: l);
      final line = letterLine(packs, l)!;
      final upper = l.toUpperCase();
      expect(line.text, startsWith('$upper. '));
      expect(clips, contains(line.text));
    }
  });

  test('the Little learner weeks run 1 to 9, a to z, then Sound it out weeks 1 '
      'to 8 and Early writing weeks 1 to 9, each course looping to its week 1, '
      'each week with its letters in its writing tasks, '
      '4 tasks a day with tips, week 1 habit ids, books that open and a Heart '
      'clip for every line', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final packs = [
      for (final text in (await loadDefaultPacks() as Right).value as List)
        (parsePack(text as String) as Right).value as Pack,
    ];
    final sample = packs.firstWhere((p) => p.id == 'starbook.sample-week');
    final sheets = {for (final s in sample.sheets) s.id: s};
    final clips = {
      for (final c
          in ((jsonDecode(
                        utf8.decode(
                          ZipDecoder()
                                  .decodeBytes(
                                    File(
                                      'assets/voices/heart.starbook-voice',
                                    ).readAsBytesSync(),
                                  )
                                  .find('voice.json')!
                                  .content
                              as List<int>,
                        ),
                      )
                      as Map<String, dynamic>)['clips']
                  as List)
              .cast<Map<String, dynamic>>())
        c['text'] as String,
    };
    const weeks = {
      'little-learner': ['m', 's', 't'],
      'little-learner-2': ['b', 'k', 'f'],
      'little-learner-3': ['d', 'j', 'n'],
      'little-learner-4': ['p', 'v', 'l'],
      'little-learner-5': ['z', 'r', 'x'],
      'little-learner-6': ['a', 'e', 'i'],
      'little-learner-7': ['o', 'u', 'g'],
      'little-learner-8': ['h', 'y', 'q'],
      'little-learner-9': ['c', 'w'],
    };
    expect(weeks.values.expand((l) => l).toSet().length, 26);
    const soundItOut = {
      'sound-it-out-1': ['m', 'a'],
      'sound-it-out-2': ['s', 'a'],
      'sound-it-out-3': ['m', 's', 'a'],
      'sound-it-out-4': ['s', 'a', 't'],
      'sound-it-out-5': ['i', 'p', 'n'],
      'sound-it-out-6': ['o', 'd', 'g'],
      'sound-it-out-7': ['u', 'e'],
      'sound-it-out-8': <String>[],
    };
    const earlyWriting = {
      'early-writing-1': ['m', 's', 't'],
      'early-writing-2': ['b', 'k', 'f'],
      'early-writing-3': ['d', 'j', 'n'],
      'early-writing-4': ['p', 'v', 'l'],
      'early-writing-5': ['z', 'r', 'x'],
      'early-writing-6': ['a', 'e', 'i'],
      'early-writing-7': ['o', 'u', 'g'],
      'early-writing-8': ['h', 'y', 'q'],
      'early-writing-9': ['c', 'w'],
    };
    final habits = [for (final h in sheets['little-learner']!.habits) h.id];
    final ids = [...weeks.keys, ...soundItOut.keys, ...earlyWriting.keys];
    for (final (i, id) in ids.indexed) {
      final sheet = sheets[id]!;
      expect(sheet.next, switch (id) {
        'little-learner-9' => 'little-learner',
        'sound-it-out-8' => 'sound-it-out-1',
        'early-writing-9' => 'early-writing-1',
        _ => ids[i + 1],
      }, reason: id);
      expect(sheet.letters, weeks[id] ?? soundItOut[id] ?? earlyWriting[id]);
      expect([for (final h in sheet.habits) h.id], habits);
      final writing = [
        for (final d in sheet.days)
          for (final t in d.tasks)
            if (t.icon == 'pencil') t.text,
      ].join(' ');
      for (final l in sheet.letters) {
        expect(writing, matches(RegExp('\\b$l\\b')), reason: '$id $l');
      }
      expect(sheet.days.length, 5, reason: id);
      for (final day in sheet.days) {
        expect(clips, contains(day.title));
        expect(day.tasks.length, 4, reason: '$id ${day.title}');
        expect(day.tasks.where((t) => t.bonus).length, 1);
        for (final t in day.tasks) {
          expect(t.tip, isNotNull, reason: t.text);
          expect(t.tip, isNot(matches(RegExp(r'\b[a-z]uh\b'))), reason: t.text);
          expect(clips, contains(t.text));
          if (t.cheer != null) expect(clips, contains(t.cheer));
          if (t.opens != null) {
            expect(
              bookKindOf(packs, 'starbook.sample-week/$id', t.opens!),
              isNotNull,
              reason: t.opens,
            );
          }
        }
      }
    }
    expect(sheets['superstar-week']!.next, isNull);
    expect(
      [for (final c in sample.courses) '${c.id} ${c.sheets} ${c.then}'],
      [
        'letter-sounds ${weeks.keys.toList()} sound-it-out',
        'sound-it-out ${soundItOut.keys.toList()} early-writing',
        'early-writing ${earlyWriting.keys.toList()} null',
      ],
    );
  });

  test('the Little learner week has the four cue habits in day order, and the '
      'school sheet keeps its six habit ids', () {
    final Pack pack =
        (parsePack(File('packs/sample-week.json').readAsStringSync()) as Right)
            .value;
    List<String> habitIds(String sheet) => [
      for (final h in pack.sheets.firstWhere((s) => s.id == sheet).habits) h.id,
    ];
    expect(habitIds('little-learner'), [
      'teeth-morning',
      'own-hands',
      'toys',
      'teeth-night',
    ]);
    expect(habitIds('superstar-week'), [
      'bath',
      'teeth-morning',
      'teeth-night',
      'breakfast',
      'lunch',
      'dinner',
    ]);
  });

  test('the Letter sounds book has A to Z once each, B D P T K first and C, W '
      'last, its word is the letter pair, and a card says a sound only where '
      'Heart says it cleanly, else the letter and a word', () {
    final json =
        jsonDecode(File('packs/vowels.json').readAsStringSync())
            as Map<String, dynamic>;
    final book =
        (json['wordbooks'] as List).firstWhere(
              (b) => (b as Map)['id'] == 'letter-sounds',
            )
            as Map<String, dynamic>;
    // Held sounds and short vowels only, each with a phoneme hint in
    // tool/voice/render.py where Heart would read it as letter names. "buh" is
    // not the sound the tips teach.
    const sounds = {
      'M': 'mmm',
      'S': 'sss',
      'F': 'fff',
      'L': 'lll',
      'N': 'nnn',
      'R': 'rrr',
      'V': 'vvv',
      'Z': 'zzz',
      'A': 'a',
      'E': 'eh',
      'I': 'ih',
      'O': 'ah',
      'U': 'uh',
    };
    final say = RegExp(
      r'^([A-Z])\. (?:\1 says ([a-z]+)\. )?\1 (?:for|as in) [a-z]+\.$',
    );
    final letters = <String>[];
    for (final card in (book['cards'] as List).cast<Map<String, dynamic>>()) {
      final m = say.firstMatch(card['say'] as String);
      expect(m, isNotNull, reason: card['say'] as String);
      final letter = m!.group(1)!;
      expect(card['word'], '$letter${letter.toLowerCase()}');
      expect(m.group(2), sounds[letter], reason: card['say'] as String);
      letters.add(letter);
    }
    expect(letters.toSet().length, 26);
    expect(letters.take(5), ['B', 'D', 'P', 'T', 'K']);
    expect(letters.skip(24), ['C', 'W']);
  });

  test('the Sound games book has its clap, rhyme and first sound cards in that '
      'order, rhyme is not the largest group, every clap card says its word in '
      'beats and claps once for each beat, and each first sound card names '
      'three words that start the same way, with no sound said alone', () {
    final json =
        jsonDecode(File('packs/vowels.json').readAsStringSync())
            as Map<String, dynamic>;
    final book =
        (json['wordbooks'] as List).firstWhere(
              (b) => (b as Map)['id'] == 'sound-games',
            )
            as Map<String, dynamic>;
    final cards = (book['cards'] as List).cast<Map<String, dynamic>>();
    final groups = <String>[];
    final counts = <String, int>{};
    for (final card in cards) {
      final group = card['group'] as String;
      if (groups.isEmpty || groups.last != group) groups.add(group);
      counts[group] = (counts[group] ?? 0) + 1;
    }
    expect(groups, ['Clap', 'Rhyme', 'First sound']);
    expect(counts['Rhyme'], lessThan(counts.values.reduce(max)));

    final clap = RegExp(
      r'^([A-Z][a-z]+)\. ([A-Z][a-z]*(?:, [a-z]+)+)\. Clap (\d+) times!$',
    );
    final first = RegExp(
      r'^([A-Z][a-z]+(?:, [a-z]+){2})\. They all start the same way\.$',
    );
    for (final card in cards) {
      final say = card['say'] as String;
      switch (card['group']) {
        case 'Clap':
          final m = clap.firstMatch(say);
          expect(m, isNotNull, reason: say);
          final beats = m!.group(2)!.split(', ');
          expect(beats.join().toLowerCase(), m.group(1)!.toLowerCase());
          expect(int.parse(m.group(3)!), beats.length);
          expect(card['word'], beats.join('-').toLowerCase());
        case 'First sound':
          final m = first.firstMatch(say);
          expect(m, isNotNull, reason: say);
          final words = m!.group(1)!.toLowerCase().split(', ');
          expect(words.map((w) => w[0]).toSet(), hasLength(1), reason: say);
      }
    }
  });

  test('each Sound it out card shows its letters apart, has no picture, says '
      'each sound then the word using only the 15 sounds checked by ear, and every '
      'card and title has a Heart clip', () {
    final json =
        jsonDecode(File('packs/vowels.json').readAsStringSync())
            as Map<String, dynamic>;
    final books = (json['wordbooks'] as List)
        .cast<Map<String, dynamic>>()
        .where((b) => (b['id'] as String).startsWith('sound-it-out-'))
        .toList();
    expect(books.length, 3);
    final voice =
        jsonDecode(
              utf8.decode(
                ZipDecoder()
                        .decodeBytes(
                          File(
                            'assets/voices/heart.starbook-voice',
                          ).readAsBytesSync(),
                        )
                        .find('voice.json')!
                        .content
                    as List<int>,
              ),
            )
            as Map<String, dynamic>;
    final clips = {
      for (final c in (voice['clips'] as List).cast<Map<String, dynamic>>())
        c['text'] as String,
    };
    // Held sounds are held; stops are said once.
    const sounds = {
      'm': 'mmm', 's': 'sss', 'n': 'nnn', //
      'a': 'aaa', 'i': 'iii', 'o': 'ooo', 'u': 'uuu', 'e': 'eee',
      't': 't', 'p': 'p', 'd': 'd', 'g': 'g', 'h': 'h', 'b': 'b', 'c': 'c',
    };
    for (final book in books) {
      expect(clips, contains(book['title']));
      for (final card in (book['cards'] as List).cast<Map<String, dynamic>>()) {
        final word = card['word'] as String;
        expect(card['picture'], isNull, reason: word);
        expect(card['big'], word.split('').join(' '));
        expect(word.split('').every(sounds.containsKey), isTrue, reason: word);
        expect(
          card['say'],
          '${word.split('').map((l) => sounds[l]).join('... ')}. $word.',
        );
        expect(clips, contains(card['say']));
      }
    }
  });

  test('How to write it has one card per letter in the order the Letter '
      'sounds course teaches them, shows the small letter big with no picture, '
      'says the letter name first, and every line has a Heart clip', () {
    final vowels =
        jsonDecode(File('packs/vowels.json').readAsStringSync())
            as Map<String, dynamic>;
    final week =
        jsonDecode(File('packs/sample-week.json').readAsStringSync())
            as Map<String, dynamic>;
    final course =
        (week['courses'] as List).firstWhere(
              (c) => (c as Map)['id'] == 'letter-sounds',
            )
            as Map<String, dynamic>;
    final sheets = {
      for (final s in (week['sheets'] as List).cast<Map<String, dynamic>>())
        s['id']: s,
    };
    final taught = [
      for (final id in course['sheets'] as List)
        ...(sheets[id]!['letters'] as List).cast<String>(),
    ];
    final book =
        (vowels['wordbooks'] as List).firstWhere(
              (b) => (b as Map)['id'] == 'how-to-write',
            )
            as Map<String, dynamic>;
    final voice =
        jsonDecode(
              utf8.decode(
                ZipDecoder()
                        .decodeBytes(
                          File(
                            'assets/voices/heart.starbook-voice',
                          ).readAsBytesSync(),
                        )
                        .find('voice.json')!
                        .content
                    as List<int>,
              ),
            )
            as Map<String, dynamic>;
    final clips = {
      for (final c in (voice['clips'] as List).cast<Map<String, dynamic>>())
        c['text'] as String,
    };
    final cards = (book['cards'] as List).cast<Map<String, dynamic>>();
    expect(taught.toSet().length, 26);
    expect(cards.map((c) => c['big']), taught);
    expect(clips, contains(book['title']));
    for (final card in cards) {
      final letter = card['big'] as String;
      expect(card['word'], letter);
      expect(card['picture'], isNull, reason: letter);
      expect(card['say'], startsWith('${letter.toUpperCase()}. '));
      expect(clips, contains(card['say']));
    }
  });

  test('every card in the fruits, vegetables, animals and helpers books says '
      'its word, then one meaning sentence under 8 words', () {
    final json =
        jsonDecode(File('packs/topics.json').readAsStringSync())
            as Map<String, dynamic>;
    const ids = ['fruits', 'vegetables', 'animals', 'helpers'];
    final books = (json['wordbooks'] as List)
        .cast<Map<String, dynamic>>()
        .where((b) => ids.contains(b['id']))
        .toList();
    expect(books.map((b) => b['id']).toSet(), ids.toSet());
    final shape = RegExp(r'^([^.!?]+)\. ([A-Z][^.!?]*)\.$');
    for (final book in books) {
      for (final card in (book['cards'] as List).cast<Map<String, dynamic>>()) {
        final say = card['say'];
        expect(say, isA<String>(), reason: '${card['word']}');
        final m = shape.firstMatch(say as String);
        expect(m, isNotNull, reason: say);
        if (card['word'] != 'chikoo') {
          expect(m!.group(1)!.toLowerCase(), card['word'], reason: say);
        }
        expect(m!.group(2)!.split(' ').length, lessThan(8), reason: say);
      }
    }
  });

  test('the Shapes book keeps its first 8 cards in order with a not-a card '
      'after circle, square and triangle, and the Patterns book is question '
      'and answer pairs of AB patterns whose answer is what comes next', () {
    final json =
        jsonDecode(File('packs/topics.json').readAsStringSync())
            as Map<String, dynamic>;
    final books = (json['wordbooks'] as List).cast<Map<String, dynamic>>();
    final shapesAt = books.indexWhere((b) => b['id'] == 'shapes');
    List<Map<String, dynamic>> cardsOf(Map<String, dynamic> b) =>
        (b['cards'] as List).cast<Map<String, dynamic>>();
    final shapes = cardsOf(books[shapesAt]);

    final old = shapes.where(
      (c) => !(c['word'] as String).startsWith('not a '),
    );
    expect(old.map((c) => c['word']), [
      'circle',
      'square',
      'triangle',
      'rectangle',
      'star',
      'heart',
      'oval',
      'diamond',
    ]);
    expect(old.every((c) => c['say'] == null), isTrue);
    final notA = <int>[];
    for (var i = 0; i < shapes.length; i++) {
      final word = shapes[i]['word'] as String;
      if (!word.startsWith('not a ')) continue;
      notA.add(i);
      final shape = shapes[i - 1];
      expect(word, 'not a ${shape['word']}');
      expect(shapes[i]['say'], matches(RegExp('^This is $word\\. [^.]+\\.\$')));
      expect(shapes[i]['picture'], isNot(shape['picture']));
    }
    expect(notA.length, 3);

    final patterns = books[shapesAt + 1];
    expect(patterns['id'], 'patterns');
    final cards = cardsOf(patterns);
    expect(cards.length.isEven, isTrue);
    expect(cards.length, inInclusiveRange(4, 10));
    String cap(String s) => s[0].toUpperCase() + s.substring(1);
    final ask = RegExp(r'^([A-Z][a-z]+(?:, [a-z]+)+)\. What comes next\?$');
    for (var i = 0; i < cards.length; i += 2) {
      final q = cards[i];
      final a = cards[i + 1];
      final m = ask.firstMatch(q['say'] as String);
      expect(m, isNotNull, reason: '${q['say']}');
      final items = m!.group(1)!.toLowerCase().split(', ');
      expect(items.length, greaterThanOrEqualTo(3));
      expect(items[0], isNot(items[1]));
      for (var k = 0; k < items.length; k++) {
        expect(items[k], items[k % 2], reason: '${q['say']}');
      }
      final answer = items[items.length % 2];
      expect(a['word'], answer);
      expect(
        a['say'],
        '${cap(answer)}! ${cap([...items, answer].join(', '))}.',
      );
      expect(a['picture'], '${q['picture']}-next');
    }
  });

  test('every card in the Shapes and Patterns books, and both titles, has a '
      'Heart clip', () {
    final voice =
        jsonDecode(
              utf8.decode(
                ZipDecoder()
                        .decodeBytes(
                          File(
                            'assets/voices/heart.starbook-voice',
                          ).readAsBytesSync(),
                        )
                        .find('voice.json')!
                        .content
                    as List<int>,
              ),
            )
            as Map<String, dynamic>;
    final clips = {
      for (final c in (voice['clips'] as List).cast<Map<String, dynamic>>())
        c['text'] as String,
    };
    final json =
        jsonDecode(File('packs/topics.json').readAsStringSync())
            as Map<String, dynamic>;
    final books = (json['wordbooks'] as List)
        .cast<Map<String, dynamic>>()
        .where((b) => b['id'] == 'shapes' || b['id'] == 'patterns');
    expect(books.length, 2);
    for (final book in books) {
      expect(clips, contains(book['title']));
      for (final card in (book['cards'] as List).cast<Map<String, dynamic>>()) {
        expect(clips, contains(card['say'] ?? card['word']));
      }
    }
  });

  test('every default story page has an ask, and each story has one ask that '
      'points to a word on its page', () {
    final point = RegExp(r"^Point to the word '([^']+)'\.$");
    final problems = <String>[];
    for (final file in Directory(
      'packs',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
      final Pack pack = (parsePack(file.readAsStringSync()) as Right).value;
      for (final story in pack.stories) {
        var points = 0;
        for (var n = 0; n < story.pages.length; n++) {
          final page = story.pages[n];
          final ask = page.ask;
          if (ask == null) {
            problems.add('${story.id} page ${n + 1}: no ask');
            continue;
          }
          final word = point.firstMatch(ask)?.group(1);
          if (word == null) continue;
          points++;
          final onPage = [
            for (final w in page.text.toLowerCase().split(' '))
              w.replaceAll(RegExp(r'[^\w]'), ''),
          ];
          if (!onPage.contains(word.toLowerCase())) {
            problems.add('${story.id} page ${n + 1}: $word is not on the page');
          }
        }
        if (points != 1) problems.add('${story.id}: $points point asks');
      }
    }
    expect(problems, isEmpty);
  });
}
