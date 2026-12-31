import 'dart:typed_data';

import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/byok/byok_client.dart';
import 'package:duvi_client/features/byok/byok_controller.dart';
import 'package:duvi_client/features/byok/byok_models.dart';
import 'package:duvi_client/features/byok/byok_store.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/paper/capture.dart';
import 'package:duvi_client/features/paper/instant_paper_controller.dart';
import 'package:duvi_client/features/paper/l10n/instant_paper_zh.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _samplePng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG header
  0x00, 0x00, 0x00, 0x0D,
]);

void main() {
  testWidgets(
    'instant paper capture generates exam analysis in one tap with zero manual typing',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1100, 900);
      addTearDown(tester.view.reset);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(theme: studioTheme(), home: const Capture()),
        ),
      );
      await tester.pumpAndSettle();

      // No manual question text fields are shown on the primary capture surface.
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text(InstantPaperZh.badge), findsOneWidget);

      await tester.tap(find.text(InstantPaperZh.sampleInstantAction));
      await tester.pumpAndSettle();

      expect(find.text(InstantPaperZh.reportTitle), findsOneWidget);
      expect(find.text(InstantPaperZh.sampleReportBadge), findsOneWidget);
      expect(find.text(InstantPaperZh.openPlan), findsOneWidget);
      expect(find.text(InstantPaperZh.openVideo), findsOneWidget);
      expect(container.read(studyProvider).paper, isNotNull);
      expect(container.read(studyProvider).repair, isTrue);
    },
  );

  testWidgets(
    'BYOK analysis requires review before retaining paper evidence and XP',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1100, 900);
      addTearDown(tester.view.reset);

      const profile = ByokProfile(
        id: 'wb-vision',
        name: 'WorkBuddy Vision',
        preset: ByokPreset.workbuddy,
        protocol: ByokProtocol.openAiCompatible,
        endpointUrl: 'https://wb.example.com/v1/chat/completions',
        apiKey: 'sk-vision-1234',
        model: 'gpt-4o',
        supportsImages: true,
      );
      final store = MemoryByokConfigStore(
        const ByokWorkspaceConfig(
          profiles: [profile],
          activeProfileId: 'wb-vision',
        ),
      );
      final gateway = _FakeVisionGateway();
      final container = ProviderContainer(
        overrides: [
          byokStoreProvider.overrideWithValue(store),
          byokGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(theme: studioTheme(), home: const Capture()),
        ),
      );
      await container.read(byokProvider.notifier).settled;
      await tester.pumpAndSettle();

      final xpBefore = container.read(plannerProvider).rewards.xp;
      container.read(instantPaperProvider.notifier).addPhotos([
        (bytes: _samplePng, time: DateTime(2026, 12, 19, 10), device: 'ios'),
      ]);
      await tester.pumpAndSettle();

      final analyzeBtn = find.text(InstantPaperZh.analyzeAction);
      await tester.ensureVisible(analyzeBtn);
      await tester.tap(analyzeBtn);
      await tester.pumpAndSettle();

      expect(gateway.calls, 1);
      expect(find.text(InstantPaperZh.byokReportBadge), findsOneWidget);
      expect(find.text('WorkBuddy 视觉直出整卷分析完成'), findsOneWidget);
      expect(container.read(studyProvider).paper, isNull);
      expect(container.read(plannerProvider).rewards.xp, xpBefore);
      final confirm = find.text(InstantPaperZh.confirm);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, InstantPaperZh.confirm),
            )
            .onPressed,
        isNull,
      );
      final keep = find.text(InstantPaperZh.keep);
      await tester.ensureVisible(keep);
      await tester.tap(keep);
      await tester.pumpAndSettle();
      expect(find.text(InstantPaperZh.openPractice), findsOneWidget);
      expect(find.text(InstantPaperZh.noRepair), findsOneWidget);
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(container.read(studyProvider).paper, isNotNull);
      expect(container.read(studyProvider).paper!.source, PaperSource.exam);
      expect(
        container.read(studyProvider).paper!.entries.single.mark,
        Mark.unknown,
      );
      expect(container.read(studyProvider).repair, isFalse);
      expect(container.read(plannerProvider).rewards.xp, xpBefore + 40);
    },
  );
}

class _FakeVisionGateway implements StudyAiGateway {
  int calls = 0;

  @override
  Future<AiPaperAnalysis> analyzePaperImages({
    required ByokProfile profile,
    required PaperVisionRequest request,
  }) async {
    calls++;
    return const AiPaperAnalysis(
      summary: 'WorkBuddy 视觉直出整卷分析完成',
      weakNodes: ['分式增根检验'],
      planAdvice: '已在 4–7 月分式模块增加验根专项训练。',
      findings: [
        AiPaperQuestionFinding(
          questionNumber: '第 3 题',
          prompt: '解分式方程 1/(x-1) = 2/(x²-1)',
          studentStep: '解得 x = 1，直接写为最终答案',
          isWrong: true,
          rootCause: '未将 x=1 代回最简公分母验根，x=1 为增根',
          correctApproach: '去分母后必须检验 x-1 ≠ 0，故原方程无解',
          knowledgeNode: '分式增根检验',
        ),
      ],
    );
  }

  @override
  Future<ByokProbeResult> testConnection(ByokProfile profile) async =>
      ByokProbeResult(latencyMs: 12, model: profile.model);

  @override
  Future<AiPlanSuggestion> generatePlanAdjustment({
    required ByokProfile profile,
    required PlanAiRequest request,
  }) async => const AiPlanSuggestion(
    summary: 'ok',
    studyMethodTip: 'ok',
    paceNote: 'ok',
  );

  @override
  Future<AiVideoAdaptation> adaptVideoLesson({
    required ByokProfile profile,
    required VideoAdaptationRequest request,
  }) async => const AiVideoAdaptation(
    recommendedDepth: 'advanced',
    changeSummary: 'ok',
    sceneTitles: ['s1'],
    sceneNarrations: ['n1'],
    techniques: ['t1'],
  );
}
