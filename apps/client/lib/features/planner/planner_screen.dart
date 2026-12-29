import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/desk_zh.dart';
import '../../ui/studio.dart';
import '../../ui/study_navigation.dart';
import '../desk/plan.dart';
import '../desk/study_controller.dart';
import '../video/video_controller.dart';
import 'concept_animation.dart';
import 'daily_entry.dart';
import 'l10n/planner_zh.dart';
import 'planner_controller.dart';
import 'planner_models.dart';
import 'planner_views.dart';

class PlannerScreen extends ConsumerWidget {
  const PlannerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(plannerProvider);
    final day = ref.watch(studyProvider);
    final review = ref.watch(videoStudioProvider).reviewLessons;
    final compact = usesBottomBar(context);

    return Scaffold(
      appBar: const DuviShellAppBar(activeIndex: 0),
      bottomNavigationBar: compact ? const StudyNavigation(0) : null,
      body: SafeArea(
        child: Pair(
          main: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (state.horizon == PlanHorizon.series) ...[
                DailyEntry(day),
                gap16,
              ],
              _PlannerHero(state: state),
              gap16,
              for (final lesson in review) ...[
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(PlannerZh.review(lesson.title)),
                  onPressed: () =>
                      context.go('/videos?lesson=${lesson.id}&review=1'),
                ),
                gap8,
              ],
              _HorizonBar(state: state),
              gap16,
              switch (state.horizon) {
                PlanHorizon.series => SeriesLadderSection(state: state),
                PlanHorizon.annual => AnnualRoadmapSection(state: state),
                PlanHorizon.monthly => MonthlyPlanSection(state: state),
                PlanHorizon.daily => _DailyExecutionSection(day: day),
              },
              gap24,
              _AnimationPreviewCard(state: state),
            ],
          ),
          side: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CheckpointMapPanel(state: state),
              gap24,
              _QuickStudyLinks(day: day),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlannerHero extends ConsumerWidget {
  const _PlannerHero({required this.state});

  final PlannerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(plannerProvider.notifier);
    final updating = state.aiState is PlanAiUpdating;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffdefaf2), Color(0xffc7f5ec), Color(0xffcee9ff)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Label(
                PlannerZh.xpSummary(
                  state.rewards.xp,
                  state.rewards.level,
                  state.rewards.streakDays,
                ),
                color: Colors.white,
                foreground: teal,
              ),
              Label(PlannerZh.tierTitle(state.targetTier), color: sun),
            ],
          ),
          gap16,
          const SectionHeading(PlannerZh.headline, level: 1, style: title),
          gap8,
          Text(PlannerZh.trackNote(state.track), style: body),
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final track in StudyTrackId.values)
                ChoiceChip(
                  label: Text(PlannerZh.trackName(track)),
                  selected: state.track == track,
                  selectedColor: Colors.white,
                  onSelected: (_) => notifier.selectTrack(track),
                ),
            ],
          ),
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: updating ? null : notifier.recalibratePlan,
                icon: const Icon(Icons.auto_awesome_rounded),
                label: Text(
                  updating ? PlannerZh.recalibrating : PlannerZh.recalibrate,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/videos'),
                icon: const Glyph('book-open', size: 18),
                label: const Text(PlannerZh.openVideoStudio),
              ),
              TextButton.icon(
                onPressed: () => context.go('/capture'),
                icon: const Glyph('camera', size: 18),
                label: const Text(PlannerZh.openPaperCapture),
              ),
            ],
          ),
          ...switch (state.aiState) {
            PlanAiIdle() => const <Widget>[],
            PlanAiUpdating() => const [
              gap16,
              LinearProgressIndicator(semanticsLabel: PlannerZh.recalibrating),
            ],
            final PlanAiAdjusted adjusted => [
              gap16,
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(PlannerZh.shiftBannerTitle, style: strong),
                        Label(
                          adjusted.usedByok
                              ? PlannerZh.aiAdjustedBadge
                              : PlannerZh.localAdjustedBadge,
                          color: mint,
                        ),
                      ],
                    ),
                    gap8,
                    Text(adjusted.summary, style: body),
                    for (final note in adjusted.paceNotes.take(2))
                      Text('• $note', style: caption),
                    gap8,
                    Text(
                      '${PlannerZh.studyMethods}：${adjusted.methodTip}',
                      style: caption.copyWith(color: teal),
                    ),
                  ],
                ),
              ),
            ],
            final PlanAiError error => [
              gap16,
              Semantics(
                liveRegion: true,
                child: Label(
                  error.message,
                  color: const Color(0xfffff0ee),
                  foreground: const Color(0xffb42318),
                ),
              ),
            ],
          },
        ],
      ),
    );
  }
}

class _HorizonBar extends ConsumerWidget {
  const _HorizonBar({required this.state});

  final PlannerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(plannerProvider.notifier);
    return Panel(
      padding: 14,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final horizon in PlanHorizon.values)
            ChoiceChip(
              label: Text(PlannerZh.horizonLabel(horizon)),
              selected: state.horizon == horizon,
              selectedColor: mint,
              onSelected: (_) => notifier.selectHorizon(horizon),
            ),
        ],
      ),
    );
  }
}

class _DailyExecutionSection extends StatelessWidget {
  const _DailyExecutionSection({required this.day});

  final StudyDay day;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Budget(day),
        gap16,
        if (day.hasPlanEvidence) ...[
          PlanCard(day),
          if (day.previous != null) ...[gap16, Changes(day)],
        ] else if (!day.awaitingQuizRecall)
          Panel(
            padding: 16,
            child: Tile(
              'clipboard-check',
              Zh.restart,
              Zh.noHistory,
              () => context.push('/quiz'),
              tint: const Color(0xffefedff),
            ),
          ),
      ],
    );
  }
}

class _AnimationPreviewCard extends ConsumerWidget {
  const _AnimationPreviewCard({required this.state});

  final PlannerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(plannerProvider.notifier);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                const SectionHeading(PlannerZh.animationCardTitle),
                TextButton(
                  onPressed: () => context.go('/videos'),
                  child: const Text('${PlannerZh.openVideoStudio}  ›'),
                ),
              ],
            ),
          ),
          gap8,
          const Text(PlannerZh.animationCardSub, style: caption),
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in ConceptAnimationKind.values)
                ChoiceChip(
                  label: Text(PlannerZh.animationTitle(kind).split('：').first),
                  selected: state.animationKind == kind,
                  selectedColor: mint,
                  onSelected: (_) => notifier.selectAnimation(kind),
                ),
            ],
          ),
          gap16,
          ConceptAnimationPlayer(kind: state.animationKind),
        ],
      ),
    );
  }
}

class _QuickStudyLinks extends StatelessWidget {
  const _QuickStudyLinks({required this.day});

  final StudyDay day;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(Zh.school, style: strong),
          gap8,
          Tile(
            'clipboard-check',
            PlannerZh.openQuiz,
            Zh.noHistory,
            () => context.push('/quiz'),
            tint: const Color(0xffefedff),
          ),
          const Divider(height: 1),
          Tile(
            'chart-line',
            PlannerZh.openHistory,
            Zh.record,
            () => context.push('/history'),
            tint: const Color(0xffe7f6f4),
          ),
          const Divider(height: 1),
          Tile(
            'book-marked',
            Zh.chapter(day.school),
            day.school.next == null ? Zh.finalChapter : Zh.sync,
            () => context.push('/school'),
          ),
        ],
      ),
    );
  }
}
