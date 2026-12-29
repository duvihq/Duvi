import 'package:duvi_client/features/planner/concept_animation.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/planner/planner_catalog.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/planner/planner_models.dart';
import 'package:duvi_client/features/planner/planner_screen.dart';
import 'package:duvi_client/features/quiz/l10n/quiz_zh.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('recalibrateAnnualMilestones accelerates mastered blocks earlier', () {
    final initial = defaultAnnualMilestones(StudyTrackId.grade5ToJuniorAlgebra);
    expect(initial.first.startMonth, 1);
    expect(initial.first.endMonth, 3);
    expect(initial[1].startMonth, 4);
    expect(initial[1].endMonth, 7);

    final result = recalibrateAnnualMilestones(initial);
    // Mastery 90% on Polynomials compresses 1-3 -> 1-2 and pulls Fractions to month 3.
    expect(result.milestones.first.startMonth, 1);
    expect(result.milestones.first.endMonth, 2);
    expect(result.milestones[1].startMonth, 3);
    expect(result.acceleratedTitles.first.$1, '整式与因式分解');
    expect(result.reinforcedTitles, contains('分式与分式方程'));
  });

  test('completing a checkpoint gate awards XP and unlocks the next gate', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(plannerProvider.notifier);

    final initialXp = container.read(plannerProvider).rewards.xp;
    expect(container.read(plannerProvider).gates[1].status, GateStatus.active);
    expect(container.read(plannerProvider).gates[2].status, GateStatus.locked);

    final draft = container
        .read(plannerProvider)
        .checkpoint('g2')
        .edit('small', '3')
        .edit('large', '6');
    expect(notifier.submitCheckpoint(draft)?.passed, isTrue);
    final next = container.read(plannerProvider);
    expect(next.rewards.xp, initialXp + 40);
    expect(next.gates[1].status, GateStatus.completed);
    expect(next.gates[2].status, GateStatus.active);
  });

  testWidgets(
    'PlannerScreen displays 7 tiers, annual roadmap, monthly methods, and gamification',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1000);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(theme: studioTheme(), home: const PlannerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Series horizon shows fine-grained tiers up to L7 CMO.
      expect(
        find.text(PlannerZh.tierTitle(CurriculumTier.textbook)),
        findsOneWidget,
      );
      expect(
        find.text(PlannerZh.tierTitle(CurriculumTier.juniorOlympiad)),
        findsWidgets,
      );
      expect(
        find.text(PlannerZh.tierTitle(CurriculumTier.seniorOlympiad)),
        findsOneWidget,
      );

      // Switch to Annual horizon: shows Grade 5 accelerated milestones (1-3月 整式, 4-7月 分式).
      await tester.tap(find.text(PlannerZh.horizonAnnual));
      await tester.pumpAndSettle();
      expect(find.text('整式与因式分解'), findsOneWidget);
      expect(find.text('分式与分式方程'), findsOneWidget);
      expect(find.text('1月–3月'), findsOneWidget);
      expect(find.text('4月–7月'), findsOneWidget);

      // Trigger dynamic recalibration: compresses 1-3月 -> 1-2月 and shows shift banner.
      await tester.tap(find.text(PlannerZh.recalibrate));
      await tester.pumpAndSettle();
      expect(find.text(PlannerZh.shiftBannerTitle), findsOneWidget);
      expect(find.text('1月–2月'), findsOneWidget);

      // Switch to Monthly horizon: shows tasks & study methods.
      await tester.tap(find.text(PlannerZh.horizonMonthly));
      await tester.pumpAndSettle();
      expect(find.text(PlannerZh.monthlyTitle), findsOneWidget);
      expect(find.text(PlannerZh.studyMethods), findsWidgets);

      // Complete active checkpoint gate and verify XP grows.
      final gateBtn = find.text(PlannerZh.startGate);
      await tester.ensureVisible(gateBtn);
      await tester.tap(gateBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('135 积分'), findsWidgets);
      await tester.enterText(find.byType(TextFormField).first, '3');
      await tester.enterText(find.byType(TextFormField).last, '6');
      await tester.pumpAndSettle();
      await tester.tap(find.text(QuizZh.submit));
      await tester.pumpAndSettle();
      expect(find.text(PlannerZh.passed(40)), findsOneWidget);
      await tester.tap(find.text(PlannerZh.backToMap));
      await tester.pumpAndSettle();
      expect(find.textContaining('175 积分'), findsWidgets);
    },
  );

  testWidgets('ConceptAnimationPlayer honors reduced motion stepping', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: const MediaQuery(
          data: MediaQueryData(size: Size(600, 800), disableAnimations: true),
          child: Scaffold(
            body: SingleChildScrollView(
              child: ConceptAnimationPlayer(kind: ConceptAnimationKind.vectors),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(PlannerZh.reduceMotionNote), findsOneWidget);
    expect(find.text(PlannerZh.animationStepLabel(0, 4)), findsOneWidget);

    final nextStep = find.text(PlannerZh.nextStep);
    await tester.ensureVisible(nextStep);
    await tester.pumpAndSettle();
    await tester.tap(nextStep);
    await tester.pumpAndSettle();
    expect(find.text(PlannerZh.animationStepLabel(1, 4)), findsOneWidget);
  });

  for (final width in [320, 840, 1200]) {
    testWidgets('PlannerScreen renders cleanly at ${width}px with 2x text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width.toDouble(), 900);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: studioTheme(),
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width.toDouble(), 900),
                textScaler: const TextScaler.linear(2.0),
              ),
              child: const PlannerScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(PlannerZh.headline), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
