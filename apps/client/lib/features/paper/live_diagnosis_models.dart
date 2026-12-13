import '../../core/domain/study_plan.dart';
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
}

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
  final text =
      '${candidate.printedText} ${candidate.formulaLatex} ${candidate.studentHandwritingLatex}'
          .toLowerCase();
  final nodes = <String>[];
  void add(String id) {
    if (!nodes.contains(id)) nodes.add(id);
  }

  if (text.contains('平分') ||
      text.contains('bisect') ||
      text.contains('triangle') ||
      text.contains('三角形') ||
      text.contains('中点')) {
    add('math.geometry.angle_bisector');
  }
  if (text.contains('向量') || text.contains('vector')) {
    add('math.vectors.operations');
  }
  if (text.contains('不等式') || text.contains('inequal')) {
    add('math.algebra.inequalities');
  }
  if (text.contains('函数') || text.contains('function')) {
    add('math.functions.concept');
  }
  if (text.contains('指数') || text.contains('对数') || text.contains('log')) {
    add('math.algebra.exponents');
  }
  if (text.contains('sin') ||
      text.contains('cos') ||
      text.contains('三角') ||
      text.contains('弧度')) {
    add('math.trigonometry.radians');
  }
  if (text.contains('复数') || text.contains('complex')) {
    add('math.algebra.complex_numbers');
  }
  if (text.contains('立体') || text.contains('棱') || text.contains('solid')) {
    add('math.geometry.solids');
  }
  if (text.contains('概率') || text.contains('probab')) {
    add('math.probability.events');
  }
  if (text.contains('统计') || text.contains('样本')) {
    add('math.statistics.sampling');
  }
  if (text.contains('集合') || text.contains('set')) {
    add('math.sets.concept');
  }
  if (nodes.isEmpty) {
    add('math.geometry.angle_bisector');
  }
  return List.unmodifiable(nodes.take(6));
}
