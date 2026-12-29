import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';

ScoreRecord planScore(
  int earned,
  int maximum, {
  String? id,
  Map<String, NodeScore>? nodes,
}) => ScoreRecord(
  id: id ?? 'quiz-$earned-$maximum',
  sequence: 0,
  completedAt: DateTime.utc(2026, 12, 1),
  earned: earned,
  maximum: maximum,
  itemCount: 5,
  nodes:
      nodes ??
      {DemoQuizQuestionSource.bisectorNode: NodeScore(earned, maximum)},
  steps: {'total': NodeScore(earned, maximum)},
);
