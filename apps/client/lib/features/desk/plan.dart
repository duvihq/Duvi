import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/desk_zh.dart';
import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import 'study_controller.dart';

class PlanScreen extends ConsumerWidget {
  const PlanScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(studyProvider);
    return Detail(
      Zh.plan,
      child: Pair(
        main: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(Zh.date(DateTime.now()), style: caption),
            gap8,
            const SectionHeading(Zh.today, style: title),
            gap16,
            PlanCard(day),
            gap16,
            if (day.previous != null) Changes(day),
          ],
        ),
        side: Column(
          children: [
            Budget(day),
            gap16,
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeading(Zh.future, style: strong),
                  gap16,
                  for (final date in List.generate(
                    7,
                    (i) => DateTime.now().add(Duration(days: i)),
                  ))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 16,
                        children: [
                          Text(Zh.date(date), style: body),
                          Text(
                            Zh.duration(
                              total(
                                date.day == DateTime.now().day
                                    ? day.plan
                                    : schedule(
                                        budget: day.budget,
                                        needsRepair: day.repair,
                                        completed: {},
                                        scorePercent: day.percent,
                                      ),
                              ),
                            ),
                            style: strong,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Changes extends StatelessWidget {
  const Changes(this.day, {super.key});
  final StudyDay day;
  @override
  Widget build(BuildContext context) {
    final before = {for (final a in day.previous!) a.task: a.minutes};
    final now = day.plan;
    final lines = [
      for (final a in now)
        if (before[a.task] != a.minutes) Zh.changeLine(a, before[a.task]),
      for (final k in before.keys)
        if (!now.any((a) => a.task == k))
          '${day.completed.contains(k) ? Zh.done : Zh.removed}  ·  ${Zh.tasks[k.index]}',
    ];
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
        gap16,
        Text(Zh.remaining(day), style: caption),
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
      return Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: ShapeDecoration(
          color: selected ? mint : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: side,
          ),
        ),
        child: Text(Zh.duration(widget.minutes), style: caption),
      );
    },
  );
}

class PlanCard extends StatelessWidget {
  const PlanCard(this.day, {super.key, this.compact = false});
  final StudyDay day;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final tasks = day.plan;
    final inlineTime =
        MediaQuery.textScalerOf(context).scale(16) > 20 ||
        MediaQuery.sizeOf(context).width < 430;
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
                  ),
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
            Text(day.hasDiagnosis ? Zh.empty : Zh.noHistory, style: body),
          for (final (index, a) in tasks.indexed) ...[
            if (index > 0) const Divider(height: 1),
            Tile(
              [
                'book-open',
                'notebook-pen',
                'clipboard-check',
                'lightbulb',
              ][a.task.index],
              Zh.tasks[a.task.index],
              inlineTime
                  ? '${Zh.duration(a.minutes)} · ${Zh.reasons[a.task.index]}'
                  : Zh.reasons[a.task.index],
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
              trailing: inlineTime
                  ? null
                  : Text(Zh.duration(a.minutes), style: caption),
            ),
          ],
          if (day.completed.isNotEmpty) ...[
            gap8,
            for (final task in day.completed)
              StudyText(
                '✓  ${Zh.tasks[task.index]} · ${Zh.done}',
                style: caption,
              ),
          ],
        ],
      ),
    );
  }
}
