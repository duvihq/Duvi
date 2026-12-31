import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/study_plan.dart';
import '../settings/auth_session.dart';
import '../settings/settings_models.dart';
import 'live_diagnosis_models.dart';
import 'live_paper_http.dart';
import 'live_paper_models.dart';
import 'live_paper_ports.dart';
import 'live_paper_workflow.dart';

typedef PaperCapturePortFactory = PaperCapturePort Function(String accessToken);
typedef AttemptDiagnosisPortFactory = AttemptDiagnosisPort Function(
  String accessToken,
);

final paperCapturePortFactoryProvider = Provider<PaperCapturePortFactory>((
  ref,
) {
  final endpoints = ref.watch(runtimeEndpointsProvider);
  final client = ref.watch(httpClientProvider);
  return (token) {
    final origin = endpoints.apiOrigin;
    if (origin == null) {
      throw const PaperProtocolException(
        'unconfigured',
        'API origin is not configured',
      );
    }
    return HttpPaperCapturePort(client, origin, token);
  };
});

final attemptDiagnosisPortFactoryProvider =
    Provider<AttemptDiagnosisPortFactory>((ref) {
      final endpoints = ref.watch(runtimeEndpointsProvider);
      final client = ref.watch(httpClientProvider);
      return (token) {
        final origin = endpoints.apiOrigin;
        if (origin == null) {
          throw const PaperProtocolException(
            'unconfigured',
            'API origin is not configured',
          );
        }
        return HttpAttemptDiagnosisPort(client, origin, token);
      };
    });

final paperPhotoPickerProvider = Provider<PaperPhotoPicker>(
  (_) => const ImagePickerPaperPhotoPicker(),
);

final paperClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

sealed class ConsentCheckOutcome {
  const ConsentCheckOutcome();
}

final class ConsentCheckAllowed extends ConsentCheckOutcome {
  const ConsentCheckAllowed();
}

final class ConsentCheckAuthExpired extends ConsentCheckOutcome {
  const ConsentCheckAuthExpired();
}

