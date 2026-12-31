import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/learning_progress.dart';
import '../byok/byok_client.dart';
import '../byok/byok_controller.dart';
import '../byok/byok_models.dart';
import '../desk/study_controller.dart';
import 'checkpoint_items.dart';
import 'checkpoint_round.dart';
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
    this.variants = const {},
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
  final Map<String, int> variants;

  CheckpointDraft checkpoint(String gateId) =>
      CheckpointDraft(gateId, variants[gateId] ?? 0);

  PlannerState copyWith({
    StudyTrackId? track,
    PlanHorizon? horizon,
    CurriculumTier? targetTier,
    List<AnnualMilestone>? milestones,
    List<MonthlyStage>? monthlyStages,
    List<CheckpointGate>? gates,
    RewardProfile? rewards,
    ConceptAnimationKind? animationKind,
    Map<String, int>? variants,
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
    variants: variants ?? this.variants,
  );
}

final plannerProvider = NotifierProvider<PlannerController, PlannerState>(
  PlannerController.new,
);

class PlannerController extends Notifier<PlannerState> {
  final _earned = <String>{};
  int _revision = 0;

  @override
  PlannerState build() {
    ref.listen(
      byokProvider.select((s) => s.config.activeProfile),
      (_, _) => stopAdvice(),
    );
    ref.listen(
      studyProvider.select((day) => day.budget),
      (_, _) => stopAdvice(),
    );
    final store = ref.read(progressProvider);
    final saved = store.read('planner');
    final track = enumOr(
      StudyTrackId.values,
      saved['track'],
      StudyTrackId.grade5ToJuniorAlgebra,
    );
    final earned = saved['earned'];
    if (earned is List<Object?>) _earned.addAll(earned.whereType<String>());
    for (final id in StudyTrackId.values) {
      for (final stage in defaultMonthlyStages(id)) {
        if (stage.completed) _earned.add('stage/${stage.id}');
      }
    }
    listenSelf((_, next) {
      store.save('planner', {
        'track': next.track.name,
        'horizon': next.horizon.name,
        'xp': next.rewards.xp,
        'earned': _earned.toList(),
        for (final id in StudyTrackId.values)
          id.name: id == next.track
              ? _snapshot(next)
              : store.read('planner')[id.name],
      });
    });
    final xp = saved['xp'];
    return _restore(track).copyWith(
      horizon: enumOr(PlanHorizon.values, saved['horizon'], PlanHorizon.series),
      rewards: xp is int && xp >= 0 && xp < 100000
          ? RewardProfile(xp: xp)
          : null,
    );
  }

  Map<String, Object?> _snapshot(PlannerState value) => {
    'tier': value.targetTier.name,
    'variants': value.variants,
    'mastery': {for (final m in value.milestones) m.id: m.mastery},
    'completed': [
      for (final s in value.monthlyStages)
        if (s.completed) s.id,
    ],
    'gates': [
      for (final g in value.gates)
        if (g.status == GateStatus.completed) g.id,
    ],
    'ends': [for (final m in value.milestones) m.endMonth],
  };

  PlannerState _restore(StudyTrackId track) {
    final initial = PlannerState.initial(track: track);
    final data = ref.read(progressProvider).read('planner')[track.name];
    if (data is! Map<String, Object?>) return initial;
    final mastery = data['mastery'];
    final completed = data['completed'];
    final gates = data['gates'];
    final variants = data['variants'];
    final validVariants = <String, int>{};
    if (variants is Map<String, Object?>) {
      for (final gate in initial.gates) {
        final variant = variants[gate.id];
        if (variant is int && variant >= 0 && variant < checkpointVariants) {
          validVariants[gate.id] = variant;
        }
      }
    }
    var restored = initial.gates;
    if (gates is List<Object?>) {
      for (final g in initial.gates) {
        if (gates.contains(g.id)) {
          restored = completeCheckpointGate(restored, g.id);
        }
      }
    }
    final milestones = initial.milestones.map((item) {
      final score = mastery is Map<String, Object?> ? mastery[item.id] : null;
      return score is int && score >= 0 && score <= 100
          ? item.copyWith(mastery: score)
          : item;
    }).toList();
    final ends = data['ends'];
    if (ends is List<Object?> && ends.length == milestones.length) {
      var start = 1;
      final dated = <AnnualMilestone>[];
      for (final (i, end) in ends.indexed) {
        if (end is! int || end < start || end > 12) break;
        dated.add(milestones[i].copyWith(startMonth: start, endMonth: end));
        start = end + 1;
      }
      if (dated.length == milestones.length) milestones.setAll(0, dated);
    }
    return initial.copyWith(
      targetTier: enumOr(
        CurriculumTier.values,
        data['tier'],
        initial.targetTier,
      ),
      gates: restored,
      variants: Map.unmodifiable(validVariants),
      milestones: milestones,
      monthlyStages: completed is List<Object?>
          ? [
              for (final stage in initial.monthlyStages)
                stage.copyWith(completed: completed.contains(stage.id)),
            ]
          : null,
    );
  }

