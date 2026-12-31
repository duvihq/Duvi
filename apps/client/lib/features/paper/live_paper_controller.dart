import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/study_plan.dart';
import '../desk/study_controller.dart';
import '../settings/auth_session.dart';
import 'live_paper_models.dart';
import 'live_paper_ports.dart';
import 'live_paper_providers.dart';
import 'live_paper_workflow.dart';

export 'live_paper_providers.dart';

final livePaperProvider = NotifierProvider<LivePaperController, LivePaperState>(
  LivePaperController.new,
);

class LivePaperController extends Notifier<LivePaperState> {
  int _nextRequestId = 1;
  final _signedCache = SignedAssetCache();

  @override
  LivePaperState build() {
    final endpoints = ref.watch(runtimeEndpointsProvider);
    ref.listen(authSessionProvider, (_, _) => _clearRemotePaper());
    final session = ref.watch(authSessionProvider);
    if (!endpoints.isConfigured) return const LiveUnconfigured();
    if (session is AuthSessionSignedOut) {
      _signedCache.clear();
      return const LiveSignedOut();
    }
    final requestId = _allocateRequestId();
    Future<void>.microtask(() => _runConsentCheck(requestId));
    return LiveCheckingConsent(requestId: requestId);
  }

  int _allocateRequestId() => _nextRequestId++;
  void _dispatch(LivePaperEvent event) {
    if (event is ConsentRevokedMidFlow) _clearRemotePaper();
    state = transitionLivePaper(state, event);
  }

  void _clearRemotePaper() {
    _signedCache.clear();
    if (ref.read(studyProvider.exists) &&
        ref.read(studyProvider).paper?.remotePaperId != null) {
      ref.read(studyProvider.notifier).reset();
    }
  }

  String? _token() => ref.read(authSessionProvider).accessToken;

  Future<void> refreshConsent() async {
    if (_token() == null) {
      _dispatch(const LiveSessionCleared());
      return;
    }
    if (state is! LiveSignedOut &&
        state is! LiveConsentBlocked &&
        state is! LiveRecoverableError) {
      return;
    }
    final requestId = _allocateRequestId();
    _dispatch(StartConsentCheck(requestId: requestId));
    await _runConsentCheck(requestId);
  }

  bool _checking(int id) =>
      ref.mounted &&
      switch (state) {
        LiveCheckingConsent(:final requestId) => requestId == id,
        _ => false,
      };

  Future<void> _runConsentCheck(int requestId) async {
    if (!_checking(requestId)) return;
    final token = _token();
    if (token == null) return;
    final outcome = await evaluateStudentConsent(
      ref.read(identityAccountFactoryProvider)(token),
    );
    if (!_checking(requestId)) return;
    switch (outcome) {
      case ConsentCheckAllowed():
        _dispatch(ConsentVerified(requestId: requestId));
      case ConsentCheckAuthExpired():
        _handleAuthExpired();
      case ConsentCheckBlocked():
        _dispatch(outcome.denial(requestId));
    }
  }

  Future<void> grantStudentConsentAndContinue(String version) async {
    final token = _token();
    final blocked = state;
    if (token == null ||
        blocked is! LiveConsentBlocked ||
        !blocked.canGrantInApp ||
        blocked.consentVersion != version) {
      return;
    }
    final requestId = _allocateRequestId();
    _dispatch(StartConsentCheck(requestId: requestId));
    final outcome = await grantStudentConsent(
      ref.read(identityAccountFactoryProvider)(token),
      version,
    );
    if (!_checking(requestId)) return;
    switch (outcome) {
      case ConsentCheckAllowed():
        await _runConsentCheck(requestId);
      case ConsentCheckAuthExpired():
        _handleAuthExpired();
      case ConsentCheckBlocked():
        _dispatch(outcome.denial(requestId));
    }
  }

  void setSource(PaperSource source) {
    if (state is LiveComposing) _dispatch(UpdateDraftMetadata(source: source));
  }

