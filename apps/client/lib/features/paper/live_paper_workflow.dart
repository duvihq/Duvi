import 'live_diagnosis_models.dart';
import 'live_paper_events.dart';
import 'live_paper_models.dart';
import 'live_paper_states.dart';

export 'live_paper_events.dart';
export 'live_paper_states.dart';

LivePaperState transitionLivePaper(LivePaperState state, LivePaperEvent event) {
  if (event is LiveSessionCleared) {
    return state is LiveUnconfigured
        ? state
        : LiveSignedOut(noticeCode: event.noticeCode);
  }
  if (event is ConsentRevokedMidFlow) {
    return state is LiveUnconfigured
        ? state
        : const LiveConsentBlocked(
            reason: ConsentBlockReason.studentConsentRequired,
            errorCode: 'paper_consent_required',
          );
  }
  return switch ((state, event)) {
    (LiveSignedOut(), StartConsentCheck(:final requestId)) ||
    (LiveConsentBlocked(), StartConsentCheck(:final requestId)) ||
    (
      LiveRecoverableError(),
      StartConsentCheck(:final requestId),
    ) => LiveCheckingConsent(requestId: requestId),
    (
      LiveCheckingConsent(requestId: final expected),
      ConsentVerified(requestId: final incoming),
    ) =>
      expected == incoming ? const LiveComposing() : state,
    (
      LiveCheckingConsent(requestId: final expected),
      ConsentDenied(
        requestId: final incoming,
        :final reason,
        :final consentVersion,
        :final consentRole,
        :final guardianConsentAge,
        :final errorCode,
      ),
    ) =>
      expected == incoming
          ? LiveConsentBlocked(
              reason: reason,
              consentVersion: consentVersion,
              consentRole: consentRole,
              guardianConsentAge: guardianConsentAge,
              errorCode: errorCode,
            )
          : state,
    (
      final LiveComposing draft,
      UpdateDraftMetadata(:final source, :final markingStatus),
    ) =>
      draft.copyWith(
        source: source,
        markingStatus: markingStatus,
        clearError: true,
      ),
    (final LiveComposing draft, AddDraftPages(:final pages)) =>
      draft.pages.length + pages.length <= maxPaperPages
          ? draft.copyWith(
              pages: List.unmodifiable([...draft.pages, ...pages]),
              clearError: true,
            )
          : draft.copyWith(
              errorCode: 'page_limit_exceeded',
              errorMessage: 'At most $maxPaperPages pages allowed',
              errorNonce: draft.errorNonce + 1,
            ),
    (final LiveComposing draft, RemoveDraftPage(:final index)) =>
      index >= 0 && index < draft.pages.length
          ? draft.copyWith(
              pages: List.unmodifiable([
                for (var i = 0; i < draft.pages.length; i++)
                  if (i != index) draft.pages[i],
              ]),
              clearError: true,
            )
          : state,
    (
      final LiveComposing draft,
      ReorderDraftPage(:final fromIndex, :final toIndex),
    ) =>
      _reorderDraft(draft, fromIndex, toIndex),
    (final LiveComposing draft, SetDraftError(:final code, :final message)) =>
      draft.copyWith(
        errorCode: code,
        errorMessage: message,
        errorNonce: draft.errorNonce + 1,
      ),
    (final LiveComposing draft, BeginUploadAndRecognize(:final requestId)) =>
      draft.pages.isEmpty
          ? draft.copyWith(
              errorCode: 'pages_required',
              errorMessage: 'At least one page is required',
              errorNonce: draft.errorNonce + 1,
            )
          : LiveUploading(
              requestId: requestId,
              source: draft.source,
              markingStatus: draft.markingStatus,
              pages: draft.pages,
              phase: LiveUploadPhase.creatingPaper,
              uploadedPages: 0,
            ),
    (
      final LiveUploading uploading,
      UploadProgressUpdated(
        :final requestId,
        :final phase,
        :final uploadedPages,
        :final paperId,
      ),
    ) =>
      uploading.requestId == requestId
          ? LiveUploading(
              requestId: uploading.requestId,
              source: uploading.source,
              markingStatus: uploading.markingStatus,
              pages: uploading.pages,
              phase: phase,
              uploadedPages: uploadedPages,
              paperId: paperId ?? uploading.paperId,
            )
          : state,
    (
      final LiveUploading uploading,
      RecognitionFinished(:final requestId, :final paper),
    ) =>
      uploading.requestId == requestId
          ? LiveReviewing(paper: paper, localPages: uploading.pages)
          : state,
    (
      final LiveReviewing reviewing,
      BeginReviewMutation(:final requestId, :final candidateId),
    )
        when reviewing.activity is ReviewIdle =>
      LiveReviewing(
        paper: reviewing.paper,
        localPages: reviewing.localPages,
        reviewedCandidateIds: reviewing.reviewedCandidateIds,
        activity: ReviewMutating(
          requestId: requestId,
          candidateId: candidateId,
        ),
      ),
    (
      final LiveReviewing reviewing,
      ReviewPaperUpdated(:final requestId, :final paper),
    ) =>
      switch (reviewing.activity) {
        ReviewMutating(requestId: final expected, :final candidateId)
            when expected == requestId =>
          LiveReviewing(
            paper: paper,
            localPages: reviewing.localPages,
            reviewedCandidateIds: Set.unmodifiable({
              for (final candidate in paper.candidatesNeedingReview)
                if (candidate.candidateId != candidateId &&
                    reviewing.reviewedCandidateIds.contains(
                      candidate.candidateId,
                    ))
                  candidate.candidateId,
            }),
          ),
        _ => state,
      },
    (final LiveReviewing reviewing, ToggleCandidateReviewed(:final candidateId))
        when reviewing.activity is ReviewIdle =>
      LiveReviewing(
        paper: reviewing.paper,
        localPages: reviewing.localPages,
        reviewedCandidateIds: Set.unmodifiable(
          reviewing.reviewedCandidateIds.contains(candidateId)
              ? ({...reviewing.reviewedCandidateIds}..remove(candidateId))
              : {...reviewing.reviewedCandidateIds, candidateId},
        ),
      ),
    (final LiveReviewing reviewing, BeginConfirmPaper(:final requestId))
        when reviewing.activity is ReviewIdle =>
      reviewing.canConfirm
          ? LiveReviewing(
              paper: reviewing.paper,
              localPages: reviewing.localPages,
              reviewedCandidateIds: reviewing.reviewedCandidateIds,
              activity: ReviewConfirming(requestId: requestId),
            )
          : LiveReviewing(
              paper: reviewing.paper,
              localPages: reviewing.localPages,
              reviewedCandidateIds: reviewing.reviewedCandidateIds,
              errorCode: reviewing.paper.candidates.isEmpty
                  ? 'candidates_required'
                  : 'confirmation_review_required',
              errorMessage: reviewing.paper.candidates.isEmpty
                  ? 'Add at least one candidate before confirmation'
                  : 'Review all flagged candidates before confirmation',
              errorNonce: reviewing.errorNonce + 1,
            ),
    (
      final LiveReviewing reviewing,
      RejectConfirmLocally(:final code, :final message),
    ) =>
      LiveReviewing(
        paper: reviewing.paper,
        localPages: reviewing.localPages,
        reviewedCandidateIds: reviewing.reviewedCandidateIds,
        errorCode: code,
        errorMessage: message,
        errorNonce: reviewing.errorNonce + 1,
      ),
    (
      final LiveReviewing reviewing,
      PaperConfirmedStartDiagnosis(
        :final requestId,
        :final paper,
        :final initialResults,
        :final totalToDiagnose,
      ),
    ) =>
      switch (reviewing.activity) {
        ReviewConfirming(requestId: final expected)
            when expected == requestId =>
          paper.status == RemotePaperStatus.confirmed &&
                  paper.isReadyForDiagnosis
              ? (totalToDiagnose == 0
                    ? LiveCompleted(
                        paper: paper,
                        results: Map.unmodifiable(initialResults),
                      )
                    : LiveDiagnosing(
                        requestId: requestId,
                        paper: paper,
                        results: Map.unmodifiable(initialResults),
                        completedCount: 0,
                        totalCount: totalToDiagnose,
                      ))
              : throw const InvalidLivePaperTransitionException(
                  'Cannot start diagnosis before paper is confirmed',
                ),
        _ => state,
      },
    (
      final LiveDiagnosing diagnosing,
      CandidateDiagnosisUpdated(
        :final requestId,
        :final candidateId,
        :final result,
      ),
    ) =>
      diagnosing.requestId == requestId
          ? LiveDiagnosing(
              requestId: diagnosing.requestId,
              paper: diagnosing.paper,
              results: Map.unmodifiable({
                ...diagnosing.results,
                candidateId: result,
              }),
              completedCount:
                  result is CandidateDiagnosisRunning ||
                      result is CandidateDiagnosisPending
                  ? diagnosing.completedCount
                  : (diagnosing.completedCount + 1).clamp(
                      0,
                      diagnosing.totalCount,
                    ),
              totalCount: diagnosing.totalCount,
            )
          : state,
    (
      final LiveDiagnosing diagnosing,
      DiagnosisBatchFinished(:final requestId),
    ) =>
      diagnosing.requestId == requestId
          ? LiveCompleted(paper: diagnosing.paper, results: diagnosing.results)
          : state,
    (
      final LiveCompleted completed,
      BeginRetryCandidateDiagnosis(:final candidateId),
    ) =>
      !completed.canRetry(candidateId)
          ? state
          : LiveCompleted(
              paper: completed.paper,
              results: completed.results,
              retryingCandidateIds: Set.unmodifiable({
                ...completed.retryingCandidateIds,
                candidateId,
              }),
            ),
    (
      final LiveCompleted completed,
      FinishRetryCandidateDiagnosis(:final candidateId, :final result),
    ) =>
      !completed.retryingCandidateIds.contains(candidateId)
          ? state
          : LiveCompleted(
              paper: completed.paper,
              results: Map.unmodifiable({
                ...completed.results,
                candidateId: result,
              }),
              retryingCandidateIds: Set.unmodifiable(
                {...completed.retryingCandidateIds}..remove(candidateId),
              ),
            ),
    (
      final LiveUploading uploading,
      LiveOperationFailed(
        :final requestId,
        :final kind,
        :final code,
        :final message,
      ),
    ) =>
      uploading.requestId == requestId
          ? LiveRecoverableError(
              kind: kind,
              code: code,
              message: message,
              fallbackState: LiveComposing(
                source: uploading.source,
                markingStatus: uploading.markingStatus,
                pages: uploading.pages,
              ),
            )
          : state,
    (final LiveReviewing reviewing, final LiveOperationFailed failure) =>
      _reviewFailure(reviewing, failure),
    (final LiveRecoverableError error, RecoverToFallback()) =>
      error.fallbackState,
    (LiveCompleted(), StartNewPaperDraft()) ||
    (LiveReviewing(), StartNewPaperDraft()) ||
    (LiveRecoverableError(), StartNewPaperDraft()) => const LiveComposing(),
    _ => throw InvalidLivePaperTransitionException(
      'Cannot apply ${event.runtimeType} in state ${state.runtimeType}',
    ),
  };
}

