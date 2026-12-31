import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/desk_zh.dart';
import '../../l10n/live_paper_zh.dart';
import '../../l10n/paper_zh.dart';
import '../../ui/accordion.dart';
import '../../ui/motion.dart';
import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import '../desk/plan.dart';
import '../video/video_catalog.dart';
import 'l10n/live_diagnosis_zh.dart';
import 'live_diagnosis_models.dart';
import 'live_paper_controller.dart';
import 'live_paper_models.dart';

class LiveResultsView extends ConsumerWidget {
  const LiveResultsView({
    super.key,
    required this.day,
    required this.paper,
    required this.results,
    required this.retryingCandidateIds,
    this.diagnosingProgress,
  });

  final StudyDay day;
  final RemotePaper paper;
  final Map<String, CandidateDiagnosisResult> results;
  final Set<String> retryingCandidateIds;
  final ({int done, int total})? diagnosingProgress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wrongCount = paper.candidates
        .where((c) => c.teacherMark == Mark.wrong)
        .length;
    final firstInteresting = paper.candidates
        .where(
          (c) =>
              results[c.candidateId] is CandidateDiagnosisReady ||
              results[c.candidateId] is CandidateDiagnosisDegraded ||
              results[c.candidateId] is CandidateDiagnosisUnmatched,
        )
        .firstOrNull
        ?.candidateId;
    final planSupport = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (day.previous != null) Changes(day),
        gap16,
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: () => context.push('/plan'),
              child: const Text(PaperZh.plan),
            ),
            if (paper.source == PaperSource.homework)
              TextButton(
                onPressed: () => context.push('/school'),
                child: const Text(Zh.school),
              ),
          ],
        ),
      ],
    );
    return Detail(
      PaperZh.diagnosis,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final split = Pair.canSplit(context, constraints.maxWidth);
          return Pair(
            main: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SectionHeading(
                      PaperZh.summary(paper.candidates.length, wrongCount),
                    ),
                    const Label(LivePaperZh.liveResultBadge, color: mint),
                  ],
                ),
                if (paper.recognition case final run?) ...[
                  gap8,
                  Text(LivePaperZh.traceIdLabel(run.traceId), style: caption),
                ],
                if (diagnosingProgress case final progress?) ...[
                  gap16,
                  DelayedProgressIndicator(
                    statusLabel: LivePaperZh.diagnosingProgress(
                      progress.done,
                      progress.total,
                    ),
                    linear: true,
                  ),
                ],
                gap16,
                if (!split) ...[planSupport, gap16],
                for (final (i, candidate) in paper.candidates.indexed) ...[
                  Panel(
                    padding: 16,
                    child: Accordion(
                      shape: const Border(),
                      initiallyExpanded:
                          candidate.candidateId ==
                          (firstInteresting ??
                              (paper.candidates.isEmpty
                                  ? null
                                  : paper.candidates.first.candidateId)),
                      title: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Text(
                            '第 ${candidate.questionNumber} 题',
                            style: strong,
                          ),
                          if (results[candidate.candidateId]
                              is CandidateDiagnosisUnmatched)
                            const Label(LiveDiagnosisZh.unmatchedBadge),
                          Label(
                            PaperZh.markLabel(candidate.teacherMark),
                            color: switch (candidate.teacherMark) {
                              Mark.wrong => sun,
                              Mark.correct => const Color(0xffe1fbf3),
                              Mark.unknown => const Color(0xfff6f8ff),
                            },
                          ),
                        ],
                      ),
                      children: [
                        _LiveDiagnosisCardBody(
                          candidate: candidate,
                          result:
                              results[candidate.candidateId] ??
                              const CandidateDiagnosisPending(),
                          retrying: retryingCandidateIds.contains(
                            candidate.candidateId,
                          ),
                          onRetry: () => ref
                              .read(livePaperProvider.notifier)
                              .retryCandidateDiagnosis(candidate.candidateId),
                        ),
                      ],
                    ),
                  ),
                  if (i < paper.candidates.length - 1) gap8,
                ],
              ],
            ),
            side: split ? planSupport : const SizedBox.shrink(),
          );
        },
      ),
    );
  }
}

class _LiveDiagnosisCardBody extends StatelessWidget {
  const _LiveDiagnosisCardBody({
    required this.candidate,
    required this.result,
    required this.retrying,
    required this.onRetry,
  });