  void setMarkingStatus(PaperMarkingStatus status) {
    if (state is LiveComposing) {
      _dispatch(UpdateDraftMetadata(markingStatus: status));
    }
  }

  Future<void> pickPages(CaptureOrigin origin) async {
    final current = state;
    if (current is! LiveComposing) return;
    final remaining = maxPaperPages - current.pages.length;
    if (remaining <= 0) {
      _dispatch(
        const SetDraftError(code: 'page_limit_exceeded', message: 'Max pages'),
      );
      return;
    }
    try {
      final picked = await ref
          .read(paperPhotoPickerProvider)
          .pick(origin, remaining);
      if (picked.isNotEmpty && state is LiveComposing) {
        _dispatch(AddDraftPages(picked));
      }
    } on PaperProtocolException catch (error) {
      if (state is LiveComposing) {
        _dispatch(SetDraftError(code: error.code, message: error.message));
      }
    } on Object {
      if (state is LiveComposing) {
        _dispatch(const SetDraftError(code: 'pick_failed', message: 'Failed'));
      }
    }
  }

  void removePage(int index) {
    if (state is LiveComposing) _dispatch(RemoveDraftPage(index));
  }

  void reorderPage(int fromIndex, int toIndex) {
    if (state is LiveComposing) _dispatch(ReorderDraftPage(fromIndex, toIndex));
  }

  void toggleCandidateReviewed(String candidateId) {
    if (state is LiveReviewing) _dispatch(ToggleCandidateReviewed(candidateId));
  }

  void recoverFromError() {
    if (state is LiveRecoverableError) _dispatch(const RecoverToFallback());
  }

  void startNewDraft() {
    if (state is LiveCompleted ||
        state is LiveReviewing ||
        state is LiveRecoverableError) {
      _dispatch(const StartNewPaperDraft());
    }
  }

  Future<void> uploadAndRecognize() async {
    final current = state;
    final token = _token();
    if (current is! LiveComposing || token == null) return;
    final requestId = _allocateRequestId();
    _dispatch(BeginUploadAndRecognize(requestId: requestId));
    if (state is! LiveUploading) return;

    final port = ref.read(paperCapturePortFactoryProvider)(token);
    final now = ref.read(paperClockProvider)().toUtc();
    try {
      final recognized = await executeUploadAndRecognize(
        port: port,
        source: current.source,
        markingStatus: current.markingStatus,
        pages: current.pages,
        fallbackDevice: defaultTargetPlatform.name,
        capturedAt: now,
        isActive: () =>
            state is LiveUploading &&
            (state as LiveUploading).requestId == requestId,
        onProgress: (phase, uploaded, paperId) => _dispatch(
          UploadProgressUpdated(
            requestId: requestId,
            phase: phase,
            uploadedPages: uploaded,
            paperId: paperId,
          ),
        ),
      );
      if (recognized != null) {
        _dispatch(RecognitionFinished(requestId: requestId, paper: recognized));
      }
    } on PaperProtocolException catch (error) {
      _handleProtocolError(requestId, LiveFailureKind.upload, error);
    } on Object {
      _failNetwork(requestId, LiveFailureKind.upload);
    }
  }

  void _failNetwork(int requestId, LiveFailureKind kind) => _dispatch(
    LiveOperationFailed(
      requestId: requestId,
      kind: kind,
      code: 'network_error',
      message: 'Network request failed',
    ),
  );

  Future<bool> _mutateReview({
    required LiveFailureKind failureKind,
    required Future<RemotePaper> Function(PaperCapturePort port, String paperId)
    action,
    String? candidateId,
  }) async {
    final current = state;
    final token = _token();
    if (current is! LiveReviewing ||
        current.activity is! ReviewIdle ||
        token == null) {
      return false;
    }
    final requestId = _allocateRequestId();
    _dispatch(
      BeginReviewMutation(requestId: requestId, candidateId: candidateId),
    );
    try {
      final port = ref.read(paperCapturePortFactoryProvider)(token);
      final updated = await action(port, current.paper.paperId);
      _dispatch(ReviewPaperUpdated(requestId: requestId, paper: updated));
      return true;
    } on PaperProtocolException catch (error) {
      _handleProtocolError(requestId, failureKind, error);
      return false;
    } on Object {
      _failNetwork(requestId, failureKind);
      return false;
    }
  }

