import 'package:duvi_client/features/quiz/quiz_drill.dart';
import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';
import 'package:duvi_client/features/quiz/quiz_recall.dart';
import 'package:flutter_test/flutter_test.dart';

import 'quiz_drill_test.dart' show missedQuiz;

ScoreRecord scoredQuiz(
  int sequence,
  DateTime date,
  Set<String> missed, {
  String? id,
  String difficulty = 'foundation-v1',
  int? earned,
  int? itemCount,
  Map<String, NodeScore>? nodes,
  Map<String, NodeScore>? steps,
}) {
  final r = missedQuiz(missed, sequence: sequence);
  return ScoreRecord(
    id: id ?? r.id,
    sequence: sequence,
    completedAt: date,
    earned: earned ?? r.earned,
    maximum: r.maximum,
    itemCount: itemCount ?? r.itemCount,
    difficulty: difficulty,
    nodes: nodes ?? r.nodes,
    steps: steps ?? r.steps,
  );
}

void main() {
  final start = DateTime(2026, 12, 31, 9);
  final noon = DateTime(2026, 12, 31, 12);
  final evening = DateTime(2026, 12, 31, 23, 59);
  final later = DateTime(2027);
  final lost = scoredQuiz(0, start, {'ratio'});
  final corrected = scoredQuiz(1, noon, {});
  final repeated = scoredQuiz(2, evening, {});
  final nextDay = scoredQuiz(3, later, {});

  test('a second calendar date after correction requires a new score', () {
    final pending = recoveredQuizSteps([repeated, corrected, lost]).single;
    expect(pending.missedAt, start);
    expect(pending.recoveredAt, noon);
    expect(pending.current.step.id, 'ratio');
    expect(pending.checkedAt, isNull);
    final checked = recoveredQuizSteps([nextDay, repeated, corrected, lost])
        .single;
    expect(checked.recoveredAt, noon);
    expect(checked.checkedAt, later);
    expect(checked.current.earned, 4);
    expect(localQuizDay(evening.toUtc()), DateTime.utc(2026, 12, 31));
    expect(localQuizDay(later.toUtc()), DateTime.utc(2027));
  });

  test('a loss yesterday and one score today still need a later retest', () {
    final result = recoveredQuizSteps([
      scoredQuiz(1, later.toUtc(), {}),
      scoredQuiz(0, evening.toUtc(), {'y'}),
    ]).single;
    expect(result.checkedAt, isNull);
    expect(result.current.step.id, 'y');
  });

  test('use only the last 50 results, even for a larger in-memory history', () {
    final records = [
      for (var i = 50; i > 0; i--)
        scoredQuiz(i, start.add(Duration(days: i)), {}),
      lost,
    ];
    expect(recoveredQuizSteps(records), isEmpty);
    expect(recoveredQuizSteps(records.skip(1).toList()), hasLength(1));
  });

  test('a new miss discards earlier checks, then starts a new cycle', () {
    final prior = [nextDay, repeated, corrected, lost];
    final relapse = scoredQuiz(4, DateTime(2027, 1, 3), {'ratio'});
    expect(recoveredQuizSteps([relapse, ...prior]), isEmpty);
    final now = scoredQuiz(5, DateTime(2027, 1, 4), {});
    final step = recoveredQuizSteps([now, relapse, ...prior]).single;
    expect(step.missedAt, relapse.completedAt);
    expect(step.recoveredAt, now.completedAt);
    expect(step.checkedAt, isNull);
  });

  test(
    'no history, no lost step or an unresolved loss creates no recovery',
    () {
      for (final records in <List<ScoreRecord>>[
        [],
        [lost],
        [corrected, scoredQuiz(0, start, {})],
        [
          scoredQuiz(1, noon, {'ratio'}),
          lost,
        ],
        [nextDay, repeated, corrected],
      ]) {
        expect(recoveredQuizSteps(records), isEmpty);
      }
    },
  );

  test('never bridges an unmatched, duplicated or out-of-order result', () {
    for (final invalid in [
      scoredQuiz(1, noon, {}, id: lost.id),
      scoredQuiz(1, noon, {}, id: ' '),
      scoredQuiz(1, noon, {}, difficulty: 'custom'),
      scoredQuiz(1, noon, {}, itemCount: 4),
      scoredQuiz(1, noon, {}, earned: 16),
      scoredQuiz(1, noon, {}, nodes: lost.nodes),
      scoredQuiz(1, noon, {}, steps: lost.steps),
      scoredQuiz(1, noon, {}, steps: {}),
      scoredQuiz(1, start, {}),
      scoredQuiz(1, start.subtract(const Duration(minutes: 1)), {}),
      scoredQuiz(2, noon, {}),
      scoredQuiz(0, noon, {}),
    ]) {
      expect(recoveredQuizSteps([invalid, lost]), isEmpty);
      expect(recoveredQuizSteps([repeated, invalid, lost]), isEmpty);
    }
    expect(recoveredQuizSteps([repeated, lost]), isEmpty);
    expect(recoveredQuizSteps([lost, corrected]), isEmpty);
    expect(recoveredQuizSteps([corrected, lost, lost]), hasLength(1));
  });

  test('every scored mask distinguishes still missed from recovered steps', () {
    final ids = const DemoQuizQuestionSource()
        .questions(0)
        .expand((q) => q.criteria)
        .map((step) => step.id)
        .toSet();
    final first = scoredQuiz(0, start, ids);
    final last = scoredQuiz(2, later, {});
    for (var mask = 0; mask < 1 << ids.length; mask++) {
      final misses = {
        for (final (index, id) in ids.indexed)
          if (mask & (1 << index) != 0) id,
      };
      final middle = scoredQuiz(1, noon, misses);
      final pending = recoveredQuizSteps([middle, first]);
      expect(
        pending.map((s) => s.current.step.id).toSet(),
        ids.difference(misses),
      );
      final items = quizStepVariants(pending.map((s) => s.current))
          .expand((set) => set);
      expect(
        items.map((item) => item.sourceStep.id).toSet(),
        ids.difference(misses),
      );
      expect(items.every((d) => d.question.id.startsWith('drill-1-')), isTrue);
      final results = recoveredQuizSteps([last, middle, first]);
      expect(results, hasLength(ids.length));
      for (final result in results) {
        final missedAgain = misses.contains(result.current.step.id);
        expect(result.checkedAt == null, missedAgain);
        expect(result.recoveredAt, missedAgain ? later : noon);
      }
    }
  });

  test(
    'the stored method point reports credit only, never a correct answer',
    () {
      final graded = ScoreRecord.fromQuestions(
        id: 'new',
        sequence: 1,
        completedAt: noon,
        questions: [
          for (final q in const DemoQuizQuestionSource().questions(1))
            gradeQuestion(q, {
              for (final c in q.criteria)
                c.id: switch (c.id) {
                  'x' => '3',
                  'y' => '4',
                  'norm' => '25',
                  _ => '${c.expected}',
                },
            }),
        ],
      );
      final result = recoveredQuizSteps([
        graded,
        scoredQuiz(0, start, {'x', 'y', 'norm'}),
      ]).single;
      expect(result.current.step.id, 'norm');
      expect(result.current.earned, 2);
      expect(result.checkedAt, isNull);
    },
  );
}
