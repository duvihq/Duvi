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

sealed class AnnualResource {
  const AnnualResource();
}

final class AnnualVideo extends AnnualResource {
  const AnnualVideo(this.lessonId);

  final String lessonId;
}

final class AnnualReadings extends AnnualResource {
  const AnnualReadings(this.nodes);

  final List<String> nodes;
}

final class AnnualMilestone {
  const AnnualMilestone({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.startMonth,
    required this.endMonth,
    required this.mastery,
    required this.tier,
    required this.resource,
    required this.methods,
  });

  final String id;
  final String title;
  final String subtitle;
  final int startMonth;
  final int endMonth;
  final int mastery;
  final CurriculumTier tier;
  final AnnualResource resource;
  final List<String> methods;

  AnnualMilestone copyWith({int? startMonth, int? endMonth, int? mastery}) =>
      AnnualMilestone(
        id: id,
        title: title,
        subtitle: subtitle,
        startMonth: startMonth ?? this.startMonth,
        endMonth: endMonth ?? this.endMonth,
        mastery: mastery ?? this.mastery,
        tier: tier,
        resource: resource,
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
  const RewardProfile({this.xp = 120});

  static const _xpPerLevel = 150;
  final int xp;

  int get level => (xp ~/ _xpPerLevel) + 1;
  int get xpIntoLevel => xp % _xpPerLevel;
  int get xpToNextLevel => _xpPerLevel - xpIntoLevel;
  double get levelProgress => xpIntoLevel / _xpPerLevel;

  RewardProfile earn(int points) => RewardProfile(xp: xp + points);
}

sealed class PlanAiState {
  const PlanAiState();
}

final class PlanAiIdle extends PlanAiState {
  const PlanAiIdle();
}

final class PlanAiAdjusted extends PlanAiState {
  const PlanAiAdjusted(this.paceNotes, [this.advice = const AdviceIdle()]);

  final List<String> paceNotes;
  final PlanAdvice advice;
}

sealed class PlanAdvice {
  const PlanAdvice();
}

final class AdviceIdle extends PlanAdvice {
  const AdviceIdle();
}

final class AdvicePending extends PlanAdvice {
  const AdvicePending();
}

final class AdviceReady extends PlanAdvice {
  const AdviceReady(this.summary, this.methodTip, this.paceNote);

  final String summary;
  final String methodTip;
  final String paceNote;
}

final class AdviceFailed extends PlanAdvice {
  const AdviceFailed();
}

final class RecalibrationResult {
  const RecalibrationResult({
    required this.milestones,
    required this.acceleratedTitles,
    required this.reinforcedTitles,
    required this.unchangedWeakTitles,
  });

  final List<AnnualMilestone> milestones;
  final List<(String title, int monthsSaved)> acceleratedTitles;
  final List<String> reinforcedTitles;
  final List<String> unchangedWeakTitles;
}

/// Allocate only spare months, in curriculum order. An earlier extension
/// must never shorten a later unit that still needs its full study time.
RecalibrationResult recalibrateAnnualMilestones(List<AnnualMilestone> source) {
  final spans = <int>[];
  final accelerated = <(String, int)>[];
  final reinforced = <String>[];
  final unchanged = <String>[];
  var cursor = source.firstOrNull?.startMonth ?? 1;
  var expectedStart = cursor;
  var available = 13 - cursor;
  for (final item in source) {
    if (item.startMonth != expectedStart ||
        item.startMonth < 1 ||
        item.endMonth < item.startMonth ||
        item.endMonth > 12) {
      throw ArgumentError('Expected consecutive months within one year.');
    }
    RangeError.checkValueInInterval(item.mastery, 0, 100, 'mastery');
    expectedStart = item.endMonth + 1;
    var span = expectedStart - item.startMonth;
    if (item.mastery >= 85 && span > 1) {
      span--;
      accelerated.add((item.title, 1));
    }
    spans.add(span);
    available -= span;
  }

  final updated = <AnnualMilestone>[];
  for (final (i, item) in source.indexed) {
    var span = spans[i];
    if (item.mastery < 65) {
      if (available > 0 && span < 5) {
        span++;
        available--;
        reinforced.add(item.title);
      } else {
        unchanged.add(item.title);
      }
    }
    updated.add(item.copyWith(startMonth: cursor, endMonth: cursor + span - 1));
    cursor += span;
  }
  return RecalibrationResult(
    milestones: List.unmodifiable(updated),
    acceleratedTitles: List.unmodifiable(accelerated),
    reinforcedTitles: List.unmodifiable(reinforced),
    unchangedWeakTitles: List.unmodifiable(unchanged),
  );
}

List<CheckpointGate> completeCheckpointGate(
  List<CheckpointGate> gates,
  String gateId,
) {
  final index = gates.indexWhere((g) => g.id == gateId);
  if (index < 0 || gates[index].status != GateStatus.active) return gates;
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
