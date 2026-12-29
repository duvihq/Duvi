import '../../core/domain/study_plan.dart';
import '../quiz/quiz_models.dart';

QuizEvidence? quizEvidence(ScoreRecord record) {
  if (record.id.isEmpty ||
      record.maximum <= 0 ||
      record.earned < 0 ||
      record.earned > record.maximum) {
    return null;
  }
  var earned = 0;
  var maximum = 0;
  for (final node in record.nodes.values) {
    if (node.maximum <= 0 || node.earned < 0 || node.earned > node.maximum) {
      return null;
    }
    earned += node.earned;
    maximum += node.maximum;
  }
  if (record.nodes.isNotEmpty &&
      (earned != record.earned || maximum != record.maximum)) {
    return null;
  }
  return QuizEvidence(
    id: record.id,
    percent: record.earned * 100 ~/ record.maximum,
    repairPercent: record.nodes[StudyTask.repair.nodeId]?.mastery,
    reviewPercent: record.nodes[StudyTask.review.nodeId]?.mastery,
  );
}

/// Recall only the evidence. Charging time or marking work complete here
/// would replay a previous assessment each time the app opens.
StudyDay restoreSavedQuiz(StudyDay day, ScoreRecord record) {
  final evidence = quizEvidence(record);
  return evidence == null
      ? day.change(quiz: SavedQuiz.absent)
      : day.change(evidence: evidence, quiz: SavedQuiz.restored);
}
