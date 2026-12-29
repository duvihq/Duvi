import 'dart:convert';

import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/video/l10n/video_zh.dart';
import 'package:duvi_client/features/video/video_catalog.dart';
import 'package:duvi_client/features/video/video_controller.dart';
import 'package:duvi_client/features/video/video_models.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _tap(WidgetTester tester, String name) async {
  final target = find.text(name).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<ProviderContainer> _launch(WidgetTester tester) async {
  final app = ProviderContainer(
    overrides: [
      progressProvider.overrideWithValue(await LearningProgress.open()),
      quizHistoryProvider.overrideWithValue(MemoryQuizHistoryStore()),
    ],
  );
  addTearDown(app.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: app, child: const DuviApp()),
  );
  await tester.pumpAndSettle();
  GoRouter.of(tester.element(find.byType(Scaffold).first)).go('/');
  await tester.pumpAndSettle();
  return app;
}

Future<void> _fill(WidgetTester tester, String a, String b) async {
  for (final (index, value) in [a, b].indexed) {
    final field = find.byType(TextFormField).at(index);
    await tester.ensureVisible(field);
    await tester.enterText(field, value);
    await tester.pump();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  testWidgets(
    'a chapter mistake survives independent checks, cancellation and restart',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final app = await _launch(tester);
      await _tap(tester, Zh.navVideos);
      final fractions = initialVideoCatalog().firstWhere(
        (lesson) => lesson.id == 'fractions',
      );
      final original = fractions.exercises.single;
      await _tap(tester, '${fractions.title} · v1');
      await _tap(tester, VideoZh.practice);
      expect(find.text('换一道题检验'), findsNothing);
      await _tap(tester, original.choices[1]);
      await _tap(tester, VideoZh.checkAnswer);
      expect(find.text(VideoZh.incorrect), findsOneWidget);
      expect(find.text('换一道题检验'), findsOneWidget);
      final progress = app.read(progressProvider);
      final before = jsonEncode(progress.read('video'));
      final day = app.read(studyProvider);
      final xp = app.read(plannerProvider).rewards.xp;

      await _tap(tester, '换一道题检验');
      expect(find.text('第 1 / 3 题'), findsOneWidget);
      await _tap(tester, '看原题提示');
      expect(find.textContaining('负根'), findsOneWidget);
      await _fill(tester, '−4', '31239');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(VideoZh.incorrect), findsOneWidget);
      await _tap(tester, '换一道题检验');
      expect(find.text('31239'), findsNothing);
      await _fill(tester, '−4', '2.000001');
      await _tap(tester, '核对两步');
      expect(find.text('请填写整数'), findsOneWidget);
      await _fill(tester, '4', '1');
      final toggle = find.byTooltip('切换正负号 · 不能取的负数');
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('-4'), findsOneWidget);
      await _tap(tester, '核对两步');
      expect(find.text('答对 1 / 2 步'), findsOneWidget);
      expect(find.textContaining('正数'), findsWidgets);
      await _tap(tester, '再换一道');
      expect(find.text('第 2 / 3 题'), findsOneWidget);
      await _fill(tester, '-5', '3');
      await _tap(tester, '核对两步');
      expect(find.text('答对 2 / 2 步'), findsOneWidget);
      expect(app.read(videoStudioProvider).needsReview(original), isTrue);
      expect(app.read(plannerProvider).rewards.xp, xp);
      expect(app.read(studyProvider), same(day));
      expect(await app.read(quizHistoryProvider).read(), isEmpty);
      await progress.flush();
      expect(jsonEncode(progress.read('video')), before);
      await tester.pumpWidget(const SizedBox.shrink());

      final next = await _launch(tester);
      await _tap(tester, PlannerZh.review(fractions.title));
      expect(find.text(VideoZh.incorrect), findsOneWidget);
      await _tap(tester, '换一道题检验');
      expect(find.text('第 1 / 3 题'), findsOneWidget);
      await _fill(tester, '-4', '2');
      await _tap(tester, '核对两步');
      await _tap(tester, '回去重做原题');
      expect(next.read(videoStudioProvider).needsReview(original), isTrue);
      expect(find.text('换一道题检验'), findsNothing);
      await _tap(tester, original.choices.first);
      await _tap(tester, VideoZh.checkAnswer);
      expect(next.read(videoStudioProvider).needsReview(original), isFalse);
      expect(next.read(plannerProvider).rewards.xp, xp + original.xpReward);
      next.read(videoStudioProvider.notifier).submitExercise(original);
      expect(next.read(plannerProvider).rewards.xp, xp + original.xpReward);
      expect(find.text('换一道题检验'), findsNothing);
      await _tap(tester, Zh.navPlan);
    },
  );

  testWidgets('a missed positive root starts with the factor that hides it', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 870);
    addTearDown(tester.view.reset);
    final app = await _launch(tester);
    await _tap(tester, Zh.navVideos);
    final lesson = initialVideoCatalog().firstWhere(
      (item) => item.id == 'fractions',
    );
    await _tap(tester, '${lesson.title} · v1');
    await _tap(tester, lesson.exercises.single.choices[2]);
    await _tap(tester, VideoZh.checkAnswer);
    await _tap(tester, '换一道题检验');
    expect(find.textContaining('(x − 3) / [(x − 3)(x + 5)]'), findsOneWidget);
    await _tap(tester, '看原题提示');
    expect(find.textContaining('正根'), findsOneWidget);
    await _fill(tester, '-5', '3');
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await _tap(tester, '核对两步');
    expect(find.text('答对 2 / 2 步'), findsOneWidget);
    await _tap(tester, '回去重做原题');
    final exercise = lesson.exercises.single;
    expect(app.read(videoStudioProvider).needsReview(exercise), isTrue);
    expect(app.read(videoStudioProvider).retrying, contains(exercise.id));
    expect(find.text(exercise.choices.first).hitTestable(), findsOneWidget);
    await _tap(tester, Zh.navPlan);
  });

  testWidgets(
    'last example links the relevant worked explanation on a small phone',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 710);
      addTearDown(tester.view.reset);
      final app = await _launch(tester);
      await _tap(tester, Zh.navVideos);
      final lesson = initialVideoCatalog().firstWhere(
        (item) => item.id == 'bisector',
      );
      await _tap(tester, '${lesson.title} · v1');
      await _tap(tester, VideoZh.practice);
      await _tap(tester, lesson.exercises.single.choices[1]);
      await _tap(tester, VideoZh.checkAnswer);
      await _tap(tester, '换一道题检验');
      for (var i = 1; i <= 3; i++) {
        expect(find.text('第 $i / 3 题'), findsOneWidget);
        await _fill(tester, '0', '0');
        await _tap(tester, '核对两步');
        expect(find.text('答对 0 / 2 步'), findsOneWidget);
        if (i < 3) await _tap(tester, '再换一道');
      }
      expect(find.text('再换一道'), findsNothing);
      await _tap(tester, '回看相关例题');
      final state = app.read(videoStudioProvider);
      expect(state.activeLesson.path?.focus, VideoFocus.midpoint);
      expect(state.needsReview(lesson.exercises.single), isTrue);
      await _tap(tester, Zh.navPlan);
    },
  );
}
