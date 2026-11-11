import 'dart:typed_data';

import 'package:fpdart/fpdart.dart' show Either, Unit;

import 'failure.dart';
import 'pack/pack.dart';
import 'progress/progress.dart';

enum InstallResult { installed, needsConfirm }

abstract interface class PackRepository {
  List<Pack> get installed;

  /// Replaces a default only when the bundled revision is higher; installs a
  /// default that was never offered before; never puts back a removed one.
  Future<Either<Failure, Unit>> start(List<String> defaultPacks);

  /// Installs when the id is new or the revision is higher. At the same or a
  /// lower revision it returns needsConfirm and writes nothing until called
  /// again with confirmed: true.
  Future<Either<Failure, InstallResult>> install(
    String json, {
    bool confirmed = false,
  });

  Future<Either<Failure, Unit>> remove(String id);

  /// Parses and checks [json] against the pack rules; writes nothing.
  Either<Failure, Pack> check(String json);
}

/// A voice pack clip: the file to play and the start time in seconds of each
/// word, when the pack has them.
typedef Clip = ({String path, List<double>? starts});

typedef VoiceInfo = ({String id, String title, String language, int revision});

abstract interface class VoiceRepository {
  /// Installs a bundled voice pack when its id is not installed or its revision
  /// is higher; at the same or a lower revision nothing is written. Every zip
  /// is decoded and checked on each start, and one that fails a check writes
  /// nothing.
  Future<Either<Failure, Unit>> start(List<Uint8List> bundled);

  /// The installed voice packs, by id.
  List<VoiceInfo> get installed;

  /// The ids of the voices used first, one for each installed language.
  Set<String> get active;

  /// Runs the checks of [start] on [zip]; writes nothing.
  Either<Failure, VoiceInfo> check(Uint8List zip);

  /// Same checks as [start]. A new id or a higher revision installs; the same
  /// or a lower revision returns needsConfirm and writes nothing until called
  /// again with confirmed: true.
  Future<Either<Failure, InstallResult>> install(
    Uint8List zip, {
    bool confirmed = false,
  });

  /// Makes [id] the active voice for its language.
  Future<Either<Failure, Unit>> pick(String id);

  /// The clip for [text] in a voice pack that serves [language]: the active
  /// voice first, then the other installed voices by id.
  Clip? clipFor(String text, String language);
}

typedef Prefs = ({bool sound, bool slowReading});

typedef HabitPrefs = ({Set<String> answered, Set<String> stickerOff});

typedef BackupInfo = ({DateTime made, String? child, int stars, int packs});

abstract interface class BackupRepository {
  /// Every table but voices as one JSON text.
  Future<Either<Failure, String>> export();

  /// Checks [json] as a backup this version can restore; writes nothing.
  Either<Failure, BackupInfo> check(String json);

  /// Replaces every table but voices in one transaction; a failure changes
  /// nothing.
  Future<Either<Failure, Unit>> restore(String json);
}

typedef FamilyState = ({
  List<String>? code,
  DateTime? lastSent,
  DateTime? lastReceived,
  String? folder,
  DateTime? lastSynced,
  bool folderFailed,
});

typedef FolderFile = ({String name, int modified});

/// A folder the parent picked, which the family's own sync app keeps the same
/// on both phones.
abstract interface class SharedFolder {
  /// Asks the parent for a folder; null when none was picked.
  Future<({String uri, String name})?> pick();

  /// The files in the folder; throws when it cannot be reached, as do the
  /// others.
  Future<List<FolderFile>> list(String uri);

  Future<Uint8List> read(String uri, String name);

  /// Makes or replaces the file [name].
  Future<void> write(String uri, String name, Uint8List bytes);

  Future<void> delete(String uri, String name);

  /// Gives back the access Android kept for the folder.
  Future<void> forget(String uri);
}

abstract interface class FamilyRepository {
  Future<Either<Failure, FamilyState>> state();

  /// This phone's family code, made the first time it is asked for.
  Future<Either<Failure, List<String>>> showCode();

  /// Keeps [typed] as the family code; a failure when it is not eight words of
  /// the list.
  Future<Either<Failure, Unit>> pair(String typed);

