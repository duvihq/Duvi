import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/quiz_zh.dart';
import 'quiz_history_screen.dart';
import 'quiz_history_store.dart';
import 'quiz_models.dart';
import 'quiz_question_source.dart';
import 'quiz_question_view.dart';
import 'quiz_reflection_sheet.dart';
import 'quiz_result_view.dart';
import 'quiz_session.dart';
import 'quiz_widgets.dart';

enum QuizEntry { intro, firstQuestion }

class QuizScreen extends StatefulWidget {
  const QuizScreen({
    super.key,
    required this.onComplete,
    this.onHistoryCleared,
    this.historyStore = const LocalQuizHistoryStore(),
    this.questionSource = const DemoQuizQuestionSource(),
    this.entry = QuizEntry.intro,
  });
  final ValueChanged<ScoreRecord> onComplete;
  final void Function()? onHistoryCleared;
  final QuizHistoryStore historyStore;
  final QuizQuestionSource questionSource;
  final QuizEntry entry;
  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  QuizState _state = const QuizLoading();
  final _questionKey = GlobalKey();
  final _scroll = ScrollController();
  List<String> _reflection = const ['', '', ''];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _state = const QuizLoading());
    try {
      final history = await widget.historyStore.read();
      final sequence =
          history.fold<int>(
            -1,
            (max, r) => r.sequence > max ? r.sequence : max,
          ) +
          1;
      final questions = widget.questionSource.questions(sequence);
      if (mounted) {
        final intro = QuizIntro(questions, history, sequence);
        setState(
          () => _state = switch (widget.entry) {
            QuizEntry.intro => intro,
            QuizEntry.firstQuestion => startQuiz(intro),
          },
        );
      }
    } on Exception {
      if (mounted) setState(() => _state = const QuizLoadFailed());
    }
  }

  void _answer(String id, String value) {
    if (_state case final QuizAnswering state) {
      setState(() => _state = answerQuiz(state, id, value));
    }
  }

  void _submit() {
    if (_state case final QuizAnswering state when state.complete) {
      FocusScope.of(context).unfocus();
      setState(() => _state = submitQuiz(state));
    }
  }

  Future<void> _next() async {
    if (_state case final QuizReviewing state) {
      final run = acceptQuizScore(state);
      if (run.scores.length < run.questions.length) {
        setState(() => _state = QuizAnswering(run, const {}));
        if (_scroll.hasClients) _scroll.jumpTo(0);
        return;
      }
      final now = DateTime.now();
      final record = ScoreRecord.fromQuestions(
        id: 'quiz-${now.microsecondsSinceEpoch}',
        sequence: run.sequence,
        completedAt: now,
        questions: run.scores,
      );
      setState(() => _state = QuizFinished(run, record, SaveStatus.saving));
      if (_scroll.hasClients) _scroll.jumpTo(0);
      widget.onComplete(record);
      await _save(run, record);
    }
  }

  Future<void> _save(QuizRun run, ScoreRecord record) async {
    setState(() => _state = QuizFinished(run, record, SaveStatus.saving));
    try {
      await widget.historyStore.append(record);
      if (_state case QuizFinished(record: final current)
          when mounted && current.id == record.id) {
        setState(() => _state = QuizFinished(run, record, SaveStatus.saved));
      }
    } on Exception {
      if (mounted) {
        setState(() => _state = QuizFinished(run, record, SaveStatus.failed));
      }
    }
  }

  Future<void> _openResultsChild(String path) async {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    await context.push<void>(path);
    if (!mounted) return;
    final result = _state;
    if (result is! QuizFinished ||
        result.saveStatus == SaveStatus.saving ||
        result.saveStatus == SaveStatus.failed) {
      return;
    }

    // History may have been cleared or extended while a child page was open.
    // Only older, retained scores can be a baseline for this result.
    final run = result.run;
    QuizFinished refreshed(
      SaveStatus status, [
      List<ScoreRecord> older = const [],
    ]) => QuizFinished(
      QuizRun(run.questions, older, run.sequence, run.scores),
      result.record,
      status,
    );
    final request = refreshed(SaveStatus.checking);
    setState(() => _state = request);
    QuizFinished next;
    try {
      final records = await widget.historyStore.read();
      final index = records.indexWhere((r) => r.id == result.record.id);
      next = index < 0
          ? refreshed(SaveStatus.removed)
          : refreshed(
              SaveStatus.saved,
              List.unmodifiable(records.skip(index + 1)),
            );
    } on Exception {
      next = refreshed(SaveStatus.unverified);
    }
    if (mounted && identical(_state, request)) setState(() => _state = next);
  }

  Future<void> _reflect() async {
    final reflection = await showQuizReflection(context, _reflection);
    if (mounted && reflection != null) setState(() => _reflection = reflection);
  }

  Future<void> _clear() async {
    if (!await confirmClearQuizHistory(context) || !mounted) return;
    try {
      await widget.historyStore.clear();
      widget.onHistoryCleared?.call();
      if (mounted) await _load();
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(QuizZh.clearFailed)));
      }
    }
  }

  @override
  Widget build(BuildContext context) => QuizScaffold(
    title: _state is QuizFinished ? QuizZh.results : QuizZh.quiz,
    child: switch (_state) {
      QuizLoading() => const Center(
        child: CircularProgressIndicator(semanticsLabel: QuizZh.loading),
      ),
      QuizLoadFailed() => QuizLayout(
        main: Column(
          children: [
            const QuizProse(QuizZh.loadFailed),
            const SizedBox(height: 24),
            FilledButton(onPressed: _load, child: const Text(QuizZh.retry)),
            TextButton(onPressed: _clear, child: const Text(QuizZh.clear)),
          ],
        ),
        support: const QuizProse(QuizZh.historyPrivacy),
      ),
      final QuizIntro intro => QuizLayout(
        main: _intro(intro),
        support: _scope(),
      ),
      final QuizAnswering state => QuizLayout(
        mainScroll: _scroll,
        main: QuizQuestionView(
          key: _questionKey,
          question: state.run.current,
          index: state.run.scores.length,
          answers: state.answers,
          onAnswer: _answer,
          onSubmit: state.complete ? _submit : null,
          onNext: _next,
        ),
        support: QuizSupport(state.run.current),
      ),
      final QuizReviewing state => QuizLayout(
        mainScroll: _scroll,
        main: QuizQuestionView(
          key: _questionKey,
          question: state.run.current,
          index: state.run.scores.length,
          answers: state.score.answers,
          onAnswer: null,
          onSubmit: null,
          onNext: _next,
          score: state.score,
        ),
        support: const QuizSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              QuizHeading(QuizZh.reviewTitle),
              SizedBox(height: 12),
              QuizProse(QuizZh.reviewBody),
            ],
          ),
        ),
      ),
      final QuizFinished state => QuizLayout(
        mainScroll: _scroll,
        main: QuizResultView(
          state: state,
          onReflect: _reflect,
          onOpen: _openResultsChild,
          onRetrySave: () => _save(state.run, state.record),
          reflectionKept: _reflection.any((value) => value.trim().isNotEmpty),
        ),
        support: QuizSurface(
          child: QuizMastery(
            record: state.record,
            previous: state.run.history.firstOrNull,
          ),
        ),
      ),
    },
  );

  Widget _intro(QuizIntro intro) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        QuizZh.demo,
        style: TextStyle(color: quizMuted, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 24),
      const QuizHeading(QuizZh.title, large: true),
      const SizedBox(height: 16),
      const QuizProse(QuizZh.intro, muted: true),
      const SizedBox(height: 32),
      const QuizSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            QuizProse(QuizZh.metadata),
            SizedBox(height: 16),
            QuizProse(QuizZh.demoDetail, muted: true),
          ],
        ),
      ),
      const SizedBox(height: 32),
      FilledButton(
        onPressed: () => setState(() => _state = startQuiz(intro)),
        child: const Text(QuizZh.start),
      ),
      const SizedBox(height: 12),
      TextButton(
        onPressed: () async {
          await context.push('/history?from=quiz');
          if (mounted && _state is QuizIntro) await _load();
        },
        child: const Text(QuizZh.history),
      ),
    ],
  );

  Widget _scope() => const QuizSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        QuizHeading(QuizZh.scope),
        SizedBox(height: 24),
        Text(QuizZh.firstPair, style: TextStyle(color: quizMuted)),
        SizedBox(height: 8),
        QuizHeading(QuizZh.bisector),
        SizedBox(height: 8),
        QuizProse(QuizZh.bisectorDetail, muted: true),
        SizedBox(height: 24),
        Divider(),
        SizedBox(height: 24),
        Text(QuizZh.lastThree, style: TextStyle(color: quizMuted)),
        SizedBox(height: 8),
        QuizHeading(QuizZh.vectors),
        SizedBox(height: 8),
        QuizProse(QuizZh.vectorsDetail, muted: true),
      ],
    ),
  );
}
