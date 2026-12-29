import 'package:material_ui/material_ui.dart';

import '../../ui/accordion.dart';
import 'l10n/quiz_zh.dart';
import 'l10n/recall_zh.dart';
import 'quiz_drill.dart';
import 'quiz_drill_view.dart';
import 'quiz_models.dart';
import 'quiz_recall.dart';
import 'quiz_widgets.dart';

class QuizRecallCard extends StatelessWidget {
  const QuizRecallCard({
    super.key,
    required this.records,
    required this.onRetest,
  });

  final List<ScoreRecord> records;
  final Future<void> Function() onRetest;

  @override
  Widget build(BuildContext context) {
    final recovered = recoveredQuizSteps(records);
    if (recovered.isEmpty) return const SizedBox.shrink();
    final pending = recovered.where((step) => step.checkedAt == null).toList();
    final checked = recovered.where((step) => step.checkedAt != null).toList();
    final sets = quizStepVariants(pending.map((step) => step.current));
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: QuizSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pending.isNotEmpty) ...[
              QuizHeading(RecallZh.pending(pending.length)),
              const SizedBox(height: 8),
              const QuizProse(RecallZh.schedule, muted: true),
              _Evidence(steps: pending),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onRetest,
                child: const Text(QuizZh.drillRetest),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => openQuizPractice(
                  context,
                  sets: sets,
                  source: PracticeSource.recovered,
                  onRetest: onRetest,
                ),
                child: Text(RecallZh.review(sets.first.length)),
              ),
            ],
            if (checked.isNotEmpty) ...[
              if (pending.isNotEmpty) const Divider(height: 32),
              QuizHeading(RecallZh.checked(checked.length)),
              _Evidence(steps: checked),
            ],
            const SizedBox(height: 12),
            const QuizProse(RecallZh.method, muted: true),
          ],
        ),
      ),
    );
  }
}

class _Evidence extends StatelessWidget {
  const _Evidence({required this.steps});
  final List<RecoveredStep> steps;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _row(steps.first),
      if (steps.length > 1)
        Material(
          type: MaterialType.transparency,
          child: Accordion(
            title: Text(RecallZh.more(steps.length - 1)),
            children: [for (final step in steps.skip(1)) _row(step)],
          ),
        ),
    ],
  );

  Widget _row(RecoveredStep step) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 12),
      QuizProse(RecallZh.label(step.current.number, step.current.step.label)),
      QuizProse(RecallZh.evidence(step), muted: true),
    ],
  );
}
