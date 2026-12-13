import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/study_text.dart';

import 'l10n/quiz_zh.dart';
import 'quiz_models.dart';
import 'quiz_question_source.dart';

const quizPaper = Color(0xFFF6F8FF);
const quizInk = Color(0xFF101D45);
const quizMuted = Color(0xFF506082);
const quizMint = Color(0xFFE0F8F0);

class QuizScaffold extends StatelessWidget {
  const QuizScaffold({
    super.key,
    required this.title,
    required this.child,
    this.actions,
  });
  final String title;
  final Widget child;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(
      scaffoldBackgroundColor: quizPaper,
      colorScheme: ColorScheme.fromSeed(
        seedColor: quizInk,
        primary: const Color(0xFF090A0D),
        onPrimary: Colors.white,
        surface: Colors.white,
        onSurface: quizInk,
      ),
      textTheme: Theme.of(context).textTheme
          .apply(bodyColor: quizInk, displayColor: quizInk),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.all(16),
      ),
    ),
    child: Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
        ),
        title: Text(title),
        backgroundColor: Colors.white,
        foregroundColor: quizInk,
        scrolledUnderElevation: 0,
        actions: actions,
      ),
      body: SafeArea(top: false, child: child),
    ),
  );
}

class QuizLayout extends StatelessWidget {
  const QuizLayout({
    super.key,
    required this.main,
    required this.support,
    this.mainScroll,
  });
  final Widget main;
  final Widget support;
  final ScrollController? mainScroll;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final wide =
          size.maxWidth >= 840 &&
          MediaQuery.textScalerOf(context).scale(16) <= 24;
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 3, child: _scroll(main, 24, mainScroll)),
                    const VerticalDivider(width: 1),
                    Expanded(flex: 2, child: _scroll(support, 24)),
                  ],
                )
              : _scroll(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [main, const SizedBox(height: 24), support],
                  ),
                  20,
                  mainScroll,
                ),
        ),
      );
    },
  );

  Widget _scroll(
    Widget child,
    double padding, [
    ScrollController? controller,
  ]) => SingleChildScrollView(
    controller: controller,
    padding: EdgeInsets.fromLTRB(padding, 24, padding, 40),
    child: child,
  );
}

class QuizSurface extends StatelessWidget {
  const QuizSurface({
    super.key,
    required this.child,
    this.color = Colors.white,
  });
  final Widget child;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(24),
    ),
    child: child,
  );
}

class QuizHeading extends StatelessWidget {
  const QuizHeading(this.text, {super.key, this.large = false});
  final String text;
  final bool large;
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: StudyText(
      text,
      style: TextStyle(
        fontSize: large ? 32 : 22,
        height: 1.4,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class QuizProse extends StatelessWidget {
  const QuizProse(this.text, {super.key, this.muted = false});
  final String text;
  final bool muted;
  @override
  Widget build(BuildContext context) => StudyText(
    text,
    style: TextStyle(
      fontSize: 16,
      height: 1.65,
      color: muted ? quizMuted : quizInk,
    ),
  );
}

String quizNodeName(String id) => switch (id) {
  DemoQuizQuestionSource.bisectorNode => QuizZh.bisector,
  DemoQuizQuestionSource.vectorNode => QuizZh.vectors,
  _ => QuizZh.unknownNode,
};

class QuizMastery extends StatelessWidget {
  const QuizMastery({super.key, required this.record, this.previous});
  final ScoreRecord record;
  final ScoreRecord? previous;
  @override
  Widget build(BuildContext context) {
    final comparison = previous == null
        ? null
        : ScoreComparison(record, previous!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const QuizHeading(QuizZh.estimate),
        const SizedBox(height: 8),
        const QuizProse(QuizZh.estimateDetail, muted: true),
        const SizedBox(height: 16),
        if (comparison != null) ...[
          QuizProse(
            comparison.comparable
                ? QuizZh.comparable
                : QuizZh.comparisonWarning,
          ),
          const SizedBox(height: 16),
          if (comparison.masteryChanges.isEmpty)
            const QuizProse(QuizZh.noSharedNodes),
        ],
        for (final entry in record.nodes.entries) ...[
          Text(
            quizNodeName(entry.key),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                QuizZh.mastery(entry.value.mastery),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(QuizZh.points(entry.value.earned, entry.value.maximum)),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: entry.value.mastery / 100,
            minHeight: 6,
            color: const Color(0xFF087B71),
            backgroundColor: quizPaper,
            semanticsLabel: quizNodeName(entry.key),
            semanticsValue: QuizZh.mastery(entry.value.mastery),
          ),
          const SizedBox(height: 8),
          Text(switch (comparison?.masteryChanges[entry.key]) {
            final int delta => QuizZh.delta(delta),
            _ => QuizZh.firstRecord,
          }, style: const TextStyle(color: quizMuted, height: 1.5)),
          const SizedBox(height: 24),
        ],
      ],
    );
  }
}

class QuizSupport extends StatelessWidget {
  const QuizSupport({super.key});
  @override
  Widget build(BuildContext context) => const QuizSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('01—05', style: TextStyle(color: quizMuted, letterSpacing: 2)),
        SizedBox(height: 24),
        QuizHeading(QuizZh.supportTitle),
        SizedBox(height: 12),
        QuizProse(QuizZh.supportBody),
        SizedBox(height: 24),
        Divider(),
        SizedBox(height: 16),
        QuizProse(QuizZh.supportNote, muted: true),
      ],
    ),
  );
}
