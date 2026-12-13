class QuizCriterion {
  const QuizCriterion({
    required this.id,
    required this.label,
    required this.points,
    required this.expected,
    required this.explanation,
    this.choices = const [],
    this.followThroughFrom = const [],
  });

  final String id;
  final String label;
  final int points;
  final num expected;
  final String explanation;
  final List<String> choices;
  final List<String> followThroughFrom;
}

class QuizQuestion {
  const QuizQuestion({
    required this.id,
    required this.nodeId,
    required this.topic,
    required this.prompt,
    required this.criteria,
  });

  final String id;
  final String nodeId;
  final String topic;
  final String prompt;
  final List<QuizCriterion> criteria;
  int get maximum => criteria.fold(0, (sum, c) => sum + c.points);
}

enum Credit { correct, followThrough, missing }

class CriterionScore {
  const CriterionScore(this.criterion, this.earned, this.credit);
  final QuizCriterion criterion;
  final int earned;
  final Credit credit;
}

class QuestionScore {
  QuestionScore(this.question, Map<String, String> answers, this.steps)
    : answers = Map.unmodifiable(answers);
  final QuizQuestion question;
  final Map<String, String> answers;
  final List<CriterionScore> steps;
  int get earned => steps.fold(0, (sum, step) => sum + step.earned);
}

double? parseQuizNumber(String text) {
  final number = double.tryParse(text.trim().replaceAll('−', '-'));
  return number != null && number.isFinite ? number : null;
}

QuestionScore gradeQuestion(
  QuizQuestion question,
  Map<String, String> answers,
) {
  final steps = <CriterionScore>[];
  for (final criterion in question.criteria) {
    final value = parseQuizNumber(answers[criterion.id] ?? '');
    var credit = Credit.missing;
    if (value != null && (value - criterion.expected).abs() < 0.000001) {
      credit = Credit.correct;
    } else if (value != null && criterion.followThroughFrom.isNotEmpty) {
      final inputs = criterion.followThroughFrom
          .map((id) => parseQuizNumber(answers[id] ?? ''))
          .toList();
      if (inputs.every((input) => input != null)) {
        final ownResult = inputs.fold<double>(0, (sum, n) => sum + n! * n);
        if ((value - ownResult).abs() < 0.000001) {
          credit = Credit.followThrough;
        }
      }
    }
    steps.add(
      CriterionScore(
        criterion,
        credit == Credit.missing ? 0 : criterion.points,
        credit,
      ),
    );
  }
  return QuestionScore(question, answers, List.unmodifiable(steps));
}

String scoreBand(num earned, int maximum) {
  if (maximum <= 0 || !earned.isFinite || earned < 0 || earned > maximum) {
    throw ArgumentError('Score must be within a positive maximum.');
  }
  final rate = earned.floor() / maximum;
  return switch (rate) {
    >= .97 => 'SSS',
    >= .925 => 'SS',
    >= .875 => 'S',
    >= .80 => 'A',
    >= .60 => 'B',
    _ => 'C',
  };
}

class NodeScore {
  const NodeScore(this.earned, this.maximum);
  final int earned;
  final int maximum;
  int get mastery => (earned * 100 / maximum).floor();
}

class ScoreRecord {
  ScoreRecord({
    required this.id,
    required this.sequence,
    required this.completedAt,
    required this.earned,
    required this.maximum,
    required this.itemCount,
    required Map<String, NodeScore> nodes,
    required Map<String, NodeScore> steps,
    this.difficulty = 'foundation-v1',
  }) : nodes = Map.unmodifiable(nodes),
       steps = Map.unmodifiable(steps);

  factory ScoreRecord.fromQuestions({
    required String id,
    required int sequence,
    required DateTime completedAt,
    required List<QuestionScore> questions,
  }) {
    final nodes = <String, NodeScore>{};
    final steps = <String, NodeScore>{};
    var earned = 0;
    var maximum = 0;
    for (final result in questions) {
      earned += result.earned;
      maximum += result.question.maximum;
      final prior = nodes[result.question.nodeId];
      nodes[result.question.nodeId] = NodeScore(
        (prior?.earned ?? 0) + result.earned,
        (prior?.maximum ?? 0) + result.question.maximum,
      );
      for (final step in result.steps) {
        steps['${result.question.id}/${step.criterion.id}'] = NodeScore(
          step.earned,
          step.criterion.points,
        );
      }
    }
    return ScoreRecord(
      id: id,
      sequence: sequence,
      completedAt: completedAt,
      earned: earned,
      maximum: maximum,
      itemCount: questions.length,
      nodes: nodes,
      steps: steps,
    );
  }

  final String id;
  final int sequence;
  final DateTime completedAt;
  final int earned;
  final int maximum;
  final int itemCount;
  final String difficulty;
  final Map<String, NodeScore> nodes;
  final Map<String, NodeScore> steps;
  String get band => scoreBand(earned, maximum);
}

class ScoreComparison {
  ScoreComparison(this.current, this.previous);
  final ScoreRecord current;
  final ScoreRecord previous;
  bool get sameScope =>
      current.nodes.length == previous.nodes.length &&
      current.nodes.keys.every(previous.nodes.containsKey);
  bool get comparable =>
      sameScope &&
      current.maximum == previous.maximum &&
      current.itemCount == previous.itemCount &&
      current.difficulty == previous.difficulty;
  Map<String, int> get masteryChanges => {
    for (final node in current.nodes.keys)
      if (previous.nodes.containsKey(node))
        node: current.nodes[node]!.mastery - previous.nodes[node]!.mastery,
  };
}
