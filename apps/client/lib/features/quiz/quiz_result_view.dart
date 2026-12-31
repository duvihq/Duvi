import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/accordion.dart';
import 'l10n/quiz_zh.dart';
import 'quiz_drill_view.dart';
import 'quiz_models.dart';
import 'quiz_question_view.dart';
import 'quiz_session.dart';
import 'quiz_widgets.dart';

class QuizResultView extends StatelessWidget {
  const QuizResultView({
    super.key,
    required this.state,
    required this.onReflect,
    required this.onOpen,
    required this.onRetrySave,
    required this.reflectionKept,
  });
  final QuizFinished state;
  final VoidCallback onReflect;
  final Future<void> Function(String path) onOpen;
  final VoidCallback onRetrySave;
  final bool reflectionKept;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const QuizHeading(QuizZh.resultTitle, large: true),
      const SizedBox(height: 8),
      const QuizProse(QuizZh.resultSubtitle, muted: true),
      const SizedBox(height: 24),
      QuizSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 12,
              children: [
                Text(
                  QuizZh.points(state.record.earned, state.record.maximum),
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Chip(
                  label: Text(QuizZh.band(state.record.band)),
                  backgroundColor: quizMint,
                ),
              ],
            ),
            const SizedBox(height: 12),
            const QuizProse(QuizZh.metadata, muted: true),
            const SizedBox(height: 12),
            const QuizProse(QuizZh.scoreDisplay, muted: true),
            const SizedBox(height: 24),
            Semantics(
              liveRegion: true,
              child: Text(switch (state.saveStatus) {
                SaveStatus.saving => QuizZh.saving,
                SaveStatus.saved => QuizZh.saved,
                SaveStatus.failed => QuizZh.saveFailed,
                SaveStatus.checking => QuizZh.checking,
                SaveStatus.removed => QuizZh.removed,
                SaveStatus.unverified => QuizZh.unverified,
              }, style: const TextStyle(height: 1.6, color: quizMuted)),
            ),
            if (state.saveStatus == SaveStatus.failed)
              TextButton(
                onPressed: onRetrySave,
                child: const Text(QuizZh.retrySave),
              ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      if (state.saveStatus == SaveStatus.saved)
        QuizDrillCard(
          record: state.record,
          onRetest: () => onOpen('/quiz?start=1'),
        ),
      QuizSurface(
        color: quizMint,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const QuizHeading(QuizZh.evidenceTitle),
            const SizedBox(height: 8),
            QuizProse(_evidence(state.run.scores)),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: onReflect,
              child: const Text(QuizZh.reflect),
            ),
            if (reflectionKept) ...[
              const SizedBox(height: 12),
              const QuizProse(QuizZh.reflectionKept),
            ],
          ],
        ),
      ),
      const SizedBox(height: 24),
      const QuizHeading(QuizZh.rubric),
      const SizedBox(height: 12),
      for (var i = 0; i < state.run.scores.length; i++)
        Accordion(
          title: Text(
            '${QuizZh.questionNumber(i + 1)} · ${state.run.scores[i].question.topic}',
          ),
          subtitle: Text(
            QuizZh.points(
              state.run.scores[i].earned,
              state.run.scores[i].question.maximum,
            ),
          ),
          children: [
            QuizProse(state.run.scores[i].question.prompt),
            const SizedBox(height: 16),
            for (final criterion in state.run.scores[i].question.criteria)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: QuizProse(
                  '${criterion.label} · ${QuizZh.selected(_answer(criterion, state.run.scores[i].answers[criterion.id]!))}',
                ),
              ),
            QuizStepFeedback(score: state.run.scores[i]),
            const SizedBox(height: 16),
          ],
        ),
      const SizedBox(height: 24),
      OutlinedButton(
        onPressed: state.saveStatus == SaveStatus.saving
            ? null
            : () => onOpen('/plan'),
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Text(QuizZh.plan),
        ),
      ),
      const SizedBox(height: 12),
      TextButton(
        onPressed: state.saveStatus == SaveStatus.saving
            ? null
            : () => onOpen('/history?from=quiz'),
        child: const Text(QuizZh.history),
      ),
      TextButton(
        onPressed: () => context.go('/'),
        child: const Text(QuizZh.desk),
      ),
    ],
  );

  String _answer(QuizCriterion criterion, String answer) =>
      criterion.choices.isEmpty ? answer : criterion.choices[int.parse(answer)];

  String _evidence(List<QuestionScore> scores) {
    final index = scores.indexWhere((score) => score.earned > 0);
    return index < 0
        ? QuizZh.neutralEvidence
        : QuizZh.evidence(
            index + 1,
            scores[index].earned,
            scores[index].question.maximum,
          );
  }
}
