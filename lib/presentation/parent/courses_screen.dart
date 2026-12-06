import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/pack/pack.dart';
import '../providers.dart';
import '../theme/colours.dart';
import '../widgets/plain_line.dart';
import 'parts.dart';

final _grey = hind(14, FontWeight.w400, Colours.inkSoft).copyWith(height: 1.4);

/// The installed courses in order. A pick sets the active sheet to the
/// course's first sheet, so the course starts next week.
class CoursesScreen extends ConsumerWidget {
  const CoursesScreen({super.key});

  Future<void> _start(
    BuildContext context,
    WidgetRef ref,
    Pack pack,
    Course course,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(progressRepositoryProvider)
        .setActiveSheet('${pack.id}/${course.sheets.first}');
    if (result.isLeft()) showLine(messenger, notSaved);
    ref.invalidate(parentTodayProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(parentTodayProvider).value;
    final courses = courseOrder(ref.watch(packRepositoryProvider).installed);
    final now = data?.week == null
        ? null
        : courseAt(courses, data!.week!.sheetRef);
    final active = data?.activeSheet;
    final next = active == null || active == data?.week?.sheetRef
        ? null
        : courseAt(courses, active);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) ref.invalidate(parentTodayProvider);
      },
      child: Scaffold(
        backgroundColor: Colours.parentPaper,
        body: SafeArea(
          child: Column(
            children: [
              parentHeader('Courses'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                      child: Text(
                        'This week keeps its sheet. A new course starts next '
                        'week.',
                        style: _grey,
                      ),
                    ),
                    if (data != null)
                      for (final (pack, course) in courses)
                        whiteRow(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Text(
                                course.title,
                                style: hind(16, FontWeight.w500, Colours.ink),
                              ),
                              if (course.about case final about?)
                                Text(about, style: _grey),
                              if (now?.course == course)
                                Text(
                                  'Week ${now!.week} of '
                                  '${course.sheets.length} now',
                                  style: hind(
                                    14,
                                    FontWeight.w500,
                                    Colours.ink,
                                  ).copyWith(height: 1.4),
                                ),
                              if (next?.course == course) ...[
                                const SizedBox(height: 8),
                                Text(
                                  next!.week == 1
                                      ? 'Starts next week'
                                      : 'Week ${next.week} starts next week',
                                  style: hind(
                                    14,
                                    FontWeight.w500,
                                    Colours.leaf,
                                  ).copyWith(height: 1.4),
                                ),
                              ]
                              // In its week 1 the course has just started, and
                              // a pick of its first sheet would change nothing.
                              else if (now?.course != course ||
                                  now!.week > 1) ...[
                                const SizedBox(height: 8),
                                parentButton(
                                  now?.course == course
                                      ? 'Start again next week'
                                      : 'Start next week',
                                  () => _start(context, ref, pack, course),
                                  ghost: true,
                                ),
                              ],
                            ],
                          ),
                        ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                      child: Text(
                        'To start at another week, pick it on Packs.',
                        style: _grey,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
