import 'dart:convert';
import 'dart:typed_data';

import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/paper/live_diagnosis_models.dart';
import 'package:duvi_client/features/paper/live_paper_models.dart';
import 'package:duvi_client/features/paper/live_paper_ports.dart';
import 'package:duvi_client/features/settings/auth_session.dart';
import 'package:duvi_client/features/settings/settings_models.dart';

final testNow = DateTime.utc(2026, 12, 13, 10, 0);

// Valid 1x1 transparent PNG so Image.memory decodes cleanly in widget tests.
final validPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
);

final testEndpoints = DuviRuntimeEndpoints(
  apiOrigin: Uri.https('api.example.org'),
  keycloakIssuer: Uri.https('auth.example.org', '/realms/duvi'),
  keycloakClientId: 'duvi-client',
);

final class FakeDeviceSignIn implements SettingsSignIn {
  FakeDeviceSignIn({this.delay = Duration.zero, this.token = 'mem-token-1'});

  final Duration delay;
  final String token;
  int startCalls = 0;

  @override
  Future<DeviceSignIn> start() async {
    startCalls++;
    return DeviceSignIn(
      deviceCode: 'dev-code',
      userCode: 'DUVI-2026',
      verificationUri: Uri.https('auth.example.org', '/realms/duvi/device'),
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
      interval: Duration.zero,
    );
  }

  @override
  Future<String?> finish(DeviceSignIn signIn, bool Function() active) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return active() ? token : null;
  }
}

final class FakeIdentityAccount implements IdentityAccount {
  FakeIdentityAccount({
    this.roles = const {AccountRole.student},
    this.hasProfile = true,
    this.consentRole = AccountRole.student,
    this.consentCurrent = false,
  });

  final Set<AccountRole> roles;
  final bool hasProfile;
  final AccountRole consentRole;
  bool consentCurrent;
  int grantCalls = 0;

  @override
  Future<IdentityPolicy> policy() async => IdentityPolicy(
    roles: roles,
    guardianConsentAge: 14,
    consentVersion: '1',
    inviteMinutes: 30,
    retentionDays: 365,
  );

  @override
  Future<StudentProfile?> profile() async => hasProfile
      ? StudentProfile(
          displayName: '林同学',
          birthdate: DateTime(2009, 5, 1),
          expiresAt: testNow.add(const Duration(days: 365)),
          guardians: const [],
          invitationExpiresAt: null,
          consentRole: consentRole,
          consentCurrent: consentCurrent,
          consent: const [],
        )
      : null;

  @override
  Future<void> studentConsent(String version, ConsentDecision decision) async {
    grantCalls++;
    consentCurrent = decision == ConsentDecision.granted;
  }

  @override
  Future<StudentProfile> saveProfile(String d) => throw UnimplementedError();
  @override
  Future<GuardianInvite> createInvite() => throw UnimplementedError();
  @override
  Future<void> cancelInvite() => throw UnimplementedError();
  @override
  Future<void> revokeGuardian(String b) => throw UnimplementedError();
  @override
  Future<void> acceptInvite(String c) => throw UnimplementedError();
  @override
  Future<List<LinkedStudent>> linkedStudents() async => const [];
  @override
  Future<void> revokeStudent(String b) => throw UnimplementedError();
  @override
  Future<void> guardianConsent(String b, String v, ConsentDecision d) =>
      throw UnimplementedError();
  @override
  Future<Uint8List> exportIdentity() => throw UnimplementedError();
  @override
  Future<void> deleteIdentity() => throw UnimplementedError();
}

final class FakePhotoPicker implements PaperPhotoPicker {
  FakePhotoPicker(this.queue);
  final List<List<LocalPage>> queue;

  @override
  Future<List<LocalPage>> pick(CaptureOrigin origin, int remaining) async {
    if (queue.isEmpty) return const [];
    return queue.removeAt(0);
  }
}

final class FakePaperCapturePort implements PaperCapturePort {
  FakePaperCapturePort({
    this.degradedRecognition = false,
    this.includeFlaggedCandidate = true,
  });

  final bool degradedRecognition;
  final bool includeFlaggedCandidate;
  bool rejectFirstConfirmation = false;
  int createCalls = 0;
  final List<int> uploadedPageNumbers = [];
  int recognizeCalls = 0;
  int editCalls = 0;
  int addCalls = 0;
  int confirmCalls = 0;
  Set<String> lastReviewedIds = const {};

  PaperSource _source = PaperSource.homework;
  PaperMarkingStatus _marking = PaperMarkingStatus.marked;
  RemotePaperStatus _status = RemotePaperStatus.capturing;
  final List<RemoteCapturedPage> _pages = [];
  List<RemoteCandidate> _candidates = [];
  RecognitionRun? _recognition;

