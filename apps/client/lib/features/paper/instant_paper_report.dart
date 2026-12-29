import '../../core/domain/study_plan.dart';
import '../../l10n/paper_zh.dart';
import '../byok/byok_client.dart';
import 'l10n/instant_paper_zh.dart';

enum PaperReviewDecision { keep, exclude }

enum PaperLesson { bisector, vectors, polynomials, fractions }

PaperLesson? _matchLesson(String label, String prompt) {
  final node = label.trim().toLowerCase();
  final lower = prompt.toLowerCase();
  final question = lower.replaceAll(RegExp(r'\s+'), '');
  final angle =
      InstantPaperZh.bisectorClues.any(question.contains) ||
      RegExp(r'\b(angle\s+bisector|bisects\s+(the\s+)?angle)\b')
          .hasMatch(lower);
  final vector =
      InstantPaperZh.vectorClues.any(question.contains) ||
      RegExp(r'\bvectors?\b').hasMatch(lower);
  final evidence = {
    if (angle && !InstantPaperZh.externalAngleClues.any(question.contains))
      PaperLesson.bisector,
    if (vector && !InstantPaperZh.unrelatedVectors.any(question.contains))
      PaperLesson.vectors,
    if (InstantPaperZh.polynomialClues.any(question.contains))
      PaperLesson.polynomials,
    if (InstantPaperZh.fractionClues.any(question.contains))
      PaperLesson.fractions,
  };
  final lesson = evidence.singleOrNull;
  if (lesson == null) return null;
  final matches = switch (lesson) {
    PaperLesson.bisector =>
      node == StudyTask.repair.nodeId ||
          node == 'angle-bisector-theorem' ||
          InstantPaperZh.bisectorNodes.contains(node),
    PaperLesson.vectors =>
      node == StudyTask.review.nodeId ||
          const {
            'plane-vector-linear-operations',
            'plane-vector-coordinate-operations',
            'plane-vector-dot-product-and-unit',
          }.contains(node) ||
          InstantPaperZh.vectorNodes.contains(node),
    PaperLesson.polynomials => InstantPaperZh.polynomialNodes.contains(node),
    PaperLesson.fractions => InstantPaperZh.fractionNodes.contains(node),
  };
  return matches ? lesson : null;
}

final class InstantPaperFinding {
  const InstantPaperFinding({
    required this.questionNumber,
    required this.prompt,
    required this.studentStep,
    required this.isWrong,
    required this.rootCause,
    required this.correctApproach,
    required this.knowledgeNode,
  });

  final String questionNumber;
  final String prompt;
  final String studentStep;
  final bool isWrong;
  final String rootCause;
  final String correctApproach;
  final String knowledgeNode;

  PaperLesson? get lesson =>
      isWrong ? _matchLesson(knowledgeNode, prompt) : null;
}

final class InstantPaperReport {
  const InstantPaperReport._({
    required this.source,
    required this.summary,
    required this.findings,
    this.decisions = const {},
    this.isSample = false,
  });

  factory InstantPaperReport.fromAnalysis(
    PaperSource source,
    AiPaperAnalysis analysis,
  ) {
    if (analysis.findings.isEmpty) {
      throw const FormatException('Missing paper findings.');
    }
    return InstantPaperReport._(
      source: source,
      summary: analysis.summary,
      findings: List.unmodifiable([
        for (final f in analysis.findings)
          InstantPaperFinding(
            questionNumber: f.questionNumber,
            prompt: f.prompt,
            studentStep: f.studentStep,
            isWrong: f.isWrong,
            rootCause: f.rootCause,
            correctApproach: f.correctApproach,
            knowledgeNode: f.knowledgeNode,
          ),
      ]),
    );
  }

  factory InstantPaperReport.sample(PaperSource source) {
    final first = PaperZh.question(1);
    final findings = [
      InstantPaperFinding(
        questionNumber: first,
        prompt: PaperZh.samplePrompt,
        studentStep: PaperZh.sampleStep,
        isWrong: true,
        rootCause: PaperZh.cause,
        correctApproach: InstantPaperZh.sampleApproach,
        knowledgeNode: InstantPaperZh.sampleBisector,
      ),
      InstantPaperFinding(
        questionNumber: PaperZh.question(2),
        prompt: PaperZh.sampleVector,
        studentStep: PaperZh.sampleVectorStep,
        isWrong: false,
        rootCause: InstantPaperZh.sampleVectorFinding,
        correctApproach: InstantPaperZh.sampleVectorApproach,
        knowledgeNode: InstantPaperZh.sampleVector,
      ),
    ];
    return InstantPaperReport._(
      source: source,
      summary: InstantPaperZh.sampleSummary(findings.length),
      isSample: true,
      findings: List.unmodifiable(findings),
      decisions: Map.unmodifiable({first: PaperReviewDecision.keep}),
    );
  }

  final PaperSource source;
  final bool isSample;
  final String summary;
  final List<InstantPaperFinding> findings;
  final Map<String, PaperReviewDecision> decisions;
  int get flagged => findings.where((item) => item.isWrong).length;
  int get pending => flagged - decisions.length;
  Iterable<InstantPaperFinding> get retained => findings.where(
    (item) => decisions[item.questionNumber] == PaperReviewDecision.keep,
  );
  List<String> get weakNodes =>
      retained.map((item) => item.knowledgeNode).toSet().toList();
  bool get canConfirm => pending == 0 && retained.isNotEmpty;
  bool get needsRepair =>
      retained.any((item) => item.lesson == PaperLesson.bisector);

  InstantPaperReport review(
    InstantPaperFinding item,
    PaperReviewDecision decision,
  ) {
    if (isSample || !item.isWrong || !findings.contains(item)) {
      throw ArgumentError(
        'Only flagged findings in this report can be reviewed.',
      );
    }
    return InstantPaperReport._(
      source: source,
      summary: summary,
      findings: findings,
      decisions: Map.unmodifiable({
        ...decisions,
        item.questionNumber: decision,
      }),
    );
  }

  InstantPaperReport forSession() {
    if (!canConfirm) throw StateError('No confirmed report.');
    if (isSample) return this;
    final kept = retained.toList(growable: false);
    return InstantPaperReport._(
      source: source,
      summary: InstantPaperZh.keptSummary(kept.length),
      findings: List.unmodifiable(kept),
      decisions: Map.unmodifiable({
        for (final item in kept) item.questionNumber: PaperReviewDecision.keep,
      }),
    );
  }

  Paper toStudyPaper() {
    if (!canConfirm) throw StateError('No confirmed report.');
    final entries = [
      for (final item in isSample ? findings : retained)
        Entry(
          item.prompt,
          item.studentStep,
          // A learner's choice to practise is never a teacher mark.
          isSample ? (item.isWrong ? Mark.wrong : Mark.correct) : Mark.unknown,
        ),
    ];
    return isSample
        ? Paper(source, entries, remoteNeedsRepair: needsRepair, isSample: true)
        : Paper.byok(source, entries, needsRepair: needsRepair);
  }
}
