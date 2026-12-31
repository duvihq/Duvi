import 'dart:typed_data';

import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/paper/live_diagnosis_models.dart';
import 'package:duvi_client/features/paper/live_paper_json.dart';
import 'package:duvi_client/features/paper/live_paper_models.dart';
import 'package:duvi_client/features/paper/live_paper_workflow.dart';
import 'package:duvi_client/features/settings/settings_models.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime.utc(2026, 12, 13, 9, 30);
final _pngBytes = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
]);
final _jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
final _webpBytes = Uint8List.fromList([
  0x52,
  0x49,
  0x46,
  0x46,
  0x24,
  0x00,
  0x00,
  0x00,
  0x57,
  0x45,
  0x42,
  0x50,
]);

LocalPage _page(CaptureOrigin origin) => LocalPage(
  bytes: _pngBytes,
  contentType: 'image/png',
  origin: origin,
  capturedAt: _now,
  device: 'ios',
);

RemoteCandidate _candidate({
  required String id,
  required String number,
  CandidateReviewState reviewState = CandidateReviewState.readyToConfirm,
  List<String> reviewReasons = const [],
  Mark mark = Mark.wrong,
}) => RemoteCandidate(
  candidateId: id,
  questionNumber: number,
  pageNumber: 1,
  printedText: '在三角形 ABC 中，AD 平分角 BAC',
  formulaLatex: r'AB = 3, AC = 5',
  studentHandwritingLatex: '取 BC 中点 D，所以 BD:DC = 1:1',
  teacherMark: mark,
  figures: const [],
  figureAssetKeys: const [],
  confidence: reviewState == CandidateReviewState.needsReview ? 0.61 : 0.94,
  formulaConfidence: 0.92,
  handwritingConfidence: 0.91,
  reviewState: reviewState,
  reviewReasons: reviewReasons,
  originalFormulaLatex: r'AB = 3, AC = 5',
  originalStudentHandwritingLatex: '取 BC 中点 D，所以 BD:DC = 1:1',
  isEdited: false,
);

RemotePaper _paper({
  required RemotePaperStatus status,
  required bool ready,
  required List<RemoteCandidate> candidates,
}) => RemotePaper(
  paperId: 'paper-1',
  version: 2,
  source: PaperSource.homework,
  markingStatus: PaperMarkingStatus.marked,
  device: 'ios',
  capturedAt: _now,
  status: status,
  isReadyForDiagnosis: ready,
  pages: [
    RemoteCapturedPage(
      pageNumber: 1,
      asset: const LogicalAsset(assetKey: 'papers/paper-1/p1', version: 1),
      contentType: 'image/png',
      byteSize: _pngBytes.length,
      sha256: List.filled(64, 'a').join(),
      width: 100,
      height: 100,
      origin: CaptureOrigin.camera,
      capturedAt: _now,
      device: 'ios',
    ),
  ],
  candidates: candidates,
  recognition: RecognitionRun(
    available: true,
    degraded: false,
    traceId: 'trace-123',
    provider: 'bailian',
    model: 'qwen-vl',
    promptVersion: 'paper-recognition.v1',
    confidenceThreshold: 0.85,
    recognizedAt: _now,
    failureKind: null,
    warnings: const [],
  ),
  confirmedAt: ready ? _now : null,
  updatedAt: _now,
);

