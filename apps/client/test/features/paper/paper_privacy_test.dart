import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/paper/l10n/instant_paper_zh.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/live_paper_zh.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _entries = [Entry('私有测试题目', '私有测试答案', Mark.unknown)];

Future<(ProviderContainer, GoRouter)> _launch(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      quizHistoryProvider.overrideWithValue(MemoryQuizHistoryStore()),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const DuviApp()),
  );
  await tester.pumpAndSettle();
  final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
  router.go('/');
  await tester.pumpAndSettle();
  return (container, router);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  testWidgets(
    'the plan settings distinguish manual entry, BYOK and school transfers',
    (tester) async {
      await _launch(tester);
      await tester.tap(find.byTooltip(Zh.settings));
      await tester.pumpAndSettle();
      expect(find.text(Zh.info), findsOneWidget);
      expect(Zh.info, contains('手动录入'));
      expect(Zh.info, contains('BYOK'));
      expect(Zh.info, contains('学校服务'));
      expect(Zh.info, contains('成长记录'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'missing authenticated results never fall back to a local report',
    (tester) async {
      final (container, router) = await _launch(tester);
      container
          .read(studyProvider.notifier)
          .record(
            Paper(PaperSource.exam, _entries, remotePaperId: 'stale-paper'),
          );
      router.go('/diagnosis');
      await tester.pumpAndSettle();
      expect(find.text('当前会话无法查看这份试卷。'), findsOneWidget);
      expect(find.text(LivePaperZh.manualBadge), findsNothing);
      expect(find.textContaining('私有测试'), findsNothing);
      expect(find.text(InstantPaperZh.byokReportBadge), findsNothing);
      router.go('/');
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'a provider report without its matching session shows no private detail',
    (tester) async {
      final (container, router) = await _launch(tester);
      final paper = Paper.byok(
        PaperSource.homework,
        _entries,
        needsRepair: false,
      );
      expect(paper.origin, PaperOrigin.byok);
      expect(paper.remotePaperId, isNull);
      expect(paper.isSample, isFalse);
      container.read(studyProvider.notifier).record(paper);
      router.go('/diagnosis');
      await tester.pumpAndSettle();
      expect(find.text(InstantPaperZh.unavailable), findsOneWidget);
      expect(find.textContaining('私有测试'), findsNothing);
      expect(find.text(LivePaperZh.manualBadge), findsNothing);
      expect(find.text(InstantPaperZh.openPractice), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, Zh.navCapture));
      await tester.pumpAndSettle();
      expect(find.text(InstantPaperZh.sampleInstantAction), findsOneWidget);
      router.go('/');
      await tester.pumpAndSettle();
    },
  );

  testWidgets('local and sample results keep distinct provenance', (
    tester,
  ) async {
    final (container, router) = await _launch(tester);
    final study = container.read(studyProvider.notifier);
    study.record(Paper(PaperSource.homework, _entries));
    router.go('/diagnosis');
    await tester.pumpAndSettle();
    expect(find.text(LivePaperZh.manualBadge), findsOneWidget);
    expect(find.text(Zh.school), findsOneWidget);
    study.record(Paper(PaperSource.exam, _entries, isSample: true));
    await tester.pumpAndSettle();
    expect(find.text(LivePaperZh.sampleBadge), findsOneWidget);
    expect(find.text(LivePaperZh.manualBadge), findsNothing);
    expect(find.text(InstantPaperZh.byokReportBadge), findsNothing);
    router.go('/');
    await tester.pumpAndSettle();
  });
}
