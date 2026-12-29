import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/lesson/lesson_steps.dart';
import 'package:duvi_client/features/quiz/quiz_drill.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';
import 'package:flutter_test/flutter_test.dart';

import '../quiz/quiz_recall_test.dart' show scoredQuiz;

void main() {
  final date = DateTime(2026, 12, 14, 11);
  final later = DateTime(2026, 12, 14, 12);
  final nextDay = DateTime(2026, 12, 15, 10);
  const tasks = [StudyTask.repair, StudyTask.review];

  test('each miss combination offers only the steps that belong to the open lesson', () {
    final questions = const DemoQuizQuestionSource().questions(0);
    final steps = {
      for (final q in questions)
        for (final step in q.criteria) step.id: q.nodeId,
    };
    expect(steps, hasLength(9));
    for (var mask = 0; mask < 1 << steps.length; mask++) {
      final missed = {
        for (final (i, id) in steps.keys.indexed)
          if (mask & (1 << i) != 0) id,
      };
      final record = scoredQuiz(0, date, missed);
      for (final task in tasks) {
        final selected = lessonSteps([record], task);
        final expected = missed.where((id) => steps[id] == task.nodeId);
        if (expected.isEmpty) {
          expect(selected, isNull);
          continue;
        }
        expect(selected!.choices.map((c) => c.evidence.step.id), expected);
        for (final choice in selected.choices) {
          expect(choice.recovered, isFalse);
          final items = quizStepVariants([choice.evidence]).single;
          expect(items, hasLength(2));
          expect(
            items.map((item) => item.question.prompt).toSet(),
            hasLength(2),
          );
          for (final item in items) {
            expect(item.sourceStep.id, choice.evidence.step.id);
            expect(item.question.nodeId, task.nodeId);
          }
        }
      }
    }
  });

  test(
    'separate new misses from method points and previously recovered steps',
    () {
      final missed = scoredQuiz(0, date, {'ratio', 'length', 'x'});
      final recovered = scoredQuiz(1, later, {'length', 'dot'});
      final checked = scoredQuiz(2, nextDay, {'length', 'dot'});
      final updated = [recovered, missed];
      expect(
        lessonSteps(
          updated,
          StudyTask.repair,
        )!.choices.map((c) => (c.evidence.step.id, c.recovered)),
        [('length', false), ('ratio', true)],
      );
      expect(
        lessonSteps(
          updated,
          StudyTask.review,
        )!.choices.map((c) => (c.evidence.step.id, c.recovered)),
        [('dot', false), ('x', true)],
      );
      for (final task in tasks) {
        final after = lessonSteps([checked, ...updated], task)!;
        expect(after.choices.single.recovered, isFalse);
      }
    },
  );

  test(
    'never substitute an older record or another task for a missing rubric',
    () {
      final prior = scoredQuiz(0, date, {'ratio'});
      expect(lessonSteps([prior], StudyTask.preview), isNull);
      expect(lessonSteps([prior], StudyTask.practice), isNull);
      expect(lessonSteps([], StudyTask.repair), isNull);
      for (final invalid in [
        scoredQuiz(1, later, {'ratio'}, id: ' '),
        scoredQuiz(1, later, {'ratio'}, difficulty: 'other'),
        scoredQuiz(1, later, {'ratio'}, steps: const {}),
        scoredQuiz(1, later, {'ratio'}, earned: 100),
      ]) {
        expect(lessonSteps([invalid, prior], StudyTask.repair), isNull);
      }
    },
  );

  test('revalidate the exact choice against a fresh read, including ties', () {
    final original = scoredQuiz(0, date, {'ratio'});
    const task = StudyTask.repair;
    final initial = lessonSteps([original], task)!;
    final selected = initial.choices.single;
    expect(currentLessonStep(initial, selected, null), isNull);
    for (final other in [
      scoredQuiz(1, later, {'ratio'}),
      scoredQuiz(0, date, {'ratio'}, id: 'different'),
      scoredQuiz(0, date, {'parts', 'length'}),
      scoredQuiz(0, later, {'ratio'}),
    ]) {
      expect(
        currentLessonStep(initial, selected, lessonSteps([other], task)),
        isNull,
      );
    }
    final same = lessonSteps([
      scoredQuiz(0, date, {'ratio'}),
    ], task);
    expect(
      currentLessonStep(initial, selected, same)!.evidence.step.id,
      'ratio',
    );
  });
}