  Future<void> retryRecognition() => _mutateReview(
    failureKind: LiveFailureKind.recognition,
    action: (port, paperId) => port.recognizePaper(paperId),
  );

  Future<void> updateReviewSource(PaperSource source) async {
    final current = state;
    if (current is LiveReviewing && current.paper.source == source) return;
    await _mutateReview(
      failureKind: LiveFailureKind.candidateMutation,
      action: (port, paperId) =>
          port.updateMetadata(paperId: paperId, source: source),
    );
  }

  Future<bool> editCandidate({
    required String candidateId,
    required String printedText,
    required String formulaLatex,
    required String studentHandwritingLatex,
    required Mark teacherMark,
  }) => _mutateReview(
    failureKind: LiveFailureKind.candidateMutation,
    candidateId: candidateId,
    action: (port, paperId) => port.editCandidate(
      paperId: paperId,
      candidateId: candidateId,
      printedText: printedText,
      formulaLatex: formulaLatex,
      studentHandwritingLatex: studentHandwritingLatex,
      teacherMark: teacherMark,
    ),
  );

  Future<bool> addCandidate({
    required String questionNumber,
    required int pageNumber,
    required String printedText,
    required String formulaLatex,
    required String studentHandwritingLatex,
    required Mark teacherMark,
  }) => _mutateReview(
    failureKind: LiveFailureKind.candidateMutation,
    action: (port, paperId) => port.addCandidate(
      paperId: paperId,
      questionNumber: questionNumber,
      pageNumber: pageNumber,
      printedText: printedText,
      formulaLatex: formulaLatex,
      studentHandwritingLatex: studentHandwritingLatex,
      teacherMark: teacherMark,
    ),
  );

  Future<void> removeCandidate(String candidateId) => _mutateReview(
    failureKind: LiveFailureKind.candidateMutation,
    candidateId: candidateId,
    action: (port, paperId) =>
        port.removeCandidate(paperId: paperId, candidateId: candidateId),
  );

  Future<bool> confirmAndDiagnose() async {
    final current = state;
    final token = _token();
    if (current is! LiveReviewing ||
        current.activity is! ReviewIdle ||
        token == null) {
      return false;
    }
    final requestId = _allocateRequestId();
    _dispatch(BeginConfirmPaper(requestId: requestId));
    if (!current.canConfirm) return false;
    final confirming = state;
    bool active() => ref.mounted && identical(state, confirming);
    final paperPort = ref.read(paperCapturePortFactoryProvider)(token);
    try {
      final confirmed = await paperPort.confirmPaper(
        paperId: current.paper.paperId,
        reviewedCandidateIds: current.reviewedCandidateIds,
        source: current.paper.source,
      );
      if (!active()) return false;
      final batch = prepareDiagnosisBatch(confirmed);
      _dispatch(
        PaperConfirmedStartDiagnosis(
          requestId: requestId,
          paper: confirmed,
          initialResults: batch.initialResults,
          totalToDiagnose: batch.toDiagnose.length,
        ),
      );
      final outcome = await executeDiagnosisBatch(
        port: ref.read(attemptDiagnosisPortFactoryProvider)(token),
        paperId: confirmed.paperId,
        queue: batch.toDiagnose,
        isActive: () =>
            ref.mounted &&
            state is LiveDiagnosing &&
            (state as LiveDiagnosing).requestId == requestId,
        onUpdate: (candidateId, result) => _dispatch(
          CandidateDiagnosisUpdated(
            requestId: requestId,
            candidateId: candidateId,
            result: result,
          ),
        ),
      );
      switch (outcome) {
        case DiagnosisBatchAuthExpired():
          _handleAuthExpired();
          return false;
        case DiagnosisBatchConsentRevoked():
          _dispatch(const ConsentRevokedMidFlow());
          return false;
        case DiagnosisBatchInterrupted():
          return false;
        case DiagnosisBatchCompleted():
          if (!ref.mounted) return false;
          if (state is LiveDiagnosing) {
            _dispatch(DiagnosisBatchFinished(requestId: requestId));
          }
          final done = state;
          if (done is! LiveCompleted || !identical(done.paper, confirmed)) {
            return false;
          }
          ref.read(studyProvider.notifier).record(studyPaperFromRemote(done));
          return true;
      }
    } on PaperProtocolException catch (error) {
      if (active()) {
        _handleProtocolError(requestId, LiveFailureKind.confirmation, error);
      }
      return false;
    } on Object {
      if (active()) _failNetwork(requestId, LiveFailureKind.confirmation);
      return false;
    }
  }

