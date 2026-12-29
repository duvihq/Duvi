import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/planner/planner_models.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/ui/progress_notice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Preferences extends Fake implements SharedPreferences {
  bool available = false;
  final saved = <String, String>{};
  @override
  Object? get(String key) => saved[key];
  @override
  Future<bool> setString(String key, String value) async {
    if (!available) return false;
    saved[key] = value;
    return true;
  }
}

Future<ProviderContainer> _launch(
  WidgetTester tester,
  LearningProgress progress,
) async {
  final scope = ProviderContainer(
    overrides: [
      progressProvider.overrideWithValue(progress),
      quizHistoryProvider.overrideWithValue(MemoryQuizHistoryStore()),
    ],
  );
  addTearDown(scope.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: scope, child: const DuviApp()),
  );
  await tester.pumpAndSettle();
  return scope;
}

Future<void> _tap(WidgetTester tester, String title) async {
  final target = find.text(title).first;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  testWidgets(
    'a landscape phone with large text keeps study and retry reachable',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 355);
      addTearDown(tester.view.reset);
      final disk = _Preferences();
      final progress = LearningProgress(disk);
      progress.save('study', {'budget': 30});
      await progress.flush();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [progressProvider.overrideWithValue(progress)],
          child: MaterialApp(
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: const ProgressNotice(
                  child: SizedBox.expand(key: Key('study')),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const Key('study'))).height,
        greaterThan(170),
      );
      disk.available = true;
      await _tap(tester, '重试保存进度');
      expect(find.text('重试保存进度'), findsNothing);
      expect(disk.saved, isNotEmpty);
    },
  );

  testWidgets(
    'unreadable startup storage stays session-only across navigation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 710);
      addTearDown(tester.view.reset);
      var opens = 0;
      final progress = await LearningProgress.open(
        load: () async {
          opens++;
          throw StateError('synthetic private error');
        },
      );
      final app = await _launch(tester, progress);
      final notice = find.textContaining('未能读取本机进度');
      expect(notice, findsOneWidget);
      expect(find.textContaining('synthetic private error'), findsNothing);
      expect(find.text('重试保存进度'), findsNothing);
      await _tap(tester, PlannerZh.horizonMonthly);
      expect(app.read(plannerProvider).horizon, PlanHorizon.monthly);
      expect(notice, findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('未能读取本机进度')), findsOneWidget);
      expect(opens, 1);
    },
  );

  testWidgets(
    'a refused plan write can be retried without losing the current view',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final disk = _Preferences()..available = true;
      final app = await _launch(tester, LearningProgress(disk));
      final before = Map.of(disk.saved);
      expect(find.text('重试保存进度'), findsNothing);
      disk.available = false;
      await _tap(tester, PlannerZh.horizonMonthly);
      expect(app.read(plannerProvider).horizon, PlanHorizon.monthly);
      expect(find.text('重试保存进度'), findsOneWidget);
      final warning = find.bySemanticsLabel(RegExp('部分学习进度尚未保存到本机'));
      expect(warning, findsOneWidget);
      expect(tester.getSemantics(warning), isSemantics(isLiveRegion: true));
      expect(
        tester.getSemantics(find.bySemanticsLabel('重试保存进度')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await _tap(tester, '重试保存进度');
      expect(find.text('重试保存进度'), findsOneWidget);
      expect(disk.saved, before);
      await _tap(tester, PlannerZh.horizonAnnual);
      disk.available = true;
      await _tap(tester, '重试保存进度');
      expect(find.text('重试保存进度'), findsNothing);
      expect(find.bySemanticsLabel('重试保存进度'), findsNothing);
      expect(find.bySemanticsLabel(PlannerZh.horizonAnnual), findsOneWidget);
      expect(app.read(plannerProvider).horizon, PlanHorizon.annual);
      const key = 'duvi.progress.v1.planner';
      expect(disk.saved[key], isNot(before[key]));
      expect(Map.of(disk.saved)..remove(key), Map.of(before)..remove(key));
      await tester.pumpWidget(const SizedBox.shrink());
      final reopened = await _launch(tester, LearningProgress(disk));
      expect(reopened.read(plannerProvider).horizon, PlanHorizon.annual);
    },
  );
}
