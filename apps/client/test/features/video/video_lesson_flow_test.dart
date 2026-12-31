import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/video/l10n/video_zh.dart';
import 'package:duvi_client/features/video/video_catalog.dart';
import 'package:duvi_client/features/video/video_controller.dart';
import 'package:duvi_client/features/video/video_models.dart';
import 'package:duvi_client/features/video/video_screen.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/paper_zh.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:duvi_client/ui/study_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _tap(WidgetTester tester, String text) async {
  final finder = find.text(text).last;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  testWidgets(
    'from the home bar to a paced example, a missed question and a targeted repair',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final progress = await LearningProgress.open();
      final app = ProviderContainer(
        overrides: [progressProvider.overrideWithValue(progress)],
      );
      addTearDown(app.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: app, child: const DuviApp()),
      );
      await tester.pumpAndSettle();
      await _tap(tester, Zh.navVideos);
      final fractions = initialVideoCatalog().firstWhere(
        (l) => l.id == 'fractions',
      );
      await _tap(tester, '${fractions.title} · v1');
      final exercise = fractions.exercises.single;
      final xp = app.read(plannerProvider).rewards.xp;
      await _tap(tester, VideoZh.feedbackLabel(VideoFeedbackKind.moreExamples));
      expect(find.byType(TextField), findsNothing);
      await _tap(tester, VideoZh.focusLabel(VideoFocus.roots));
      await _tap(tester, VideoZh.probeSubmit);
      final adapted = app.read(videoStudioProvider).activeLesson;
      expect(adapted.path?.focus, VideoFocus.roots);
      expect(
        find.text(adapted.scenes.first.narration).hitTestable(),
        findsOneWidget,
      );
      await _tap(tester, VideoZh.nextScene);
      await _tap(tester, VideoZh.feedbackLabel(VideoFeedbackKind.tooFast));
      final scene = adapted.scenes[1];
      final calculation = find.byWidgetPredicate(
        (widget) => widget is Equation && widget.source == scene.formula,
      );
      expect(app.read(videoStudioProvider).activeSceneIndex, 1);
      expect(find.text(scene.narration), findsNothing);
      expect(calculation, findsNothing);
      await _tap(tester, VideoZh.showReasoning);
      expect(find.text(scene.narration), findsOneWidget);
      expect(calculation, findsNothing);
      await _tap(tester, VideoZh.showFormula);
      expect(calculation, findsOneWidget);
      expect(find.text(PaperZh.formulaError), findsNothing);
      await _tap(tester, VideoZh.nextScene);
      expect(find.text(VideoZh.showReasoning), findsOneWidget);
      await _tap(tester, VideoZh.normalPace);
      expect(find.text(adapted.scenes[2].narration), findsOneWidget);

      await _tap(tester, VideoZh.practice);
      expect(find.text(exercise.choices[1]).hitTestable(), findsOneWidget);
      await _tap(tester, exercise.choices[1]);
      await _tap(tester, VideoZh.checkAnswer);
      expect(
        app.read(videoStudioProvider).reviewLessons.single.id,
        fractions.id,
      );
      await _tap(tester, VideoZh.review);
      final repair = app.read(videoStudioProvider).activeLesson;
      expect(repair.path?.focus, VideoFocus.domain);
      expect(repair.path?.feedback, VideoFeedbackKind.tooHard);
      expect(
        find.text(repair.scenes.first.narration).hitTestable(),
        findsOneWidget,
      );
      expect(app.read(plannerProvider).rewards.xp, xp + 30);
      await _tap(tester, Zh.navPlan);
      await _tap(tester, PlannerZh.review(fractions.title));
      expect(find.text(VideoZh.exercisesTitle).hitTestable(), findsOneWidget);
      await _tap(tester, VideoZh.review);
      await _tap(tester, VideoZh.returnToMiss);
      expect(find.text(exercise.choices[1]).hitTestable(), findsOneWidget);
      await _tap(tester, VideoZh.retry);
      await _tap(tester, exercise.choices[0]);
      await _tap(tester, VideoZh.checkAnswer);
      expect(app.read(videoStudioProvider).reviewLessons, isEmpty);
      expect(app.read(plannerProvider).rewards.xp, xp + 30 + exercise.xpReward);
      await _tap(tester, Zh.navPlan);
      expect(find.text(PlannerZh.review(fractions.title)), findsNothing);
      await progress.flush();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'guided algebra steps survive a large-text breakpoint and recover the original lesson',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 900);
      addTearDown(tester.view.reset);
      final app = ProviderContainer();
      addTearDown(app.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: app,
          child: MaterialApp(
            theme: studioTheme(),
            home: const VideoStudioScreen(initialLessonId: 'polynomials'),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: MediaQuery.sizeOf(context).width < 840
                    ? const TextScaler.linear(2)
                    : TextScaler.noScaling,
                disableAnimations: true,
              ),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: child!,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tap(tester, VideoZh.feedbackLabel(VideoFeedbackKind.tooHard));
      await _tap(tester, VideoZh.focusLabel(VideoFocus.signs));
      await _tap(tester, VideoZh.probeCancel);
      expect(app.read(videoStudioProvider).activeLesson.version, 1);
      await _tap(tester, VideoZh.feedbackLabel(VideoFeedbackKind.tooEasy));
      await _tap(tester, VideoZh.focusLabel(VideoFocus.signs));
      await _tap(tester, VideoZh.probeSubmit);
      await _tap(tester, VideoZh.feedbackLabel(VideoFeedbackKind.tooFast));
      await _tap(tester, VideoZh.showReasoning);
      await _tap(tester, VideoZh.showFormula);
      await _tap(tester, VideoZh.nextScene);
      tester.view.physicalSize = const Size(1024, 840);
      await tester.pumpAndSettle();
      expect(
        app.read(videoStudioProvider).activeLesson.path?.focus,
        VideoFocus.signs,
      );
      expect(app.read(videoStudioProvider).activeSceneIndex, 1);
      expect(find.text(VideoZh.guided), findsOneWidget);
      await _tap(tester, VideoZh.originalLesson);
      expect(app.read(videoStudioProvider).activeLesson.version, 1);
      expect(find.text(VideoZh.guided), findsNothing);
      expect(find.text(VideoZh.originalLesson), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
