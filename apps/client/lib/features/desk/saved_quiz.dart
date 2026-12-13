import '../../core/domain/study_plan.dart';
import '../quiz/quiz_models.dart';
import '../quiz/quiz_question_source.dart';

/// Restores plan evidence from the newest saved quiz.
///
/// Repair follows [DemoQuizQuestionSource.bisectorNode] at the same 80% line
/// as an in-session retest. Spent minutes and completed tasks stay put, so a
/// previous quiz does not consume today's budget or replay its completion.
StudyDay restoreSavedQuiz(StudyDay day, ScoreRecord record) {
  final score = record.earned * 100 ~/ record.maximum;
  final repairNode = record.nodes[DemoQuizQuestionSource.bisectorNode];
  final needsRepair = repairNode != null ? repairNode.mastery < 80 : score < 80;
  return day.change(
    score: score,
    needsRepair: needsRepair,
    quiz: SavedQuiz.restored,
  );
}
