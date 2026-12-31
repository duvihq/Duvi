import 'package:duvi_client/features/byok/byok_client.dart';
import 'package:duvi_client/features/byok/byok_controller.dart';
import 'package:duvi_client/features/byok/byok_models.dart';
import 'package:duvi_client/features/byok/byok_store.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/video/l10n/video_zh.dart';
import 'package:duvi_client/features/video/video_controller.dart';
import 'package:duvi_client/features/video/video_models.dart';
import 'package:duvi_client/features/video/video_screen.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'phone review opens with the missed exercise before the catalog',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.reset);
      final app = ProviderContainer();
      addTearDown(app.dispose);
      final controller = app.read(videoStudioProvider.notifier);
      final missed = app.read(videoStudioProvider).activeLesson.exercises.last;
      controller.selectExerciseChoice(missed.id, 1);
      controller.submitExercise(missed);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: app,
          child: MaterialApp(
            theme: studioTheme(),
            home: const VideoStudioScreen(
              initialLessonId: 'vectors',
              review: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(VideoZh.exercisesTitle).hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(find.text(VideoZh.incorrect)).dy, lessThan(720));
      await tester.ensureVisible(find.text(VideoZh.retry));
      await tester.pumpAndSettle();
      await tester.tap(find.text(VideoZh.retry));
      await tester.pumpAndSettle();
      expect(app.read(videoStudioProvider).retrying, contains(missed.id));
    },
  );

  testWidgets(
    'an original local vectors lesson adapts from foundation to advanced',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1100);
      addTearDown(tester.view.reset);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: studioTheme(),
            home: const VideoStudioScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Duvi 原创 · 本机基础讲稿'), findsOneWidget);
      expect(find.textContaining('一数'), findsNothing);
      expect(
        find.text(VideoZh.versionBadge(1, VideoDepth.foundation)),
        findsOneWidget,
      );

      // Student clicks "Too easy", selects the default focus, and submits answer.
      final tooEasy = find.text(
        VideoZh.feedbackLabel(VideoFeedbackKind.tooEasy),
      );
      await tester.ensureVisible(tooEasy);
      await tester.pumpAndSettle();
      await tester.tap(tooEasy);
      await tester.pumpAndSettle();

      expect(find.text(VideoZh.probeTitle), findsOneWidget);
      final submitProbe = find.text(VideoZh.probeSubmit);
      await tester.ensureVisible(submitProbe);
      await tester.pumpAndSettle();
      await tester.tap(submitProbe);
      await tester.pumpAndSettle();

      // Video regenerates in place to v2 Advanced with polarization identity content.
      expect(find.text(VideoZh.adaptedBannerTitle), findsOneWidget);
      expect(
        find.text(VideoZh.versionBadge(2, VideoDepth.advanced)),
        findsWidgets,
      );
      expect(find.textContaining('极化恒等式'), findsWidgets);
    },
  );

  testWidgets(
    'video studio uses BYOK gateway when configured and grades chapter exercises',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1100);
      addTearDown(tester.view.reset);

      const profile = ByokProfile(
        id: 'wb-1',
        name: 'WorkBuddy',
        preset: ByokPreset.workbuddy,
        protocol: ByokProtocol.openAiCompatible,
        endpointUrl: 'https://wb.example.com/v1/chat/completions',
        apiKey: 'sk-test-1234',
        model: 'gpt-4o',
      );
      final store = MemoryByokConfigStore(
        const ByokWorkspaceConfig(profiles: [profile], activeProfileId: 'wb-1'),
      );
      final gateway = _FakeVideoGateway();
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
          child: MaterialApp(
            theme: studioTheme(),
            home: const VideoStudioScreen(),
          ),
        ),
      );
      await container.read(byokProvider.notifier).settled;
      await tester.pumpAndSettle();

      final xpBefore = container.read(plannerProvider).rewards.xp;

      final tooEasy = find.text(
        VideoZh.feedbackLabel(VideoFeedbackKind.tooEasy),
      );
      await tester.ensureVisible(tooEasy);
      await tester.pumpAndSettle();
      await tester.tap(tooEasy);
      await tester.pumpAndSettle();

      final submitProbe = find.text(VideoZh.modelSubmit);
      await tester.ensureVisible(submitProbe);
      await tester.pumpAndSettle();
      await tester.tap(submitProbe);
      await tester.pumpAndSettle();

      expect(gateway.calls, 1);
      expect(find.text(VideoZh.byokBadge), findsOneWidget);
      expect(find.textContaining('BYOK 定制极化恒等式'), findsWidgets);

      // Solve chapter exercise in side pane and verify XP award.
      final firstChoice = find.text('3').first;
      await tester.ensureVisible(firstChoice);
      await tester.pumpAndSettle();
      await tester.tap(firstChoice);
      await tester.pumpAndSettle();

      final checkBtn = find.text(VideoZh.checkAnswer).first;
      await tester.ensureVisible(checkBtn);
      await tester.pumpAndSettle();
      await tester.tap(checkBtn);
      await tester.pumpAndSettle();

      expect(find.text(VideoZh.correct), findsOneWidget);
      expect(container.read(plannerProvider).rewards.xp, xpBefore + 50);
    },
  );
}

class _FakeVideoGateway implements StudyAiGateway {
  int calls = 0;

  @override
  Future<AiVideoAdaptation> adaptVideoLesson({
    required ByokProfile profile,
    required VideoAdaptationRequest request,
  }) async {
    calls++;
    return const AiVideoAdaptation(
      recommendedDepth: 'olympiad',
      changeSummary: 'BYOK 定制极化恒等式与高联向量专题已生成。',
      sceneTitles: ['01 · BYOK 极化恒等式'],
      sceneNarrations: ['使用中点转化处理动点数量积。'],
      techniques: ['BYOK 技巧：中点优先转化'],
    );
  }

  @override
  Future<ByokProbeResult> testConnection(ByokProfile profile) async =>
      ByokProbeResult(latencyMs: 10, model: profile.model);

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
  Future<AiPaperAnalysis> analyzePaperImages({
    required ByokProfile profile,
    required PaperVisionRequest request,
  }) async => const AiPaperAnalysis(
    summary: 'ok',
    weakNodes: [],
    planAdvice: 'ok',
    findings: [],
  );
}
