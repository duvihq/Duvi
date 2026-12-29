import '../../core/domain/study_plan.dart';
import 'l10n/live_diagnosis_zh.dart';
import 'live_paper_models.dart';

enum DiagnosisErrorCause {
  conceptGap('concept_gap'),
  modelNotAcquired('model_not_acquired'),
  computationSlip('computation_slip'),
  misreading('misreading'),
  stepOmission('step_omission'),
  timePressure('time_pressure');

  const DiagnosisErrorCause(this.wireValue);
  final String wireValue;
}

enum ExplanationDepth {
  conceptRepair('concept_repair'),
  modelApplication('model_application'),
  competitionMethod('competition_method');

  const ExplanationDepth(this.wireValue);
  final String wireValue;
}

final class DiagnosisCause {
  const DiagnosisCause({
    required this.cause,
    required this.confidence,
    required this.evidence,
    required this.nodeIds,
  });

  final DiagnosisErrorCause cause;
  final double confidence;
  final String evidence;
  final List<String> nodeIds;
}

final class AttemptDiagnosis {
  final String traceId;
  const AttemptDiagnosis({
    required this.traceId,
    required this.available,
    required this.causes,
    required this.depth,
    required this.depthReason,
  });

  final bool available;
  final List<DiagnosisCause> causes;
  final ExplanationDepth depth;
  final String depthReason;

  Set<LivePaperLesson> get lessons {
    final nodes = causes.expand((cause) => cause.nodeIds).toSet();
    return {
      if (nodes.contains(StudyTask.repair.nodeId)) LivePaperLesson.bisector,
      if (nodes.contains(StudyTask.review.nodeId)) LivePaperLesson.vectors,
    };
  }
}

enum LivePaperLesson { bisector, vectors }

sealed class CandidateDiagnosisResult {
  const CandidateDiagnosisResult();
}

final class CandidateDiagnosisPending extends CandidateDiagnosisResult {
  const CandidateDiagnosisPending();
}

final class CandidateDiagnosisRunning extends CandidateDiagnosisResult {
  const CandidateDiagnosisRunning();
}

final class CandidateDiagnosisReady extends CandidateDiagnosisResult {
  const CandidateDiagnosisReady(this.diagnosis);
  final AttemptDiagnosis diagnosis;
}

final class CandidateDiagnosisDegraded extends CandidateDiagnosisResult {
  const CandidateDiagnosisDegraded({
    required this.code,
    required this.message,
    this.fallback,
  });

  final String code;
  final String message;
  final AttemptDiagnosis? fallback;
}

final class CandidateDiagnosisTeacherCorrect extends CandidateDiagnosisResult {
  const CandidateDiagnosisTeacherCorrect();
}

final class CandidateDiagnosisUnmatched extends CandidateDiagnosisResult {
  const CandidateDiagnosisUnmatched();
}

final class CandidateDiagnosisSkippedBlank extends CandidateDiagnosisResult {
  const CandidateDiagnosisSkippedBlank();
}

String normalizeQuotableText(String text) =>
    text.toLowerCase().trim().split(RegExp(r'\s+')).join(' ');

CandidateDiagnosisResult validateDiagnosisAgainstAttempt(
  AttemptDiagnosis diagnosis, {
  required String questionLatex,
  required String studentStepLatex,
  required Mark teacherMark,
  required List<String> requestedNodeIds,
}) {
  if (!diagnosis.available) {
    return CandidateDiagnosisDegraded(
      code: 'diagnosis_unavailable',
      message: 'Live diagnosis model unavailable',
      fallback: diagnosis,
    );
  }
  if (teacherMark == Mark.correct && diagnosis.causes.isNotEmpty) {
    return const CandidateDiagnosisDegraded(
      code: 'contradicts_teacher_mark',
      message: 'Rejected diagnosis that contradicted teacher marking',
    );
  }
  final allowedNodes = requestedNodeIds.toSet();
  final quotable = normalizeQuotableText('$questionLatex\n$studentStepLatex');
  for (final cause in diagnosis.causes) {
    if (!allowedNodes.containsAll(cause.nodeIds)) {
      return const CandidateDiagnosisDegraded(
        code: 'unknown_node_id',
        message: 'Rejected diagnosis naming an unrequested knowledge node',
      );
    }
    if (!quotable.contains(normalizeQuotableText(cause.evidence))) {
      return const CandidateDiagnosisDegraded(
        code: 'unquoted_evidence',
        message: 'Rejected diagnosis evidence not grounded in attempt text',
      );
    }
  }
  return CandidateDiagnosisReady(diagnosis);
}

List<String> inferCandidateNodeIds(RemoteCandidate candidate) {
  // Only the reviewed question is topic evidence. A student's mistaken step
  // may itself name a different concept.
  final text = candidate.displayQuestion.toLowerCase();
  final compact = text.replaceAll(RegExp(r'\s+'), '');
  bool matches(List<String> terms) => terms.any(compact.contains);
  final angle =
      matches(LiveDiagnosisZh.bisector) ||
      RegExp(r'\b(angle\s+bisector|bisects\s+(the\s+)?angle)\b').hasMatch(text);
  final vector =
      matches(LiveDiagnosisZh.vector) || RegExp(r'\bvectors?\b').hasMatch(text);
  final nodes = [
    if (angle && !matches(LiveDiagnosisZh.exterior)) StudyTask.repair.nodeId!,
    if (vector && !matches(LiveDiagnosisZh.unrelatedVector))
      StudyTask.review.nodeId!,
    if (matches(LiveDiagnosisZh.inequalities))
      Chapter.logicAndInequalities.firstNode,
    if (matches(LiveDiagnosisZh.functions)) Chapter.functions.firstNode,
    if (matches(LiveDiagnosisZh.exponents) ||
        RegExp(r'\b(log|ln)\b').hasMatch(text))
      Chapter.exponents.firstNode,
    if (matches(LiveDiagnosisZh.trigonometry) ||
        RegExp(r'\b(sin|cos|tan)\b').hasMatch(text))
      Chapter.trigonometry.firstNode,
    if (matches(LiveDiagnosisZh.complex)) Chapter.complex.firstNode,
    if (matches(LiveDiagnosisZh.solids)) Chapter.solids.firstNode,
    if (matches(LiveDiagnosisZh.probability)) Chapter.probability.firstNode,
    if (matches(LiveDiagnosisZh.statistics)) Chapter.statistics.firstNode,
    if (matches(LiveDiagnosisZh.sets) || RegExp(r'\bsets?\b').hasMatch(text))
      Chapter.sets.firstNode,
  ];
  return List.unmodifiable(nodes.take(6));
}
