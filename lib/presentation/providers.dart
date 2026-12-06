import 'dart:async';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:fpdart/fpdart.dart' show Either;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../domain/failure.dart';
import '../domain/pack/pack.dart';
import '../domain/progress/progress.dart';
import '../domain/repositories.dart';
import '../domain/speaker.dart';
import 'sfx.dart';

part 'providers.g.dart';

@Riverpod(keepAlive: true)
PackRepository packRepository(Ref ref) => throw UnimplementedError();

@Riverpod(keepAlive: true)
ProgressRepository progressRepository(Ref ref) => throw UnimplementedError();

@Riverpod(keepAlive: true)
VoiceRepository voiceRepository(Ref ref) => throw UnimplementedError();

@Riverpod(keepAlive: true)
BackupRepository backupRepository(Ref ref) => throw UnimplementedError();

@Riverpod(keepAlive: true)
FamilyRepository familyRepository(Ref ref) => throw UnimplementedError();

typedef PickedFile = ({String name, Uint8List bytes});

/// A file opened with Starbook from another app, waiting for the gate.
@Riverpod(keepAlive: true)
class IncomingFile extends _$IncomingFile {
  @override
  PickedFile? build() => null;

  void set(PickedFile file) => state = file;

  void drop() => state = null;
}

/// Counts the shared folder syncs, so the family screen reads its lines again.
@Riverpod(keepAlive: true)
class FolderSyncs extends _$FolderSyncs {
  @override
  int build() => 0;

  /// Syncs the shared folder; what it merged shows on every screen.
  Future<void> run() async {
    final synced = await ref.read(familyRepositoryProvider).syncFolder();
    if (synced.getOrElse((_) => false)) {
      ref
        ..invalidate(parentTodayProvider)
        ..invalidate(thisWeekProvider)
        ..invalidate(trophyRoomProvider)
        ..invalidate(habitsTodayProvider);
    }
    state++;
  }
}

@Riverpod(keepAlive: true)
Sfx sfx(Ref ref) => Sfx();

/// The clock for today and this week. The store screenshot tool sets a fixed
/// school day. The progress repository takes its own now, so the tool sets
/// both from one date.
@Riverpod(keepAlive: true)
DateTime Function() clock(Ref ref) => DateTime.now;

/// The roll for home's day surprise; tests set it.
@Riverpod(keepAlive: true)
Random random(Ref ref) => Random();

/// The date of the last day surprise on home, in memory only.
@Riverpod(keepAlive: true)
class SurpriseDay extends _$SurpriseDay {
  @override
  DateTime? build() => null;

  void played(DateTime day) => state = day;
}

@Riverpod(keepAlive: true)
Speaker speaker(Ref ref) => throw UnimplementedError();

typedef ThisWeek = ({
  Week week,
  List<GivenAward> awards,
  Set<int> unseen,
  Child? child,
});

T _value<T>(Either<Failure, T> result) =>
    result.getOrElse((failure) => throw failure);

/// The current week with its live awards. Null when no sheet is installed.
@riverpod
Future<ThisWeek?> thisWeek(Ref ref) async {
  final progress = ref.watch(progressRepositoryProvider);
  final week = _value(await progress.currentWeek());
  if (week == null) return null;
  final awards = _value(await progress.awardsFor(week.id));
  // takeUnseen marks awards seen, so nothing that can fail runs after it.
  final child = _value(await progress.child());
  return (
    week: week,
    awards: [
      for (final a in awards)
        if (a.undoneAt == null) a,
    ],
    unseen: _value(await progress.takeUnseen(week.id)),
    child: child,
  );
}

typedef ParentToday = ({
  Week? week,
  List<GivenAward> awards,
  Week? lastWeek,
  List<GivenAward> lastAwards,
  Child? child,
  Map<DateTime, Set<String>> ticked,
  Map<String, int> tickedDays,
  HabitPrefs habits,
  List<OwnHabit> own,
  Set<BothGiven> bothGiven,
  String? sheetBefore,
  String? activeSheet,
});

