import '../../core/domain/study_plan.dart';
import '../settings/settings_models.dart';
import 'live_diagnosis_models.dart';
import 'live_paper_models.dart';
import 'live_paper_states.dart';

sealed class LivePaperEvent {
  const LivePaperEvent();
}

final class LiveSessionCleared extends LivePaperEvent {
  const LiveSessionCleared({this.noticeCode});
  final String? noticeCode;
}

final class StartConsentCheck extends LivePaperEvent {
  const StartConsentCheck({required this.requestId});
  final int requestId;
}

final class ConsentVerified extends LivePaperEvent {
  const ConsentVerified({required this.requestId});
  final int requestId;
}

final class ConsentDenied extends LivePaperEvent {
  const ConsentDenied({
    required this.requestId,
    required this.reason,
    this.consentVersion,
    this.consentRole,
    this.guardianConsentAge,
    this.errorCode,
  });

  final int requestId;
  final ConsentBlockReason reason;
  final String? consentVersion;
  final AccountRole? consentRole;
  final int? guardianConsentAge;
  final String? errorCode;
}

final class ConsentRevokedMidFlow extends LivePaperEvent {
  const ConsentRevokedMidFlow();
}

final class UpdateDraftMetadata extends LivePaperEvent {
  const UpdateDraftMetadata({this.source, this.markingStatus});
  final PaperSource? source;
  final PaperMarkingStatus? markingStatus;
}

final class AddDraftPages extends LivePaperEvent {
  const AddDraftPages(this.pages);
  final List<LocalPage> pages;
}

final class RemoveDraftPage extends LivePaperEvent {
  const RemoveDraftPage(this.index);
  final int index;
}

final class ReorderDraftPage extends LivePaperEvent {
  const ReorderDraftPage(this.fromIndex, this.toIndex);
  final int fromIndex;
  final int toIndex;
}

final class SetDraftError extends LivePaperEvent {
  const SetDraftError({required this.code, required this.message});
  final String code;
  final String message;
}

final class BeginUploadAndRecognize extends LivePaperEvent {
  const BeginUploadAndRecognize({required this.requestId});
  final int requestId;
}

final class UploadProgressUpdated extends LivePaperEvent {
  const UploadProgressUpdated({
    required this.requestId,
    required this.phase,
    required this.uploadedPages,
    this.paperId,
  });

  final int requestId;
  final LiveUploadPhase phase;
  final int uploadedPages;
  final String? paperId;
}

final class RecognitionFinished extends LivePaperEvent {
  const RecognitionFinished({required this.requestId, required this.paper});
  final int requestId;
  final RemotePaper paper;
}

final class BeginReviewMutation extends LivePaperEvent {
  const BeginReviewMutation({required this.requestId, this.candidateId});
  final int requestId;
  final String? candidateId;
}

final class ReviewPaperUpdated extends LivePaperEvent {
  const ReviewPaperUpdated({required this.requestId, required this.paper});

  final int requestId;
  final RemotePaper paper;
}

final class ToggleCandidateReviewed extends LivePaperEvent {
  const ToggleCandidateReviewed(this.candidateId);
  final String candidateId;
}

final class BeginConfirmPaper extends LivePaperEvent {
  const BeginConfirmPaper({required this.requestId});
  final int requestId;
}

final class RejectConfirmLocally extends LivePaperEvent {
  const RejectConfirmLocally({required this.code, required this.message});
  final String code;
  final String message;
}

final class PaperConfirmedStartDiagnosis extends LivePaperEvent {
  const PaperConfirmedStartDiagnosis({
    required this.requestId,
    required this.paper,
    required this.initialResults,
    required this.totalToDiagnose,
  });

  final int requestId;
  final RemotePaper paper;
  final Map<String, CandidateDiagnosisResult> initialResults;
  final int totalToDiagnose;
}

final class CandidateDiagnosisUpdated extends LivePaperEvent {
  const CandidateDiagnosisUpdated({
    required this.requestId,
    required this.candidateId,
    required this.result,
  });

  final int requestId;
  final String candidateId;
  final CandidateDiagnosisResult result;
}

final class DiagnosisBatchFinished extends LivePaperEvent {
  const DiagnosisBatchFinished({required this.requestId});
  final int requestId;
}

final class BeginRetryCandidateDiagnosis extends LivePaperEvent {
  const BeginRetryCandidateDiagnosis({required this.candidateId});
  final String candidateId;
}

final class FinishRetryCandidateDiagnosis extends LivePaperEvent {
  const FinishRetryCandidateDiagnosis({
    required this.candidateId,
    required this.result,
  });

  final String candidateId;
  final CandidateDiagnosisResult result;
}

final class LiveOperationFailed extends LivePaperEvent {
  const LiveOperationFailed({
    required this.requestId,
    required this.kind,
    required this.code,
    required this.message,
    this.unreviewedCandidateIds = const [],
  });

  final int requestId;
  final LiveFailureKind kind;
  final String code;
  final String message;
  final List<String> unreviewedCandidateIds;
}

final class RecoverToFallback extends LivePaperEvent {
  const RecoverToFallback();
}

final class StartNewPaperDraft extends LivePaperEvent {
  const StartNewPaperDraft();
}
