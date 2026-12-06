enum Weekday { monday, tuesday, wednesday, thursday, friday, saturday, sunday }

enum AwardKind { star, stamp, sticker }

enum MilestoneCounter {
  stars,
  stickers,
  daysDone,
  weeksDone,
  wordbooksDone,
  storiesRead,
}

/// What a tap on [letter] says: the say of the first card in [packs] whose
/// word is the letter pair ("Mm"), with its language; null when no pack has
/// one.
({String text, String language})? letterLine(List<Pack> packs, String letter) {
  final pair = '${letter.toUpperCase()}$letter';
  for (final pack in packs) {
    for (final book in pack.wordBooks) {
      for (final card in book.cards) {
        if (card.word == pair) {
          return (
            text: card.say ?? card.word,
            language: card.language ?? book.language ?? pack.language,
          );
        }
      }
    }
  }
  return null;
}

class Pack {
  const Pack({
    required this.id,
    required this.revision,
    required this.title,
    required this.language,
    this.author,
    this.license,
    this.sheets = const [],
    this.awards = const [],
    this.milestones = const [],
    this.wordBooks = const [],
    this.stories = const [],
    this.courses = const [],
  });

  final String id;
  final int revision;
  final String title;
  final String language;
  final String? author;
  final String? license;
  final List<Sheet> sheets;
  final List<Award> awards;
  final List<Milestone> milestones;
  final List<WordBook> wordBooks;
  final List<Story> stories;
  final List<Course> courses;
}

/// Sheets in order, one a week; [then] is a course id in this pack or
/// pack-id/course-id.
class Course {
  const Course({
    required this.id,
    required this.title,
    required this.sheets,
    this.about,
    this.then,
  });

  final String id;
  final String title;
  final String? about;
  final List<String> sheets;
  final String? then;
}

/// The installed courses in order: each `then` chain from a course no other
/// course points to, then any course left, in pack order.
List<(Pack, Course)> courseOrder(List<Pack> installed) {
  final all = [
    for (final p in installed)
      for (final c in p.courses) (p, c),
  ];
  (Pack, Course)? then((Pack, Course) e) {
    final ref = e.$2.then;
    if (ref == null) return null;
    final slash = ref.indexOf('/');
    final packId = slash < 0 ? e.$1.id : ref.substring(0, slash);
    final id = slash < 0 ? ref : ref.substring(slash + 1);
    return all.where((o) => o.$1.id == packId && o.$2.id == id).firstOrNull;
  }

  final pointedTo = {for (final e in all) ?then(e)};
  final order = <(Pack, Course)>[];
  for (final start in [...all.where((e) => !pointedTo.contains(e)), ...all]) {
    for (
      (Pack, Course)? e = start;
      e != null && !order.contains(e);
      e = then(e)
    ) {
      order.add(e);
    }
  }
  return order;
}

/// The course of [courses] that holds the sheet [sheetRef] (pack-id/sheet-id),
/// with the sheet's week number from 1.
({Pack pack, Course course, int week})? courseAt(
  List<(Pack, Course)> courses,
  String sheetRef,
) {
  for (final (pack, course) in courses) {
    final i = course.sheets.indexWhere((s) => '${pack.id}/$s' == sheetRef);
    if (i >= 0) return (pack: pack, course: course, week: i + 1);
  }
  return null;
}

/// The sheet that starts the week after a week of [sheet], or null when the
/// sheet repeats. At the end of a course whose `then` course is in
/// [installed], that course's first sheet; otherwise the sheet's `next`.
(Pack, Sheet)? sheetAfter(List<Pack> installed, Pack pack, Sheet sheet) {
  final course = pack.courses
      .where((c) => c.sheets.last == sheet.id)
      .firstOrNull;
  final then = course?.then;
  if (then != null) {
    final slash = then.indexOf('/');
    final packId = slash < 0 ? pack.id : then.substring(0, slash);
    final courseId = slash < 0 ? then : then.substring(slash + 1);
    for (final p in installed.where((p) => p.id == packId)) {
      for (final c in p.courses.where((c) => c.id == courseId)) {
        final first = p.sheets.where((s) => s.id == c.sheets.first);
        if (first.isNotEmpty) return (p, first.first);
      }
    }
  }
  final next = pack.sheets.where((s) => s.id == sheet.next).firstOrNull;
  return next == null ? null : (pack, next);
}

