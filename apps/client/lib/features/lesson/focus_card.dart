import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/lesson_steps_zh.dart';
import '../../ui/studio.dart';
import '../quiz/l10n/quiz_zh.dart';
import '../quiz/quiz_drill.dart';
import '../quiz/quiz_drill_view.dart';
import '../quiz/quiz_history_store.dart';
import 'lesson_steps.dart';

class LessonStepCard extends StatefulWidget {
  const LessonStepCard({super.key, required this.task, required this.history});

  final StudyTask task;
  final QuizHistoryStore history;

  @override
  State<LessonStepCard> createState() => _LessonStepCardState();
}

class _LessonStepCardState extends State<LessonStepCard> {
  late Future<LessonSteps?> _snapshot = _read();
  bool _opening = false;

  Future<LessonSteps?> _read() async {
    final task = widget.task;
    return lessonSteps(await widget.history.read(), task);
  }

  @override
  void didUpdateWidget(LessonStepCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.task != widget.task || oldWidget.history != widget.history) {
      _snapshot = _read();
      _opening = false;
    }
  }

  void _reload() {
    final future = _read();
    setState(() {
      _snapshot = future;
    });
  }

  Future<void> _choose(LessonSteps plan, LessonStep choice) async {
    if (_opening || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() => _opening = true);
    final initial = _snapshot;
    final refresh = _read();
    final LessonSteps? next;
    try {
      next = await refresh;
    } on Object {
      if (!mounted || initial != _snapshot) return;
      if (ModalRoute.of(context)?.isCurrent == true) {
        // Keep the shorter retry prompt on screen when a long list of
        // scoring steps disappears from a single-column phone layout.
        await Scrollable.ensureVisible(context);
      }
      if (!mounted || initial != _snapshot) return;
      setState(() {
        _snapshot = refresh;
        _opening = false;
      });
      return;
    }
    if (!mounted || initial != _snapshot) return;
    setState(() => _opening = false);
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final selected = currentLessonStep(plan, choice, next);
    if (selected == null) {
      setState(() {
        _snapshot = refresh;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(LessonStepsZh.changed)));
      return;
    }
    await openQuizPractice(
      context,
      sets: quizStepVariants([selected.evidence]),
      source: selected.recovered
          ? PracticeSource.recovered
          : PracticeSource.missed,
      onRetest: () async {
        if (mounted) await context.push<void>('/quiz?start=1');
      },
    );
    if (mounted && initial == _snapshot) _reload();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<LessonSteps?>(
    future: _snapshot,
    builder: (context, result) {
      if (result.connectionState != ConnectionState.done) {
        return const SizedBox.shrink();
      }
      if (result.hasError) {
        return TextButton(
          onPressed: _reload,
          child: const Text(LessonStepsZh.reload),
        );
      }
      final plan = result.data;
      if (plan == null) return const SizedBox.shrink();
      final first = plan.choices.first.evidence;
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeading(LessonStepsZh.title, style: strong),
              gap8,
              Text(
                LessonStepsZh.source(
                  QuizZh.date(plan.record.completedAt),
                  first.question.topic,
                  first.nodeMastery,
                ),
                style: body,
              ),
              gap8,
              const Text(LessonStepsZh.detail, style: caption),
              if (_opening)
                Semantics(
                  liveRegion: true,
                  child: const Text(LessonStepsZh.checking, style: caption),
                ),
              for (final choice in plan.choices) ...[
                gap16,
                Text(
                  LessonStepsZh.step(
                    choice.evidence.number,
                    choice.evidence.step.points,
                    choice.recovered,
                  ),
                  style: caption,
                ),
                gap8,
                OutlinedButton(
                  onPressed: _opening ? null : () => _choose(plan, choice),
                  child: Text(
                    LessonStepsZh.start(
                      choice.evidence.step.label,
                      choice.recovered,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
