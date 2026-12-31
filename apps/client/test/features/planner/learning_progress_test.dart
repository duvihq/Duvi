import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/planner/planner_models.dart';
import 'package:duvi_client/features/video/video_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> start() async {
    final store = await LearningProgress.open();
    final app = ProviderContainer(
      overrides: [progressProvider.overrideWithValue(store)],
    );
    addTearDown(app.dispose);
    return app;
  }

  test('restores both tracks and awards each accomplishment once', () async {
    final app = await start();
    final plan = app.read(plannerProvider.notifier);
    final initial = app.read(plannerProvider);
    final locked = initial
        .checkpoint('g4')
        .edit('candidate', '3')
        .edit('roots', '0');
    expect(plan.submitCheckpoint(locked), isNull);
    expect(app.read(plannerProvider).rewards.xp, initial.rewards.xp);
    final draft = initial
        .checkpoint('g2')
        .edit('small', '3')
        .edit('large', '6');
    expect(plan.submitCheckpoint(draft)?.passed, isTrue);
    plan.selectHorizon(PlanHorizon.monthly);
    plan.selectTargetTier(CurriculumTier.examCapstone);
    plan.toggleMonthlyStage('m-w2');
    plan.updateMilestoneMastery('frac', 80);
    await plan.recalibratePlan();
    final earned = app.read(plannerProvider).rewards.xp;
    await plan.recalibratePlan();
    expect(app.read(plannerProvider).milestones.first.endMonth, 2);
    plan.selectTrack(StudyTrackId.highSchoolVectors);
    plan.updateMilestoneMastery('vec', 75);
    await app.read(progressProvider).flush();
    final reopened = await start();
    final controller = reopened.read(plannerProvider.notifier);
    expect(reopened.read(plannerProvider).milestones[1].mastery, 75);
    controller.selectTrack(StudyTrackId.grade5ToJuniorAlgebra);
    final resumed = reopened.read(plannerProvider);
    expect(resumed.horizon, PlanHorizon.monthly);
    expect(resumed.targetTier, CurriculumTier.examCapstone);
    expect(resumed.gates[2].status, GateStatus.active);
    expect(resumed.monthlyStages[1].completed, isTrue);
    expect(resumed.milestones[1].mastery, 80);
    expect(resumed.milestones.first.endMonth, 2);
    controller.toggleMonthlyStage('m-w2');
    controller.toggleMonthlyStage('m-w2');
    expect(controller.submitCheckpoint(draft), isNull);
    final replay = resumed
        .checkpoint('g2')
        .edit('small', '4')
        .edit('large', '7');
    expect(controller.submitCheckpoint(replay)?.passed, isTrue);
    expect(reopened.read(plannerProvider).rewards.xp, earned);
  });

  test(
    'wrong answers survive restart and leave review after correction',
    () async {
      final app = await start();
      final video = app.read(videoStudioProvider.notifier);
      video.selectLesson('fractions');
      video.selectScene(1);
      final exercise = app
          .read(videoStudioProvider)
          .activeLesson
          .exercises
          .first;
      video.selectExerciseChoice(
        exercise.id,
        (exercise.correctIndex + 1) % exercise.choices.length,
      );
      video.submitExercise(exercise);
      await app.read(progressProvider).flush();
      final reopened = await start();
      final state = reopened.read(videoStudioProvider);
      expect(state.activeLessonId, 'fractions');
      expect(state.activeSceneIndex, 1);
      expect(state.reviewLessons.single.id, 'fractions');
      final before = reopened.read(plannerProvider).rewards.xp;
      final controller = reopened.read(videoStudioProvider.notifier);
      controller.retryExercise(exercise);
      expect(reopened.read(videoStudioProvider).selectedChoices, isEmpty);
      expect(
        reopened.read(videoStudioProvider).reviewLessons.single.id,
        'fractions',
      );
      await reopened.read(progressProvider).flush();
      final interrupted = await start();
      expect(
        interrupted.read(videoStudioProvider).reviewLessons.single.id,
        'fractions',
      );
      controller.selectExerciseChoice(exercise.id, exercise.correctIndex);
      controller.submitExercise(exercise);
      controller.retryExercise(exercise);
      controller.submitExercise(exercise);
      await reopened.read(progressProvider).flush();
      final next = await start();
      expect(next.read(videoStudioProvider).reviewLessons, isEmpty);
      expect(
        next.read(videoStudioProvider).submittedExercises,
        contains(exercise.id),
      );
      expect(next.read(plannerProvider).rewards.xp, before + exercise.xpReward);
    },
  );

  test('invalid local data falls back to catalog defaults', () async {
    SharedPreferences.setMockInitialValues({
      'duvi.progress.v1.planner': '{broken',
      'duvi.progress.v1.video': '{"lesson":"missing","vec-q1":500,"scene":-1}',
    });
    final app = await start();
    expect(app.read(plannerProvider).horizon, PlanHorizon.series);
    expect(app.read(videoStudioProvider).activeSceneIndex, 0);
    expect(app.read(videoStudioProvider).submittedExercises, isEmpty);
  });
}
