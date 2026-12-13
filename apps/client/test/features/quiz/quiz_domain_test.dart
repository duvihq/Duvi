import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';
import 'package:duvi_client/features/quiz/quiz_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const source = DemoQuizQuestionSource();

  test('bands truncate raw points and apply every PRD boundary', () {
    final cases = <num, String>{
      150: 'SSS',
      146: 'SSS',
      145.99: 'SS',
      139: 'SS',
      138.99: 'S',
      132: 'S',
      131.99: 'A',
      120: 'A',
      119.99: 'B',
      90: 'B',
      89.99: 'C',
      0: 'C',
    };
    for (final entry in cases.entries) {
      expect(scoreBand(entry.key, 150), entry.value);
    }
    expect(() => scoreBand(1, 0), throwsArgumentError);
    expect(() => scoreBand(double.nan, 20), throwsArgumentError);
    expect(() => scoreBand(21, 20), throwsArgumentError);
  });

  test(
    'one hundred generated sessions have unique IDs and correct rubrics',
    () {
      final ids = <String>{};
      for (var sequence = 0; sequence < 100; sequence++) {
        final questions = source.questions(sequence);
        expect(questions.length, 5);
        var total = 0;
        for (final question in questions) {
          expect(ids.add(question.id), isTrue);
          final answers = {
            for (final c in question.criteria) c.id: '${c.expected}',
          };
          final graded = gradeQuestion(question, answers);
          expect(graded.earned, question.maximum);
          expect(graded.steps.every((s) => s.credit == Credit.correct), isTrue);
          total += graded.earned;
        }
        expect(total, 20);
        final n = sequence + 2;
        expect(n + (n + 1), greaterThan(n + .5));
        expect(questions[1].criteria.last.expected, n / 2);
      }
    },
  );

  test(
    'follow-through credit survives an incorrect intermediate coordinate',
    () {
      final question = source.questions(0).last;
      final graded = gradeQuestion(question, {
        'x': '5',
        'y': '1',
        'norm': '26',
      });
      expect(graded.earned, 3);
      expect(graded.steps.map((s) => s.earned), [0, 1, 2]);
      expect(graded.steps.last.credit, Credit.followThrough);
      expect(
        gradeQuestion(question, {'x': '5', 'y': '1', 'norm': '27'}).earned,
        1,
      );
      expect(gradeQuestion(question, {'norm': '0'}).earned, 0);
    },
  );

  test('state guards reject incomplete, invalid and non-finite answers', () {
    final intro = QuizIntro(source.questions(0), const [], 0);
    var state = startQuiz(intro);
    expect(state.complete, isFalse);
    expect(() => submitQuiz(state), throwsStateError);
    state = answerQuiz(state, 'ratio', '999');
    expect(state.complete, isFalse);
    state = answerQuiz(state, 'ratio', '0');
    expect(state.complete, isTrue);
    final review = submitQuiz(state);
    expect(review.score.earned, 4);
    final run = acceptQuizScore(review);
    expect(run.scores.length, 1);
    expect(run.current.id, intro.questions[1].id);
    expect(() => answerQuiz(state, 'unknown', '1'), throwsArgumentError);
    for (final text in ['NaN', 'Infinity', '-Infinity', '1e999', '']) {
      expect(parseQuizNumber(text), isNull);
    }
    expect(parseQuizNumber(' −2.5 '), -2.5);
  });

  test(
    'comparison uses only shared nodes and never treats differing scopes alike',
    () {
      ScoreRecord record(
        int maximum,
        Map<String, NodeScore> nodes, {
        String difficulty = 'foundation-v1',
      }) => ScoreRecord(
        id: '$maximum',
        sequence: 0,
        completedAt: DateTime.utc(2026),
        earned: maximum ~/ 2,
        maximum: maximum,
        itemCount: 5,
        nodes: nodes,
        steps: const {'step': NodeScore(1, 2)},
        difficulty: difficulty,
      );
      final prior = record(100, {
        'shared': const NodeScore(2, 10),
        'old': const NodeScore(1, 10),
      });
      final current = record(20, {
        'shared': const NodeScore(3, 10),
        'new': const NodeScore(1, 10),
      });
      final comparison = ScoreComparison(current, prior);
      expect(comparison.comparable, isFalse);
      expect(comparison.masteryChanges, {'shared': 10});
      final differentDifficulty = record(
        20,
        current.nodes,
        difficulty: 'advanced-v1',
      );
      expect(ScoreComparison(current, differentDifficulty).comparable, isFalse);
      expect(ScoreComparison(current, current).comparable, isTrue);
    },
  );
}
