import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/accordion.dart';
import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import '../video/video_catalog.dart';
import 'instant_paper_controller.dart';
import 'instant_paper_photos.dart';
import 'instant_paper_report.dart';
import 'l10n/instant_paper_zh.dart';

class InstantPaperReview extends ConsumerWidget {
  const InstantPaperReview(this.result, {super.key, this.onRestart});
  final VoidCallback? onRestart;
  final InstantPaperResult result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = result.report;
    final sample = report.isSample;
    final controller = ref.read(instantPaperProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          color: const Color(0xffe7f6f4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const SectionHeading(InstantPaperZh.reportTitle),
                  Label(
                    sample
                        ? InstantPaperZh.sampleReportBadge
                        : InstantPaperZh.byokReportBadge,
                    color: sample ? sun : mint,
                  ),
                ],
              ),
              gap8,
              Text(report.summary, style: body),
              if (result case InstantPaperReviewing(:final pages)) ...[
                gap8,
                const Text(InstantPaperZh.reviewHint, style: caption),
                gap8,
                Accordion(
                  title: const Text(InstantPaperZh.original, style: strong),
                  shape: const Border(),
                  children: [InstantPaperPhotos(pages)],
                ),
              ],
              if (report.weakNodes.isNotEmpty) ...[
                gap16,
                const Text(InstantPaperZh.weakNodesTitle, style: caption),
                gap8,
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final node in report.weakNodes)
                      Label(node, color: Colors.white),
                  ],
                ),
              ],
              if (result is InstantPaperAnalyzed) ...[
                gap8,
                const Text(InstantPaperZh.recorded, style: caption),
              ],
              gap8,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (result is InstantPaperAnalyzed)
                    FilledButton(
                      onPressed: () => context.push('/plan'),
                      child: const Text(InstantPaperZh.openPlan),
                    ),
                  TextButton(
                    onPressed: () {
                      controller.reset();
                      onRestart?.call();
                    },
                    child: const Text(InstantPaperZh.reanalyzeNew),
                  ),
                ],
              ),
            ],
          ),
        ),
        gap16,
        const SectionHeading(InstantPaperZh.findingsTitle, style: strong),
        gap8,
        for (final item in report.findings) ...[
          _ItemPanel(
            key: ValueKey(item.questionNumber),
            item: item,
            sample: sample,
            decision: report.decisions[item.questionNumber],
            onReview: result is InstantPaperReviewing
                ? (decision) => controller.review(item, decision)
                : null,
          ),
          gap8,
        ],
        if (result is InstantPaperReviewing)
          _ConfirmPanel(
            report: report,
            onConfirm: () => controller.confirm(report),
          ),
      ],
    );
  }
}

class _ItemPanel extends StatelessWidget {
  const _ItemPanel({
    super.key,
    required this.item,
    required this.sample,
    required this.decision,
    required this.onReview,
  });

  final InstantPaperFinding item;
  final bool sample;
  final PaperReviewDecision? decision;
  final ValueChanged<PaperReviewDecision>? onReview;

  String get status {
    if (sample) {
      return item.isWrong
          ? InstantPaperZh.sampleWrong
          : InstantPaperZh.sampleCorrect;
    }
    if (!item.isWrong) return InstantPaperZh.correctBadge;
    return switch (decision) {
      PaperReviewDecision.keep => InstantPaperZh.kept,
      PaperReviewDecision.exclude => InstantPaperZh.excluded,
      null => InstantPaperZh.wrongBadge,
    };
  }

  @override
  Widget build(BuildContext context) {
    final excluded = decision == PaperReviewDecision.exclude;
    return Panel(
      padding: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SectionHeading(item.questionNumber, style: strong, level: 3),
              Label(status, color: item.isWrong && !excluded ? sun : paper),
              if (!excluded) Label(item.knowledgeNode),
            ],
          ),
          gap8,
          StudyText(item.prompt, style: body),
          gap8,
          const Text(InstantPaperZh.studentStepLabel, style: caption),
          StudyText(item.studentStep, style: strong),
          if (!excluded && item.isWrong) ...[
            gap8,
            const Text(InstantPaperZh.rootCauseLabel, style: caption),
            StudyText(item.rootCause, style: body),
            gap8,
            const Text(InstantPaperZh.approachLabel, style: caption),
            StudyText(item.correctApproach, style: body.copyWith(color: teal)),
          ],
          if (item.isWrong && onReview != null) ...[
            gap8,
            Wrap(
              spacing: 8,
              children: [
                for (final choice in PaperReviewDecision.values)
                  ChoiceChip(
                    label: Text(
                      choice == PaperReviewDecision.keep
                          ? InstantPaperZh.keep
                          : InstantPaperZh.exclude,
                    ),
                    selected: decision == choice,
                    selectedColor: mint,
                    onSelected: (_) => onReview!(choice),
                  ),
              ],
            ),
          ],
          if (decision == PaperReviewDecision.keep) ...[
            gap8,
            _LessonLinks(item.lesson),
          ],
        ],
      ),
    );
  }
}

class _LessonLinks extends StatelessWidget {
  const _LessonLinks(this.target);
  final PaperLesson? target;

  @override
  Widget build(BuildContext context) {
    final lesson = initialVideoCatalog()
        .where((entry) => entry.id == target?.name)
        .firstOrNull;
    if (lesson == null) {
      return const Text(InstantPaperZh.noMatch, style: caption);
    }
    final path = '/videos?lesson=${lesson.id}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(InstantPaperZh.related(lesson.title), style: strong),
        gap8,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              onPressed: () => context.push(path),
              child: const Text(InstantPaperZh.openVideo),
            ),
            if (lesson.exercises.isNotEmpty)
              TextButton(
                onPressed: () => context.push('$path&review=1'),
                child: const Text(InstantPaperZh.openPractice),
              ),
          ],
        ),
      ],
    );
  }
}

class _ConfirmPanel extends StatelessWidget {
  const _ConfirmPanel({required this.report, required this.onConfirm});
  final InstantPaperReport report;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final status = switch (report) {
      InstantPaperReport(pending: > 0) => InstantPaperZh.reviewProgress(
        report.decisions.length,
        report.flagged,
      ),
      InstantPaperReport(canConfirm: false) => InstantPaperZh.noChanges,
      InstantPaperReport(needsRepair: true) => InstantPaperZh.willRepair,
      InstantPaperReport() => InstantPaperZh.noRepair,
    };
    return Panel(
      padding: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(liveRegion: true, child: Text(status, style: body)),
          if (report.flagged > 0) ...[
            gap8,
            FilledButton(
              onPressed: report.canConfirm ? onConfirm : null,
              child: const Text(InstantPaperZh.confirm),
            ),
          ],
        ],
      ),
    );
  }
}