class Sheet {
  const Sheet({
    required this.id,
    required this.title,
    required this.days,
    this.intro,
    this.language,
    this.everyDay = const [],
    this.restDays = const [],
    this.restMessage,
    this.weekGoal,
    this.habits = const [],
    this.letters = const [],
    this.next,
  });

  final String id;
  final String title;
  final String? intro;
  final String? language;
  final List<Day> days;
  final List<Task> everyDay;
  final List<Weekday> restDays;
  final String? restMessage;
  final String? weekGoal;
  final List<Habit> habits;

  /// The week's 2 or 3 letters, lowercase; empty when the sheet names none.
  final List<String> letters;

  /// The id of the sheet in this pack that follows this one; null repeats it.
  final String? next;
}

class Habit {
  const Habit({
    required this.id,
    required this.text,
    required this.picture,
    this.sticker,
    this.say,
  });

  final String id;
  final String text;
  final String picture;

  /// Shown when the habit is ticked; the habit's picture when null.
  final String? sticker;
  final String? say;
}

class Day {
  const Day({
    required this.weekday,
    required this.title,
    required this.tasks,
    this.colour,
  });

  final Weekday weekday;
  final String title;
  final String? colour;
  final List<Task> tasks;
}

class Task {
  const Task({
    required this.id,
    required this.text,
    this.say,
    this.cheer,
    this.tip,
    this.language,
    this.icon,
    this.opens,
    this.bonus = false,
  });

  final String id;
  final String text;
  final String? say;
  final String? cheer;
  final String? tip;
  final String? language;
  final String? icon;
  final String? opens;
  final bool bonus;
}

class Award {
  const Award({
    required this.id,
    required this.kind,
    required this.label,
    this.say,
    this.language,
    this.colour,
    this.stars = 1,
    this.stickers = const [],
    this.retired = false,
  });

  final String id;
  final AwardKind kind;
  final String label;
  final String? say;
  final String? language;
  final String? colour;
  final int stars;
  final List<String> stickers;
  final bool retired;
}

class Milestone {
  const Milestone({
    required this.id,
    required this.title,
    required this.trophy,
    required this.counter,
    required this.target,
  });

  final String id;
  final String title;
  final String trophy;
  final MilestoneCounter counter;
  final int target;
}

class WordBook {
  const WordBook({
    required this.id,
    required this.title,
    required this.cards,
    this.letter,
    this.colour,
    this.language,
  });

  final String id;
  final String title;
  final String? letter;
  final String? colour;
  final String? language;
  final List<WordCard> cards;
}

class WordCard {
  const WordCard({
    required this.word,
    this.picture,
    this.big,
    this.count,
    this.group,
    this.say,
    this.language,
  });

  final String word;
  final String? picture;
  final String? big;
  final int? count;
  final String? group;
  final String? say;
  final String? language;
}

class Story {
  const Story({
    required this.id,
    required this.title,
    required this.level,
    required this.pages,
    this.cover,
    this.language,
    this.say = const {},
    this.credit,
  });

  final String id;
  final String title;
  final int level;
  final String? cover;
  final String? language;
  final List<StoryPage> pages;
  final Map<String, String> say;
  final Credit? credit;
}

class StoryPage {
  const StoryPage({required this.text, this.picture, this.ask});

  final String text;
  final String? picture;
  final String? ask;
}

class Credit {
  const Credit({
    required this.source,
    required this.license,
    this.url,
    this.text,
  });

  final String source;
  final String? url;
  final String license;
  final String? text;
}
