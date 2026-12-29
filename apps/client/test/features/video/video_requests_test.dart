import 'dart:async';

import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/byok/byok_client.dart';
import 'package:duvi_client/features/byok/byok_controller.dart';
import 'package:duvi_client/features/byok/byok_models.dart';
import 'package:duvi_client/features/byok/byok_store.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/video/l10n/video_zh.dart';
import 'package:duvi_client/features/video/video_catalog.dart';
import 'package:duvi_client/features/video/video_controller.dart';
import 'package:duvi_client/features/video/video_models.dart';
import 'package:duvi_client/features/video/video_response.dart';
import 'package:duvi_client/features/video/video_screen.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _profile = ByokProfile(
  id: 'local',
  name: 'Device',
  preset: ByokPreset.workbuddy,
  protocol: ByokProtocol.openAiCompatible,
  endpointUrl: 'https://local.example.com/v1/chat/completions',
  apiKey: 'synthetic-only',
  model: 'test-model',
);

AiVideoAdaptation _response({
  String depth = 'standard',
  String summary = 'Three parts',
  List<String> titles = const ['A', 'B', 'C'],
  List<String> narrations = const ['First part', 'Second part', 'Last part'],
  List<String> hints = const ['Try again'],
}) => AiVideoAdaptation(
  recommendedDepth: depth,
  changeSummary: summary,
  sceneTitles: titles,
  sceneNarrations: narrations,
  techniques: hints,
);

class _DelayedGateway extends Fake implements StudyAiGateway {
  final requests = <VideoAdaptationRequest>[];
  final pending = <Completer<AiVideoAdaptation>>[];

  @override
  Future<AiVideoAdaptation> adaptVideoLesson({
    required ByokProfile profile,
    required VideoAdaptationRequest request,
  }) {
    requests.add(request);
    final result = Completer<AiVideoAdaptation>();
    pending.add(result);
    return result.future;
  }
}

Future<ProviderContainer> _open(_DelayedGateway gateway) async {
  final progress = await LearningProgress.open();
  final app = ProviderContainer(
    overrides: [
      progressProvider.overrideWithValue(progress),
      byokStoreProvider.overrideWithValue(
        MemoryByokConfigStore(
          const ByokWorkspaceConfig(
            profiles: [_profile],
            activeProfileId: 'local',
          ),
        ),
      ),
      byokGatewayProvider.overrideWithValue(gateway),
    ],
  );
  addTearDown(app.dispose);
  await app.read(byokProvider.notifier).settled;
  return app;
}