final class ConsentCheckBlocked extends ConsentCheckOutcome {
  const ConsentCheckBlocked({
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

  ConsentDenied denial(int requestId) => ConsentDenied(
    requestId: requestId,
    reason: reason,
    consentVersion: consentVersion,
    consentRole: consentRole,
    guardianConsentAge: guardianConsentAge,
    errorCode: errorCode,
  );
}

Future<ConsentCheckOutcome> grantStudentConsent(
  IdentityAccount account,
  String version,
) async {
  try {
    await account.studentConsent(version, ConsentDecision.granted);
    return const ConsentCheckAllowed();
  } on SettingsProblem catch (problem) {
    if (problem.code == 'authentication_required') {
      return const ConsentCheckAuthExpired();
    }
    return ConsentCheckBlocked(
      reason: ConsentBlockReason.studentConsentRequired,
      consentVersion: version,
      errorCode: problem.code,
    );
  } on Object {
    return const ConsentCheckBlocked(
      reason: ConsentBlockReason.identityUnavailable,
      errorCode: 'network',
    );
  }
}

Future<ConsentCheckOutcome> evaluateStudentConsent(
  IdentityAccount account,
) async {
  try {
    final policy = await account.policy();
    if (!policy.roles.contains(AccountRole.student)) {
      return ConsentCheckBlocked(
        reason: ConsentBlockReason.notStudentRole,
        consentVersion: policy.consentVersion,
      );
    }
    final profile = await account.profile();
    if (profile == null) {
      return ConsentCheckBlocked(
        reason: ConsentBlockReason.profileMissing,
        consentVersion: policy.consentVersion,
        guardianConsentAge: policy.guardianConsentAge,
      );
    }
    if (!profile.consentCurrent) {
      return ConsentCheckBlocked(
        reason: profile.consentRole == AccountRole.guardian
            ? ConsentBlockReason.guardianConsentRequired
            : ConsentBlockReason.studentConsentRequired,
        consentVersion: policy.consentVersion,
        consentRole: profile.consentRole,
        guardianConsentAge: policy.guardianConsentAge,
      );
    }
    return const ConsentCheckAllowed();
  } on SettingsProblem catch (problem) {
    if (problem.code == 'authentication_required') {
      return const ConsentCheckAuthExpired();
    }
    return ConsentCheckBlocked(
      reason: ConsentBlockReason.identityUnavailable,
      errorCode: problem.code,
    );
  } on Object {
    return const ConsentCheckBlocked(
      reason: ConsentBlockReason.identityUnavailable,
      errorCode: 'network',
    );
  }
}

sealed class SingleDiagnosisOutcome {
  const SingleDiagnosisOutcome();
}

final class SingleDiagnosisResult extends SingleDiagnosisOutcome {
  const SingleDiagnosisResult(this.result);
  final CandidateDiagnosisResult result;
}

final class SingleDiagnosisAuthExpired extends SingleDiagnosisOutcome {
  const SingleDiagnosisAuthExpired();
}

final class SingleDiagnosisConsentRevoked extends SingleDiagnosisOutcome {
  const SingleDiagnosisConsentRevoked();
}

Future<SingleDiagnosisOutcome> diagnoseCandidateAttempt({
  required AttemptDiagnosisPort port,
  required String paperId,
  required RemoteCandidate candidate,
}) async {
  final questionLatex = candidate.displayQuestion.trim();
  final stepLatex = candidate.studentHandwritingLatex.trim();
  final nodeIds = inferCandidateNodeIds(candidate);
  if (nodeIds.isEmpty) {
    return const SingleDiagnosisResult(CandidateDiagnosisUnmatched());
  }
  try {
    final diagnosis = await port.diagnoseAttempt(
      paperId: paperId,
      candidateId: candidate.candidateId,
      questionLatex: questionLatex,
      studentStepLatex: stepLatex,
      teacherMark: candidate.teacherMark,
      nodeIds: nodeIds,
    );
    return SingleDiagnosisResult(
      validateDiagnosisAgainstAttempt(
        diagnosis,
        questionLatex: questionLatex,
        studentStepLatex: stepLatex,
        teacherMark: candidate.teacherMark,
        requestedNodeIds: nodeIds,
      ),
    );
  } on PaperProtocolException catch (error) {
    if (error.code == 'authentication_required') {
      return const SingleDiagnosisAuthExpired();
    }
    if (error.code == 'paper_consent_required') {
      return const SingleDiagnosisConsentRevoked();
    }
    return SingleDiagnosisResult(
      CandidateDiagnosisDegraded(code: error.code, message: error.message),
    );
  } on Object {
    return const SingleDiagnosisResult(
      CandidateDiagnosisDegraded(
        code: 'network_error',
        message: 'Diagnosis request failed',
      ),
    );
  }
}

({
  Map<String, CandidateDiagnosisResult> initialResults,
  List<RemoteCandidate> toDiagnose,
})
prepareDiagnosisBatch(RemotePaper confirmed) {
  final initial = <String, CandidateDiagnosisResult>{};
  final queue = <RemoteCandidate>[];
  for (final candidate in confirmed.candidates) {
    if (candidate.teacherMark == Mark.correct) {
      initial[candidate.candidateId] = const CandidateDiagnosisTeacherCorrect();
    } else if (candidate.studentHandwritingLatex.trim().isEmpty ||
        candidate.displayQuestion.trim().isEmpty) {
      initial[candidate.candidateId] = const CandidateDiagnosisSkippedBlank();
    } else if (inferCandidateNodeIds(candidate).isEmpty) {
      initial[candidate.candidateId] = const CandidateDiagnosisUnmatched();
    } else {
      initial[candidate.candidateId] = const CandidateDiagnosisPending();
      queue.add(candidate);
    }
  }
  return (initialResults: initial, toDiagnose: queue);
}

Future<RemotePaper?> executeUploadAndRecognize({
  required PaperCapturePort port,
  required PaperSource source,
  required PaperMarkingStatus markingStatus,
  required List<LocalPage> pages,
  required String fallbackDevice,
  required DateTime capturedAt,
  required bool Function() isActive,
  required void Function(
    LiveUploadPhase phase,
    int uploadedPages,
    String? paperId,
  )
  onProgress,
}) async {
  final created = await port.createPaper(
    source: source,
    markingStatus: markingStatus,
    device: pages.first.device.isEmpty ? fallbackDevice : pages.first.device,
    capturedAt: capturedAt,
  );
  if (!isActive()) return null;
  onProgress(LiveUploadPhase.uploadingPage, 0, created.paperId);
  for (var i = 0; i < pages.length; i++) {
    if (!isActive()) return null;
    final page = pages[i];
    await port.uploadPage(
      paperId: created.paperId,
      pageNumber: i + 1,
      origin: page.origin,
      contentType: page.contentType,
      bytes: page.bytes,
      device: page.device,
      capturedAt: page.capturedAt,
    );
    if (!isActive()) return null;
    onProgress(LiveUploadPhase.uploadingPage, i + 1, created.paperId);
  }
  onProgress(LiveUploadPhase.recognizing, pages.length, created.paperId);
  return port.recognizePaper(created.paperId);
}

sealed class DiagnosisBatchOutcome {
  const DiagnosisBatchOutcome();
}

final class DiagnosisBatchCompleted extends DiagnosisBatchOutcome {
  const DiagnosisBatchCompleted();
}

final class DiagnosisBatchInterrupted extends DiagnosisBatchOutcome {
  const DiagnosisBatchInterrupted();
}

final class DiagnosisBatchAuthExpired extends DiagnosisBatchOutcome {
  const DiagnosisBatchAuthExpired();
}

final class DiagnosisBatchConsentRevoked extends DiagnosisBatchOutcome {
  const DiagnosisBatchConsentRevoked();
}

Future<DiagnosisBatchOutcome> executeDiagnosisBatch({
  required AttemptDiagnosisPort port,
  required String paperId,
  required List<RemoteCandidate> queue,
  required bool Function() isActive,
  required void Function(String candidateId, CandidateDiagnosisResult result)
  onUpdate,
}) async {
  for (final candidate in queue) {
    if (!isActive()) return const DiagnosisBatchInterrupted();
    onUpdate(candidate.candidateId, const CandidateDiagnosisRunning());
    final outcome = await diagnoseCandidateAttempt(
      port: port,
      paperId: paperId,
      candidate: candidate,
    );
    if (!isActive()) return const DiagnosisBatchInterrupted();
    switch (outcome) {
      case SingleDiagnosisAuthExpired():
        return const DiagnosisBatchAuthExpired();
      case SingleDiagnosisConsentRevoked():
        return const DiagnosisBatchConsentRevoked();
      case SingleDiagnosisResult(:final result):
        onUpdate(candidate.candidateId, result);
    }
  }
  return const DiagnosisBatchCompleted();
}

Paper studyPaperFromRemote(LiveCompleted completed) {
  final paper = completed.paper;
  return Paper(
    paper.source,
    [
      for (final c in paper.candidates)
        Entry(
          c.displayQuestion,
          c.studentHandwritingLatex,
          c.teacherMark,
          page: c.pageNumber,
        ),
    ],
    remotePaperId: paper.paperId,
    remoteNeedsRepair: completed.needsRepair,
  );
}

final class SignedAssetCache {
  final Map<String, ({SignedPaperAsset asset, DateTime expiresAt})> _entries =
      {};

  SignedPaperAsset? get(String paperId, LogicalAsset asset, DateTime now) {
    final hit = _entries['$paperId:${asset.cacheKey}'];
    return hit != null && now.isBefore(hit.expiresAt) ? hit.asset : null;
  }

  void put(
    String paperId,
    LogicalAsset asset,
    SignedPaperAsset signed,
    DateTime now,
  ) {
    _entries['$paperId:${asset.cacheKey}'] = (
      asset: signed,
      expiresAt: now.add(
        Duration(seconds: (signed.expiresInSeconds - 10).clamp(5, 300)),
      ),
    );
  }

  void clear() => _entries.clear();
}
