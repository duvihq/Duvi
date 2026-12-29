import 'dart:async';

import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/paper/l10n/live_diagnosis_zh.dart';
import 'package:duvi_client/features/paper/live_diagnosis_models.dart';
import 'package:duvi_client/features/paper/live_paper_controller.dart';
import 'package:duvi_client/features/paper/live_paper_models.dart';
import 'package:duvi_client/features/paper/live_paper_ports.dart';
import 'package:duvi_client/features/paper/live_paper_workflow.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/settings/auth_session.dart';
import 'package:duvi_client/features/video/l10n/video_zh.dart';
import 'package:duvi_client/features/video/video_controller.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/live_paper_zh.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_paper_fakes.dart';

const _vector = '已知平面向量 a=(1,2)，求 a·a。';
const _bisector = r'三角形 ABC 中 AD 平分 \angle BAC，求 BD:DC。';
const _unknown = '已知 x+3=8，求 x。';
const _work = '我的手写步骤';
const _unavailable = AttemptDiagnosis(
  traceId: 'unavailable',
  available: false,
  causes: [],
  depth: ExplanationDepth.conceptRepair,
  depthReason: 'No diagnosis.',
);

AttemptDiagnosis _diagnosis(String node) => AttemptDiagnosis(
  traceId: 'trace',
  available: true,
  causes: [
    DiagnosisCause(
      cause: DiagnosisErrorCause.computationSlip,
      confidence: 0.9,
      evidence: _work,
      nodeIds: [node],
    ),
  ],
  depth: ExplanationDepth.modelApplication,
  depthReason: 'Revisit the matched topic.',
);

final class _DeferredDiagnosis implements AttemptDiagnosisPort {
  final retry = Completer<AttemptDiagnosis>();
  int calls = 0;

  @override
  Future<AttemptDiagnosis> diagnoseAttempt({
    required String paperId,
    required String candidateId,
    required String questionLatex,
    required String studentStepLatex,
    required Mark teacherMark,
    required List<String> nodeIds,
  }) async {
    calls++;
    return calls == 1 ? _unavailable : retry.future;
  }
}

