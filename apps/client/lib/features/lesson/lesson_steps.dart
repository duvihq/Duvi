import '../../core/domain/study_plan.dart';
import '../quiz/quiz_drill.dart';
import '../quiz/quiz_models.dart';
import '../quiz/quiz_recall.dart';

typedef LessonStep = ({ScoredQuizStep evidence, bool recovered});
typedef LessonSteps = ({ScoreRecord record, List<LessonStep> choices});

/// Offer only steps from the current lesson and the latest saved rubric.
/// A correct method can earn credit even with an earlier numerical error.
LessonSteps? lessonSteps(List<ScoreRecord> history, StudyTask task) {
  if (task != StudyTask.review && task != StudyTask.repair) return null;
  final latest = history.firstOrNull;
  if (latest == null || latest.id.trim().isEmpty) return null;
  final year = latest.completedAt.toLocal().year;
  if (year < 1 || year > 9999) return null;
  final steps = matchedQuizSteps(latest);
  if (steps == null) return null;
  final choices = <LessonStep>[
    for (final step in steps)
      if (step.question.nodeId == task.nodeId && step.earned == 0)
        (evidence: step, recovered: false),
    for (final item in recoveredQuizSteps(history))
      if (item.current.question.nodeId == task.nodeId && item.checkedAt == null)
        (evidence: item.current, recovered: true),
  ];
  if (choices.isEmpty) return null;
  return (record: latest, choices: List.unmodifiable(choices));
}

/// Recheck the source after the learner chooses a step. A clear or an update
/// in another view must not launch a stale practice from the old card.
LessonStep? currentLessonStep(
  LessonSteps shown,
  LessonStep selected,
  LessonSteps? latest,
) {
  if (latest == null ||
      shown.record.id != latest.record.id ||
      shown.record.sequence != latest.record.sequence ||
      shown.record.completedAt != latest.record.completedAt ||
      shown.record.earned != latest.record.earned) {
    return null;
  }
  return latest.choices
      .where(
        (choice) =>
            choice.recovered == selected.recovered &&
            choice.evidence.question.id == selected.evidence.question.id &&
            choice.evidence.step.id == selected.evidence.step.id &&
            choice.evidence.nodeMastery == selected.evidence.nodeMastery,
      )
      .firstOrNull;
}