  RemotePaper _snapshot() => RemotePaper(
    paperId: 'paper-live-1',
    version: 1 + createCalls + uploadedPageNumbers.length + recognizeCalls,
    source: _source,
    markingStatus: _marking,
    device: 'ios',
    capturedAt: testNow,
    status: _status,
    isReadyForDiagnosis: _status == RemotePaperStatus.confirmed,
    pages: List.unmodifiable(_pages),
    candidates: List.unmodifiable(_candidates),
    recognition: _recognition,
    confirmedAt: _status == RemotePaperStatus.confirmed ? testNow : null,
    updatedAt: testNow,
  );

  @override
  Future<RemotePaper> createPaper({
    required PaperSource source,
    required PaperMarkingStatus markingStatus,
    required String device,
    required DateTime capturedAt,
  }) async {
    createCalls++;
    _source = source;
    _marking = markingStatus;
    _status = RemotePaperStatus.capturing;
    _pages.clear();
    _candidates = [];
    return _snapshot();
  }

  @override
  Future<RemotePaper> uploadPage({
    required String paperId,
    required int pageNumber,
    required CaptureOrigin origin,
    required String contentType,
    required Uint8List bytes,
    required String device,
    required DateTime capturedAt,
  }) async {
    uploadedPageNumbers.add(pageNumber);
    _pages.add(
      RemoteCapturedPage(
        pageNumber: pageNumber,
        asset: LogicalAsset(
          assetKey: 'papers/$paperId/p$pageNumber',
          version: 1,
        ),
        contentType: contentType,
        byteSize: bytes.length,
        sha256: List.filled(64, 'a').join(),
        width: 1,
        height: 1,
        origin: origin,
        capturedAt: capturedAt,
        device: device,
      ),
    );
    return _snapshot();
  }

  RecognitionRun _run({required bool degraded}) => RecognitionRun(
    available: !degraded,
    degraded: degraded,
    traceId: degraded ? 'trace-degraded-1' : 'trace-live-99',
    provider: 'bailian',
    model: 'qwen-vl',
    promptVersion: 'paper-recognition.v1',
    confidenceThreshold: 0.85,
    recognizedAt: testNow,
    failureKind: degraded ? 'timeout' : null,
    warnings: degraded ? const ['vision_unavailable'] : const [],
  );

  @override
  Future<RemotePaper> recognizePaper(String paperId) async {
    recognizeCalls++;
    _status = RemotePaperStatus.needsConfirmation;
    _recognition = _run(degraded: degradedRecognition);
    if (degradedRecognition) {
      _candidates = [];
      return _snapshot();
    }
    _candidates = [
      RemoteCandidate(
        candidateId: 'cand-1',
        questionNumber: '17',
        pageNumber: 1,
        printedText: '在三角形 ABC 中，AD 平分角 BAC',
        formulaLatex: r'AB = 3, AC = 5',
        studentHandwritingLatex: '取 BC 中点 D，连接 AD，BD:DC=1:1',
        teacherMark: Mark.wrong,
        figures: includeFlaggedCandidate
            ? const [
                RecognizedFigure(
                  figureId: 'fig-1',
                  pageNumber: 1,
                  asset: null,
                  bbox: null,
                  description: '三角形辅助线草图',
                  status: FigureStatus.corrupted,
                  confidence: 0.42,
                ),
              ]
            : const [],
        figureAssetKeys: const [],
        confidence: includeFlaggedCandidate ? 0.68 : 0.95,
        formulaConfidence: 0.92,
        handwritingConfidence: 0.90,
        reviewState: includeFlaggedCandidate
            ? CandidateReviewState.needsReview
            : CandidateReviewState.readyToConfirm,
        reviewReasons: includeFlaggedCandidate
            ? const ['low_confidence', 'corrupted_figure']
            : const [],
        originalFormulaLatex: r'AB = 3, AC = 5',
        originalStudentHandwritingLatex: '取 BC 中点 D，连接 AD，BD:DC=1:1',
        isEdited: false,
      ),
      const RemoteCandidate(
        candidateId: 'cand-2',
        questionNumber: '18',
        pageNumber: 2,
        printedText: '已知向量 a=(2,1), b=(1,3)',
        formulaLatex: 'a + b',
        studentHandwritingLatex: '(3, 4)',
        teacherMark: Mark.correct,
        figures: [],
        figureAssetKeys: [],
        confidence: 0.96,
        formulaConfidence: 0.96,
        handwritingConfidence: 0.96,
        reviewState: CandidateReviewState.readyToConfirm,
        reviewReasons: [],
        originalFormulaLatex: 'a + b',
        originalStudentHandwritingLatex: '(3, 4)',
        isEdited: false,
      ),
    ];
    return _snapshot();
  }