LiveComposing _reorderDraft(LiveComposing draft, int from, int to) {
  if (from < 0 ||
      to < 0 ||
      from >= draft.pages.length ||
      to >= draft.pages.length ||
      from == to) {
    return draft;
  }
  final next = [...draft.pages];
  final item = next.removeAt(from);
  next.insert(to, item);
  return draft.copyWith(pages: List.unmodifiable(next), clearError: true);
}

LivePaperState _reviewFailure(
  LiveReviewing reviewing,
  LiveOperationFailed failure,
) {
  final LiveOperationFailed(:requestId, :kind, :code, :message) = failure;
  final matches = switch (reviewing.activity) {
    ReviewMutating(requestId: final expected) => expected == requestId,
    ReviewConfirming(requestId: final expected) => expected == requestId,
    ReviewIdle() => false,
  };
  if (!matches) return reviewing;
  if (kind == LiveFailureKind.storageUnavailable) {
    return LiveRecoverableError(
      kind: kind,
      code: code,
      message: message,
      fallbackState: LiveReviewing(
        paper: reviewing.paper,
        localPages: reviewing.localPages,
        reviewedCandidateIds: reviewing.reviewedCandidateIds,
      ),
    );
  }
  return LiveReviewing(
    paper: reviewing.paper,
    localPages: reviewing.localPages,
    reviewedCandidateIds: Set.unmodifiable(
      reviewing.reviewedCandidateIds.difference(
        failure.unreviewedCandidateIds.toSet(),
      ),
    ),
    errorCode: code,
    errorMessage: message,
    errorNonce: reviewing.errorNonce + 1,
  );
}