  /// A file for the other phone with the events it is not known to hold,
  /// encrypted with the family code.
  Future<Either<Failure, Uint8List>> send();

  /// Notes that a file from [send] went to the other phone, for Last sent.
  Future<Either<Failure, Unit>> sent();

  /// Whether [bytes] look like a file made by [send]; reads no secret.
  bool isFamilyFile(Uint8List bytes);

  /// Merges a file made by [send] on the other phone; a failure changes
  /// nothing.
  Future<Either<Failure, Unit>> receive(Uint8List bytes);

  /// Asks for a shared folder and keeps it; nothing changes when none is
  /// picked.
  Future<Either<Failure, Unit>> chooseFolder();

  /// Stops using the shared folder.
  Future<Either<Failure, Unit>> stopFolder();

  /// Merges the other phone's files in the shared folder and writes this
  /// phone's; true when it merged a file. Nothing happens on a phone
  /// with no folder or no pairing.
  Future<Either<Failure, bool>> syncFolder();
}

abstract interface class ProgressRepository {
  /// The week row for this Monday, created from the active sheet on first
  /// call. Right(null) when no sheet is installed.
  Future<Either<Failure, Week?>> currentWeek();

  /// The stored week that holds [day]; never creates one. Right(null) when
  /// there is none.
  Future<Either<Failure, Week?>> weekOf(DateTime day);

  /// The awards of week [weekId] that count or were undone. A second sticker
  /// for a job from the other phone stays in the album only.
  Future<Either<Failure, List<GivenAward>>> awardsFor(int weekId);

  /// [replaces] is the task's live award, undone in the same write. Refuses a
  /// day outside `markableDays`.
  Future<Either<Failure, GivenAward>> give({
    required int weekId,
    required Weekday weekday,
    required String taskId,
    required String awardRef,
    int? replaces,
  });

  /// Refuses an award whose own day is outside `markableDays`. [restore] is
  /// the award [awardId] replaced; it is made live again in the same write.
  Future<Either<Failure, Unit>> undo(int awardId, {int? restore});

  /// Stores the parent's reward text for the week; blank text clears it.
  Future<Either<Failure, Unit>> setSpecialReward(int weekId, String text);

  /// Adds a task to a school day of this week's sheet only. Refuses blank text,
  /// a day not on the sheet and a day that is already done.
  Future<Either<Failure, Unit>> addTask(int weekId, Weekday day, String text);

  /// Changes the text of a task of this week's sheet only; the id and its
  /// awards stay. Refuses blank text.
  Future<Either<Failure, Unit>> editTask(
    int weekId,
    String taskId,
    String text,
  );

  /// Removes a task from this week's sheet only; awards stay. Refuses when a
  /// day would be left with no task that is not a bonus.
  Future<Either<Failure, Unit>> removeTask(int weekId, String taskId);

  /// Writes the child; blank name stores null, picture is a bundled name.
  Future<Either<Failure, Unit>> setChild(Child child);

  /// Sound on and slow reading off when nothing is stored.
  Future<Either<Failure, Prefs>> prefs();

  Future<Either<Failure, Unit>> setPrefs(Prefs prefs);

  Future<Either<Failure, Unit>> finish(BookKind kind, String ref);

  Future<Either<Failure, Counters>> counters();

  Future<Either<Failure, List<Trophy>>> trophies();

  Future<Either<Failure, Child?>> child();

  /// Ids of this week's live awards the child has not seen yet, except those
  /// given after their own day; marks every award so far as seen, so each one
  /// arrives once and a backdated one never does.
  Future<Either<Failure, Set<int>>> takeUnseen(int weekId);

  /// Stickers of every award that is not undone, newest first.
  Future<Either<Failure, List<String>>> album();

  /// Whether week [weekId] is done and its moment not shown yet, the newest
  /// trophy not celebrated yet, and the sticker a parent's tick gave for
  /// today's all-done (`allDone`); marks all shown, so each comes once.
  Future<Either<Failure, Moments>> takeMoments(int weekId);

  /// Right(true) the first time it is asked for week [weekId], [day] and the
  /// place (home's big star when [home], else the day screen); marks it, so each
  /// day moment plays once. Keeps only the marks of week [weekId].
  Future<Either<Failure, bool>> takeDayMoment(
    int weekId,
    Weekday day, {
    required bool home,
  });