  final RemoteCandidate candidate;
  final CandidateDiagnosisResult result;
  final bool retrying;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      StudyText(candidate.displayQuestion, style: body),
      gap16,
      if (candidate.studentHandwritingLatex.trim().isNotEmpty) ...[
        Panel(
          color: paper,
          padding: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(PaperZh.answer, style: caption),
              gap8,
              StudyText(candidate.studentHandwritingLatex, style: body),
            ],
          ),
        ),
        gap16,
      ],
      switch (result) {
        CandidateDiagnosisPending() ||
        CandidateDiagnosisRunning() => DelayedProgressIndicator(
          statusLabel: retrying
              ? LivePaperZh.retryingDiagnosis
              : LivePaperZh.diagnosingTitle,
        ),
        CandidateDiagnosisTeacherCorrect() => const Text(
          LivePaperZh.teacherCorrectPreserved,
          style: body,
        ),
        CandidateDiagnosisUnmatched() => const Text(
          LiveDiagnosisZh.unmatched,
          style: body,
        ),
        CandidateDiagnosisSkippedBlank() => const Text(
          LivePaperZh.blankStepSkipped,
          style: body,
        ),
        final CandidateDiagnosisDegraded degraded => MotionReveal(
          child: Panel(
            color: const Color(0xfffff7de),
            padding: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeading(
                  LivePaperZh.diagnosisUnavailableTitle,
                  style: strong,
                  level: 3,
                ),
                gap8,
                Text(switch (degraded.code) {
                  'contradicts_teacher_mark' ||
                  'unknown_node_id' ||
                  'unquoted_evidence' => LivePaperZh.diagnosisRejectedBody,
                  _ => LivePaperZh.diagnosisUnavailableBody,
                }, style: body),
                if (degraded.fallback case final fallback?) ...[
                  gap8,
                  Text(
                    LivePaperZh.diagnosisTrace(fallback.traceId),
                    style: caption,
                  ),
                  gap8,
                  Text(
                    '${LivePaperZh.depthTitle}：${LivePaperZh.depthLabel(fallback.depth)} · ${fallback.depthReason}',
                    style: caption,
                  ),
                ],
                gap16,
                OutlinedButton(
                  onPressed: retrying ? null : onRetry,
                  child: Text(
                    retrying
                        ? LivePaperZh.retryingDiagnosis
                        : LivePaperZh.retryCandidateDiagnosis,
                  ),
                ),
              ],
            ),
          ),
        ),
        CandidateDiagnosisReady(:final diagnosis) => MotionReveal(
          child: _ReadyDiagnosisDetails(diagnosis: diagnosis),
        ),
      },
    ],
  );
}

class _ReadyDiagnosisDetails extends StatelessWidget {
  const _ReadyDiagnosisDetails({required this.diagnosis});

  final AttemptDiagnosis diagnosis;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(LivePaperZh.diagnosisTrace(diagnosis.traceId), style: caption),
      gap8,
      if (diagnosis.causes.isEmpty)
        const Text(LivePaperZh.noCauseFound, style: body)
      else
        for (final cause in diagnosis.causes) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Label(LivePaperZh.causeLabel(cause.cause), color: sun),
              Label('${(cause.confidence * 100).round()}%'),
            ],
          ),
          gap8,
          Panel(
            color: const Color(0xfffff7de),
            padding: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(LivePaperZh.quotedEvidenceTitle, style: caption),
                gap8,
                StudyText('“${cause.evidence}”', style: strong),
              ],
            ),
          ),
          gap8,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final node in cause.nodeIds)
                Label('${LivePaperZh.nodesTitle} · $node'),
            ],
          ),
          gap16,
        ],
      if (diagnosis.causes.isNotEmpty) ...[
        _LessonChoices(diagnosis.lessons),
        gap16,
      ],
      MotionStateBox(
        color: const Color(0xffe1fbf3),
        borderColor: edge,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${LivePaperZh.depthTitle} · ${LivePaperZh.depthLabel(diagnosis.depth)}',
              style: strong,
            ),
            gap8,
            Text(diagnosis.depthReason, style: body),
          ],
        ),
      ),
    ],
  );
}

class _LessonChoices extends StatelessWidget {
  const _LessonChoices(this.targets);

  final Set<LivePaperLesson> targets;

  @override
  Widget build(BuildContext context) {
    final lessons = initialVideoCatalog().where(
      (lesson) => targets.any((target) => lesson.id == target.name),
    );
    if (lessons.isEmpty) {
      return const Text(LiveDiagnosisZh.noLesson, style: caption);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          targets.contains(LivePaperLesson.bisector)
              ? LiveDiagnosisZh.repair
              : LiveDiagnosisZh.noRepair,
          style: caption,
        ),
        for (final lesson in lessons) ...[
          gap8,
          Text(LiveDiagnosisZh.related(lesson.title), style: strong),
          gap8,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => context.push('/videos?lesson=${lesson.id}'),
                child: const Text(LiveDiagnosisZh.watch),
              ),
              if (lesson.exercises.isNotEmpty)
                TextButton(
                  onPressed: () =>
                      context.push('/videos?lesson=${lesson.id}&review=1'),
                  child: const Text(LiveDiagnosisZh.practice),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
