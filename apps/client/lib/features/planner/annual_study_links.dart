import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/lesson_zh.dart';
import '../../ui/studio.dart';
import '../concepts/concept_notes.dart';
import '../lesson/lesson.dart';
import 'l10n/planner_zh.dart';
import 'planner_models.dart';

class AnnualStudyLinks extends StatelessWidget {
  const AnnualStudyLinks(this.milestone, {super.key});

  final AnnualMilestone milestone;

  @override
  Widget build(BuildContext context) => switch (milestone.resource) {
    AnnualVideo(:final lessonId) => Align(
      alignment: AlignmentDirectional.centerEnd,
      child: TextButton.icon(
        onPressed: () => context.push('/videos?lesson=$lessonId'),
        icon: const Icon(Icons.play_circle_outline_rounded),
        label: Text(
          PlannerZh.openVideoStudio,
          semanticsLabel: PlannerZh.videoFor(milestone.title),
        ),
      ),
    ),
    AnnualReadings(:final nodes) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(PlannerZh.localTopics, style: caption),
        gap8,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final id in nodes)
              if (noteForNode(id) case final card?)
                OutlinedButton(
                  onPressed: () => context.push(card.path),
                  child: Text(card.title),
                )
              else if (Chapter.values
                      .where((c) => c.firstNode == id)
                      .firstOrNull
                  case final chapter?)
                OutlinedButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => ChapterReview(chapter),
                    ),
                  ),
                  child: Text(LessonZh.first[chapter.index]),
                )
              else
                const Text(PlannerZh.unavailableTopic, style: caption),
          ],
        ),
      ],
    ),
  };
}
