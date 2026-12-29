import '../../core/domain/study_plan.dart';
import '../settings/settings_models.dart';
import 'live_diagnosis_models.dart';
import 'live_paper_models.dart';

enum ConsentBlockReason {
  notStudentRole,
  profileMissing,
  studentConsentRequired,
  guardianConsentRequired,
  identityUnavailable,
}

enum LiveUploadPhase { creatingPaper, uploadingPage, recognizing }

enum LiveFailureKind {
  consentCheck,
  upload,
  recognition,
  candidateMutation,
  confirmation,
  storageUnavailable,
}

sealed class ReviewActivity {
  const ReviewActivity();
}

final class ReviewIdle extends ReviewActivity {
  const ReviewIdle();
}

final class ReviewMutating extends ReviewActivity {
  const ReviewMutating({required this.requestId, this.candidateId});
  final int requestId;
  final String? candidateId;
}

final class ReviewConfirming extends ReviewActivity {
  const ReviewConfirming({required this.requestId});
  final int requestId;
}

sealed class LivePaperState {
  const LivePaperState();
}

final class LiveUnconfigured extends LivePaperState {
  const LiveUnconfigured();
}

final class LiveSignedOut extends LivePaperState {
  const LiveSignedOut({this.noticeCode});
  final String? noticeCode;
}

final class LiveCheckingConsent extends LivePaperState {
  const LiveCheckingConsent({required this.requestId});
  final int requestId;
}

final class LiveConsentBlocked extends LivePaperState {
  const LiveConsentBlocked({
    required this.reason,
    this.consentVersion,
    this.consentRole,
    this.guardianConsentAge,
    this.errorCode,
  });

  final ConsentBlockReason reason;
  final String? consentVersion;
  final AccountRole? consentRole;
  final int? guardianConsentAge;
  final String? errorCode;

  bool get canGrantInApp =>
      reason == ConsentBlockReason.studentConsentRequired &&
      consentVersion != null;
}

final class LiveComposing extends LivePaperState {
  const LiveComposing({
    this.source = PaperSource.homework,
    this.markingStatus = PaperMarkingStatus.marked,
    this.pages = const [],
    this.errorCode,
    this.errorMessage,
    this.errorNonce = 0,
  });

  final PaperSource source;
  final PaperMarkingStatus markingStatus;
  final List<LocalPage> pages;
  final String? errorCode;
  final String? errorMessage;
  final int errorNonce;

  LiveComposing copyWith({
    PaperSource? source,
    PaperMarkingStatus? markingStatus,
    List<LocalPage>? pages,
    String? errorCode,
    String? errorMessage,
    bool clearError = false,
    int? errorNonce,
  }) => LiveComposing(
    source: source ?? this.source,
    markingStatus: markingStatus ?? this.markingStatus,
    pages: pages ?? this.pages,
    errorCode: clearError ? null : (errorCode ?? this.errorCode),
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    errorNonce: errorNonce ?? this.errorNonce,
  );
}

final class LiveUploading extends LivePaperState {
  const LiveUploading({
    required this.requestId,
    required this.source,
    required this.markingStatus,
    required this.pages,
    required this.phase,
    required this.uploadedPages,
    this.paperId,
  });

  final int requestId;
  final PaperSource source;
  final PaperMarkingStatus markingStatus;
  final List<LocalPage> pages;
  final LiveUploadPhase phase;
  final int uploadedPages;
  final String? paperId;
}

final class LiveReviewing extends LivePaperState {
  const LiveReviewing({
    required this.paper,
    required this.localPages,
    this.reviewedCandidateIds = const {},
    this.activity = const ReviewIdle(),
    this.errorCode,
    this.errorMessage,
    this.errorNonce = 0,
  });

  final RemotePaper paper;
  final List<LocalPage> localPages;
  final Set<String> reviewedCandidateIds;
  final ReviewActivity activity;
  final String? errorCode;
  final String? errorMessage;
  final int errorNonce;

  List<RemoteCandidate> get unreviewedCandidates => paper.candidates
      .where(
        (c) =>
            c.reviewState == CandidateReviewState.needsReview &&
            !reviewedCandidateIds.contains(c.candidateId),
      )
      .toList(growable: false);

  bool get canConfirm =>
      activity is ReviewIdle &&
      paper.candidates.isNotEmpty &&
      unreviewedCandidates.isEmpty;
}

final class LiveDiagnosing extends LivePaperState {
  const LiveDiagnosing({
    required this.requestId,
    required this.paper,
    required this.results,
    required this.completedCount,
    required this.totalCount,
  });

  final int requestId;
  final RemotePaper paper;
  final Map<String, CandidateDiagnosisResult> results;
  final int completedCount;
  final int totalCount;
}

final class LiveCompleted extends LivePaperState {
  const LiveCompleted({
    required this.paper,
    required this.results,
    this.retryingCandidateIds = const {},
  });

  final RemotePaper paper;
  final Map<String, CandidateDiagnosisResult> results;
  final Set<String> retryingCandidateIds;

  bool canRetry(String id) =>
      results[id] is CandidateDiagnosisDegraded &&
      !retryingCandidateIds.contains(id);

  bool ownsRetry(RemotePaper owner, String id) =>
      identical(paper, owner) && retryingCandidateIds.contains(id);

  bool get needsRepair =>
      results.values.whereType<CandidateDiagnosisReady>().any(
        (result) => result.diagnosis.lessons.contains(LivePaperLesson.bisector),
      );

  bool canAddRepairTo(Paper? active) =>
      active?.remotePaperId == paper.paperId &&
      active?.remoteNeedsRepair != true &&
      needsRepair;

  bool get hasDegraded =>
      results.values.any((result) => result is CandidateDiagnosisDegraded);
}

final class LiveRecoverableError extends LivePaperState {
  const LiveRecoverableError({
    required this.kind,
    required this.code,
    required this.message,
    required this.fallbackState,
  });

  final LiveFailureKind kind;
  final String code;
  final String message;
  final LivePaperState fallbackState;
}

final class InvalidLivePaperTransitionException implements Exception {
  const InvalidLivePaperTransitionException(this.message);
  final String message;
  @override
  String toString() => 'InvalidLivePaperTransitionException: $message';
}
