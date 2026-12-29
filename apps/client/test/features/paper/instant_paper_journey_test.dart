import 'dart:async';
import 'dart:convert';

import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/byok/byok_controller.dart';
import 'package:duvi_client/features/byok/byok_models.dart';
import 'package:duvi_client/features/byok/byok_store.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/paper/capture.dart';
import 'package:duvi_client/features/paper/instant_paper_controller.dart';
import 'package:duvi_client/features/paper/instant_paper_report.dart';
import 'package:duvi_client/features/paper/l10n/instant_paper_zh.dart';
import 'package:duvi_client/features/paper/live_paper_models.dart';
import 'package:duvi_client/features/paper/live_paper_providers.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/settings/auth_session.dart';
import 'package:duvi_client/features/video/l10n/video_zh.dart';
import 'package:duvi_client/features/video/video_controller.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/live_paper_zh.dart';
import 'package:duvi_client/l10n/paper_zh.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'live_paper_fakes.dart';

const _vision = ByokProfile(
  id: 'test-vision',
  name: 'Test vision',
  preset: ByokPreset.custom,
  protocol: ByokProtocol.openAiCompatible,
  endpointUrl: 'https://vision.example.org/v1/private-path',
  apiKey: 'synthetic-value',
  model: 'vision-v1',
  supportsImages: true,
);

