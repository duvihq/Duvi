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
      bottom: usesBottomBar(context) ? const StudyNavigation(0) : null,
      child: LayoutBuilder(
        builder: (context, box) {
          final split = Pair.canSplit(context, box.maxWidth);
          return Pair(
            main: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(Zh.date(day.date), style: caption),
                gap8,
                const SectionHeading(Zh.today, style: title),
                gap16,
                if (!split) ...[Budget(day), gap16],
                if (day.hasPlanEvidence) ...[
                  PlanCard(day),
                  if (day.previous != null) ...[gap16, Changes(day)],
                ] else if (!day.awaitingQuizRecall)
                  const Text(Zh.noHistory, style: body),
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
    final today = day.date;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(Zh.future, style: strong),
          gap8,
          const Text(Zh.forecast, style: caption),
          if (day.hasPlanEvidence)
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
                    items.isEmpty
                        ? i == 0
                              ? Zh.free
                              : Zh.roundDone
                        : Zh.duration(total(items)),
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
          const SectionHeading(Zh.before, style: strong),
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
        const SectionHeading(Zh.adjust, style: strong),
        gap16,
        RadioGroup<int>(
          groupValue: day.budget,
          onChanged: (value) {
            if (value != null) ref.read(studyProvider.notifier).adjust(value);
          },
          child: const Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _BudgetChip(15),
              _BudgetChip(30),
              _BudgetChip(45),
              _BudgetChip(60),
              _BudgetChip(90),
            ],
          ),
        ),
        gap8,
        const Text(Zh.dayScope, style: caption),
        if (day.spent > 0) ...[gap16, Text(Zh.used(day.spent), style: caption)],
      ],
    ),
  );
}

class _BudgetChip extends StatefulWidget {
  const _BudgetChip(this.minutes);

  final int minutes;

  @override
  State<_BudgetChip> createState() => _BudgetChipState();
}

class _BudgetChipState extends State<_BudgetChip> {
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawRadio<int>(
    value: widget.minutes,
    mouseCursor: const WidgetStatePropertyAll(SystemMouseCursors.click),
    toggleable: false,
    focusNode: _focusNode,
    autofocus: false,
    groupRegistry: RadioGroup.maybeOf<int>(context),
    enabled: true,
    builder: (context, state) {
      final selected = state.value == true;
      final side = state.states.contains(WidgetState.focused)
          ? focusSide
          : BorderSide(color: muted, width: selected ? 2 : 1);
      final reduce = MediaQuery.disableAnimationsOf(context);
      return AnimatedContainer(
        key: ValueKey(reduce),
        duration: reduce ? Duration.zero : const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        padding: EdgeInsets.symmetric(
          horizontal: 14 - side.width,
          vertical: 8 - side.width,
        ),
        decoration: ShapeDecoration(
          color: selected ? mint : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: side,
          ),
        ),
        child: Center(
          widthFactor: 1,
          child: Text(
            Zh.duration(widget.minutes),
            style: caption.copyWith(color: selected ? ink : muted),
          ),
        ),
      );
    },
  );
}

String studyTaskRoute(StudyTask task) => switch (task) {
  StudyTask.practice => '/quiz',
  StudyTask.review || StudyTask.repair || StudyTask.preview =>
    '/lesson/${task.name}',
};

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
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                SectionHeading(
                  compact ? Zh.today : Zh.remaining(day),
                  level: compact ? 2 : 3,
                ),
                if (compact)
                  TextButton(
                    onPressed: () => context.push('/plan'),
                    child: const Text('${Zh.viewPlan}  ›'),
                  )
                else
                  Text(Zh.dailyBudget(day.budget), style: caption),
              ],
            ),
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
              !day.finished.contains(StudyTask.practice))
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
              '${Zh.duration(a.minutes)} · ${Zh.reason(a, day)}',
              () => context.push(studyTaskRoute(a.task)),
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