  Future<void> retryCandidateDiagnosis(String candidateId) async {
    final current = state;
    final token = _token();
    if (token == null || current is! LiveCompleted) return;
    if (!current.canRetry(candidateId)) return;
    final candidate = current.paper.candidates
        .where((c) => c.candidateId == candidateId)
        .firstOrNull;
    if (candidate == null) return;
    _dispatch(BeginRetryCandidateDiagnosis(candidateId: candidateId));
    final outcome = await diagnoseCandidateAttempt(
      port: ref.read(attemptDiagnosisPortFactoryProvider)(token),
      paperId: current.paper.paperId,
      candidate: candidate,
    );
    if (!ref.mounted) return;
    final active = state;
    if (active is! LiveCompleted) return;
    if (!active.ownsRetry(current.paper, candidateId)) return;
    switch (outcome) {
      case SingleDiagnosisAuthExpired():
        _handleAuthExpired();
      case SingleDiagnosisConsentRevoked():
        _dispatch(const ConsentRevokedMidFlow());
      case SingleDiagnosisResult(:final result):
        _dispatch(
          FinishRetryCandidateDiagnosis(
            candidateId: candidateId,
            result: result,
          ),
        );
        final updated = state;
        if (updated is LiveCompleted &&
            updated.canAddRepairTo(ref.read(studyProvider).paper)) {
          ref
              .read(studyProvider.notifier)
              .record(studyPaperFromRemote(updated));
        }
    }
  }

  Future<SignedPaperAsset?> signFigureAsset(
    String paperId,
    LogicalAsset asset,
  ) async {
    final token = _token();
    if (token == null) return null;
    final now = ref.read(paperClockProvider)();
    final cached = _signedCache.get(paperId, asset, now);
    if (cached != null) return cached;
    try {
      final signed = await ref
          .read(paperCapturePortFactoryProvider)(token)
          .signAsset(paperId: paperId, asset: asset);
      if (!ref.mounted || _token() != token) return null;
      _signedCache.put(paperId, asset, signed, now);
      return signed;
    } on PaperProtocolException catch (error) {
      if (!ref.mounted || _token() != token) return null;
      if (error.code == 'authentication_required') _handleAuthExpired();
      if (error.code == 'paper_consent_required') {
        _dispatch(const ConsentRevokedMidFlow());
      }
      return null;
    } on Object {
      return null;
    }
  }

  void _handleProtocolError(
    int requestId,
    LiveFailureKind defaultKind,
    PaperProtocolException error,
  ) {
    if (error.code == 'authentication_required') return _handleAuthExpired();
    if (error.code == 'paper_consent_required') {
      return _dispatch(const ConsentRevokedMidFlow());
    }
    _dispatch(
      LiveOperationFailed(
        requestId: requestId,
        kind: error.code == 'paper_storage_unavailable'
            ? LiveFailureKind.storageUnavailable
            : defaultKind,
        code: error.code,
        message: error.message,
        unreviewedCandidateIds: error.unreviewedCandidateIds,
      ),
    );
  }

  void _handleAuthExpired() {
    _signedCache.clear();
    ref.read(authSessionProvider.notifier).signOut();
    _dispatch(const LiveSessionCleared(noticeCode: 'authentication_required'));
  }
}
