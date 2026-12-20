import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../byok/byok_client.dart';
import '../byok/byok_controller.dart';
import '../desk/study_controller.dart';
import 'l10n/planner_zh.dart';
import 'planner_catalog.dart';
import 'planner_models.dart';

final class PlannerState {
  const PlannerState({
    required this.track,
    required this.horizon,
    required this.targetTier,
    required this.milestones,
    required this.monthlyStages,
    required this.gates,
    required this.rewards,
    required this.animationKind,
    this.aiState = const PlanAiIdle(),
  });

  factory PlannerState.initial({
    StudyTrackId track = StudyTrackId.grade5ToJuniorAlgebra,
  }) => PlannerState(
    track: track,
    horizon: PlanHorizon.series,
    targetTier: track == StudyTrackId.grade5ToJuniorAlgebra
        ? CurriculumTier.juniorOlympiad
        : CurriculumTier.examPass,
    milestones: defaultAnnualMilestones(track),
    monthlyStages: defaultMonthlyStages(track),
    gates: defaultCheckpointGates(track),
    rewards: const RewardProfile(),
    animationKind: defaultAnimationForTrack(track),
  );

  final StudyTrackId track;
  final PlanHorizon horizon;
  final CurriculumTier targetTier;
  final List<AnnualMilestone> milestones;
  final List<MonthlyStage> monthlyStages;
  final List<CheckpointGate> gates;
  final RewardProfile rewards;
  final ConceptAnimationKind animationKind;
  final PlanAiState aiState;

  PlannerState copyWith({
    StudyTrackId? track,
    PlanHorizon? horizon,
    CurriculumTier? targetTier,
    List<AnnualMilestone>? milestones,
    List<MonthlyStage>? monthlyStages,
    List<CheckpointGate>? gates,
    RewardProfile? rewards,
    ConceptAnimationKind? animationKind,
    PlanAiState? aiState,
  }) => PlannerState(
    track: track ?? this.track,
    horizon: horizon ?? this.horizon,
    targetTier: targetTier ?? this.targetTier,
    milestones: milestones ?? this.milestones,
    monthlyStages: monthlyStages ?? this.monthlyStages,
    gates: gates ?? this.gates,
    rewards: rewards ?? this.rewards,
    animationKind: animationKind ?? this.animationKind,
    aiState: aiState ?? this.aiState,
  );
}

final plannerProvider = NotifierProvider<PlannerController, PlannerState>(
  PlannerController.new,
);

class PlannerController extends Notifier<PlannerState> {
  @override
  PlannerState build() => PlannerState.initial();

  void selectHorizon(PlanHorizon horizon) {
    state = state.copyWith(horizon: horizon);
  }

  void selectTrack(StudyTrackId track) {
    if (track == state.track) return;
    state = PlannerState.initial(track: track).copyWith(
      horizon: state.horizon,
      rewards: state.rewards,
    );
  }

  void selectTargetTier(CurriculumTier tier) {
    state = state.copyWith(targetTier: tier);
  }

  void selectAnimation(ConceptAnimationKind kind) {
    state = state.copyWith(animationKind: kind);
  }

  void updateMilestoneMastery(String milestoneId, int mastery) {
    final clamped = mastery.clamp(0, 100);
    final updated = [
      for (final item in state.milestones)
        item.id == milestoneId ? item.copyWith(mastery: clamped) : item,
    ];
    state = state.copyWith(milestones: List.unmodifiable(updated));
  }

  void completeGate(String gateId) {
    final target = state.gates.where((g) => g.id == gateId).firstOrNull;
    if (target == null || target.status == GateStatus.completed) return;
    final nextGates = completeCheckpointGate(state.gates, gateId);
    state = state.copyWith(
      gates: nextGates,
      rewards: state.rewards.earn(target.xpReward),
    );
  }

  void toggleMonthlyStage(String stageId) {
    var earned = 0;
    final updated = [
      for (final stage in state.monthlyStages)
        if (stage.id == stageId)
          () {
            if (!stage.completed) earned = stage.xpReward;
            return stage.copyWith(completed: !stage.completed);
          }()
        else
          stage,
    ];
    state = state.copyWith(
      monthlyStages: List.unmodifiable(updated),
      rewards: earned > 0 ? state.rewards.earn(earned) : state.rewards,
    );
  }

  void awardXp(int points) {
    if (points <= 0) return;
    state = state.copyWith(rewards: state.rewards.earn(points));
  }

  Future<void> recalibratePlan() async {
    final recalibrated = recalibrateAnnualMilestones(state.milestones);
    final paceNotes = <String>[
      for (final (title, saved) in recalibrated.acceleratedTitles)
        PlannerZh.paceShiftAccelerated(title, saved),
      for (final title in recalibrated.reinforcedTitles)
        PlannerZh.paceShiftReinforced(title),
      if (recalibrated.acceleratedTitles.isEmpty &&
          recalibrated.reinforcedTitles.isEmpty)
        PlannerZh.paceShiftSteady(),
    ];
    final activeProfile = ref.read(byokProvider).config.activeProfile;
    if (activeProfile == null) {
      state = state.copyWith(
        milestones: recalibrated.milestones,
        rewards: state.rewards.earn(15),
        aiState: PlanAiAdjusted(
          summary: paceNotes.first,
          methodTip: state.monthlyStages.first.methods.first,
          paceNotes: List.unmodifiable(paceNotes),
          usedByok: false,
        ),
      );
      return;
    }

    state = state.copyWith(
      milestones: recalibrated.milestones,
      aiState: const PlanAiUpdating(),
    );
    try {
      final day = ref.read(studyProvider);
      final suggestion = await ref
          .read(byokGatewayProvider)
          .generatePlanAdjustment(
            profile: activeProfile,
            request: PlanAiRequest(
              trackTitle: PlannerZh.trackName(state.track),
              currentTierTitle: PlannerZh.tierTitle(state.targetTier),
              dailyMinutes: day.budget,
              milestoneSummaries: [
                for (final m in recalibrated.milestones)
                  '${m.title} (${PlannerZh.monthRange(m.startMonth, m.endMonth)}, ${m.mastery}%)',
              ],
            ),
          );
      if (!ref.mounted) return;
      state = state.copyWith(
        rewards: state.rewards.earn(20),
        aiState: PlanAiAdjusted(
          summary: suggestion.summary,
          methodTip: suggestion.studyMethodTip,
          paceNotes: List.unmodifiable([suggestion.paceNote, ...paceNotes]),
          usedByok: true,
        ),
      );
    } on ByokGatewayException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(aiState: PlanAiError(error.message));
    } on Object {
      if (!ref.mounted) return;
      state = state.copyWith(
        aiState: PlanAiAdjusted(
          summary: paceNotes.first,
          methodTip: state.monthlyStages.first.methods.first,
          paceNotes: List.unmodifiable(paceNotes),
          usedByok: false,
        ),
      );
    }
  }
}