Future<void> _tap(
  WidgetTester tester,
  String label, {
  bool waiting = false,
}) async {
  final finder = find.text(label).last;
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  if (waiting) {
    // The spinner keeps rendering; allow the lazy phone panes to reposition.
    await tester.pump();
    await tester.pump();
    await tester.pump();
  } else {
    await tester.pumpAndSettle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  test(
    'never pair arbitrary narrations with built-in formulas or grade them',
    () {
      final original = initialVideoCatalog().first;
      final generated = validateVideoResponse(original, _response())!;
      expect(generated.canResume, isFalse);
      expect(generated.exercises, same(original.exercises));
      expect(generated.scenes.every((s) => s.formula == null), isTrue);
      for (final bad in [
        _response(depth: 'unknown'),
        _response(summary: '  '),
        _response(titles: []),
        _response(titles: ['A', 'B']),
        _response(narrations: ['ok', ' ', 'ok']),
        _response(narrations: ['ok', 'B', 'C' * 1201]),
        _response(hints: []),
        _response(hints: ['A', 'B', 'C', 'D']),
        _response(
          titles: ['A', 'B', 'C', 'D'],
          narrations: ['A', 'B', 'C', 'D'],
        ),
      ]) {
        expect(validateVideoResponse(original, bad), isNull);
      }
    },
  );

  test('model scripts and free text are session only; retry requires a new confirmation', () async {
    final gateway = _DelayedGateway();
    final app = await _open(gateway);
    final controller = app.read(videoStudioProvider.notifier);
    final initial = app.read(plannerProvider).rewards.xp;
    controller.startFeedback(VideoFeedbackKind.moreExamples);
    controller.selectFocus(VideoFocus.coordinates);
    final first = controller.requestModelLesson('private note');
    expect(gateway.requests.single.studentAnswer, contains('private note'));
    await controller.requestModelLesson('duplicate');
    expect(gateway.requests, hasLength(1));
    gateway.pending.single.complete(_response(narrations: ['short']));
    await first;
    expect(
      app.read(videoStudioProvider).adaptation,
      isA<VideoAdaptationError>(),
    );
    expect(app.read(videoStudioProvider).activeLesson.version, 1);
    expect(app.read(plannerProvider).rewards.xp, initial);
    controller.retryProbe();
    expect(gateway.requests, hasLength(1));
    expect(
      (app.read(videoStudioProvider).adaptation as VideoProbing).path.focus,
      VideoFocus.coordinates,
    );
    final second = controller.requestModelLesson('fresh note');
    expect(
      gateway.requests.last.studentAnswer,
      isNot(contains('private note')),
    );
    gateway.pending.last.complete(_response());
    await second;
    controller.selectScene(2);
    await app.read(progressProvider).flush();
    expect(
      app.read(videoStudioProvider).activeLesson.scenes.last.narration,
      'Last part',
    );
    expect(app.read(plannerProvider).rewards.xp, initial + 30);
    final raw = (await SharedPreferences.getInstance()).getString(
      'duvi.progress.v1.video',
    )!;
    for (final marker in [
      'note',
      'Last part',
      'test-model',
      'synthetic-only',
      'Three parts',
    ]) {
      expect(raw, isNot(contains(marker)));
    }
    final reopened = await _open(gateway);
    final restored = reopened.read(videoStudioProvider);
    expect(restored.activeSceneIndex, 0);
    expect(restored.activeLesson.version, 1);
    expect(gateway.requests, hasLength(2));
  });

  test('a temporary model draft never replaces a saved local path', () async {
    final gateway = _DelayedGateway();
    final app = await _open(gateway);
    final controller = app.read(videoStudioProvider.notifier);
    controller.startFeedback(VideoFeedbackKind.moreExamples);
    controller.selectFocus(VideoFocus.coordinates);
    controller.useLocalLesson();
    controller.selectScene(3);
    final local = app.read(videoStudioProvider).activeLesson;
    controller.startFeedback(VideoFeedbackKind.tooEasy);
    final request = controller.requestModelLesson('');
    gateway.pending.single.complete(_response());
    await request;
    controller.selectScene(1);
    expect(app.read(videoStudioProvider).activeLesson.canResume, isFalse);
    await app.read(progressProvider).flush();
    final restored = (await _open(gateway)).read(videoStudioProvider);
    expect(restored.activeLesson.path, local.path);
    expect(restored.activeLesson.version, local.version);
    expect(restored.activeSceneIndex, 3);
    expect(gateway.requests, hasLength(1));
  });

  test(
    'cancellation, lesson changes and profile deletion invalidate late replies',
    () async {
      final gateway = _DelayedGateway();
      final app = await _open(gateway);
      final controller = app.read(videoStudioProvider.notifier);
      final before = app.read(plannerProvider).rewards.xp;
      for (final cancel in [
        controller.cancelProbe,
        () => controller.selectLesson('polynomials'),
        () => app.read(byokProvider.notifier).deleteProfile(_profile.id),
      ]) {
        controller.startFeedback(VideoFeedbackKind.tooEasy);
        final pending = controller.requestModelLesson('');
        await Future<void>.sync(cancel);
        gateway.pending.last.complete(_response());
        await pending;
        expect(app.read(videoStudioProvider).adaptation, isA<VideoWatching>());
        expect(
          app.read(videoStudioProvider).lessons.every((l) => l.version == 1),
          isTrue,
        );
        expect(app.read(plannerProvider).rewards.xp, before);
      }
      expect(gateway.requests, hasLength(3));
    },
  );

  testWidgets(
    'stop waiting, handle an offline error and keep the selected local explanation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final gateway = _DelayedGateway();
      final app = await _open(gateway);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: app,
          child: MaterialApp(
            theme: studioTheme(),
            home: const VideoStudioScreen(initialLessonId: 'fractions'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tap(tester, VideoZh.feedbackLabel(VideoFeedbackKind.moreExamples));
      await _tap(tester, VideoZh.focusLabel(VideoFocus.roots));
      expect(gateway.requests, isEmpty);
      final note = find.byType(TextField);
      await tester.ensureVisible(note);
      await tester.enterText(note, 'private text');
      await tester.pump();
      expect(tester.testTextInput.setClientArgs!['autofill'], isNull);
      await _tap(tester, VideoZh.modelSubmit, waiting: true);
      expect(
        app.read(videoStudioProvider).adaptation,
        isA<VideoRegenerating>(),
      );
      expect(gateway.requests, hasLength(1));
      expect(find.text(VideoZh.stopNotice), findsOneWidget);
      expect(find.text(VideoZh.stopWaiting).hitTestable(), findsOneWidget);
      await _tap(tester, VideoZh.stopWaiting);
      expect(app.read(videoStudioProvider).activeLesson.version, 1);
      await _tap(tester, VideoZh.feedbackLabel(VideoFeedbackKind.moreExamples));
      expect(find.text('private text'), findsNothing);
      await _tap(tester, VideoZh.focusLabel(VideoFocus.roots));
      await _tap(tester, VideoZh.modelSubmit, waiting: true);
      gateway.pending.first.complete(_response());
      await tester.pump();
      expect(find.text(VideoZh.regenerating), findsOneWidget);
      gateway.pending.last.completeError(
        const ByokGatewayException('offline', 'sensitive detail'),
      );
      await tester.pumpAndSettle();
      expect(find.text(VideoZh.offlineError), findsOneWidget);
      expect(find.textContaining('sensitive detail'), findsNothing);
      await _tap(tester, VideoZh.probeSubmit);
      final lesson = app.read(videoStudioProvider).activeLesson;
      expect(lesson.path?.focus, VideoFocus.roots);
      expect(lesson.path?.feedback, VideoFeedbackKind.moreExamples);
      expect(lesson.scenes, hasLength(4));
      expect(gateway.requests, hasLength(2));
      await _tap(tester, VideoZh.feedbackLabel(VideoFeedbackKind.tooHard));
      await _tap(tester, VideoZh.probeSubmit);
      expect(gateway.requests, hasLength(2));

      await _tap(tester, VideoZh.feedbackLabel(VideoFeedbackKind.tooEasy));
      await _tap(tester, VideoZh.modelSubmit, waiting: true);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      final current = app.read(videoStudioProvider).activeLesson;
      gateway.pending.last.complete(_response());
      await tester.pump();
      expect(app.read(videoStudioProvider).activeLesson, same(current));
      expect(app.read(videoStudioProvider).adaptation, isA<VideoWatching>());
      expect(tester.takeException(), isNull);
    },
  );
}
