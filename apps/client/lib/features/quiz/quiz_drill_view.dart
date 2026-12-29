import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/accordion.dart';
import 'l10n/quiz_zh.dart';
import 'l10n/recall_zh.dart';
import 'quiz_drill.dart';
import 'quiz_models.dart';
import 'quiz_question_source.dart';
import 'quiz_question_view.dart';
import 'quiz_session.dart';
import 'quiz_widgets.dart';

enum _Exit { retest }

enum PracticeSource { missed, recovered }

Future<void> openQuizPractice(
  BuildContext context, {
  required List<List<DrillItem>> sets,
  required PracticeSource source,
  required Future<void> Function() onRetest,
}) async {
  if (ModalRoute.of(context)?.isCurrent != true) return;
  final result = await Navigator.of(context).push<_Exit>(
    MaterialPageRoute(
      barrierDismissible: true,
      builder: (_) => _DrillScreen(sets: sets, source: source),
    ),
  );
  if (context.mounted && result == _Exit.retest) await onRetest();
}

class QuizDrillCard extends StatelessWidget {
  const QuizDrillCard({
    super.key,
    required this.record,
    required this.onRetest,
  });

  final ScoreRecord record;
  final Future<void> Function() onRetest;

  @override
  Widget build(BuildContext context) {
    final sets = quizDrillSets(record);
    if (sets != null && sets.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: QuizSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const QuizHeading(QuizZh.drill),
            QuizProse(QuizZh.drillSource(record.completedAt), muted: true),
            const SizedBox(height: 8),
            if (sets == null)
              const QuizProse(QuizZh.drillUnknown, muted: true)
            else ...[
              for (final reason in sets.first.map(_reason).toSet())
                QuizProse(reason),
              const SizedBox(height: 12),
              const QuizProse(QuizZh.drillNotice, muted: true),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => openQuizPractice(
                  context,
                  sets: sets,
                  source: PracticeSource.missed,
                  onRetest: onRetest,
                ),
                child: Text(QuizZh.drillStart(sets.first.length)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _reason(DrillItem item) => QuizZh.drillReason(
  item.sourceNumber,
  item.sourceStep.label,
  item.sourceStep.points,
);

class _DrillScreen extends StatefulWidget {
  const _DrillScreen({required this.sets, required this.source});

  final PracticeSource source;

  final List<List<DrillItem>> sets;

  @override
  State<_DrillScreen> createState() => _DrillScreenState();
}

class _DrillScreenState extends State<_DrillScreen> {
  final _scroll = ScrollController();
  final _questionKey = GlobalKey();
  late QuizState _attempt = _start(0);

  QuizAnswering _start(int index) => QuizAnswering(
    QuizRun(
      [for (final item in widget.sets[index]) item.question],
      const [],
      index,
      const [],
    ),
    const {},
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _answer(String id, String value) {
    if (_attempt case final QuizAnswering active) {
      setState(() => _attempt = answerQuiz(active, id, value));
    }
  }

  void _submit() {
    if (_attempt case final QuizAnswering active when active.complete) {
      FocusScope.of(context).focusedChild?.unfocus();
      setState(() => _attempt = submitQuiz(active));
    }
  }

  void _next() {
    if (_attempt case final QuizReviewing graded) {
      final run = acceptQuizScore(graded);
      if (run.scores.length >= run.questions.length) return;
      setState(() => _attempt = QuizAnswering(run, const {}));
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (run, answers, score, submit) = switch (_attempt) {
      QuizAnswering(:final run, :final answers, :final complete) => (
        run,
        answers,
        null,
        complete ? _submit : null,
      ),
      QuizReviewing(:final run, :final score) => (
        run,
        score.answers,
        score,
        null,
      ),
      QuizIntro() || QuizLoading() || QuizLoadFailed() || QuizFinished() =>
        throw StateError('Practice has no score history lifecycle.'),
    };
    final index = run.scores.length;
    final items = widget.sets[run.sequence];
    final item = items[index];
    final last = index + 1 == items.length;
    final (title, reason) = switch (widget.source) {
      PracticeSource.missed => (QuizZh.drill, _reason(item)),
      PracticeSource.recovered => (
        RecallZh.title,
        RecallZh.reason(item.sourceNumber, item.sourceStep.label),
      ),
    };
    return QuizScaffold(
      title: title,
      child: QuizLayout(
        mainScroll: _scroll,
        main: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            QuizProse(reason, muted: true),
            const SizedBox(height: 12),
            QuizQuestionView(
              key: _questionKey,
              question: item.question,
              index: index,
              answers: answers,
              onAnswer: score == null ? _answer : null,
              onSubmit: submit,
              onNext: last ? null : _next,
              score: score,
              practice: (size: items.length, title: title),
            ),
            if (last && score != null) ...[
              const SizedBox(height: 24),
              _Recap(
                source: widget.source,
                scores: [...run.scores, score],
                onContinue: run.sequence + 1 < widget.sets.length
                    ? () {
                        setState(() => _attempt = _start(run.sequence + 1));
                        if (_scroll.hasClients) _scroll.jumpTo(0);
                      }
                    : null,
              ),
            ],
          ],
        ),
        support: QuizSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (score == null) ...[
                Material(
                  type: MaterialType.transparency,
                  child: Accordion(
                    key: ValueKey(item.question.id),
                    title: const Text(QuizZh.drillHint),
                    children: [QuizProse(item.hint)],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              const QuizProse(QuizZh.drillNotice, muted: true),
            ],
          ),
        ),
      ),
    );
  }
}

class _Recap extends StatelessWidget {
  const _Recap({
    required this.source,
    required this.scores,
    required this.onContinue,
  });
  final PracticeSource source;
  final List<QuestionScore> scores;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) => QuizSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const QuizHeading(QuizZh.drillDone),
        const SizedBox(height: 16),
        for (final node in scores.map((s) => s.question.nodeId).toSet())
          _nodeResult(context, node),
        if (onContinue != null)
          OutlinedButton(
            onPressed: onContinue,
            child: Text(switch (source) {
              PracticeSource.missed => QuizZh.drillContinue,
              PracticeSource.recovered => RecallZh.continueSet,
            }),
          ),
        const SizedBox(height: 12),
        QuizProse(switch (source) {
          PracticeSource.missed => QuizZh.drillRetestNote,
          PracticeSource.recovered => RecallZh.retestNotice,
        }, muted: true),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () {
            if (ModalRoute.of(context)?.isCurrent == true) {
              Navigator.pop(context, _Exit.retest);
            }
          },
          child: const Text(QuizZh.drillRetest),
        ),
      ],
    ),
  );

  Widget _nodeResult(BuildContext context, String node) {
    final group = scores.where((s) => s.question.nodeId == node);
    final correct = group.where((s) => s.earned == s.question.maximum).length;
    final lesson = switch (node) {
      DemoQuizQuestionSource.bisectorNode => 'bisector',
      DemoQuizQuestionSource.vectorNode => 'vectors',
      _ => null,
    };
    final name = quizNodeName(node);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        QuizProse(QuizZh.drillResult(name, correct, group.length)),
        if (lesson != null)
          TextButton(
            onPressed: () => context.push('/videos?lesson=$lesson'),
            child: Text(QuizZh.drillLesson(name)),
          ),
      ],
    );
  }
}
