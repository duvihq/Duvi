import 'package:duvi_client/features/quiz/quiz_drill.dart';
import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';
import 'package:flutter_test/flutter_test.dart';

const _source = DemoQuizQuestionSource();

ScoreRecord missedQuiz(Set<String> missed, {int sequence = 0}) =>
    ScoreRecord.fromQuestions(
      id: 'quiz-$sequence',
      sequence: sequence,
      completedAt: DateTime.utc(2026, 12, 12),
      questions: [
        for (final q in _source.questions(sequence))
          gradeQuestion(q, {
            for (final step in q.criteria)
              if (!missed.contains(step.id)) step.id: '${step.expected}',
          }),
      ],
    );

void main() {
  test('new prompts and answers for every original scoring criterion', () {
    const gold = {
      'ratio': [8, 24],
      'parts': [7, 15],
      'length': [14, 45],
      'difference': [-2, -5],
      'dot': [2, 13],
      'perpendicular': [-3, -7],
      'x': [5, 17],
      'y': [-2, -13],
      'norm': [4, 8],
    };
    final originals = _source.questions(0);
    expect(
      originals.expand((q) => q.criteria).map((s) => s.id),
      unorderedEquals(gold.keys),
    );
    for (final MapEntry(key: id, value: answers) in gold.entries) {
      final items = quizDrillSets(missedQuiz({id}))!.single;
      expect(items, hasLength(2));
      expect(items.map((d) => d.question.prompt).toSet(), hasLength(2));
      for (final (index, item) in items.indexed) {
        final q = item.question;
        final original = originals[item.sourceNumber - 1];
        expect(item.sourceStep.id, id);
        expect(q.nodeId, original.nodeId);
        expect(q.prompt, isNot(original.prompt));
        expect(q.id, isNot(original.id));
        expect(q.criteria.single.explanation, isNotEmpty);
        expect(item.hint, isNotEmpty);
        final answer = answers[index];
        expect(gradeQuestion(q, {id: '$answer'}).earned, 1);
        expect(gradeQuestion(q, {id: '${answer + 1}'}).earned, 0);
      }
    }
  });

  test('all 512 miss patterns target only lost steps and interleave nodes', () {
    final ids = _source
        .questions(0)
        .expand((q) => q.criteria)
        .map((step) => step.id)
        .toList();
    for (var mask = 0; mask < 1 << ids.length; mask++) {
      final missed = {
        for (final (i, id) in ids.indexed)
          if (mask & (1 << i) != 0) id,
      };
      final record = missedQuiz(missed, sequence: mask);
      final nodes = record.nodes.keys
          .where((id) => record.nodes[id]!.mastery < 100)
          .toList();
      final sets = quizDrillSets(record)!;
      expect(sets.length, lessThanOrEqualTo(3));
      final all = sets.expand((items) => items);
      expect(all.map((d) => d.question.id).toSet(), hasLength(all.length));
      expect(all.map((d) => d.sourceStep.id).toSet(), missed);
      if (missed.isEmpty) {
        expect(sets, isEmpty);
        continue;
      }
      expect(sets.first, hasLength(nodes.length * 2));
      for (final items in sets) {
        expect(items.length, anyOf(2, 4));
        for (final (i, item) in items.indexed) {
          final node = item.question.nodeId;
          expect(nodes, contains(node));
          if (items.length == 4 && i > 0) {
            expect(node, isNot(items[i - 1].question.nodeId));
          }
        }
        if (items.length == 4) {
          final first = record.nodes[items.first.question.nodeId]!;
          final second = record.nodes[items[1].question.nodeId]!;
          expect(first.mastery, lessThanOrEqualTo(second.mastery));
        }
      }
    }
  });

  test('fully credited follow-through steps are not flagged as misses', () {
    final questions = _source.questions(0);
    final scores = [
      for (final question in questions.take(4))
        gradeQuestion(question, {
          for (final step in question.criteria) step.id: '${step.expected}',
        }),
      gradeQuestion(questions.last, {'x': '5', 'y': '1', 'norm': '26'}),
    ];
    expect(scores.last.steps.last.credit, Credit.followThrough);
    final record = ScoreRecord.fromQuestions(
      id: 'method-credit',
      sequence: 0,
      completedAt: DateTime.utc(2026),
      questions: scores,
    );
    final items = quizDrillSets(record)!.single;
    expect(items.map((d) => d.sourceStep.id), ['x', 'x']);
  });

  test('unknown or inconsistent evidence never produces advice', () {
    final valid = missedQuiz({'length', 'norm'});
    ScoreRecord change({
      String? difficulty,
      int? sequence,
      int? earned,
      Map<String, NodeScore>? steps,
      Map<String, NodeScore>? nodes,
    }) => ScoreRecord(
      id: valid.id,
      sequence: sequence ?? valid.sequence,
      completedAt: valid.completedAt,
      earned: earned ?? valid.earned,
      maximum: valid.maximum,
      itemCount: valid.itemCount,
      nodes: nodes ?? valid.nodes,
      steps: steps ?? valid.steps,
      difficulty: difficulty ?? valid.difficulty,
    );

    final foreign = {...valid.steps};
    foreign['foreign'] = foreign.remove(foreign.keys.first)!;
    for (final record in [
      change(difficulty: 'foundation-v2'),
      change(sequence: -1),
      change(sequence: 1),
      change(sequence: 1000001),
      change(earned: 1),
      change(steps: const {'total': NodeScore(16, 20)}),
      change(steps: foreign),
      change(
        steps: {
          ...valid.steps,
          'bisector-ratio-0/ratio': const NodeScore(4, 5),
        },
      ),
      change(
        steps: {...valid.steps, 'vector-dot-0/dot': const NodeScore(1, 2)},
      ),
      change(
        nodes: const {
          DemoQuizQuestionSource.bisectorNode: NodeScore(8, 8),
          DemoQuizQuestionSource.vectorNode: NodeScore(8, 12),
        },
      ),
      change(
        nodes: const {
          DemoQuizQuestionSource.bisectorNode: NodeScore(6, 8),
          'unknown': NodeScore(10, 12),
        },
      ),
    ]) {
      expect(quizDrillSets(record), isNull);
    }
  });

  test('upper sequence bound stays small and deterministic', () {
    final record = missedQuiz({'ratio', 'norm'}, sequence: 1000000);
    final first = quizDrillSets(record)!.single;
    final second = quizDrillSets(record)!.single;
    expect(
      first.map((d) => d.question.prompt),
      second.map((d) => d.question.prompt),
    );
    for (final item in first) {
      expect(item.question.criteria.single.expected.abs(), lessThan(100));
    }
  });
}