  /// Right(true) the first time it is asked for week [weekId] and [day]: the
  /// line of home's done-for-today card. Kept with the [takeDayMoment] marks,
  /// so it plays once for each day.
  Future<Either<Failure, bool>> takeDoneCard(int weekId, Weekday day);

  /// The jobs, on days that can still be marked, where a file from the other
  /// phone kept a second sticker that this phone's parent was not told of.
  Future<Either<Failure, Set<BothGiven>>> bothGiven();

  /// Marks the parent told of [jobs]; jobs on days that can no longer be
  /// marked are dropped too.
  Future<Either<Failure, Unit>> toldBothGiven(Set<BothGiven> jobs);

  /// Every stored week that starts before this week, newest first, with its
  /// awards that are not undone and its habit ticks.
  Future<Either<Failure, List<KeptWeek>>> pastWeeks();

  /// Ids of the habits ticked on [day]'s date.
  Future<Either<Failure, Set<String>>> ticksOn(DateTime day);

  /// Ticks habit [habitId] of week [weekId] for [day], today when null;
  /// Right(false) when it is already ticked that day. Refuses a day outside
  /// `markableDays` or outside that week. A sheet habit ticked on five days
  /// of the week earns its trophy, `pack-id/sheet-id/habit-id`. [habitId] may
  /// be an own habit's (`own:<id>`): refused on a day it does not apply or
  /// once removed; it earns its own trophy at [OwnHabit.trophyDays] ticked
  /// days of its days that week.
  Future<Either<Failure, bool>> tickHabit(
    int weekId,
    String habitId, {
    DateTime? day,
  });

  /// Removes the tick of [habitId] on [day], today when null; refuses a day
  /// outside `markableDays`. A trophy already earned stays.
  Future<Either<Failure, Unit>> undoHabit(String habitId, {DateTime? day});

  /// When every habit of week [weekId]'s sheet whose daily sticker is on, and
  /// every own habit on [day]'s weekday, is ticked on [day], today when null,
  /// and that day has not had its habit
  /// sticker, gives one new book sticker and returns it; Right(null)
  /// otherwise, when every habit's sticker is off, and for a day outside
  /// `markableDays` or outside that week. An untick never takes it back. When
  /// [byParent] and [day] is today, takeMoments returns the sticker once, for
  /// home's All done! moment.
  Future<Either<Failure, String?>> takeHabitSticker(
    int weekId, {
    DateTime? day,
    bool byParent = false,
  });

  /// The number of days each habit id was ever ticked, on any sheet; a day with
  /// no tick changes nothing.
  Future<Either<Failure, Map<String, int>>> tickedDays();

  /// The habits whose offer the parent answered and those whose daily sticker
  /// is off; both empty when nothing is stored.
  Future<Either<Failure, HabitPrefs>> habitPrefs();

  Future<Either<Failure, Unit>> setHabitPrefs(HabitPrefs prefs);

  /// Every own habit by id, removed ones too.
  Future<Either<Failure, List<OwnHabit>>> ownHabits();

  /// Adds an own habit. Refuses blank text, text over [ownHabitTextMax], no
  /// day, a picture not in [ownHabitPictures], and a [ownHabitsMax]th + 1.
  Future<Either<Failure, Unit>> addOwnHabit(
    String text,
    String picture,
    Set<Weekday> days,
  );

  /// Writes [habit]'s text, picture and days, with the checks of
  /// [addOwnHabit]; refuses a removed or unknown id.
  Future<Either<Failure, Unit>> editOwnHabit(OwnHabit habit);

  /// Takes the habit off every list; its ticks and trophy stay.
  Future<Either<Failure, Unit>> removeOwnHabit(int id);

  /// The sheet new weeks start from, as pack-id/sheet-id: the activeSheet
  /// setting when it is installed, else the sheet of the newest week when no
  /// sheet was picked, else the first installed sheet; null when none is
  /// installed.
  Future<Either<Failure, String?>> activeSheet();

  /// The week in progress keeps its own sheet.
  Future<Either<Failure, Unit>> setActiveSheet(String ref);
}
