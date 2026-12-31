import '../quiz/quiz_models.dart';
import 'checkpoint_items.dart';

final _decimal = RegExp(r'^[+−-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)$');
final _fraction = RegExp(r'\.[0-9]*[1-9]');

bool isCheckpointNumber(String text) =>
    text.length <= 24 && _decimal.hasMatch(text.trim());

sealed class CheckpointRound {
  const CheckpointRound._(this.gateId, this.variant, this.item);

  final String gateId;
  final int variant;
  final CheckpointItem item;
}

final class CheckpointDraft extends CheckpointRound {
  factory CheckpointDraft(String gateId, int variant) => CheckpointDraft._(
    gateId,
    variant,
    checkpointItem(gateId, variant),
    const {},
  );

  const CheckpointDraft._(
    super.gateId,
    super.variant,
    super.item,
    this._answers,
  ) : super._();

  final Map<String, String> _answers;

  bool get complete => item.question.criteria.every(
    (step) => isCheckpointNumber(_answers[step.id] ?? ''),
  );
  String? answer(String id) => _answers[id];

  CheckpointDraft edit(String id, String value) {
    if (!item.question.criteria.any((step) => step.id == id)) {
      throw ArgumentError.value(id, 'id');
    }
    return CheckpointDraft._(gateId, variant, item, {..._answers, id: value});
  }

  CheckpointReview grade() {
    if (!complete) throw StateError('All steps need a decimal number.');
    final steps = <CriterionScore>[];
    for (final step in item.question.criteria) {
      final text = _answers[step.id]!;
      // All expected answers here are integers. Reject a fractional tail
      // before parsing can round it away, even for a count of zero roots.
      final correct =
          !_fraction.hasMatch(text) && parseQuizNumber(text) == step.expected;
      steps.add(
        CriterionScore(
          step,
          correct ? step.points : 0,
          correct ? Credit.correct : Credit.missing,
        ),
      );
    }
    return CheckpointReview._(
      gateId,
      variant,
      item,
      QuestionScore(item.question, _answers, List.unmodifiable(steps)),
    );
  }
}

final class CheckpointReview extends CheckpointRound {
  const CheckpointReview._(super.gateId, super.variant, super.item, this.score)
    : super._();

  final QuestionScore score;
  bool get passed => score.earned == score.question.maximum;
}
