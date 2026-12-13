import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/desk_zh.dart';
import '../../ui/studio.dart';
import '../../ui/study_navigation.dart';
import '../../ui/study_text.dart';
import 'study_controller.dart';

class PlanScreen extends ConsumerWidget {
  const PlanScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(studyProvider);
    return Detail(
      Zh.plan,
      bottom: usesBottomBar(context) ? const StudyNavigation(1) : null,
      child: LayoutBuilder(
        builder: (context, box) {
          final split = Pair.canSplit(context, box.maxWidth);
          return Pair(
            main: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(Zh.date(DateTime.now()), style: caption),
                gap8,
                const Text(Zh.today, style: title),
                gap16,
                if (!split) ...[Budget(day), gap16],
                PlanCard(day),
                if (day.previous != null) ...[gap16, Changes(day)],
              ],
            ),
            side: Column(
              children: [
                if (split) ...[Budget(day), gap16],
                _Week(day),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Week extends StatelessWidget {
  const _Week(this.day);
  final StudyDay day;
  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(Zh.future, style: strong),
          gap8,
          const Text(Zh.forecast, style: caption),
          for (final (i, items) in day.week.indexed) ...[
            gap16,
            Wrap(
              spacing: 16,
              children: [
                Text(
                  Zh.date(DateTime(today.year, today.month, today.day + i)),
                  style: body,
                ),
                Text(
                  items.isEmpty ? Zh.free : Zh.duration(total(items)),
                  style: strong,
                ),
              ],
            ),
            if (items.isNotEmpty)
              Text(
                items
                    .map((a) => '${Zh.name(a)} · ${Zh.duration(a.minutes)}')
                    .join('\n'),
                style: caption,
              ),
          ],
        ],
      ),
    );
  }
}

class Changes extends StatelessWidget {
  const Changes(this.day, {super.key});
  final StudyDay day;
  @override
  Widget build(BuildContext context) {
    final before = {for (final a in day.previous!) a.task: a};
    final now = day.plan;
    final lines = [
      for (final a in now)
        if (before[a.task]?.minutes != a.minutes ||
            before[a.task]?.school != a.school)
          Zh.changeLine(
            a,
            before[a.task]?.school == a.school ? before[a.task]?.minutes : null,
          ),
      for (final a in before.values)
        if (day.completed.contains(a.task)) '${Zh.done}  ·  ${Zh.name(a)}',
    ];
    final week = day.week;
    for (final (i, items) in week.indexed.skip(1)) {
      for (final a in items) {
        final reason = day.skipped.contains(a.task)
            ? Zh.skip
            : a.task == StudyTask.practice &&
                  day.repair &&
                  day.skipped.contains(StudyTask.repair)
            ? Zh.afterRepair
            : Zh.budgetLimit;
        lines.add(Zh.deferred(Zh.name(a), i, reason));
      }
    }
    return Panel(
      color: const Color(0xffe1fbf3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(Zh.before, style: strong),
          gap8,
          StudyText(
            lines.isEmpty ? Zh.noChange : lines.join('\n'),
            style: body,
          ),
        ],
      ),
    );
  }
}

class Budget extends ConsumerWidget {
  const Budget(this.day, {super.key});
  final StudyDay day;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(Zh.adjust, style: strong),
        gap16,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final value in [15, 30, 45, 60, 90])
              ChoiceChip(
                label: Text(Zh.duration(value)),
                selected: day.budget == value,
                selectedColor: mint,
                onSelected: (_) =>
                    ref.read(studyProvider.notifier).adjust(value),
              ),
          ],
        ),
        if (day.spent > 0) ...[gap16, Text(Zh.used(day.spent), style: caption)],
      ],
    ),
  );
}

class PlanCard extends ConsumerWidget {
  const PlanCard(this.day, {super.key, this.compact = false});
  final StudyDay day;
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = day.plan;
    final actions = ref.read(studyProvider.notifier);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(compact ? Zh.today : Zh.remaining(day), style: heading),
              if (compact)
                TextButton(
                  onPressed: () => context.push('/plan'),
                  child: const Text('${Zh.viewPlan}  ›'),
                ),
            ],
          ),
          if (compact)
            Text(Zh.summary(total(tasks), tasks.length), style: caption),
          gap16,
          Row(
            children: [
              for (final t in StudyTask.values)
                if (tasks.any((a) => a.task == t) || day.completed.contains(t))
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 5),
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: day.completed.contains(t) ? teal : edge,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
          gap8,
          if (tasks.isEmpty)
            Text(
              day.week.skip(1).any((items) => items.isNotEmpty)
                  ? Zh.clear
                  : Zh.empty,
              style: body,
            ),
          if (!compact &&
              day.repair &&
              !day.completed.contains(StudyTask.practice))
            const Text(Zh.priority, style: caption),
          for (final (index, a) in tasks.indexed) ...[
            if (index > 0) const Divider(height: 1),
            Tile(
              [
                'book-open',
                'notebook-pen',
                'clipboard-check',
                'lightbulb',
              ][a.task.index],
              Zh.name(a),
              '${Zh.duration(a.minutes)} · ${Zh.reason(a)}',
              () => context.push(
                [
                  '/lesson/review',
                  '/lesson/repair',
                  '/quiz',
                  '/lesson/preview',
                ][a.task.index],
              ),
              tint: const [
                Color(0xffe3faf4),
                Color(0xffece7ff),
                Color(0xffefedff),
                Color(0xfffff4d1),
              ][a.task.index],
            ),
            if (!compact)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => actions.skip(a.task),
                  child: Text(Zh.skip, semanticsLabel: Zh.skipTask(Zh.name(a))),
                ),
              ),
          ],
          if (!compact)
            for (final task in day.skipped)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(Zh.task(task, day.school), style: caption),
                  TextButton(
                    onPressed: () => actions.restore(task),
                    child: const Text(Zh.restore),
                  ),
                ],
              ),
          if (day.completed.isNotEmpty) ...[
            gap8,
            for (final task in day.completed)
              StudyText(
                '✓  ${Zh.task(task, day.school)} · ${Zh.done}',
                style: caption,
              ),
          ],
        ],
      ),
    );
  }
}
