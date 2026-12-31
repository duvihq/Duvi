import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/desk_zh.dart';
import '../../l10n/lesson_zh.dart';
import '../../ui/accordion.dart';
import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import '../desk/study_controller.dart';
import 'focus_card.dart';
import 'geometry.dart';
import 'homework_chapter.dart';
import 'solids.dart';

class Lesson extends ConsumerStatefulWidget {
  const Lesson(this.task, {super.key, this.model = false});
  final bool model;
  final StudyTask task;
  @override
  ConsumerState<Lesson> createState() => _LessonState();
}

class _LessonState extends ConsumerState<Lesson> {
  int? selected;
  late int tab = widget.model ? 1 : 0;
  @override
  Widget build(BuildContext context) {
    final day = ref.watch(studyProvider);
    final recommended = (day.applicableRepairPercent ?? 0) >= masteryThreshold
        ? 2
        : day.repair
        ? 0
        : 1;
    final level = selected ?? recommended;
    final task = widget.task;
    final repair = task == StudyTask.repair;
    final chapter = day.school.next ?? day.school;
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (repair) ...[
          Wrap(
            spacing: 10,
            children: [
              for (final (i, name) in [
                LessonZh.explain,
                LessonZh.model,
              ].indexed)
                ChoiceChip(
                  selectedColor: mint,
                  label: StudyText(name),
                  selected: tab == i,
                  onSelected: (_) => setState(() => tab = i),
                ),
            ],
          ),
          gap16,
          if (tab == 0)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(LessonZh.reason, style: caption),
                  gap8,
                  Text(
                    '${LessonZh.level[recommended]} · ${LessonZh.reasons[recommended]}',
                    style: body,
                  ),
                  gap16,
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (i, s) in LessonZh.level.indexed)
                        ChoiceChip(
                          label: Text(s),
                          selected: i == level,
                          onSelected: (_) => setState(() => selected = i),
                        ),
                    ],
                  ),
                  gap24,
                  SectionHeading(LessonZh.titles[level]),
                  gap16,
                  StudyText(LessonZh.text[level], style: body),
                  gap16,
                  _Equation(LessonZh.formula[level]),
                ],
              ),
            )
          else
            const _Model(),
        ] else if (task == StudyTask.review)
          const Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeading(LessonZh.vector),
                gap16,
                StudyText(LessonZh.vectorBody),
                gap24,
                _Equation(LessonZh.vectorFormula),
                gap16,
                StudyText(LessonZh.vectorHint, style: caption),
              ],
            ),
          )
        else
          ChapterCard(chapter),
        if (day.percent != null && (repair || task == StudyTask.review))
          LessonStepCard(
            key: ObjectKey(day),
            task: task,
            history: ref.watch(quizHistoryProvider),
          ),
      ],
    );
    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton(
          onPressed: () {
            ref.read(studyProvider.notifier).complete(task);
            context.go('/');
          },
          child: const Text(LessonZh.finish),
        ),
        if (task != StudyTask.preview)
          TextButton(
            onPressed: () {
              ref.read(studyProvider.notifier).complete(task);
              context.push('/quiz');
            },
            child: const Text(LessonZh.test),
          ),
        if (day.cost(task) > 0)
          TextButton(
            onPressed: () {
              ref.read(studyProvider.notifier).skip(task);
              context.go('/plan');
            },
            child: const Text(Zh.skip),
          ),
      ],
    );
    final support = task == StudyTask.review
        ? const _Practice(chapter: Chapter.vectors)
        : task == StudyTask.preview
        ? Column(
            children: [
              if (chapter == Chapter.solids) ...[const Solids(), gap16],
              _Practice(chapter: chapter),
            ],
          )
        : const Column(
            children: [
              Diagram(),
              gap8,
              Text(LessonZh.line, style: caption),
              gap24,
              _Practice(),
            ],
          );
    return Detail(
      repair ? Zh.angle : Zh.task(task, day.school),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final split = Pair.canSplit(context, constraints.maxWidth);
          return Pair(
            main: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                main,
                if (split) ...[gap24, actions],
              ],
            ),
            side: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                support,
                if (!split) ...[gap24, actions],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Equation extends StatelessWidget {
  const _Equation(this.value);
  final String value;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xffe5faf4),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Equation(value, style: strong),
  );
}

class _Model extends StatelessWidget {
  const _Model();
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Label('AB : AC = BD : DC', color: mint),
        for (final (label, value) in const [
          (LessonZh.common, LessonZh.family),
          (LessonZh.steps, LessonZh.method),
          (LessonZh.scope, LessonZh.applies),
          (LessonZh.limit, LessonZh.exception),
        ]) ...[gap16, SectionHeading(label, style: strong), gap8, Text(value)],
      ],
    ),
  );
}

