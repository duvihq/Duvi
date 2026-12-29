import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import '../quiz/l10n/quiz_zh.dart';
import '../quiz/quiz_question_view.dart';
import 'checkpoint_round.dart';
import 'l10n/planner_zh.dart';
import 'planner_controller.dart';
import 'planner_models.dart';

Future<void> openCheckpoint(BuildContext context, CheckpointGate gate) async {
  final lesson = await showDialog<String>(
    context: context,
    builder: (_) => _CheckpointDialog(gate: gate),
  );
  if (context.mounted && lesson != null) {
    await context.push<void>('/videos?lesson=$lesson');
  }
}

class _CheckpointDialog extends ConsumerStatefulWidget {
  const _CheckpointDialog({required this.gate});

  final CheckpointGate gate;

  @override
  ConsumerState<_CheckpointDialog> createState() => _CheckpointDialogState();
}

class _CheckpointDialogState extends ConsumerState<_CheckpointDialog> {
  late CheckpointRound _round;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _round = ref.read(plannerProvider).checkpoint(widget.gate.id);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _replace(CheckpointRound next) {
    FocusScope.of(context).unfocus();
    _scroll.jumpTo(0);
    setState(() => _round = next);
  }

  void _submit(CheckpointDraft draft) {
    if (!identical(_round, draft)) return;
    final result = ref.read(plannerProvider.notifier).submitCheckpoint(draft);
    if (result == null) {
      Navigator.pop(context);
      return;
    }
    _replace(result);
  }

  @override
  Widget build(BuildContext context) {
    final gate = widget.gate;
    final question = _round.item.question;
    final practice = gate.status == GateStatus.completed;
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: SectionHeading(gate.title, style: strong)),
                  const CloseButton(),
                ],
              ),
              gap8,
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  const Glyph('clipboard-check'),
                  Text(question.topic, style: strong),
                  Label(
                    practice
                        ? PlannerZh.replay
                        : PlannerZh.gateReward(gate.xpReward),
                    color: practice ? paper : mint,
                  ),
                ],
              ),
              gap16,
              StudyText(question.prompt, style: heading),
              gap16,
              switch (_round) {
                final CheckpointDraft draft => _Entry(
                  key: ValueKey(question.id),
                  draft: draft,
                  onEdit: (id, value) {
                    if (_round case final CheckpointDraft current) {
                      setState(() => _round = current.edit(id, value));
                    }
                  },
                  onSubmit: () => _submit(draft),
                ),
                final CheckpointReview review => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      !review.passed
                          ? PlannerZh.tryAnother
                          : practice
                          ? PlannerZh.replayPassed
                          : PlannerZh.passed(gate.xpReward),
                      style: strong.copyWith(color: review.passed ? teal : ink),
                    ),
                    gap8,
                    for (final step in question.criteria)
                      Text(
                        PlannerZh.yourStep(
                          step.label,
                          review.score.answers[step.id]!,
                        ),
                        style: caption,
                      ),
                    gap16,
                    QuizStepFeedback(score: review.score),
                    gap16,
                    if (!review.passed) ...[
                      FilledButton(
                        onPressed: () => _replace(
                          ref.read(plannerProvider).checkpoint(gate.id),
                        ),
                        child: const Text(PlannerZh.retryGate),
                      ),
                      gap8,
                      OutlinedButton.icon(
                        onPressed: () =>
                            Navigator.pop(context, review.item.lessonId),
                        icon: const Glyph('book-open'),
                        label: const Text(PlannerZh.reviewLesson),
                      ),
                    ] else
                      FilledButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text(PlannerZh.backToMap),
                      ),
                  ],
                ),
              },
            ],
          ),
        ),
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({
    super.key,
    required this.draft,
    required this.onEdit,
    required this.onSubmit,
  });

  final CheckpointDraft draft;
  final void Function(String id, String value) onEdit;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final criteria = draft.item.question.criteria;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(PlannerZh.checkpointInstructions, style: caption),
        gap16,
        for (final step in criteria) ...[
          Text(step.label, style: body),
          gap8,
          Semantics(
            label: step.label,
            child: TextFormField(
              key: ValueKey(step.id),
              autofillHints: null,
              initialValue: draft.answer(step.id),
              maxLength: 24,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              textInputAction: step == criteria.last
                  ? TextInputAction.done
                  : TextInputAction.next,
              decoration: InputDecoration(
                hintText: QuizZh.answer,
                counterText: '',
                errorMaxLines: 3,
                errorText:
                    (draft.answer(step.id)?.isNotEmpty ?? false) &&
                        !isCheckpointNumber(draft.answer(step.id)!)
                    ? PlannerZh.checkpointNumber
                    : null,
              ),
              onChanged: (value) => onEdit(step.id, value),
            ),
          ),
          gap16,
        ],
        FilledButton(
          onPressed: draft.complete ? onSubmit : null,
          child: const Text(QuizZh.submit),
        ),
      ],
    );
  }
}