Future<void> _tap(
  WidgetTester tester,
  String label, {
  int occurrence = 0,
}) async {
  final target = find.text(label).at(occurrence);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

typedef _Handler = Future<http.Response> Function(http.Request);

ProviderContainer _workspace({_Handler? gateway, LearningProgress? progress}) {
  final picker = FakePhotoPicker([
    [
      LocalPage(
        bytes: validPngBytes,
        contentType: 'image/png',
        origin: CaptureOrigin.gallery,
        capturedAt: testNow,
        device: 'test',
      ),
    ],
  ]);
  final client = MockClient(gateway ?? (_) => fail('Unexpected image upload'));
  addTearDown(client.close);
  final container = ProviderContainer(
    overrides: [
      if (progress != null) progressProvider.overrideWithValue(progress),
      quizHistoryProvider.overrideWithValue(MemoryQuizHistoryStore()),
      paperPhotoPickerProvider.overrideWithValue(picker),
      byokHttpClientProvider.overrideWithValue(client),
      byokStoreProvider.overrideWithValue(
        MemoryByokConfigStore(
          gateway == null
              ? const ByokWorkspaceConfig()
              : const ByokWorkspaceConfig(profiles: [_vision]),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<ProviderContainer> _draft(
  _Handler gateway, {
  LearningProgress? progress,
}) async {
  final container = _workspace(gateway: gateway, progress: progress);
  await container.read(byokProvider.notifier).settled;
  await container.read(studyProvider.notifier).settled;
  container.listen(instantPaperProvider, (_, _) {});
  await container
      .read(instantPaperProvider.notifier)
      .pickPhotos(ImageSource.gallery);
  return container;
}

Future<ProviderContainer> _openCapture(
  WidgetTester tester, {
  _Handler? gateway,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final container = _workspace(gateway: gateway);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const DuviApp()),
  );
  await tester.pumpAndSettle();
  final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
  router.go('/');
  await tester.pumpAndSettle();
  await _tap(tester, Zh.navCapture);
  return container;
}

http.Response _report() {
  const bisector = <String, Object?>{
    'question_number': '第 1 题',
    'prompt': '三角形中，AD 平分角 BAC。',
    'student_step': '我的原始手写步骤',
    'is_wrong': true,
    'root_cause': '误用中点',
    'correct_approach': '按两边之比分配',
    'knowledge_node': '内角平分线定理',
  };
  final body = jsonEncode({
    'summary': '识别到两道待核对题。',
    'weak_nodes': ['没有依据的节点'],
    'plan_advice': '已改变全年计划',
    'findings': [
      bisector,
      {
        ...bisector,
        'question_number': '第 2 题',
        'prompt': '向量 a = (1, 2)，求 a · a。',
        'student_step': '1 + 2 = 3',
        'knowledge_node': 'math.vectors.operations',
        'root_cause': '坐标未平方',
        'correct_approach': '1² + 2² = 5',
      },
    ],
  });
  return http.Response.bytes(
    utf8.encode(
      jsonEncode({
        'choices': [
          {
            'message': {'content': body},
          },
        ],
      }),
    ),
    200,
  );
}

void main() {
  testWidgets('sample links its actual lesson, practice and daily plan', (
    tester,
  ) async {
    final container = await _openCapture(tester);
    final before = container.read(plannerProvider).rewards.xp;
    await _tap(tester, InstantPaperZh.sampleInstantAction);
    expect(find.text(InstantPaperZh.openVideo), findsOneWidget);
    expect(find.text(InstantPaperZh.openPractice), findsOneWidget);
    expect(container.read(plannerProvider).rewards.xp, before + 20);
    await _tap(tester, InstantPaperZh.openPlan);
    expect(find.text(Zh.today), findsOneWidget);
    expect(container.read(studyProvider).plan.first.task, StudyTask.repair);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, InstantPaperZh.openVideo);
    expect(container.read(videoStudioProvider).activeLessonId, 'bisector');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, InstantPaperZh.openPractice);
    expect(find.text(VideoZh.exercisesTitle).hitTestable(), findsOneWidget);
    await _tap(tester, '9/4');
    await _tap(tester, VideoZh.checkAnswer);
    expect(find.text(VideoZh.correct), findsOneWidget);
    expect(container.read(plannerProvider).rewards.xp, before + 40);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, InstantPaperZh.reanalyzeNew);
    expect(container.read(studyProvider).paper, isNull);
    await _tap(tester, InstantPaperZh.sampleInstantAction);
    expect(container.read(plannerProvider).rewards.xp, before + 40);
    await _tap(tester, Zh.navPlan);
  });

  testWidgets(
    'photo review excludes a false positive and keeps only vector practice',
    (tester) async {
      var calls = 0;
      final container = await _openCapture(
        tester,
        gateway: (request) async {
          calls++;
          expect(request.url.origin, 'https://vision.example.org');
          return _report();
        },
      );
      await _tap(tester, PaperZh.album);
      expect(calls, 0);
      expect(find.textContaining('https://vision.example.org'), findsOneWidget);
      expect(find.textContaining('private-path'), findsNothing);
      expect(find.textContaining('synthetic-value'), findsNothing);
      await _tap(tester, InstantPaperZh.analyzeAction);
      expect(calls, 1);
      expect(find.text('没有依据的节点'), findsNothing);
      expect(find.text('已改变全年计划'), findsNothing);
      expect(find.text(InstantPaperZh.openVideo), findsNothing);
      expect(container.read(studyProvider).paper, isNull);
      await _tap(tester, InstantPaperZh.original);
      expect(find.byTooltip(PaperZh.remove), findsNothing);
      await _tap(tester, InstantPaperZh.original);
      await _tap(tester, InstantPaperZh.exclude);
      await _tap(tester, InstantPaperZh.keep, occurrence: 1);
      expect(find.text(InstantPaperZh.openVideo), findsOneWidget);
      expect(find.text(InstantPaperZh.noRepair), findsOneWidget);
      await _tap(tester, InstantPaperZh.confirm);
      expect(find.text('我的原始手写步骤'), findsNothing);
      expect(find.text(InstantPaperZh.original), findsNothing);
      final day = container.read(studyProvider);
      expect(day.repair, isFalse);
      expect(day.paper!.entries.single.step, '1 + 2 = 3');
      expect(day.paper!.entries.single.mark, Mark.unknown);
      final progress = container.read(progressProvider);
      expect(jsonEncode(progress.read('planner')), isNot(contains('原始手写')));
      await _tap(tester, InstantPaperZh.openPractice);
      expect(container.read(videoStudioProvider).activeLessonId, 'vectors');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final router = GoRouter.of(tester.element(find.byType(Capture)));
      router.go('/desk');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(Zh.result),
        380,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await _tap(tester, Zh.result);
      expect(find.text(LivePaperZh.manualBadge), findsNothing);
      expect(find.text(InstantPaperZh.byokReportBadge), findsOneWidget);
      expect(find.textContaining('BYOK'), findsOneWidget);
      expect(find.text(InstantPaperZh.original), findsNothing);
      expect(find.text('我的原始手写步骤'), findsNothing);
      expect(find.textContaining('private-path'), findsNothing);
      expect(find.textContaining('synthetic-value'), findsNothing);
      expect(find.text(InstantPaperZh.openPractice), findsOneWidget);
      await _tap(tester, InstantPaperZh.openPractice);
      expect(container.read(videoStudioProvider).activeLessonId, 'vectors');
      expect(calls, 1);
      final xp = container.read(plannerProvider).rewards.xp;
      router.go('/capture');
      await tester.pumpAndSettle();
      expect(container.read(plannerProvider).rewards.xp, xp);
      await tester.tap(find.byTooltip(Zh.settings));
      await tester.pumpAndSettle();
      await _tap(tester, Zh.reset);
      expect(find.text(InstantPaperZh.reportTitle), findsNothing);
      expect(find.text('我的原始手写步骤'), findsNothing);
      expect(container.read(studyProvider).paper, isNull);
      await _tap(tester, Zh.navPlan);
    },
  );

  testWidgets('restart from a reopened report clears the accepted session', (
    tester,
  ) async {
    final container = await _openCapture(
      tester,
      gateway: (_) async => _report(),
    );
    await _tap(tester, PaperZh.album);
    await _tap(tester, InstantPaperZh.analyzeAction);
    await _tap(tester, InstantPaperZh.keep);
    await _tap(tester, InstantPaperZh.exclude, occurrence: 1);
    await _tap(tester, InstantPaperZh.confirm);
    final router = GoRouter.of(tester.element(find.byType(Capture)));
    router.go('/diagnosis');
    await tester.pumpAndSettle();
    await _tap(tester, InstantPaperZh.reanalyzeNew);
    expect(container.read(studyProvider).paper, isNull);
    expect(find.text(InstantPaperZh.sampleInstantAction), findsOneWidget);
    expect(find.text(InstantPaperZh.byokReportBadge), findsNothing);
    await _tap(tester, Zh.navPlan);
  });

  testWidgets('closing capture drops a pending upload and any late result', (
    tester,
  ) async {
    final reply = Completer<http.Response>();
    final container = await _openCapture(tester, gateway: (_) => reply.future);
    await _tap(tester, PaperZh.album);
    final send = find.text(InstantPaperZh.analyzeAction);
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    expect(send.hitTestable(), findsOneWidget);
    await tester.tap(send);
    await tester.pump();
    expect(find.text(InstantPaperZh.cancel), findsOneWidget);
    await tester.tap(find.text(Zh.navPlan).first);
    await tester.pumpAndSettle();
    expect(container.read(instantPaperProvider.exists), isFalse);
    reply.complete(_report());
    await tester.pumpAndSettle();
    await _tap(tester, Zh.navCapture);
    expect(find.text(InstantPaperZh.sampleInstantAction), findsOneWidget);
    expect(container.read(studyProvider).paper, isNull);
    await _tap(tester, Zh.navPlan);
  });

  test(
    'only the latest deliberate review commits and XP survives restart alone',
    () async {
      final progress = LearningProgress();
      final first = await _draft((_) async => _report(), progress: progress);
      final initial = first.read(plannerProvider).rewards.xp;

      Future<void> submit(ProviderContainer container) async {
        final controller = container.read(instantPaperProvider.notifier);
        InstantPaperReport review() => (container.read(
          instantPaperProvider,
        ) as InstantPaperReviewing).report;
        await controller.analyzeCurrentPhotos();
        final firstItem = review().findings.first;
        final secondItem = review().findings.last;
        controller.review(firstItem, PaperReviewDecision.keep);
        controller.confirm(review());
        expect(container.read(studyProvider).paper, isNull);
        controller.review(secondItem, PaperReviewDecision.keep);
        final superseded = review();
        controller.review(secondItem, PaperReviewDecision.exclude);
        controller.confirm(superseded);
        expect(container.read(studyProvider).paper, isNull);
        final finalReport = review();
        controller.confirm(finalReport);
        final accepted = container.read(studyProvider).paper!;
        controller.confirm(finalReport);
        expect(container.read(studyProvider).paper, same(accepted));
        expect(accepted.entries.single.mark, Mark.unknown);
        expect(container.read(studyProvider).repair, isTrue);
        expect(container.read(plannerProvider).rewards.xp, initial + 40);
      }

      await submit(first);
      final saved = jsonEncode(progress.read('planner'));
      expect(saved, contains('paper/first'));
      expect(saved, isNot(contains('我的原始手写步骤')));
      expect(saved, isNot(contains('synthetic-value')));
      final restarted = await _draft(
        (_) async => _report(),
        progress: progress,
      );
      expect(restarted.read(studyProvider).paper, isNull);
      expect(restarted.read(studyProvider).repair, isFalse);
      await submit(restarted);
    },
  );

  test('stop waiting preserves photos without letting a late failure overwrite a retry', () async {
    var calls = 0;
    final sent = Completer<void>();
    final previous = Completer<http.Response>();
    final container = await _draft((_) async {
      calls++;
      if (calls == 1) {
        sent.complete();
        return previous.future;
      }
      return _report();
    });
    final controller = container.read(instantPaperProvider.notifier);
    final pending = controller.analyzeCurrentPhotos();
    await sent.future;
    controller.cancelAnalysis();
    expect(
      (container.read(instantPaperProvider) as InstantPaperIdle).pages,
      hasLength(1),
    );
    await controller.analyzeCurrentPhotos();
    final retry = container.read(instantPaperProvider);
    expect(retry, isA<InstantPaperReviewing>());
    previous.complete(http.Response('', 429));
    await pending;
    expect(container.read(instantPaperProvider), same(retry));
    expect(calls, 2);
    expect(container.read(studyProvider).paper, isNull);
  });

  test(
    'a changed destination invalidates in-flight or stale send actions',
    () async {
      final pending = Completer<http.Response>();
      var sends = 0;
      final container = await _draft((_) {
        sends++;
        return pending.future;
      });
      final controller = container.read(instantPaperProvider.notifier);
      final done = controller.analyzeCurrentPhotos(destination: _vision);
      await container
          .read(byokProvider.notifier)
          .saveProfile(
            _vision.copyWith(endpointUrl: 'https://different.example.org/v1'),
          );
      pending.complete(_report());
      await done;
      expect(container.read(instantPaperProvider), isA<InstantPaperError>());
      await controller.analyzeCurrentPhotos(destination: _vision);
      final error = container.read(instantPaperProvider) as InstantPaperError;
      expect(error.message, InstantPaperZh.modelChanged);
      expect(error.pages, hasLength(1));
      expect(sends, 1);
      expect(container.read(studyProvider).paper, isNull);
      controller.reset();
      expect(
        (container.read(instantPaperProvider) as InstantPaperIdle).pages,
        isEmpty,
      );
    },
  );

  test('account changes clear both drafts and accepted results', () async {
    final container = await _draft((_) async => _report());
    final auth = container.read(authSessionProvider.notifier);
    final controller = container.read(instantPaperProvider.notifier);
    auth.signIn('synthetic-session');
    expect(
      (container.read(instantPaperProvider) as InstantPaperIdle).pages,
      isEmpty,
    );
    controller.analyzeSampleInstant();
    expect(container.read(studyProvider).paper, isNotNull);
    auth.signOut();
    expect(container.read(studyProvider).paper, isNull);
    expect(container.read(instantPaperProvider), isA<InstantPaperIdle>());
  });

  for (final (size, scale, direction) in [
    (const Size(320, 800), 2.0, TextDirection.rtl),
    (const Size(840, 900), 1.0, TextDirection.ltr),
  ]) {
    testWidgets('review actions fit at $size, $scale and $direction', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final container = _workspace(gateway: (_) async => _report());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: studioTheme(),
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: Directionality(
                textDirection: direction,
                child: const Capture(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tap(tester, PaperZh.album);
      await _tap(tester, InstantPaperZh.analyzeAction);
      await _tap(tester, InstantPaperZh.keep);
      await _tap(tester, InstantPaperZh.exclude, occurrence: 1);
      expect(find.text(InstantPaperZh.willRepair), findsOneWidget);
      await _tap(tester, InstantPaperZh.confirm);
      expect(container.read(studyProvider).repair, isTrue);
      expect(find.text(InstantPaperZh.openPractice), findsOneWidget);
      await _tap(tester, InstantPaperZh.reanalyzeNew);
      expect(container.read(studyProvider).paper, isNull);
      expect(tester.takeException(), isNull);
    });
  }
}
