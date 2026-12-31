import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/desk_zh.dart';
import '../../l10n/lesson_zh.dart';
import '../../l10n/live_paper_zh.dart';
import '../../l10n/paper_zh.dart';
import '../../ui/accordion.dart';
import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import '../desk/plan.dart';
import '../desk/study_controller.dart';
import '../lesson/geometry.dart';
import 'diagnosis.dart';
import 'instant_paper_controller.dart';
import 'instant_paper_review.dart';
import 'l10n/instant_paper_zh.dart';
import 'live_paper_controller.dart';
import 'live_paper_workflow.dart';
import 'live_results_view.dart';

class _UnavailableReport extends StatelessWidget {
  const _UnavailableReport();

  @override
  Widget build(BuildContext context) => Detail(
    PaperZh.diagnosis,
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(InstantPaperZh.unavailable, style: body),
            gap16,
            FilledButton(
              onPressed: () => context.go('/capture'),
              child: const Text(Zh.navCapture),
            ),
          ],
        ),
      ),
    ),
  );
}

class Results extends ConsumerWidget {
  const Results({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(studyProvider);
    final paper = day.paper;
    final liveState = ref.watch(livePaperProvider);
    if (paper?.remotePaperId case final remoteId?) {
      if (liveState is LiveCompleted && liveState.paper.paperId == remoteId) {
        return LiveResultsView(
          day: day,
          paper: liveState.paper,
          results: liveState.results,
          retryingCandidateIds: liveState.retryingCandidateIds,
        );
      }
      if (liveState is LiveDiagnosing && liveState.paper.paperId == remoteId) {
        return LiveResultsView(
          day: day,
          paper: liveState.paper,
          results: liveState.results,
          retryingCandidateIds: const {},
          diagnosingProgress: (
            done: liveState.completedCount,
            total: liveState.totalCount,
          ),
        );
      }
      return const _UnavailableReport();
    }
    if (paper?.origin == PaperOrigin.byok) {
      final current = ref.watch(instantPaperProvider);
      if (current is! InstantPaperAnalyzed ||
          !identical(current.paper, paper)) {
        return const _UnavailableReport();
      }
      return Detail(
        PaperZh.diagnosis,
        child: Pair(
          main: InstantPaperReview(
            current,
            onRestart: () => context.go('/capture'),
          ),
          side: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Panel(
                child: Text(InstantPaperZh.providerReminder, style: body),
              ),
              if (day.previous != null) ...[gap16, Changes(day)],
              if (current.paper.source == PaperSource.homework) ...[
                gap16,
                TextButton(
                  onPressed: () => context.push('/school'),
                  child: const Text(Zh.school),
                ),
              ],
            ],
          ),
        ),
      );
    }
    if (paper == null) {
      return const Detail(
        PaperZh.diagnosis,
        child: Center(child: Text(PaperZh.noPaper)),
      );
    }
    final wrong = paper.entries.where((e) => e.mark == Mark.wrong).length;
    final firstError = paper.indexed
        .where((row) => diagnose(row.$2) == Finding.midpoint)
        .firstOrNull
        ?.$1;
    final plan = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (day.previous != null) Changes(day),
        gap16,
        Wrap(
          spacing: 12,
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
    final support = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (firstError != null) ...[const Diagram(), gap16],
        plan,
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
                      PaperZh.summary(paper.entries.length, wrong),
                    ),
                    if (paper.isSample)
                      const Label(LivePaperZh.sampleBadge, color: sun)
                    else
                      const Label(LivePaperZh.manualBadge),
                  ],
                ),
                gap16,
                if (!split) ...[plan, gap16],
                for (final (i, e) in paper.indexed) ...[
                  Panel(
                    padding: 16,
                    child: Accordion(
                      title: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Text(PaperZh.question(i + 1), style: strong),
                          Label(
                            PaperZh.markLabel(e.mark),
                            color: switch (e.mark) {
                              Mark.wrong => sun,
                              Mark.correct => const Color(0xffe1fbf3),
                              Mark.unknown => const Color(0xfff6f8ff),
                            },
                          ),
                        ],
                      ),
                      shape: const Border(),
                      initiallyExpanded:
                          i == (firstError ?? paper.indexed.first.$1),
                      children: [
                        _Finding(e, i),
                        if (!split && i == firstError) const Diagram(),
                      ],
                    ),
                  ),
                  gap8,
                ],
              ],
            ),
            side: split ? support : const SizedBox.shrink(),
          );
        },
      ),
    );
  }
}

class _Finding extends ConsumerWidget {
  const _Finding(this.entry, this.index);
  final Entry entry;
  final int index;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finding = diagnose(entry);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StudyText(entry.prompt, style: body),
        gap16,
        Panel(
          color: const Color(0xfffff7de),
          padding: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(PaperZh.evidence, style: caption),
              gap8,
              StudyText('“${entry.step}”', style: strong),
            ],
          ),
        ),
        gap16,
        if (finding == Finding.midpoint) ...[
          const Label(PaperZh.tag, color: sun),
          gap8,
          const Text(PaperZh.node, style: strong),
          gap8,
          const StudyText(PaperZh.cause),
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: () => context.push('/lesson/repair'),
                child: const Text(LessonZh.explain),
              ),
              TextButton(
                onPressed: () => context.push('/lesson/model'),
                child: const Text(LessonZh.model),
              ),
            ],
          ),
        ] else
          Text(switch (finding) {
            Finding.teacherCorrect =>
              midpointStep(entry) ? PaperZh.disagree : PaperZh.correct,
            Finding.normalized => PaperZh.right,
            Finding.manual => PaperZh.unknown,
            Finding.midpoint => throw StateError('Unexpected diagnosis'),
          }),
        gap8,
        TextButton(
          onPressed: () async {
            final result = await showDialog<String>(
              context: context,
              builder: (_) => const _Rejection(),
            );
            if (result == null || !context.mounted) return;
            ref
                .read(studyProvider.notifier)
                .report('D01-${index + 1}: $result');
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text(PaperZh.ack)));
          },
          child: const Text(PaperZh.feedback),
        ),
      ],
    );
  }
}

class _Rejection extends StatefulWidget {
  const _Rejection();
  @override
  State<_Rejection> createState() => _RejectionState();
}

class _RejectionState extends State<_Rejection> {
  String reason = '';
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text(PaperZh.feedback),
    content: TextField(
      autofillHints: null,
      maxLines: 3,
      maxLength: 250,
      onChanged: (value) => setState(() => reason = value.trim()),
      decoration: const InputDecoration(labelText: PaperZh.why),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text(Zh.close),
      ),
      FilledButton(
        onPressed: reason.isEmpty ? null : () => Navigator.pop(context, reason),
        child: const Text(PaperZh.send),
      ),
    ],
  );
}
