import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/planner/planner_catalog.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/planner/planner_models.dart';
import 'package:duvi_client/features/planner/planner_screen.dart';
import 'package:duvi_client/features/planner/planner_views.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

int _span(AnnualMilestone m) => m.endMonth - m.startMonth + 1;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final track in StudyTrackId.values) {
    final initial = defaultAnnualMilestones(track);

    test('$track uses a saved month once and protects later weak units', () {
      final result = recalibrateAnnualMilestones(initial);
      expect(result.milestones.map(_span), [
        _span(initial.first) - 1,
        _span(initial[1]) + 1,
        _span(initial[2]),
        _span(initial.last),
      ]);
      expect(result.reinforcedTitles, [initial[1].title]);
      expect(result.milestones.last.endMonth, 12);
    });

    test(
      '$track leaves a full calendar unchanged when all units need time',
      () {
        final source = [for (final item in initial) item.copyWith(mastery: 64)];
        final result = recalibrateAnnualMilestones(source);
        expect(result.milestones.map(_span), initial.map(_span));
        expect(result.reinforcedTitles, isEmpty);
        expect(result.acceleratedTitles, isEmpty);
      },
    );

    test('$track can spend time freed by a later mastered unit', () {
      final source = [
        initial[0].copyWith(mastery: 64),
        initial[1].copyWith(mastery: 65),
        initial[2].copyWith(mastery: 84),
        initial[3].copyWith(mastery: 85),
      ];
      final result = recalibrateAnnualMilestones(source);
      expect(result.milestones.map(_span), [
        _span(source.first) + 1,
        _span(source[1]),
        _span(source[2]),
        _span(source.last) - 1,
      ]);
      expect(result.reinforcedTitles, [source.first.title]);
      expect(result.acceleratedTitles, [(source.last.title, 1)]);
      expect(result.milestones.last.endMonth, 12);
    });
  }

  test('never steal time at the thresholds or move past December', () {
    const values = [0, 64, 65, 84, 85, 100];
    for (final track in StudyTrackId.values) {
      final baseline = defaultAnnualMilestones(track);
      for (var n = 0; n < 1296; n++) {
        var code = n;
        final source = baseline.map((m) {
          final score = values[code % values.length];
          code ~/= values.length;
          return m.copyWith(mastery: score);
        }).toList();
        final result = recalibrateAnnualMilestones(source);
        var next = 1;
        var available = source.where((m) => m.mastery >= 85).length;
        final weak = <String>[];
        final gains = <String>[];
        for (final (i, item) in result.milestones.indexed) {
          final original = source[i];
          var months = _span(original);
          if (original.mastery >= 85) months--;
          if (original.mastery < 65) {
            if (available == 0) {
              weak.add(original.title);
            } else {
              gains.add(original.title);
              months++;
              available--;
            }
          }
          if (item.id != original.id ||
              item.mastery != original.mastery ||
              item.startMonth != next ||
              item.endMonth > 12 ||
              item.endMonth != next + months - 1) {
            fail('$track, ratings ${source.map((m) => m.mastery)}, index $i');
          }
          next = item.endMonth + 1;
        }
        expect(result.milestones, hasLength(source.length));
        expect(result.unchangedWeakTitles, weak);
        expect(result.reinforcedTitles, gains);
        expect(next + available, 13);
      }
    }
  });

  test('respect late starts, minimum lengths and the five-month cap', () {
    final initial = defaultAnnualMilestones(StudyTrackId.highSchoolVectors);
    final first = initial[0].copyWith(startMonth: 4, endMonth: 4, mastery: 100);
    final second = initial[1].copyWith(startMonth: 5, endMonth: 9, mastery: 0);
    final last = initial.last.copyWith(
      startMonth: 10,
      endMonth: 11,
      mastery: 0,
    );
    final result = recalibrateAnnualMilestones([first, second, last]);
    expect(result.milestones.first.startMonth, 4);
    expect(result.milestones.map(_span), [1, 5, 3]);
    expect(result.acceleratedTitles, isEmpty);
    expect(result.unchangedWeakTitles, [second.title]);
    expect(result.reinforcedTitles, [last.title]);
    expect(() => result.milestones.clear(), throwsUnsupportedError);
    expect(recalibrateAnnualMilestones([]).milestones, isEmpty);
    for (final source in [
      [first, last],
      [first, first],
      [first.copyWith(startMonth: 0)],
      [last.copyWith(endMonth: 13)],
      [last.copyWith(endMonth: 7)],
      [last.copyWith(mastery: -1)],
      [last.copyWith(mastery: 101)],
    ]) {
      expect(() => recalibrateAnnualMilestones(source), throwsArgumentError);
    }
  });

  test(
    'recalculate from the baseline and restore saved ratings and dates',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await LearningProgress.open();
      final app = ProviderContainer(
        overrides: [progressProvider.overrideWithValue(store)],
      );
      addTearDown(app.dispose);
      final planner = app.read(plannerProvider.notifier);
      await planner.recalibratePlan();
      final first = app.read(plannerProvider);
      await planner.recalibratePlan();
      final second = app.read(plannerProvider);
      expect(second.rewards.xp, first.rewards.xp);
      expect(second.milestones.map(_span), [2, 5, 3, 2]);
      planner.updateMilestoneMastery('poly', 45);
      expect(app.read(plannerProvider).aiState, isA<PlanAiIdle>());
      await planner.recalibratePlan();
      await store.flush();
      final reopened = ProviderContainer(
        overrides: [
          progressProvider.overrideWithValue(await LearningProgress.open()),
        ],
      );
      addTearDown(reopened.dispose);
      final state = reopened.read(plannerProvider);
      expect(state.milestones.map(_span), [3, 4, 3, 2]);
      expect(state.milestones.first.mastery, 45);
      expect(state.rewards.xp, first.rewards.xp);
      expect(state.aiState, isA<PlanAiIdle>());
    },
  );

  testWidgets(
    'annual view exposes each no-extension decision on narrow screens',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 820);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final app = ProviderContainer();
      addTearDown(app.dispose);
      final plan = app.read(plannerProvider.notifier);
      plan.selectHorizon(PlanHorizon.annual);
      for (final item in app.read(plannerProvider).milestones) {
        plan.updateMilestoneMastery(item.id, 45);
      }
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: app,
          child: MaterialApp(
            theme: studioTheme(),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(320, 820),
                textScaler: TextScaler.linear(2),
              ),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: PlannerScreen(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final recalculate = find.text(PlannerZh.recalibrate);
      await tester.ensureVisible(recalculate);
      await tester.pumpAndSettle();
      await tester.tap(recalculate);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AnnualRoadmapSection),
          matching: find.byType(Slider),
        ),
        findsNWidgets(4),
      );
      for (final m in app.read(plannerProvider).milestones) {
        expect(
          find.textContaining(PlannerZh.paceShiftUnchanged(m.title)),
          findsOneWidget,
        );
      }
      expect(find.text(PlannerZh.sendAdvice), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
