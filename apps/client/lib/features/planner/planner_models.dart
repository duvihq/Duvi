enum CurriculumTier {
  textbook,
  syncBoost,
  schoolExam,
  examPass,
  examCapstone,
  juniorOlympiad,
  seniorOlympiad,
}

enum StudyTrackId { grade5ToJuniorAlgebra, highSchoolVectors }

enum PlanHorizon { series, annual, monthly, daily }

enum ConceptAnimationKind { vectors, polynomials, angleBisector }

enum GateStatus { completed, active, locked }

final class AnnualMilestone {
  const AnnualMilestone({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.startMonth,
    required this.endMonth,
    required this.mastery,
    required this.tier,
    required this.videoId,
    required this.methods,
  });

  final String id;
  final String title;
  final String subtitle;
  final int startMonth;
  final int endMonth;
  final int mastery;
  final CurriculumTier tier;
  final String videoId;
  final List<String> methods;

  AnnualMilestone copyWith({
    int? startMonth,
    int? endMonth,
    int? mastery,
  }) => AnnualMilestone(
    id: id,
    title: title,
    subtitle: subtitle,
    startMonth: startMonth ?? this.startMonth,
    endMonth: endMonth ?? this.endMonth,
    mastery: mastery ?? this.mastery,
    tier: tier,
    videoId: videoId,
    methods: methods,
  );
}

final class MonthlyStage {
  const MonthlyStage({
    required this.id,
    required this.weekLabel,
    required this.title,
    required this.tasks,
    required this.methods,
    required this.xpReward,
    this.completed = false,
  });

  final String id;
  final String weekLabel;
  final String title;
  final List<String> tasks;
  final List<String> methods;
  final int xpReward;
  final bool completed;

  MonthlyStage copyWith({bool? completed}) => MonthlyStage(
    id: id,
    weekLabel: weekLabel,
    title: title,
    tasks: tasks,
    methods: methods,
    xpReward: xpReward,
    completed: completed ?? this.completed,
  );
}

final class CheckpointGate {
  const CheckpointGate({
    required this.id,
    required this.order,
    required this.title,
    required this.methodTag,
    required this.xpReward,
    required this.status,
  });

  final String id;
  final int order;
  final String title;
  final String methodTag;
  final int xpReward;
  final GateStatus status;

  CheckpointGate copyWith({GateStatus? status}) => CheckpointGate(
    id: id,
    order: order,
    title: title,
    methodTag: methodTag,
    xpReward: xpReward,
    status: status ?? this.status,
  );
}

final class RewardProfile {
  const RewardProfile({this.xp = 120, this.streakDays = 3});

  final int xp;
  final int streakDays;

  int get level => (xp ~/ 150) + 1;
  int get xpIntoLevel => xp % 150;
  double get levelProgress => (xpIntoLevel / 150).clamp(0.0, 1.0);

  RewardProfile earn(int points) => RewardProfile(
    xp: xp + points,
    streakDays: streakDays,
  );
}

sealed class PlanAiState {
  const PlanAiState();
}

final class PlanAiIdle extends PlanAiState {
  const PlanAiIdle();
}

final class PlanAiUpdating extends PlanAiState {
  const PlanAiUpdating();
}

final class PlanAiAdjusted extends PlanAiState {
  const PlanAiAdjusted({
    required this.summary,
    required this.methodTip,
    required this.paceNotes,
    required this.usedByok,
  });

  final String summary;
  final String methodTip;
  final List<String> paceNotes;
  final bool usedByok;
}

final class PlanAiError extends PlanAiState {
  const PlanAiError(this.message);
  final String message;
}

final class RecalibrationResult {
  const RecalibrationResult({
    required this.milestones,
    required this.acceleratedTitles,
    required this.reinforcedTitles,
  });

  final List<AnnualMilestone> milestones;
  final List<(String title, int monthsSaved)> acceleratedTitles;
  final List<String> reinforcedTitles;
}

/// Pure deterministic recalibration of an annual plan based on student mastery.
///
/// Modules with mastery >= 85% compress by 1 month (minimum 1 month span) and
/// pull subsequent modules earlier; modules with mastery < 65% receive a
/// consolidation extension when calendar room exists.
RecalibrationResult recalibrateAnnualMilestones(
  List<AnnualMilestone> source,
) {
  if (source.isEmpty) {
    return const RecalibrationResult(
      milestones: [],
      acceleratedTitles: [],
      reinforcedTitles: [],
    );
  }
  final updated = <AnnualMilestone>[];
  final accelerated = <(String, int)>[];
  final reinforced = <String>[];
  var cursorMonth = source.first.startMonth.clamp(1, 12);

  for (var i = 0; i < source.length; i++) {
    final item = source[i];
    final originalSpan = (item.endMonth - item.startMonth + 1).clamp(1, 12);
    var span = originalSpan;
    if (item.mastery >= 85 && originalSpan > 1) {
      span = originalSpan - 1;
      accelerated.add((item.title, 1));
    } else if (item.mastery < 65) {
      if (originalSpan < 5) span = originalSpan + 1;
      reinforced.add(item.title);
    }
    final remainingSlots = source.length - 1 - i;
    final maxEnd = (12 - remainingSlots).clamp(cursorMonth, 12);
    final endMonth = (cursorMonth + span - 1).clamp(cursorMonth, maxEnd);
    updated.add(
      item.copyWith(startMonth: cursorMonth, endMonth: endMonth),
    );
    cursorMonth = (endMonth + 1).clamp(1, 12);
  }

  return RecalibrationResult(
    milestones: List.unmodifiable(updated),
    acceleratedTitles: List.unmodifiable(accelerated),
    reinforcedTitles: List.unmodifiable(reinforced),
  );
}

List<CheckpointGate> completeCheckpointGate(
  List<CheckpointGate> gates,
  String gateId,
) {
  final index = gates.indexWhere((g) => g.id == gateId);
  if (index < 0 || gates[index].status == GateStatus.completed) return gates;
  final next = <CheckpointGate>[];
  for (var i = 0; i < gates.length; i++) {
    final gate = gates[i];
    if (i == index) {
      next.add(gate.copyWith(status: GateStatus.completed));
    } else if (i == index + 1 && gate.status == GateStatus.locked) {
      next.add(gate.copyWith(status: GateStatus.active));
    } else {
      next.add(gate);
    }
  }
  return List.unmodifiable(next);
}
