import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/quiz_zh.dart';
import 'quiz_drill_view.dart';
import 'quiz_history_store.dart';
import 'quiz_models.dart';
import 'quiz_recall_card.dart';
import 'quiz_widgets.dart';

Future<bool> confirmClearQuizHistory(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(QuizZh.clearTitle),
        content: const Text(QuizZh.clearDetail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(QuizZh.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(QuizZh.clear),
          ),
        ],
      ),
    ) ??
    false;

class QuizHistoryScreen extends StatefulWidget {
  const QuizHistoryScreen({
    super.key,
    this.historyStore = const LocalQuizHistoryStore(),
    this.onHistoryCleared,
    this.bottomNavigation,
  });
  final QuizHistoryStore historyStore;
  final void Function()? onHistoryCleared;
  final Widget? bottomNavigation;
  @override
  State<QuizHistoryScreen> createState() => _QuizHistoryScreenState();
}

class _QuizHistoryScreenState extends State<QuizHistoryScreen> {
  late Future<List<ScoreRecord>> _history;
  @override
  void initState() {
    super.initState();
    _history = widget.historyStore.read();
  }

  void _reload() {
    final history = widget.historyStore.read();
    setState(() {
      _history = history;
    });
  }

  Future<void> _startQuiz() async {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    await context.push('/quiz?start=1');
    if (mounted) _reload();
  }

  Future<void> _clear() async {
    if (!await confirmClearQuizHistory(context) || !mounted) return;
    try {
      await widget.historyStore.clear();
      widget.onHistoryCleared?.call();
      if (mounted) _reload();
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(QuizZh.clearFailed)));
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<ScoreRecord>>(
    future: _history,
    builder: (context, snapshot) => QuizScaffold(
      title: QuizZh.history,
      bottomNavigation: widget.bottomNavigation,
      actions: [
        if (snapshot.connectionState == ConnectionState.done &&
            (snapshot.hasError || snapshot.data!.isNotEmpty))
          TextButton(onPressed: _clear, child: const Text(QuizZh.clear)),
      ],
      child: _content(snapshot),
    ),
  );

  Widget _content(AsyncSnapshot<List<ScoreRecord>> snapshot) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(
        child: CircularProgressIndicator(semanticsLabel: QuizZh.loading),
      );
    }
    if (snapshot.hasError) {
      return QuizLayout(
        main: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const QuizProse(QuizZh.loadFailed),
            const SizedBox(height: 24),
            FilledButton(onPressed: _reload, child: const Text(QuizZh.retry)),
          ],
        ),
        support: const QuizProse(QuizZh.historyPrivacy),
      );
    }
    final records = snapshot.data!;
    return QuizLayout(
      main: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          QuizHeading(
            records.isEmpty ? QuizZh.emptyTitle : QuizZh.history,
            large: true,
          ),
          const SizedBox(height: 12),
          QuizProse(
            records.isEmpty ? QuizZh.emptyDetail : QuizZh.historyPrivacy,
            muted: true,
          ),
          const SizedBox(height: 24),
          if (records.isEmpty)
            FilledButton(
              onPressed: _startQuiz,
              child: const Text(QuizZh.start),
            ),
          if (records.isNotEmpty)
            QuizDrillCard(record: records.first, onRetest: _startQuiz),
          if (records.length > 1)
            QuizRecallCard(records: records, onRetest: _startQuiz),
          for (var i = 0; i < records.length; i++) ...[
            _HistoryEntry(
              record: records[i],
              previous: i + 1 < records.length ? records[i + 1] : null,
            ),
            const SizedBox(height: 24),
          ],
        ],
      ),
      support: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const QuizSurface(child: QuizProse(QuizZh.historyHint)),
          const SizedBox(height: 24),
          if (records.isNotEmpty)
            FilledButton(
              onPressed: _startQuiz,
              child: const Text(QuizZh.newQuiz),
            ),
        ],
      ),
    );
  }
}

class _HistoryEntry extends StatelessWidget {
  const _HistoryEntry({required this.record, required this.previous});
  final ScoreRecord record;
  final ScoreRecord? previous;
  @override
  Widget build(BuildContext context) => QuizSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          QuizZh.date(record.completedAt),
          style: const TextStyle(color: quizMuted),
        ),
        const SizedBox(height: 16),
        QuizMastery(record: record, previous: previous),
        const Divider(),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            Text(
              QuizZh.points(record.earned, record.maximum),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            Text(QuizZh.band(record.band)),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${QuizZh.scopeSummary(record.itemCount, record.maximum)} · ${record.difficulty == 'foundation-v1' ? QuizZh.difficulty : record.difficulty}',
        ),
      ],
    ),
  );
}
