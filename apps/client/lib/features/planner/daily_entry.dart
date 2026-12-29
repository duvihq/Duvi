import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/desk_zh.dart';
import '../../ui/studio.dart';
import '../desk/plan.dart';
import 'l10n/daily_entry_zh.dart';

class DailyEntry extends StatelessWidget {
  const DailyEntry(this.day, {super.key});

  final StudyDay day;

  @override
  Widget build(BuildContext context) {
    if (day.savedQuiz == SavedQuiz.pending) {
      return Panel(
        padding: 16,
        child: Semantics(
          liveRegion: true,
          child: const Text(DailyEntryZh.loading, style: caption),
        ),
      );
    }
    final next = day.hasPlanEvidence ? day.plan.firstOrNull : null;
    final firstQuiz =
        !day.hasPlanEvidence &&
        day.budget - day.spent >= StudyTask.practice.minutes;
    final task = firstQuiz ? StudyTask.practice : next?.task;
    final (title, detail) = switch (next) {
      final allocation? => (
        DailyEntryZh.next(Zh.name(allocation)),
        DailyEntryZh.detail(
          Zh.duration(allocation.minutes),
          Zh.reason(allocation, day),
        ),
      ),
      null when firstQuiz => (
        DailyEntryZh.firstQuiz,
        DailyEntryZh.detail(
          Zh.duration(StudyTask.practice.minutes),
          DailyEntryZh.scope,
        ),
      ),
      null when !day.hasPlanEvidence || day.week[1].isNotEmpty => (
        Zh.free,
        DailyEntryZh.later,
      ),
      null => (Zh.empty, DailyEntryZh.nextRound),
    };
    return Panel(
      padding: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: strong),
          gap8,
          Text(detail, style: caption),
          gap16,
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (task != null)
                FilledButton(
                  onPressed: () => context.push(studyTaskRoute(task)),
                  child: Text(
                    task == StudyTask.practice
                        ? DailyEntryZh.retest
                        : DailyEntryZh.lesson,
                  ),
                ),
              if (!firstQuiz)
                TextButton(
                  onPressed: () => context.push('/plan'),
                  child: const Text(DailyEntryZh.plan),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
