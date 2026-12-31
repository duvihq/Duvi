import 'quiz_drill.dart';
import 'quiz_models.dart';

typedef RecoveredStep = ({
  ScoredQuizStep current,
  DateTime missedAt,
  DateTime recoveredAt,
  DateTime? checkedAt,
});

/// A new miss replaces prior corrections. Never bridge a broken history or
/// compare a result with itself after an idempotent save or a clock change.
List<RecoveredStep> recoveredQuizSteps(List<ScoreRecord> history) {
  if (history.length < 2) return const [];
  final ids = <String>{};
  final evidence = <List<ScoredQuizStep>>[];
  for (final (index, record) in history.take(50).indexed) {
    if (record.id.trim().isEmpty || !ids.add(record.id)) break;
    final year = record.completedAt.toLocal().year;
    if (year < 1 || year > 9999) break;
    if (index > 0) {
      final newer = history[index - 1];
      if (newer.sequence != record.sequence + 1 ||
          !newer.completedAt.isAfter(record.completedAt)) {
        break;
      }
    }
    final steps = matchedQuizSteps(record);
    if (steps == null ||
        (evidence.isNotEmpty && steps.length != evidence.first.length)) {
      break;
    }
    evidence.add(steps);
  }
  if (evidence.length < 2) return const [];
  final recovered = <RecoveredStep>[];
  final latest = history.first.completedAt;
  for (final (index, current) in evidence.first.indexed) {
    if (current.earned == 0) continue;
    for (var i = 1; i < evidence.length; i++) {
      final earlier = evidence[i][index];
      if (earlier.question.nodeId != current.question.nodeId ||
          earlier.step.id != current.step.id ||
          earlier.step.points != current.step.points) {
        break;
      }
      if (earlier.earned != 0) continue;
      final correction = history[i - 1].completedAt;
      recovered.add((
        current: current,
        missedAt: history[i].completedAt,
        recoveredAt: correction,
        checkedAt: localQuizDay(latest).isAfter(localQuizDay(correction))
            ? latest
            : null,
      ));
      break;
    }
  }
  return List.unmodifiable(recovered);
}

/// A local calendar date, represented at UTC midnight to make date arithmetic
/// independent of short or long days at daylight-saving boundaries.
DateTime localQuizDay(DateTime time) {
  final local = time.toLocal();
  return DateTime.utc(local.year, local.month, local.day);
}
