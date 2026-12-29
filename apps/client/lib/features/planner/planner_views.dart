import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import 'checkpoint_dialog.dart';
import 'l10n/planner_zh.dart';
import 'planner_controller.dart';
import 'planner_models.dart';

class SeriesLadderSection extends ConsumerWidget {
  const SeriesLadderSection({super.key, required this.state});

  final PlannerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(plannerProvider.notifier);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(PlannerZh.seriesTitle),
          gap8,
          const Text(PlannerZh.seriesHint, style: caption),
          gap16,
          for (final (i, tier) in CurriculumTier.values.indexed) ...[
            if (i > 0) const Divider(height: 20),
            _TierRow(
              tier: tier,
              selected: state.targetTier == tier,
              unlocked: tier.index <= state.targetTier.index,
              onSelect: () => notifier.selectTargetTier(tier),
            ),
          ],
        ],
      ),
    );
  }
}

class _TierRow extends StatelessWidget {
  const _TierRow({
    required this.tier,
    required this.selected,
    required this.unlocked,
    required this.onSelect,
  });

  final CurriculumTier tier;
  final bool selected;
  final bool unlocked;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? mint
                : unlocked
                ? const Color(0xffe7f6f4)
                : paper,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? teal : edge),
          ),
          child: Text(
            'L${tier.index + 1}',
            style: caption.copyWith(
              color: selected ? ink : muted,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(PlannerZh.tierTitle(tier), style: strong),
                  Label(
                    PlannerZh.tierGroup(tier),
                    color: selected ? mint : paper,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(PlannerZh.tierDetail(tier), style: caption),
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: selected ? null : onSelect,
                  child: Text(
                    selected ? PlannerZh.currentTarget : PlannerZh.targetTier,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AnnualRoadmapSection extends ConsumerWidget {
  const AnnualRoadmapSection({super.key, required this.state});

  final PlannerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(plannerProvider.notifier);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(PlannerZh.annualTitle),
          gap8,
          const Text(PlannerZh.annualHint, style: caption),
          gap16,
          for (final (i, m) in state.milestones.indexed) ...[
            if (i > 0) gap16,
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: paper,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: edge),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Label(
                        PlannerZh.monthRange(m.startMonth, m.endMonth),
                        color: m.mastery >= 85
                            ? mint
                            : m.mastery < 65
                            ? sun
                            : const Color(0xffe8e7ff),
                      ),
                      Text(m.title, style: strong),
                      Label(PlannerZh.tierTitle(m.tier), color: Colors.white),
                    ],
                  ),
                  gap8,
                  Text(m.subtitle, style: caption),
                  gap8,
                  Text(
                    '${PlannerZh.masteryLabel} ${PlannerZh.masteryPercent(m.mastery)}',
                    style: caption.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Semantics(
                    label: '${m.title} · ${PlannerZh.masteryLabel}',
                    child: Slider(
                      value: m.mastery.toDouble(),
                      min: 0,
                      max: 100,
                      divisions: 20,
                      semanticFormatterCallback: (v) =>
                          PlannerZh.masteryPercent(v.round()),
                      onChanged: (v) =>
                          notifier.updateMilestoneMastery(m.id, v.round()),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final method in m.methods)
                        Label(method, color: Colors.white, foreground: teal),
                    ],
                  ),
                  gap8,
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: () =>
                          context.go('/videos?lesson=${m.videoId}'),
                      icon: const Icon(Icons.play_circle_outline_rounded),
                      label: const Text(PlannerZh.openVideoStudio),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class MonthlyPlanSection extends ConsumerWidget {
  const MonthlyPlanSection({super.key, required this.state});

  final PlannerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(plannerProvider.notifier);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(PlannerZh.monthlyTitle),
          gap8,
          const Text(PlannerZh.monthlyHint, style: caption),
          gap16,
          for (final (i, stage) in state.monthlyStages.indexed) ...[
            if (i > 0) gap16,
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: stage.completed ? const Color(0xffe7f6f4) : paper,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: stage.completed ? teal : edge),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Label(
                              stage.weekLabel,
                              color: stage.completed ? mint : Colors.white,
                            ),
                            Text(stage.title, style: strong),
                          ],
                        ),
                      ),
                      Label('+${stage.xpReward} XP', color: sun),
                    ],
                  ),
                  gap16,
                  const Text(PlannerZh.studyTasks, style: caption),
                  const SizedBox(height: 4),
                  for (final task in stage.tasks)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('• $task', style: body),
                    ),
                  gap8,
                  const Text(PlannerZh.studyMethods, style: caption),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final method in stage.methods)
                        Label(method, color: Colors.white, foreground: teal),
                    ],
                  ),
                  gap16,
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: OutlinedButton.icon(
                      onPressed: () => notifier.toggleMonthlyStage(stage.id),
                      icon: Icon(
                        stage.completed
                            ? Icons.check_circle_rounded
                            : Icons.flag_outlined,
                      ),
                      label: Text(
                        stage.completed
                            ? PlannerZh.completed
                            : '+${stage.xpReward} XP',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class CheckpointMapPanel extends StatelessWidget {
  const CheckpointMapPanel({super.key, required this.state});

  final PlannerState state;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(PlannerZh.checkpointMapTitle, style: strong),
          gap8,
          Text(
            '${PlannerZh.rankTitle(state.rewards.level)} · '
            '${PlannerZh.xpSummary(state.rewards.xp, state.rewards.level, state.rewards.streakDays)}',
            style: caption.copyWith(color: teal, fontWeight: FontWeight.w700),
          ),
          gap8,
          LinearProgressIndicator(
            value: state.rewards.levelProgress,
            minHeight: 8,
            borderRadius: BorderRadius.circular(8),
            backgroundColor: paper,
            color: teal,
          ),
          gap16,
          for (final gate in state.gates) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          switch (gate.status) {
                            GateStatus.completed => Icons.check_circle_rounded,
                            GateStatus.active =>
                              Icons.play_circle_filled_rounded,
                            GateStatus.locked => Icons.lock_outline_rounded,
                          },
                          color: switch (gate.status) {
                            GateStatus.completed => teal,
                            GateStatus.active => violet,
                            GateStatus.locked => muted,
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(gate.title, style: strong),
                            Text(
                              '${gate.methodTag} · +${gate.xpReward} XP',
                              style: caption,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: switch (gate.status) {
                      GateStatus.active => FilledButton(
                        onPressed: () => openCheckpoint(context, gate),
                        child: Text(
                          PlannerZh.startGate,
                          semanticsLabel: PlannerZh.gateAction(
                            gate.title,
                            PlannerZh.startGate,
                          ),
                        ),
                      ),
                      GateStatus.completed => TextButton(
                        onPressed: () => openCheckpoint(context, gate),
                        child: Text(
                          PlannerZh.practiceGate,
                          semanticsLabel: PlannerZh.gateAction(
                            gate.title,
                            PlannerZh.practiceGate,
                          ),
                        ),
                      ),
                      GateStatus.locked => const Label(PlannerZh.locked),
                    },
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