void main() {
  test(
    'a text-only correction clears its flag without attesting other figures',
    () {
      RemotePaper snapshot(CandidateReviewState review) => _paper(
        status: RemotePaperStatus.needsConfirmation,
        ready: false,
        candidates: [
          _candidate(id: 'text', number: '1', reviewState: review),
          _candidate(
            id: 'figure',
            number: '2',
            reviewState: CandidateReviewState.needsReview,
            reviewReasons: const ['figure_crop_unavailable'],
          ),
        ],
      );
      final editing = LiveReviewing(
        paper: snapshot(CandidateReviewState.needsReview),
        localPages: const [],
        activity: const ReviewMutating(requestId: 8, candidateId: 'text'),
      );
      final updated = transitionLivePaper(
        editing,
        ReviewPaperUpdated(
          requestId: 8,
          paper: snapshot(CandidateReviewState.reviewed),
        ),
      ) as LiveReviewing;
      expect(updated.reviewedCandidateIds, isEmpty);
      expect(updated.unreviewedCandidates.single.candidateId, 'figure');
      final ready = transitionLivePaper(
        updated,
        const ToggleCandidateReviewed('figure'),
      ) as LiveReviewing;
      expect(ready.canConfirm, isTrue);
      expect(ready.reviewedCandidateIds, {'figure'});
    },
  );

  test(
    'image content-type sniffer accepts PNG, JPEG, WebP and rejects others',
    () {
      expect(detectImageContentType(_pngBytes), 'image/png');
      expect(detectImageContentType(_jpegBytes), 'image/jpeg');
      expect(detectImageContentType(_webpBytes), 'image/webp');
      expect(detectImageContentType(Uint8List(0)), isNull);
      expect(
        detectImageContentType(Uint8List.fromList([0x25, 0x50, 0x44, 0x46])),
        isNull,
      );
      expect(detectImageContentType(Uint8List(maxPageImageBytes + 1)), isNull);
    },
  );

  test('sealed workflow enforces consent, two-page order, review gate, and confirmation', () {
    LivePaperState state = const LiveSignedOut();
    state = transitionLivePaper(state, const StartConsentCheck(requestId: 1));
    expect(state, isA<LiveCheckingConsent>());

    // Stale consent result is ignored.
    state = transitionLivePaper(state, const ConsentVerified(requestId: 999));
    expect(state, isA<LiveCheckingConsent>());

    state = transitionLivePaper(state, const ConsentVerified(requestId: 1));
    expect(state, isA<LiveComposing>());

    // Uploading with zero pages stays in composing with an explicit error.
    state = transitionLivePaper(
      state,
      const BeginUploadAndRecognize(requestId: 2),
    );
    expect((state as LiveComposing).errorCode, 'pages_required');

    // Add two pages and reorder.
    state = transitionLivePaper(
      state,
      AddDraftPages([
        _page(CaptureOrigin.camera),
        _page(CaptureOrigin.gallery),
      ]),
    );
    expect((state as LiveComposing).pages.length, 2);
    state = transitionLivePaper(state, const ReorderDraftPage(0, 1));
    expect((state as LiveComposing).pages.first.origin, CaptureOrigin.gallery);

    state = transitionLivePaper(
      state,
      const BeginUploadAndRecognize(requestId: 3),
    );
    expect(state, isA<LiveUploading>());
    state = transitionLivePaper(
      state,
      const UploadProgressUpdated(
        requestId: 3,
        phase: LiveUploadPhase.recognizing,
        uploadedPages: 2,
        paperId: 'paper-1',
      ),
    );

    final reviewPaper = _paper(
      status: RemotePaperStatus.needsConfirmation,
      ready: false,
      candidates: [
        _candidate(
          id: 'cand-1',
          number: '1',
          reviewState: CandidateReviewState.needsReview,
          reviewReasons: const ['low_confidence', 'corrupted_figure'],
        ),
      ],
    );
    state = transitionLivePaper(
      state,
      RecognitionFinished(requestId: 3, paper: reviewPaper),
    );
    expect(state, isA<LiveReviewing>());
    expect((state as LiveReviewing).canConfirm, isFalse);

    // Confirmation is rejected locally while flagged candidate is unreviewed.
    state = transitionLivePaper(state, const BeginConfirmPaper(requestId: 4));
    expect((state as LiveReviewing).errorCode, 'confirmation_review_required');
    expect(state.activity, isA<ReviewIdle>());

    // Explicit review checkbox unblocks confirmation.
    state = transitionLivePaper(state, const ToggleCandidateReviewed('cand-1'));
    expect((state as LiveReviewing).canConfirm, isTrue);

    state = transitionLivePaper(state, const BeginConfirmPaper(requestId: 5));
    expect((state as LiveReviewing).activity, isA<ReviewConfirming>());

    // Unconfirmed server payload is rejected loudly by domain invariant.
    expect(
      () => transitionLivePaper(
        state,
        PaperConfirmedStartDiagnosis(
          requestId: 5,
          paper: reviewPaper,
          initialResults: const {'cand-1': CandidateDiagnosisPending()},
          totalToDiagnose: 1,
        ),
      ),
      throwsA(isA<InvalidLivePaperTransitionException>()),
    );

    final confirmed = _paper(
      status: RemotePaperStatus.confirmed,
      ready: true,
      candidates: [_candidate(id: 'cand-1', number: '1')],
    );
    state = transitionLivePaper(
      state,
      PaperConfirmedStartDiagnosis(
        requestId: 5,
        paper: confirmed,
        initialResults: const {'cand-1': CandidateDiagnosisPending()},
        totalToDiagnose: 1,
      ),
    );
    expect(state, isA<LiveDiagnosing>());

    state = transitionLivePaper(
      state,
      const CandidateDiagnosisUpdated(
        requestId: 5,
        candidateId: 'cand-1',
        result: CandidateDiagnosisDegraded(
          code: 'diagnosis_unavailable',
          message: 'Unavailable',
        ),
      ),
    );
    state = transitionLivePaper(
      state,
      const DiagnosisBatchFinished(requestId: 5),
    );
    expect(state, isA<LiveCompleted>());
    expect((state as LiveCompleted).hasDegraded, isTrue);

    // Session clear or mid-flow consent revocation halts workflow immediately.
    expect(
      transitionLivePaper(state, const ConsentRevokedMidFlow()),
      isA<LiveConsentBlocked>(),
    );
    expect(
      transitionLivePaper(
        state,
        const LiveSessionCleared(noticeCode: 'authentication_required'),
      ),
      isA<LiveSignedOut>(),
    );
  });

  test('diagnosis validator enforces quoted evidence, known nodes, and teacher marks', () {
    const question = r'AB = 3, AC = 5, AD bisects \angle BAC';
    const step = 'Take midpoint D of BC so BD:DC = 1:1';
    const nodes = ['math.geometry.angle_bisector'];

    final valid = validateDiagnosisAgainstAttempt(
      const AttemptDiagnosis(
        traceId: 'trc_test',
        available: true,
        causes: [
          DiagnosisCause(
            cause: DiagnosisErrorCause.modelNotAcquired,
            confidence: 0.9,
            evidence: 'take midpoint d of bc so bd:dc = 1:1',
            nodeIds: nodes,
          ),
        ],
        depth: ExplanationDepth.modelApplication,
        depthReason: 'Prerequisites hold.',
      ),
      questionLatex: question,
      studentStepLatex: step,
      teacherMark: Mark.wrong,
      requestedNodeIds: nodes,
    );
    expect(valid, isA<CandidateDiagnosisReady>());

    final unquoted = validateDiagnosisAgainstAttempt(
      const AttemptDiagnosis(
        traceId: 'trc_test',
        available: true,
        causes: [
          DiagnosisCause(
            cause: DiagnosisErrorCause.computationSlip,
            confidence: 0.8,
            evidence: 'Invented step not in attempt',
            nodeIds: nodes,
          ),
        ],
        depth: ExplanationDepth.modelApplication,
        depthReason: 'Reason',
      ),
      questionLatex: question,
      studentStepLatex: step,
      teacherMark: Mark.wrong,
      requestedNodeIds: nodes,
    );
    expect(
      unquoted,
      isA<CandidateDiagnosisDegraded>().having(
        (d) => d.code,
        'code',
        'unquoted_evidence',
      ),
    );

    final contradicted = validateDiagnosisAgainstAttempt(
      const AttemptDiagnosis(
        traceId: 'trc_test',
        available: true,
        causes: [
          DiagnosisCause(
            cause: DiagnosisErrorCause.modelNotAcquired,
            confidence: 0.9,
            evidence: step,
            nodeIds: nodes,
          ),
        ],
        depth: ExplanationDepth.modelApplication,
        depthReason: 'Reason',
      ),
      questionLatex: question,
      studentStepLatex: step,
      teacherMark: Mark.correct,
      requestedNodeIds: nodes,
    );
    expect(
      contradicted,
      isA<CandidateDiagnosisDegraded>().having(
        (d) => d.code,
        'code',
        'contradicts_teacher_mark',
      ),
    );

    final unavailable = validateDiagnosisAgainstAttempt(
      const AttemptDiagnosis(
        traceId: 'trc_test',
        available: false,
        causes: [],
        depth: ExplanationDepth.conceptRepair,
        depthReason: 'Fallback depth.',
      ),
      questionLatex: question,
      studentStepLatex: step,
      teacherMark: Mark.wrong,
      requestedNodeIds: nodes,
    );
    expect(
      unavailable,
      isA<CandidateDiagnosisDegraded>().having(
        (d) => d.fallback?.depth,
        'fallback.depth',
        ExplanationDepth.conceptRepair,
      ),
    );
  });

  test(
    'strict JSON parsers reject unsafe signed URLs and out-of-range payloads',
    () {
      expect(
        () => parseSignedAsset({
          'asset_key': 'papers/p1/fig1',
          'version': 1,
          'read_url': 'javascript:alert(1)',
          'expires_in_seconds': 60,
        }),
        throwsA(isA<PaperProtocolException>()),
      );
      expect(
        () => parseSignedAsset({
          'asset_key': 'papers/p1/fig1',
          'version': 1,
          'read_url': 'http://evil.example.com/file.png',
          'expires_in_seconds': 60,
        }),
        throwsA(isA<PaperProtocolException>()),
      );
      final safe = parseSignedAsset({
        'asset_key': 'papers/p1/fig1',
        'version': 1,
        'read_url': 'https://storage.example.org/signed/fig1.png',
        'expires_in_seconds': 120,
      });
      expect(safe.readUrl.scheme, 'https');

      expect(
        () => parseAttemptDiagnosis({
          'available': true,
          'causes': [
            {
              'cause': 'model_not_acquired',
              'confidence': 1.5,
              'evidence': 'step',
              'node_ids': ['math.geometry.angle_bisector'],
            },
          ],
          'depth': 'model_application',
          'depth_reason': 'Reason',
        }),
        throwsA(isA<PaperProtocolException>()),
      );
    },
  );

  test(
    'consent blocked exposes canGrantInApp only for student self-consent',
    () {
      const guardianBlocked = LiveConsentBlocked(
        reason: ConsentBlockReason.guardianConsentRequired,
        consentVersion: '1',
        consentRole: AccountRole.guardian,
      );
      expect(guardianBlocked.canGrantInApp, isFalse);

      const studentBlocked = LiveConsentBlocked(
        reason: ConsentBlockReason.studentConsentRequired,
        consentVersion: '1',
        consentRole: AccountRole.student,
      );
      expect(studentBlocked.canGrantInApp, isTrue);
    },
  );
}
