import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/live_paper_zh.dart';
import '../../l10n/paper_zh.dart';
import '../../ui/motion.dart';
import '../../ui/studio.dart';
import 'live_candidate_card.dart';
import 'live_paper_controller.dart';
import 'live_paper_models.dart';
import 'live_paper_workflow.dart';
import 'live_review_dialogs.dart';

class LiveReviewSection extends ConsumerWidget {
  const LiveReviewSection({
    super.key,
    required this.state,
    required this.split,
    required this.onConfirmed,
  });

  final LiveReviewing state;
  final bool split;
  final VoidCallback onConfirmed;

  Future<void> _confirm(BuildContext context, WidgetRef ref) async {
    final ok = await ref.read(livePaperProvider.notifier).confirmAndDiagnose();
    if (ok && context.mounted) onConfirmed();
  }

  Future<void> _openAddDialog(BuildContext context, WidgetRef ref) async {
    final maxPage = state.paper.pages.isEmpty ? 1 : state.paper.pages.length;
    final nextNumber = '${state.paper.candidates.length + 1}';
    final draft = await showDialog<ManualCandidateDraft>(
      context: context,
      builder: (_) => AddCandidateDialog(
        defaultQuestionNumber: nextNumber,
        maxPageNumber: maxPage,
      ),
    );
    if (draft == null || !context.mounted) return;
    await ref
        .read(livePaperProvider.notifier)
        .addCandidate(
          questionNumber: draft.questionNumber,
          pageNumber: draft.pageNumber,
          printedText: draft.printedText,
          formulaLatex: draft.formulaLatex,
          studentHandwritingLatex: draft.handwritingLatex,
          teacherMark: draft.teacherMark,
        );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(livePaperProvider.notifier);
    final paper = state.paper;
    final recognition = paper.recognition;
    final degraded =
        recognition != null && (recognition.degraded || !recognition.available);
    final busy = state.activity is! ReviewIdle;
    final confirming = state.activity is ReviewConfirming;
    final unreviewedCount = state.unreviewedCandidates.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SectionHeading(LivePaperZh.reviewTitle),
                        Label(LivePaperZh.liveBadge, color: mint),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: busy ? null : controller.startNewDraft,
                    child: const Text(LivePaperZh.startNewPaper),
                  ),
                ],
              ),
              gap8,
              const Text(LivePaperZh.reviewSubtitle, style: caption),
              gap8,
              Text(
                LivePaperZh.reviewSummary(
                  paper.candidates.length,
                  unreviewedCount,
                ),
                style: strong,
              ),
              if (recognition != null) ...[
                gap8,
                Text(
                  LivePaperZh.traceIdLabel(recognition.traceId),
                  style: caption,
                ),
              ],
              gap16,
              const Text(PaperZh.source, style: strong),
              gap8,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final source in PaperSource.values)
                    ChoiceChip(
                      label: Text(PaperZh.sources[source.index]),
                      selected: paper.source == source,
                      selectedColor: mint,
                      onSelected: busy
                          ? null
                          : (_) => controller.updateReviewSource(source),
                    ),
                ],
              ),
              gap16,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: busy ? null : () => _confirm(context, ref),
                    child: Text(
                      confirming
                          ? LivePaperZh.confirming
                          : LivePaperZh.confirmAndDiagnose,
                    ),
                  ),
                  OutlinedButton(
                    onPressed: busy ? null : () => _openAddDialog(context, ref),
                    child: const Text('+ ${LivePaperZh.addManualCandidate}'),
                  ),
                  TextButton(
                    onPressed: busy ? null : controller.retryRecognition,
                    child: const Text(LivePaperZh.retryRecognition),
                  ),
                ],
              ),
              if (busy) ...[
                gap8,
                DelayedProgressIndicator(
                  statusLabel: confirming
                      ? LivePaperZh.confirming
                      : LivePaperZh.savingCandidate,
                ),
              ],
              if (state.errorCode case final code?) ...[
                gap8,
                Semantics(
                  key: ValueKey(state.errorNonce),
                  container: true,
                  liveRegion: true,
                  child: Text(
                    LivePaperZh.errorMessageForCode(code),
                    style: body,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (degraded) ...[
          gap16,
          const MotionReveal(
            child: Panel(
              color: Color(0xfffff7de),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeading(
                    LivePaperZh.degradedRecognitionTitle,
                    style: strong,
                    level: 3,
                  ),
                  gap8,
                  Text(LivePaperZh.degradedRecognitionBody, style: body),
                ],
              ),
            ),
          ),
        ],
        gap16,
        for (final (i, candidate) in paper.candidates.indexed) ...[
          LiveCandidateCard(
            key: ValueKey(candidate.candidateId),
            paperId: paper.paperId,
            candidate: candidate,
            initiallyExpanded:
                i == 0 ||
                candidate.reviewState == CandidateReviewState.needsReview,
            reviewed: state.reviewedCandidateIds.contains(
              candidate.candidateId,
            ),
            busy: busy,
          ),
          gap8,
        ],
      ],
    );
  }
}
