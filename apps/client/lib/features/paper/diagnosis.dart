import '../../core/domain/study_plan.dart';
import '../../l10n/paper_zh.dart' as copy;

List<Entry> examples() => [
  const Entry(copy.PaperZh.samplePrompt, copy.PaperZh.sampleStep, Mark.wrong),
  const Entry(
    copy.PaperZh.sampleVector,
    copy.PaperZh.sampleVectorStep,
    Mark.correct,
  ),
  for (var n = 3; n <= 19; n++)
    Entry(
      copy.PaperZh.exercise(n),
      '(${n + 1}, ${n + 2})',
      Mark.correct,
      page: n <= 10 ? 1 : 2,
    ),
];

bool midpointStep(Entry e) =>
    e.prompt == copy.PaperZh.samplePrompt &&
    (e.step.contains(copy.PaperZh.midpoint) || e.step.contains('1:1')) &&
    !e.step.contains('3:5');

Finding diagnose(Entry e) {
  if (e.mark == Mark.correct) return Finding.teacherCorrect;
  if (midpointStep(e)) return Finding.midpoint;
  if (e.prompt == copy.PaperZh.samplePrompt && e.step.contains('3:5')) {
    return Finding.normalized;
  }
  return Finding.manual;
}
