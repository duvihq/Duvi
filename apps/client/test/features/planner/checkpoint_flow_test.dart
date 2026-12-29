import 'package:duvi_client/app.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/planner/planner_models.dart';
import 'package:duvi_client/features/planner/planner_views.dart';
import 'package:duvi_client/features/quiz/l10n/quiz_zh.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/video/video_controller.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, int index, String value) async {
  final field = find.byType(TextFormField).at(index);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  testWidgets('opening a checkpoint cannot award unearned XP', (tester) async {
    final app = ProviderContainer();
    addTearDown(app.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 960);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: app, child: const DuviApp()),
    );
    await tester.pumpAndSettle();
    final initial = app.read(plannerProvider);
    final start = find.descendant(
      of: find.byType(CheckpointMapPanel),
      matching: find.byType(FilledButton),
    );
    await tap(tester, start);
    expect(app.read(plannerProvider).rewards.xp, initial.rewards.xp);
    expect(app.read(plannerProvider).gates[1].status, GateStatus.active);
    expect(app.read(plannerProvider).gates[2].status, GateStatus.locked);
    await enter(tester, 0, '3');
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, QuizZh.submit),
          )
          .onPressed,
      isNull,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(app.read(plannerProvider), same(initial));
  });

  testWidgets('phone: missed step, fresh retry, unlock and unrewarded replay', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final app = ProviderContainer();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: app, child: const DuviApp()),
    );
    await tester.pumpAndSettle();
    final initial = app.read(plannerProvider);
    final start = find.text(PlannerZh.startGate);
    await tester.scrollUntilVisible(
      start,
      480,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(tester, start);
    expect(find.text(PlannerZh.gateReward(40)), findsOneWidget);
    expect(find.text(QuizZh.feedback), findsNothing);
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.autofillHints, isNull);
    }
    await enter(tester, 0, '3');
    await enter(tester, 1, 'Infinity');
    expect(find.text(PlannerZh.checkpointNumber), findsOneWidget);
    await enter(tester, 1, '2');
    await tap(tester, find.text(QuizZh.submit));
    expect(find.text(PlannerZh.tryAnother), findsOneWidget);
    expect(find.textContaining(QuizZh.points(1, 2)), findsOneWidget);
    expect(app.read(plannerProvider).rewards.xp, initial.rewards.xp);
    await tap(tester, find.text(PlannerZh.retryGate));
    expect(find.textContaining('11x'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      isEmpty,
    );
    await enter(tester, 0, '4');
    await enter(tester, 1, '7');
    final submit = find.text(QuizZh.submit);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text(PlannerZh.passed(40)), findsOneWidget);
    await tap(tester, find.text(PlannerZh.backToMap));
    expect(app.read(plannerProvider).gates[2].status, GateStatus.active);
    expect(app.read(plannerProvider).rewards.xp, initial.rewards.xp + 40);
    for (final gate in initial.gates.take(2)) {
      expect(
        find.bySemanticsLabel(
          PlannerZh.gateAction(gate.title, PlannerZh.practiceGate),
        ),
        findsOneWidget,
      );
    }
    await tap(tester, find.text(PlannerZh.practiceGate).last);
    await enter(tester, 0, '5');
    await enter(tester, 1, '8');
    await tap(tester, submit);
    expect(find.text(PlannerZh.replayPassed), findsOneWidget);
    await tap(tester, find.byType(CloseButton));
    expect(app.read(plannerProvider).rewards.xp, initial.rewards.xp + 40);
    expect(app.read(studyProvider).spent, 0);
    expect(await const LocalQuizHistoryStore().read(), isEmpty);
  });

  testWidgets(
    'geometry miss opens the matching lesson and never the next gate',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 820);
      addTearDown(tester.view.reset);
      final app = ProviderContainer();
      addTearDown(app.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: app, child: const DuviApp()),
      );
      await tester.pumpAndSettle();
      await tap(
        tester,
        find.text(PlannerZh.trackName(StudyTrackId.highSchoolVectors)),
      );
      await tap(tester, find.text(PlannerZh.startGate));
      await enter(tester, 0, '3.5');
      await enter(tester, 1, '3.5');
      await tap(tester, find.text(QuizZh.submit));
      await tap(tester, find.text(PlannerZh.reviewLesson));
      expect(app.read(videoStudioProvider).activeLessonId, 'bisector');
      expect(app.read(plannerProvider).gates[1].status, GateStatus.active);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, find.text(PlannerZh.startGate));
      expect(find.textContaining('AB = 8'), findsOneWidget);
      await tap(tester, find.byType(CloseButton));
    },
  );

  for (final width in [320, 839, 840, 1024]) {
    testWidgets('input and feedback remain reachable at $width px, RTL, 2x', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width.toDouble(), 780);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: studioTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                viewInsets: const EdgeInsets.only(bottom: 240),
                disableAnimations: true,
              ),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: child!,
              ),
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Consumer(
                  builder: (context, ref, _) =>
                      CheckpointMapPanel(state: ref.watch(plannerProvider)),
                ),
              ),
            ),
          ),
        ),
      );
      await tap(tester, find.text(PlannerZh.startGate));
      await enter(tester, 0, '3');
      await enter(tester, 1, '1');
      await tap(tester, find.text(QuizZh.submit));
      expect(find.text(PlannerZh.tryAnother), findsOneWidget);
      await tap(tester, find.text(PlannerZh.retryGate));
      await tap(tester, find.byType(CloseButton));
      expect(tester.takeException(), isNull);
    });
  }
}
