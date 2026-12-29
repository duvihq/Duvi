import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/planner/planner_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('remaining XP resets at every level boundary', () {
    for (final (xp, level, remaining) in [
      (0, 1, 150),
      (149, 1, 1),
      (150, 2, 150),
      (151, 2, 149),
      (300, 3, 150),
      (99999, 667, 51),
    ]) {
      final rewards = RewardProfile(xp: xp);
      expect(rewards.level, level);
      expect(rewards.xpToNextLevel, remaining);
      expect(rewards.levelProgress, (150 - remaining) / 150);
    }
  });

  testWidgets('home and checkpoint map update together on a level up', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 900);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});

    Future<ProviderContainer> launch() async {
      final store = await LearningProgress.open();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [progressProvider.overrideWithValue(store)],
          child: const DuviApp(),
        ),
      );
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(
        tester.element(find.byType(DuviApp)),
        listen: false,
      );
    }

    final app = await launch();
    expect(find.textContaining('120 积分 · Lv.1 · 升级还差 30 积分'), findsNWidgets(2));
    final indicator = find.bySemanticsLabel(PlannerZh.levelProgress);
    expect(tester.getSemantics(indicator).value, '80');
    final monthly = find.text(PlannerZh.horizonMonthly);
    await tester.ensureVisible(monthly);
    await tester.tap(monthly);
    await tester.pumpAndSettle();
    final secondStage = find.widgetWithText(OutlinedButton, '+50 XP');
    await tester.ensureVisible(secondStage);
    await tester.pumpAndSettle();
    await tester.tap(secondStage);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(indicator).value, '13');
    const earned = '170 积分 · Lv.2 · 升级还差 130 积分';
    expect(find.textContaining(earned), findsNWidgets(2));

    await app.read(progressProvider).flush();
    await tester.pumpWidget(const SizedBox.shrink());
    final restored = await launch();
    expect(find.textContaining(earned), findsNWidgets(2));

    final plan = restored.read(plannerProvider.notifier);
    plan.toggleMonthlyStage('m-w2');
    plan.toggleMonthlyStage('m-w2');
    plan.selectTrack(StudyTrackId.highSchoolVectors);
    await tester.pumpAndSettle();
    expect(find.textContaining(earned), findsNWidgets(2));
  });
}
