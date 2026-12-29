import 'dart:convert';

import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/video/video_catalog.dart';
import 'package:duvi_client/features/video/video_controller.dart';
import 'package:duvi_client/features/video/video_models.dart';
import 'package:duvi_client/features/video/video_scripts.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _videoKey = 'duvi.progress.v1.video';

Future<ProviderContainer> _open() async {
  final store = await LearningProgress.open();
  final app = ProviderContainer(
    overrides: [progressProvider.overrideWithValue(store)],
  );
  addTearDown(app.dispose);
  return app;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  test(
    'four lessons, two focuses and three distinct local scripts per focus',
    () {
      const choices = {
        'vec-q1': ['3', '6', '3√3', '-3'],
        'vec-q2': ['2', '-2', '1/2', '-1/2'],
        'poly-q1': ['(x-2)(x-3)', '(x+2)(x+3)', '(x-1)(x-6)', '(x+1)(x-6)'],
        'frac-q1': ['x ≠ ±3', 'x ≠ 3', 'x ≠ -3', 'x 为任意实数'],
        'bis-q1': ['9/4', '3', '15/4', '2'],
      };
      final scripts = <String>{};
      final steps = <String>{};
      final lessons = initialVideoCatalog();
      expect(lessons.map((l) => l.id), [
        'vectors',
        'polynomials',
        'fractions',
        'bisector',
      ]);
      expect(lessons.expand((l) => l.exercises).map((e) => e.id), choices.keys);
      for (final lesson in lessons) {
        expect(lesson.focuses.toSet(), hasLength(2));
        for (final exercise in lesson.exercises) {
          expect(exercise.correctIndex, 0);
          expect(exercise.choices, choices[exercise.id]);
          for (var i = 1; i < exercise.choices.length; i++) {
            expect(lesson.focuses, contains(reviewFocus(exercise.id, i)));
          }
        }
        for (final focus in lesson.focuses) {
          for (final (feedback, depth, count) in [
            (VideoFeedbackKind.tooEasy, VideoDepth.advanced, 2),
            (VideoFeedbackKind.tooHard, VideoDepth.foundation, 4),
            (VideoFeedbackKind.moreExamples, VideoDepth.standard, 4),
          ]) {
            final path = (feedback: feedback, focus: focus);
            final adapted = adaptLessonDeterministically(
              current: lesson,
              path: path,
            );
            expect(adapted.path, path);
            expect(adapted.depth, depth);
            expect(adapted.exercises, same(lesson.exercises));
            expect(adapted.scenes, hasLength(count));
            expect(
              adapted.scenes.first.narration,
              isNot(lesson.scenes.first.narration),
            );
            expect(adapted.techniques.single, lessonScripts[focus]!.technique);
            expect(adapted.pitfalls.single, lessonScripts[focus]!.pitfall);
            expect(
              scripts.add(adapted.scenes.map((s) => s.narration).join()),
              isTrue,
            );
            for (final scene in adapted.scenes) {
              expect(scene.animationStep, inInclusiveRange(0, 3));
              expect(scene.formula, isNotEmpty);
              if (steps.add(scene.narration)) {
                expect(
                  Math.tex(scene.formula!).parseError,
                  isNull,
                  reason: scene.formula,
                );
              }
            }
            final again = adaptLessonDeterministically(
              current: adapted,
              path: path,
            );
            expect(again, same(adapted));
            expect(again.techniques, adapted.techniques);
            expect(
              again.scenes.map((s) => s.formula),
              adapted.scenes.map((s) => s.formula),
            );
          }
        }
      }
      expect(scripts, hasLength(24));
      expect(steps, hasLength(56));
      expect(
        adaptLessonDeterministically(
          current: lessons.first,
          path: (feedback: VideoFeedbackKind.tooHard, focus: VideoFocus.roots),
        ),
        same(lessons.first),
      );
    },
  );

  test('each local script resumes offline without persisting prose or re-awarding XP', () async {
    final app = await _open();
    final controller = app.read(videoStudioProvider.notifier);
    final before = app.read(plannerProvider).rewards.xp;
    for (final lesson in initialVideoCatalog()) {
      controller.selectLesson(lesson.id);
      controller.startFeedback(VideoFeedbackKind.tooEasy);
      controller.selectFocus(lesson.focuses.last);
      controller.useLocalLesson();
      controller.selectScene(1);
      final advanced = app.read(videoStudioProvider).activeLesson;
      controller.startFeedback(VideoFeedbackKind.tooFast);
      expect(app.read(videoStudioProvider).activeLesson, same(advanced));
      expect(app.read(videoStudioProvider).activeSceneIndex, 1);
    }
    await app.read(progressProvider).flush();
    final earned = app.read(plannerProvider).rewards.xp;
    expect(earned, before + 120);
    final raw = (await SharedPreferences.getInstance()).getString(_videoKey)!;
    expect(raw, isNot(contains(RegExp(r'[\u4e00-\u9fff]'))));
    final saved = jsonDecode(raw) as Map<String, Object?>;
    expect(saved.keys, unorderedEquals(['lesson', 'scene', 'guided', 'paths']));
    final reopened = await _open();
    final resumed = reopened.read(videoStudioProvider);
    expect(resumed.activeLessonId, 'bisector');
    expect(resumed.activeSceneIndex, 1);
    expect(resumed.guidedLessons, hasLength(4));
    for (final lesson in resumed.lessons) {
      expect(lesson.version, 2);
      expect(lesson.path, (
        feedback: VideoFeedbackKind.tooEasy,
        focus: lesson.focuses.last,
      ));
      expect(lesson.scenes, hasLength(2));
      expect(lesson.depth, VideoDepth.advanced);
    }
    final next = reopened.read(videoStudioProvider.notifier);
    next.selectLesson('bisector');
    next.startFeedback(VideoFeedbackKind.justRight);
    expect(reopened.read(videoStudioProvider).activeSceneIndex, 1);
    expect(
      reopened.read(videoStudioProvider).guidedLessons,
      isNot(contains('bisector')),
    );
    next.startFeedback(VideoFeedbackKind.moreExamples);
    next.useLocalLesson();
    expect(reopened.read(videoStudioProvider).activeLesson.version, 3);
    expect(reopened.read(plannerProvider).rewards.xp, earned);
    next.useOriginalLesson();
    await reopened.read(progressProvider).flush();
    final original = (await _open()).read(videoStudioProvider);
    expect(original.activeLesson.version, 1);
    expect(original.activeSceneIndex, 0);
    expect(original.lessons.first.version, 2);
  });

  test('legacy mistakes, unfinished retry and the original grade survive a new script', () async {
    SharedPreferences.setMockInitialValues({
      _videoKey: '{"lesson":"bisector","scene":1,"bis-q1":1,"vec-q1":2}',
    });
    final app = await _open();
    final controller = app.read(videoStudioProvider.notifier);
    final state = app.read(videoStudioProvider);
    expect(state.activeSceneIndex, 1);
    expect(state.reviewLessons, hasLength(2));
    final exercise = state.activeLesson.exercises.single;
    final xp = app.read(plannerProvider).rewards.xp;
    controller.explainMiss(exercise);
    expect(
      app.read(videoStudioProvider).activeLesson.path?.focus,
      VideoFocus.midpoint,
    );
    expect(app.read(plannerProvider).rewards.xp, xp);
    controller.retryExercise(exercise);
    controller.selectExerciseChoice(exercise.id, 0);
    controller.selectScene(3);
    await app.read(progressProvider).flush();
    final restarted = await _open();
    final restored = restarted.read(videoStudioProvider);
    expect(restored.activeSceneIndex, 3);
    expect(restored.needsReview(exercise), isTrue);
    expect(restored.selectedChoices[exercise.id], 1);
    final next = restarted.read(videoStudioProvider.notifier);
    next.retryExercise(exercise);
    next.selectExerciseChoice(exercise.id, 0);
    next.submitExercise(exercise);
    next.explainMiss(exercise);
    next.submitExercise(exercise);
    await restarted.read(progressProvider).flush();
    final complete = await _open();
    expect(
      complete.read(videoStudioProvider).reviewLessons.single.id,
      'vectors',
    );
    expect(complete.read(videoStudioProvider).activeSceneIndex, 3);
    expect(complete.read(plannerProvider).rewards.xp, xp + exercise.xpReward);
  });

  test('unknown paths cannot misroute valid legacy answers', () async {
    SharedPreferences.setMockInitialValues({
      _videoKey: jsonEncode({
        'lesson': 'vectors',
        'scene': 999,
        'vec-q2': 2,
        'poly-q1': 19,
        'paths': {
          'vectors': {'focus': 'roots', 'feedback': 'tooHard', 'version': 2},
          'fractions': {
            'focus': 'domain',
            'feedback': 'tooEasy',
            'version': -1,
          },
          'polynomials': {'focus': 'signs', 'feedback': 'future', 'version': 5},
          'bisector': {'focus': 'ratio', 'feedback': 'tooFast', 'version': 9},
        },
        'guided': ['unrelated', 1, null],
      }),
    });
    final app = await _open();
    final state = app.read(videoStudioProvider);
    expect(state.lessons.every((lesson) => lesson.version == 1), isTrue);
    expect(state.activeSceneIndex, 0);
    expect(state.guidedLessons, isEmpty);
    expect(state.selectedChoices, {'vec-q2': 2});
    final controller = app.read(videoStudioProvider.notifier);
    controller.selectExerciseChoice('vec-q1', 999);
    controller.selectExerciseChoice('unknown', 0);
    controller.selectExerciseChoice('poly-q1', 0);
    expect(
      app.read(videoStudioProvider).selectedChoices,
      state.selectedChoices,
    );
  });
}