class _Practice extends StatelessWidget {
  const _Practice({this.chapter});
  final Chapter? chapter;
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeading(LessonZh.linked, style: strong),
        gap8,
        for (final (name, answer) in [
          if (chapter case final c?)
            LessonZh.selfCheck[c.index]
          else
            for (final (i, q) in LessonZh.examples.indexed)
              (q, LessonZh.solutions[i]),
        ])
          Accordion(
            title: StudyText(name),
            children: [
              StudyText(answer, style: body),
              gap16,
            ],
          ),
      ],
    ),
  );
}

class ChapterReview extends StatelessWidget {
  const ChapterReview(this.chapter, {super.key});

  final Chapter chapter;

  @override
  Widget build(BuildContext context) => Detail(
    LessonZh.handout,
    child: Pair(
      main: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(LessonZh.reviewOnly, style: caption),
          gap16,
          ChapterCard(chapter),
        ],
      ),
      side: Column(
        children: [
          if (chapter == Chapter.solids) ...[const Solids(), gap16],
          _Practice(chapter: chapter),
        ],
      ),
    ),
  );
}

class ChapterCard extends StatelessWidget {
  const ChapterCard(this.chapter, {super.key});
  final Chapter chapter;
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(Zh.chapter(chapter), style: caption),
        gap8,
        SectionHeading(LessonZh.first[chapter.index], level: 3),
        gap8,
        Text(
          '${LessonZh.prereq} · ${LessonZh.foundation[chapter.index]}',
          style: caption,
        ),
        gap16,
        StudyText(LessonZh.notes[chapter.index]),
      ],
    ),
  );
}

class School extends ConsumerStatefulWidget {
  const School({super.key});
  @override
  ConsumerState<School> createState() => _SchoolState();
}

class _SchoolState extends ConsumerState<School> {
  Chapter? draft;

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(studyProvider);
    ref.listen(studyProvider.select((value) => value.paper), (_, _) {
      if (draft != null) setState(() => draft = null);
    });
    final evidence = chapterEvidence(day.paper);
    final suggestion = evidence?.suggestion;
    final chapter = draft ?? day.chapter ?? suggestion ?? day.school;
    final confirmed = chapter == day.chapter;
    return Detail(
      Zh.school,
      child: Pair(
        main: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(LessonZh.inferred, style: caption),
                  gap8,
                  SectionHeading(Zh.chapter(chapter)),
                  gap8,
                  Text(
                    confirmed
                        ? LessonZh.confirmed
                        : draft != null || suggestion != null
                        ? LessonZh.browsing
                        : LessonZh.example,
                  ),
                  if (evidence != null) ...[
                    gap8,
                    Text(
                      suggestion == null
                          ? LessonZh.ambiguousHomework(evidence.distinctPrompts)
                          : LessonZh.homeworkHint(
                              Zh.chapter(suggestion),
                              evidence.rows[suggestion]!,
                              evidence.distinctPrompts,
                            ),
                      style: caption,
                    ),
                    if (suggestion != null && suggestion != chapter)
                      TextButton(
                        onPressed: () => setState(() => draft = suggestion),
                        child: Text(
                          LessonZh.inspectChapter(suggestion.index + 1),
                        ),
                      ),
                  ],
                  gap16,
                  Wrap(
                    spacing: 8,
                    runSpacing: 10,
                    children: [
                      for (final c in Chapter.values)
                        ChoiceChip(
                          showCheckmark: false,
                          avatar: SizedBox.square(
                            dimension: 20,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: c == chapter
                                  ? const Icon(Icons.check, size: 18)
                                  : Text('${c.index + 1}', style: caption),
                            ),
                          ),
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          visualDensity: VisualDensity.standard,
                          label: Text(Zh.chapters[c.index]),
                          selected: c == chapter,
                          selectedColor: mint,
                          onSelected: (_) => setState(() => draft = c),
                        ),
                    ],
                  ),
                  gap16,
                  FilledButton(
                    onPressed: confirmed
                        ? null
                        : () {
                            ref.read(studyProvider.notifier).confirm(chapter);
                            setState(() => draft = null);
                          },
                    child: Text(confirmed ? LessonZh.saved : LessonZh.chapter),
                  ),
                ],
              ),
            ),
            gap24,
            const SectionHeading(LessonZh.handout),
            gap16,
            ChapterCard(chapter),
          ],
        ),
        side: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeading(LessonZh.preview),
            gap8,
            if (chapter.next case final next?) ...[
              const Text(LessonZh.fallback, style: caption),
              gap16,
              ChapterCard(next),
            ] else
              const Text(LessonZh.finishBook),
            if (confirmed) ...[
              gap16,
              if (day.cost(StudyTask.preview) > 0)
                FilledButton(
                  onPressed: () => context.push('/lesson/preview'),
                  child: Text(
                    LessonZh.startSchoolTask(
                      chapter.next == null
                          ? null
                          : Zh.chapters[chapter.next!.index],
                      day.cost(StudyTask.preview),
                    ),
                  ),
                )
              else ...[
                _Practice(chapter: chapter.next ?? chapter),
                gap8,
                TextButton(
                  onPressed: () => context.push('/plan'),
                  child: const Text(LessonZh.backToPlan),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
