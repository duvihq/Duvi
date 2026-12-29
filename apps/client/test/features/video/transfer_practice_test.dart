import 'package:duvi_client/features/video/transfer_practice.dart';
import 'package:duvi_client/features/video/video_catalog.dart';
import 'package:duvi_client/features/video/video_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final exercises = initialVideoCatalog()
      .expand((lesson) => lesson.exercises)
      .toList();

  test('all distractors get a specific focus and three independently solved examples', () {
    const answers = {
      'vec-q1': [(12, 6), (24, -12), (40, 20)],
      'vec-q2': [(6, -3), (-12, 4), (20, -5)],
      'poly-q1': [(-5, -2), (-7, 3), (4, 9)],
      'frac-q1': [(-4, 2), (-5, 3), (-6, 4)],
      'bis-q1': [(5, 4), (8, 10), (9, 8)],
    };
    final distinct = <String>{};
    final hints = <String>{};
    expect(exercises.map((e) => e.id), unorderedEquals(answers.keys));
    for (final exercise in exercises) {
      for (final (index, _) in exercise.choices.indexed) {
        final practice = transferPractice(exercise, index);
        if (index == exercise.correctIndex) {
          expect(practice, isNull);
          continue;
        }
        expect(practice, isNotNull, reason: exercise.id);
        expect(hints.add(practice!.focus), isTrue);
        expect(
          practice.examples.map((q) => (q.first.expected, q.second.expected)),
          [
            ...answers[exercise.id]!.skip(index - 1),
            ...answers[exercise.id]!.take(index - 1),
          ],
        );
        expect(practice.examples.map((q) => q.prompt).toSet(), hasLength(3));
        expect(() => practice.examples.clear(), throwsUnsupportedError);
        for (final task in practice.examples) {
          distinct.add(task.prompt);
          expect(task.prompt, isNot(exercise.prompt));
          expect(task.first.label, isNot(task.second.label));
          for (final step in [task.first, task.second]) {
            expect(step.explanation, isNotEmpty);
            expect(transferInteger(step.expected.toString()), step.expected);
          }
        }
      }
    }
    expect(distinct, hasLength(15));
    expect(hints, hasLength(15));
  });

  test(
    'do not assume changed options with matching IDs use this remediation',
    () {
      for (final exercise in exercises) {
        for (final unsupported in [null, -1, exercise.choices.length]) {
          expect(transferPractice(exercise, unsupported), isNull);
        }
        final revised = ChapterExercise(
          id: exercise.id,
          prompt: exercise.prompt,
          choices: exercise.choices.reversed.toList(),
          correctIndex: exercise.choices.length - 1,
          explanation: exercise.explanation,
        );
        expect(transferPractice(revised, 1), isNull);
      }
    },
  );

  test('integer fields accept a signed value without inexact or nonfinite coercion', () {
    expect(transferInteger(' −05 '), -5);
    expect(transferInteger('+6'), 6);
    expect(transferInteger('-0'), 0);
    expect(transferInteger('-123456'), -123456);
    for (final input in [
      '',
      '  ',
      '-',
      '0x10',
      '+-1',
      '--2',
      'NaN',
      'Infinity',
      '4.0',
      '4.00000001',
      '40e-1',
      '1 2',
      '12/3',
      '1000000',
      '2\n4',
      '− 4',
      '4 kg',
    ]) {
      expect(transferInteger(input), isNull, reason: input);
    }
  });
}