  void selectHorizon(PlanHorizon horizon) {
    state = state.copyWith(horizon: horizon);
  }

  void selectTrack(StudyTrackId track) {
    if (track == state.track) return;
    _revision++;
    state = _restore(track)
        .copyWith(horizon: state.horizon, rewards: state.rewards);
  }

  void selectTargetTier(CurriculumTier tier) {
    _revision++;
    state = state.copyWith(targetTier: tier, aiState: const PlanAiIdle());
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
    _revision++;
    state = state.copyWith(
      milestones: List.unmodifiable(updated),
      aiState: const PlanAiIdle(),
    );
  }

  CheckpointReview? submitCheckpoint(CheckpointDraft draft) {
    final id = draft.gateId;
    final gate = state.gates.where((g) => g.id == id).firstOrNull;
    if (gate == null ||
        gate.status == GateStatus.locked ||
        draft.variant != (state.variants[id] ?? 0) ||
        !draft.complete) {
      return null;
    }
    final result = draft.grade();
    final advance = result.passed && gate.status == GateStatus.active;
    state = state.copyWith(
      variants: Map.unmodifiable({
        ...state.variants,
        id: (draft.variant + 1) % checkpointVariants,
      }),
      gates: advance ? completeCheckpointGate(state.gates, id) : null,
      rewards: advance ? state.rewards.earn(gate.xpReward) : null,
    );
    return result;
  }

  void toggleMonthlyStage(String stageId) {
    var earned = 0;
    final updated = [
      for (final stage in state.monthlyStages)
        if (stage.id == stageId)
          () {
            if (!stage.completed && _earned.add('stage/${stage.id}')) {
              earned = stage.xpReward;
            }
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

  void awardOnce(String event, int points) {
    if (points <= 0 || !_earned.add(event)) return;
    state = state.copyWith(rewards: state.rewards.earn(points));
  }

  Future<void> recalibratePlan() async {
    _revision++;
    final baseline = defaultAnnualMilestones(state.track);
    final result = recalibrateAnnualMilestones([
      for (final (i, item) in baseline.indexed)
        item.copyWith(mastery: state.milestones[i].mastery),
    ]);
    final paceNotes = <String>[
      for (final (title, saved) in result.acceleratedTitles)
        PlannerZh.paceShiftAccelerated(title, saved),
      for (final title in result.reinforcedTitles)
        PlannerZh.paceShiftReinforced(title),
      for (final title in result.unchangedWeakTitles)
        PlannerZh.paceShiftUnchanged(title),
    ];
    if (paceNotes.isEmpty) paceNotes.add(PlannerZh.paceShiftSteady());
    state = state.copyWith(
      milestones: result.milestones,
      rewards: _earned.add('pace/${state.track.name}')
          ? state.rewards.earn(15)
          : state.rewards,
      aiState: PlanAiAdjusted(List.unmodifiable(paceNotes)),
    );
  }

  void stopAdvice() {
    final current = state.aiState;
    if (current is! PlanAiAdjusted || current.advice is AdviceIdle) return;
    _revision++;
    state = state.copyWith(aiState: PlanAiAdjusted(current.paceNotes));
  }

  Future<void> requestAdvice({
    required PlanAiAdjusted plan,
    required ByokProfile confirmed,
    required int minutes,
  }) async {
    final current = state.aiState;
    if (current is! PlanAiAdjusted ||
        !identical(current, plan) ||
        current.advice is AdvicePending ||
        current.advice is AdviceReady ||
        minutes != ref.read(studyProvider).budget ||
        !identical(confirmed, ref.read(byokProvider).config.activeProfile) ||
        validateByokEndpoint(confirmed.endpointUrl) == null ||
        !confirmed.hasValidCredentials) {
      return;
    }
    final revision = ++_revision;
    final request = PlanAiRequest(
      trackTitle: PlannerZh.trackName(state.track),
      currentTierTitle: PlannerZh.tierTitle(state.targetTier),
      dailyMinutes: minutes,
      milestoneSummaries: [
        for (final m in state.milestones)
          '${m.title} (${PlannerZh.monthRange(m.startMonth, m.endMonth)}, ${m.mastery}%)',
      ],
    );
    void show(PlanAdvice advice) {
      if (!ref.mounted || revision != _revision) return;
      state = state.copyWith(
        aiState: PlanAiAdjusted(current.paceNotes, advice),
      );
    }

    show(const AdvicePending());
    try {
      final suggestion = await ref
          .read(byokGatewayProvider)
          .generatePlanAdjustment(profile: confirmed, request: request);
      show(
        AdviceReady(
          suggestion.summary,
          suggestion.studyMethodTip,
          suggestion.paceNote,
        ),
      );
    } on Object {
      show(const AdviceFailed());
    }
  }
}
