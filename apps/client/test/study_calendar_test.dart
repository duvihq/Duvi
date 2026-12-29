import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/quiz/l10n/quiz_zh.dart';
import 'package:duvi_client/features/video/video_screen.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/lesson_zh.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'features/quiz/quiz_screen_test.dart' show activate, completeQuiz;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  testWidgets('the plan after a quiz selects the plan tab and opens videos', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(820, 1180);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: DuviApp()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(PlannerZh.openQuiz),
      450,
      scrollable: find.byType(Scrollable).first,
    );
    await activate(tester, PlannerZh.openQuiz);
    await completeQuiz(tester);
    await activate(tester, QuizZh.plan);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    await activate(tester, Zh.navVideos);
    expect(find.byType(VideoStudioScreen), findsOneWidget);
    await activate(tester, Zh.navPlan);
  });

  testWidgets('school choice, budget, lesson and undo survive relaunch', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1140, 1000);
    addTearDown(tester.view.reset);
    Future<ProviderContainer> launch() async {
      final store = await LearningProgress.open();
      final app = ProviderContainer(
        overrides: [
          progressProvider.overrideWithValue(store),
          studyClockProvider.overrideWithValue(() => DateTime(2021, 1, 1, 10)),
        ],
      );
      addTearDown(app.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: app, child: const DuviApp()),
      );
      await tester.pumpAndSettle();
      return app;
    }

    final app = await launch();
    await activate(tester, Zh.chapter(Chapter.vectors));
    final chapter = find.widgetWithText(
      ChoiceChip,
      Zh.chapters[Chapter.complex.index],
    );
    await tester.ensureVisible(chapter);
    await tester.tap(chapter);
    await tester.pumpAndSettle();
    await activate(tester, LessonZh.chapter);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await activate(tester, PlannerZh.horizonDaily);
    await activate(tester, Zh.duration(60));
    await activate(tester, Zh.tasks.first);
    await activate(tester, LessonZh.finish);
    final skip = find.text(Zh.skip).first;
    await tester.ensureVisible(skip);
    await tester.tap(skip);
    await tester.pumpAndSettle();
    expect(app.read(studyProvider).skipped, {StudyTask.practice});
    await app.read(progressProvider).flush();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    final again = await launch();
    final restored = again.read(studyProvider);
    expect(restored.chapter, Chapter.complex);
    expect(restored.completed, {StudyTask.review});
    expect(restored.budget, 60);
    expect(find.text(Zh.used(10)), findsOneWidget);
    expect(find.text(Zh.chapter(Chapter.complex)), findsOneWidget);
    expect(
      find.text(Zh.task(StudyTask.preview, Chapter.complex)),
      findsOneWidget,
    );
    await activate(tester, Zh.restore);
    expect(again.read(studyProvider).skipped, isEmpty);
    expect(again.read(studyProvider).cost(StudyTask.practice), 15);
    await again.read(progressProvider).flush();
  });

  testWidgets('the open day changes at local midnight and on app resume', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(820, 1180);
    addTearDown(tester.view.reset);
    var now = DateTime(2020, 12, 31, 23, 59, 50);
    final app = ProviderContainer(
      overrides: [studyClockProvider.overrideWithValue(() => now)],
    );
    addTearDown(app.dispose);
    final actions = app.read(studyProvider.notifier);
    await actions.settled;
    actions.confirm(Chapter.complex);
    actions.adjust(15);
    actions.complete(StudyTask.review);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: app, child: const DuviApp()),
    );
    await tester.pumpAndSettle();
    await activate(tester, PlannerZh.horizonDaily);
    expect(find.text(Zh.used(10)), findsOneWidget);
    now = DateTime(2021, 1, 1);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    final today = app.read(studyProvider);
    expect(today.date, now);
    expect(today.plan.single.task, StudyTask.practice);
    expect(find.text(Zh.used(10)), findsNothing);
    actions.complete(StudyTask.practice);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    now = DateTime(2021, 1, 2, 7);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    final next = app.read(studyProvider);
    expect(next.date, DateTime(2021, 1, 2));
    expect(next.spent, 0);
    expect(next.plan.single.task, StudyTask.preview);
    expect(
      find.text(Zh.task(StudyTask.preview, Chapter.complex)),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