Future<ProviderContainer> _workspace(AttemptDiagnosisPort diagnosis) async {
  final account = FakeIdentityAccount(consentCurrent: true);
  final papers = FakePaperCapturePort(degradedRecognition: true);
  final picker = FakePhotoPicker([
    for (var i = 0; i < 2; i++)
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
  final container = ProviderContainer(
    overrides: [
      runtimeEndpointsProvider.overrideWithValue(testEndpoints),
      identityAccountFactoryProvider.overrideWithValue((_) => account),
      paperPhotoPickerProvider.overrideWithValue(picker),
      paperCapturePortFactoryProvider.overrideWithValue((_) => papers),
      attemptDiagnosisPortFactoryProvider.overrideWithValue((_) => diagnosis),
      paperClockProvider.overrideWithValue(() => testNow),
      quizHistoryProvider.overrideWithValue(MemoryQuizHistoryStore()),
    ],
  );
  addTearDown(container.dispose);
  container.read(authSessionProvider.notifier).signIn('session');
  final ready = Completer<void>();
  container.listen(livePaperProvider, (_, next) {
    if (next is LiveComposing && !ready.isCompleted) ready.complete();
  });
  await ready.future;
  await container.read(studyProvider.notifier).settled;
  await _capture(container.read(livePaperProvider.notifier));
  return container;
}

Future<void> _capture(LivePaperController controller) async {
  await controller.pickPages(CaptureOrigin.gallery);
  await controller.uploadAndRecognize();
}

Future<void> _add(
  LivePaperController controller,
  String question, {
  String number = '1',
  String step = _work,
  Mark mark = Mark.wrong,
}) async {
  expect(
    await controller.addCandidate(
      questionNumber: number,
      pageNumber: 1,
      printedText: question,
      formulaLatex: '',
      studentHandwritingLatex: step,
      teacherMark: mark,
    ),
    isTrue,
  );
}

Future<void> _tap(WidgetTester tester, String label) async {
  final button = find.text(label).first;
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  expect(button.hitTestable(), findsOneWidget);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'confirmed vector evidence cannot reopen completed bisector tasks',
    () async {
      final diagnosis = FakeAttemptDiagnosisPort();
      final container = await _workspace(diagnosis);
      final controller = container.read(livePaperProvider.notifier);
      final day = container.read(studyProvider.notifier);
      day.complete(StudyTask.repair);
      day.complete(StudyTask.practice);
      await _add(controller, _vector);
      expect(await controller.confirmAndDiagnose(), isTrue);
      final current = container.read(studyProvider);
      expect(diagnosis.calls, 1);
      expect(current.repair, isFalse);
      expect(
        current.completed,
        containsAll([StudyTask.repair, StudyTask.practice]),
      );
      expect(current.paper!.entries.single.mark, Mark.wrong);
    },
  );

  test('unknown questions preserve the submitted evidence without a guessed API request', () async {
    final diagnosis = FakeAttemptDiagnosisPort();
    final container = await _workspace(diagnosis);
    final controller = container.read(livePaperProvider.notifier);
    await _add(controller, _unknown, step: '题目不是角平分线，x=5');
    await _add(controller, '三角形 ABC 中，求 BC 的中点坐标。', number: '2');
    await _add(controller, 'AD bisects line segment BC.', number: '3');
    await _add(controller, '外角平分线交 BC 延长线于 D。', number: '4');
    expect(await controller.confirmAndDiagnose(), isTrue);
    final completed = container.read(livePaperProvider) as LiveCompleted;
    expect(completed.results, hasLength(4));
    final paper = container.read(studyProvider).paper!;
    expect(paper.entries.first.prompt, _unknown);
    expect(paper.entries.first.step, '题目不是角平分线，x=5');
    expect(paper.entries.first.mark, Mark.wrong);
    expect(diagnosis.calls, 0);
    expect(paper.remoteNeedsRepair, isFalse);
  });

  test('a vector retry never activates unrelated repair', () async {
    final diagnosis = FakeAttemptDiagnosisPort(responses: [_unavailable]);
    final container = await _workspace(diagnosis);
    final controller = container.read(livePaperProvider.notifier);
    await _add(controller, _vector);
    await controller.confirmAndDiagnose();
    await controller.retryCandidateDiagnosis('cand-manual-1');
    expect(diagnosis.calls, 2);
    expect(container.read(studyProvider).repair, isFalse);
  });

  test(
    'teacher-correct and blank work cannot be submitted via a direct retry',
    () async {
      final diagnosis = FakeAttemptDiagnosisPort();
      final container = await _workspace(diagnosis);
      final controller = container.read(livePaperProvider.notifier);
      await _add(controller, _bisector, mark: Mark.correct);
      await _add(controller, _bisector, number: '2', step: '');
      expect(await controller.confirmAndDiagnose(), isTrue);
      await controller.retryCandidateDiagnosis('cand-manual-1');
      await controller.retryCandidateDiagnosis('cand-manual-2');
      expect(diagnosis.calls, 0);
      final completed = container.read(livePaperProvider) as LiveCompleted;
      expect(
        completed.results.values.first,
        isA<CandidateDiagnosisTeacherCorrect>(),
      );
      expect(
        completed.results.values.last,
        isA<CandidateDiagnosisSkippedBlank>(),
      );
    },
  );

  test(
    'duplicate retry and late completion cannot replace another exam',
    () async {
      final diagnosis = _DeferredDiagnosis();
      final container = await _workspace(diagnosis);
      final controller = container.read(livePaperProvider.notifier);
      await _add(controller, _bisector);
      await controller.confirmAndDiagnose();
      final first = controller.retryCandidateDiagnosis('cand-manual-1');
      final second = controller.retryCandidateDiagnosis('cand-manual-1');
      controller.startNewDraft();
      await _capture(controller);
      await _add(controller, _vector, mark: Mark.correct);
      expect(await controller.confirmAndDiagnose(), isTrue);
      final newer = container.read(studyProvider).paper;
      diagnosis.retry.complete(_diagnosis(StudyTask.repair.nodeId!));
      await Future.wait([first, second]);
      expect(container.read(studyProvider).paper, same(newer));
      expect(container.read(studyProvider).repair, isFalse);
      expect(diagnosis.calls, 2);
      final completed = container.read(livePaperProvider) as LiveCompleted;
      expect(completed.results.keys, ['cand-manual-2']);
    },
  );

  test('an earlier retry cannot undo clearing a paper', () async {
    final diagnosis = _DeferredDiagnosis();
    final container = await _workspace(diagnosis);
    final controller = container.read(livePaperProvider.notifier);
    await _add(controller, _bisector);
    await controller.confirmAndDiagnose();
    final pending = controller.retryCandidateDiagnosis('cand-manual-1');
    container.read(studyProvider.notifier).reset();
    diagnosis.retry.complete(_diagnosis(StudyTask.repair.nodeId!));
    await pending;
    expect(container.read(studyProvider).paper, isNull);
    expect(container.read(studyProvider).repair, isFalse);
  });

  test(
    'an accepted bisector cause reopens repair once even with multiple causes',
    () async {
      final diagnosis = FakeAttemptDiagnosisPort(
        responses: [_diagnosis(StudyTask.repair.nodeId!), _unavailable],
      );
      final container = await _workspace(diagnosis);
      final controller = container.read(livePaperProvider.notifier);
      await _add(controller, _bisector);
      await _add(controller, _bisector, number: '2');
      expect(await controller.confirmAndDiagnose(), isTrue);
      expect(container.read(studyProvider).plan.first.task, StudyTask.repair);
      container.read(studyProvider.notifier).complete(StudyTask.repair);
      await controller.retryCandidateDiagnosis('cand-manual-2');
      expect(diagnosis.calls, 3);
      expect(
        container.read(studyProvider).completed,
        contains(StudyTask.repair),
      );
    },
  );

  test(
    'a successful retry can add supported repair after a degraded report',
    () async {
      final diagnosis = FakeAttemptDiagnosisPort(responses: [_unavailable]);
      final container = await _workspace(diagnosis);
      final controller = container.read(livePaperProvider.notifier);
      await _add(controller, _bisector);
      await controller.confirmAndDiagnose();
      expect(container.read(studyProvider).repair, isFalse);
      await controller.retryCandidateDiagnosis('cand-manual-1');
      expect(container.read(studyProvider).repair, isTrue);
      expect(container.read(studyProvider).paper!.remoteNeedsRepair, isTrue);
    },
  );

  test(
    'server cause must match the requested topic as well as the text',
    () async {
      final diagnosis = FakeAttemptDiagnosisPort(
        responses: [_diagnosis(StudyTask.repair.nodeId!)],
      );
      final container = await _workspace(diagnosis);
      final controller = container.read(livePaperProvider.notifier);
      await _add(controller, _vector);
      await controller.confirmAndDiagnose();
      final report = container.read(livePaperProvider) as LiveCompleted;
      final rejected =
          report.results.values.single as CandidateDiagnosisDegraded;
      expect(rejected.code, 'unknown_node_id');
      expect(container.read(studyProvider).repair, isFalse);
    },
  );

  test('an obsolete retry cannot sign out a newer session', () async {
    final diagnosis = _DeferredDiagnosis();
    final container = await _workspace(diagnosis);
    final controller = container.read(livePaperProvider.notifier);
    await _add(controller, _bisector);
    await controller.confirmAndDiagnose();
    final pending = controller.retryCandidateDiagnosis('cand-manual-1');
    container.read(authSessionProvider.notifier).signIn('next-session');
    await container.pump();
    diagnosis.retry.completeError(
      const PaperProtocolException('authentication_required', 'Expired'),
    );
    await pending;
    expect(container.read(authSessionProvider).accessToken, 'next-session');
    expect(container.read(studyProvider).paper, isNull);
  });

  testWidgets(
    'confirmed vector and unmatched work lead to different next steps',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final diagnosis = FakeAttemptDiagnosisPort(
        responses: [_diagnosis(StudyTask.review.nodeId!)],
      );
      final container = await _workspace(diagnosis);
      final controller = container.read(livePaperProvider.notifier);
      await _add(controller, _vector);
      await _add(controller, _unknown, number: '2', step: 'x = 4');
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const DuviApp()),
      );
      await tester.pumpAndSettle();
      await _tap(tester, Zh.navCapture);
      await _tap(tester, LivePaperZh.confirmAndDiagnose);
      expect(diagnosis.calls, 1);
      expect(find.text(LivePaperZh.quotedEvidenceTitle), findsOneWidget);
      expect(find.text(LiveDiagnosisZh.unmatchedBadge), findsOneWidget);
      expect(find.text(LiveDiagnosisZh.noRepair), findsOneWidget);
      await _tap(tester, LiveDiagnosisZh.watch);
      expect(container.read(videoStudioProvider).activeLessonId, 'vectors');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tap(tester, LiveDiagnosisZh.practice);
      expect(find.text(VideoZh.exercisesTitle).hitTestable(), findsOneWidget);
      expect(container.read(videoStudioProvider).activeLessonId, 'vectors');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tap(tester, LiveDiagnosisZh.unmatchedBadge);
      expect(find.text(LiveDiagnosisZh.unmatched), findsOneWidget);
      expect(find.text(_unknown), findsOneWidget);
      expect(find.text('x = 4'), findsOneWidget);
      expect(find.text(LivePaperZh.retryCandidateDiagnosis), findsNothing);
      expect(container.read(studyProvider).repair, isFalse);
      expect(
        container.read(studyProvider).paper!.entries.last.mark,
        Mark.wrong,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    },
  );

  test(
    'losing consent clears the reviewed remote paper and its plan evidence',
    () async {
      final diagnosis = _DeferredDiagnosis();
      final container = await _workspace(diagnosis);
      final controller = container.read(livePaperProvider.notifier);
      await _add(controller, _bisector);
      await controller.confirmAndDiagnose();
      final pending = controller.retryCandidateDiagnosis('cand-manual-1');
      diagnosis.retry.completeError(
        const PaperProtocolException('paper_consent_required', 'Revoked'),
      );
      await pending;
      expect(container.read(livePaperProvider), isA<LiveConsentBlocked>());
      expect(container.read(studyProvider).paper, isNull);
    },
  );

  test('signing out preserves unrelated local manual work', () async {
    final container = await _workspace(FakeAttemptDiagnosisPort());
    final manual = Paper(PaperSource.practice, [
      const Entry('formula', 'work', Mark.unknown),
    ]);
    container.read(studyProvider.notifier).record(manual);
    container.read(authSessionProvider.notifier).signOut();
    expect(container.read(studyProvider).paper, same(manual));
  });
}