/// This week and the stored week before it when the 7 days reach it, their
/// live awards, the child, the ticks of each of the 7 days, the days each
/// habit was ticked in total, the parent's habit choices, own habits that are
/// not removed and the jobs both phones gave a sticker for that the parent was
/// not told of, the sheet of the week before this one and the active sheet.
/// It marks
/// nothing seen, so awards still land on home afterwards.
@riverpod
Future<ParentToday> parentToday(Ref ref) async {
  final progress = ref.watch(progressRepositoryProvider);
  final days = markableDays(ref.watch(clockProvider)());
  final week = _value(await progress.currentWeek());
  final lastWeek = mondayOf(days.first) == mondayOf(days.last)
      ? null
      : _value(await progress.weekOf(days.first));
  Future<List<GivenAward>> live(Week? w) async => w == null
      ? const <GivenAward>[]
      : [
          for (final a in _value(await progress.awardsFor(w.id)))
            if (a.undoneAt == null) a,
        ];
  return (
    week: week,
    awards: await live(week),
    lastWeek: lastWeek,
    lastAwards: await live(lastWeek),
    child: _value(await progress.child()),
    ticked: {for (final d in days) d: _value(await progress.ticksOn(d))},
    tickedDays: _value(await progress.tickedDays()),
    habits: _value(await progress.habitPrefs()),
    own: [
      for (final h in _value(await progress.ownHabits()))
        if (!h.removed) h,
    ],
    bothGiven: _value(await progress.bothGiven()),
    sheetBefore: _value(
      await progress.weekOf(days.last.subtract(const Duration(days: 7))),
    )?.sheetRef,
    activeSheet: _value(await progress.activeSheet()),
  );
}

typedef TrophyRoom = ({
  List<Trophy> trophies,
  List<String> album,
  List<OwnHabit> own,
});

/// Earned trophies, the sticker album and every own habit, read each time the
/// room opens.
@riverpod
Future<TrophyRoom> trophyRoom(Ref ref) async {
  final progress = ref.watch(progressRepositoryProvider);
  return (
    trophies: _value(await progress.trophies()),
    album: _value(await progress.album()),
    own: _value(await progress.ownHabits()),
  );
}

/// The sticker album, newest first.
@riverpod
Future<List<String>> stickerBook(Ref ref) async =>
    _value(await ref.watch(progressRepositoryProvider).album());

typedef HabitsToday = ({Week? week, Set<String> done, List<Habit> own});

/// The current week, the habits ticked today and today's own habits, read each
/// time the habit screen opens.
@riverpod
Future<HabitsToday> habitsToday(Ref ref) async {
  final progress = ref.watch(progressRepositoryProvider);
  final now = ref.watch(clockProvider)();
  return (
    week: _value(await progress.currentWeek()),
    done: _value(await progress.ticksOn(now)),
    own: [
      for (final h in _value(await progress.ownHabits()))
        if (!h.removed && h.days.contains(Weekday.values[now.weekday - 1]))
          h.habit,
    ],
  );
}

typedef PastWeeks = ({List<KeptWeek> weeks, List<Habit> own});

/// The kept weeks before this one and every own habit, removed ones too.
@riverpod
Future<PastWeeks> pastWeeks(Ref ref) async {
  final progress = ref.watch(progressRepositoryProvider);
  return (
    weeks: _value(await progress.pastWeeks()),
    own: [for (final h in _value(await progress.ownHabits())) h.habit],
  );
}

/// Seconds left on the gate's lock, 0 when open. Kept alive so closing and
/// reopening the gate does not end the wait.
@Riverpod(keepAlive: true)
class GateLock extends _$GateLock {
  int _wrong = 0;
  Timer? _timer;

  @override
  int build() {
    ref.onDispose(() => _timer?.cancel());
    return 0;
  }

  /// A right answer.
  void passed() => _wrong = 0;

  /// A wrong answer; the third in a row locks the gate for 60 seconds.
  void failed() {
    if (++_wrong < 3) return;
    _wrong = 0;
    state = 60;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      state--;
      if (state == 0) timer.cancel();
    });
  }
}