  @override
  Future<RemotePaper> updateMetadata({
    required String paperId,
    PaperSource? source,
    PaperMarkingStatus? markingStatus,
  }) async {
    if (source != null) _source = source;
    if (markingStatus != null) _marking = markingStatus;
    return _snapshot();
  }

  @override
  Future<RemotePaper> editCandidate({
    required String paperId,
    required String candidateId,
    String? printedText,
    String? formulaLatex,
    String? studentHandwritingLatex,
    Mark? teacherMark,
  }) async {
    editCalls++;
    _candidates = [
      for (final c in _candidates)
        if (c.candidateId == candidateId)
          RemoteCandidate(
            candidateId: c.candidateId,
            questionNumber: c.questionNumber,
            pageNumber: c.pageNumber,
            printedText: printedText ?? c.printedText,
            formulaLatex: formulaLatex ?? c.formulaLatex,
            studentHandwritingLatex:
                studentHandwritingLatex ?? c.studentHandwritingLatex,
            teacherMark: teacherMark ?? c.teacherMark,
            figures: c.figures,
            figureAssetKeys: c.figureAssetKeys,
            confidence: c.confidence,
            formulaConfidence: c.formulaConfidence,
            handwritingConfidence: c.handwritingConfidence,
            reviewState: c.reviewReasons.contains('corrupted_figure')
                ? CandidateReviewState.needsReview
                : CandidateReviewState.reviewed,
            reviewReasons: c.reviewReasons
                .where((reason) => reason == 'corrupted_figure')
                .toList(),
            originalFormulaLatex: c.originalFormulaLatex,
            originalStudentHandwritingLatex: c.originalStudentHandwritingLatex,
            isEdited: true,
          )
        else
          c,
    ];
    return _snapshot();
  }

  @override
  Future<RemotePaper> addCandidate({
    required String paperId,
    required String questionNumber,
    required int pageNumber,
    required String printedText,
    required String formulaLatex,
    required String studentHandwritingLatex,
    required Mark teacherMark,
  }) async {
    addCalls++;
    _candidates = [
      ..._candidates,
      RemoteCandidate(
        candidateId: 'cand-manual-$addCalls',
        questionNumber: questionNumber,
        pageNumber: pageNumber,
        printedText: printedText,
        formulaLatex: formulaLatex,
        studentHandwritingLatex: studentHandwritingLatex,
        teacherMark: teacherMark,
        figures: const [],
        figureAssetKeys: const [],
        confidence: 1.0,
        formulaConfidence: 1.0,
        handwritingConfidence: 1.0,
        reviewState: CandidateReviewState.reviewed,
        reviewReasons: const [],
        originalFormulaLatex: formulaLatex,
        originalStudentHandwritingLatex: studentHandwritingLatex,
        isEdited: false,
      ),
    ];
    return _snapshot();
  }

  @override
  Future<RemotePaper> removeCandidate({
    required String paperId,
    required String candidateId,
  }) async {
    _candidates = _candidates
        .where((c) => c.candidateId != candidateId)
        .toList();
    return _snapshot();
  }

  @override
  Future<RemotePaper> confirmPaper({
    required String paperId,
    required Set<String> reviewedCandidateIds,
    PaperSource? source,
  }) async {
    confirmCalls++;
    lastReviewedIds = reviewedCandidateIds;
    if (rejectFirstConfirmation && confirmCalls == 1) {
      throw const PaperProtocolException(
        'confirmation_review_required',
        'Review the figure',
        statusCode: 409,
        unreviewedCandidateIds: ['cand-1'],
      );
    }
    if (source != null) _source = source;
    _status = RemotePaperStatus.confirmed;
    return _snapshot();
  }

  @override
  Future<SignedPaperAsset> signAsset({
    required String paperId,
    required LogicalAsset asset,
  }) async => SignedPaperAsset(
    assetKey: asset.assetKey,
    version: asset.version,
    readUrl: Uri.https('cdn.example.org', '/${asset.assetKey}'),
    expiresInSeconds: 120,
  );
}

final class FakeAttemptDiagnosisPort implements AttemptDiagnosisPort {
  FakeAttemptDiagnosisPort({this.responses = const []});

  final List<AttemptDiagnosis> responses;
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
    if (responses.isNotEmpty) {
      return responses.removeAt(0);
    }
    return AttemptDiagnosis(
      traceId: 'trc_test',
      available: true,
      causes: [
        DiagnosisCause(
          cause: DiagnosisErrorCause.modelNotAcquired,
          confidence: 0.91,
          evidence: studentStepLatex,
          nodeIds: [nodeIds.first],
        ),
      ],
      depth: ExplanationDepth.modelApplication,
      depthReason: 'Prerequisites hold; apply the angle bisector ratio model.',
    );
  }
}
