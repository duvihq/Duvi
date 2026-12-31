enum StudyTask {
  review('math.vectors.operations', 10),
  repair('math.geometry.angle_bisector', 12),
  practice('math.geometry.angle_bisector', 15),
  preview(null, 8);

  const StudyTask(this.nodeId, this.minutes);
  final String? nodeId;
  final int minutes;
}

const masteryThreshold = 80;

final class QuizEvidence {
  const QuizEvidence({
    required this.id,
    required this.percent,
    this.repairPercent,
    this.reviewPercent,
  });

  final String id;
  final int percent;
  final int? repairPercent;
  final int? reviewPercent;

  // Older records may only have an overall score for this decision.
  bool get needsRepair => (repairPercent ?? percent) < masteryThreshold;
}

typedef Allocation = ({StudyTask task, int minutes, Chapter? school});
typedef Plan = List<Allocation>;

int total(Plan items) => items.fold(0, (n, item) => n + item.minutes);

Plan schedule({
  required int budget,
  required bool needsRepair,
  required Set<StudyTask> completed,
  int? repairPercent,
  int? reviewPercent,
  Chapter school = Chapter.vectors,
  Set<StudyTask> skipped = const {},
  List<StudyTask>? ranking,
}) {
  final candidates = [
    if (needsRepair) StudyTask.repair,
    if (needsRepair) StudyTask.practice,
    StudyTask.review,
    if (!needsRepair) StudyTask.practice,
    StudyTask.preview,
  ];
  final order =
      ranking != null &&
          ranking.isNotEmpty &&
          ranking.toSet().length == ranking.length &&
          candidates.toSet().containsAll(ranking)
      ? ranking
      : null;
  final result = <Allocation>[];
  for (final task in order ?? candidates) {
    if (completed.contains(task) || skipped.contains(task)) continue;
    final blocked =
        task == StudyTask.practice &&
        needsRepair &&
        !completed.contains(StudyTask.repair) &&
        !result.any((a) => a.task == StudyTask.repair);
    final minutes = switch (task) {
      StudyTask.repair when (repairPercent ?? 0) >= masteryThreshold => 5,
      StudyTask.review when (reviewPercent ?? 0) >= masteryThreshold => 6,
      _ => task.minutes,
    };
    if (blocked || total(result) + minutes > budget) {
      if (order != null) {
        return schedule(
          budget: budget,
          needsRepair: needsRepair,
          completed: completed,
          repairPercent: repairPercent,
          reviewPercent: reviewPercent,
          school: school,
          skipped: skipped,
        );
      }
      continue;
    }
    result.add((
      task: task,
      minutes: minutes,
      school: task == StudyTask.preview ? school : null,
    ));
  }
  return List.unmodifiable(result);
}

enum PaperSource { exam, homework, practice }

enum Mark { wrong, correct, unknown }

enum Finding { midpoint, normalized, manual, teacherCorrect }

final class Entry {
  const Entry(this.prompt, this.step, this.mark, {this.page = 1});
  final String prompt;
  final String step;
  final Mark mark;
  final int page;
  bool get untouched =>
      prompt.trim().isEmpty && step.trim().isEmpty && mark == Mark.unknown;
}

enum PaperOrigin { manual, sample, byok, school }

final class Paper {
  Paper(
    this.source,
    List<Entry> entries, {
    this.remotePaperId,
    this.remoteNeedsRepair,
    bool isSample = false,
  }) : origin = remotePaperId != null
           ? PaperOrigin.school
           : isSample
           ? PaperOrigin.sample
           : PaperOrigin.manual,
       indexed = _index(entries);

  Paper.byok(this.source, List<Entry> entries, {required bool needsRepair})
    : origin = PaperOrigin.byok,
      remotePaperId = null,
      remoteNeedsRepair = needsRepair,
      indexed = _index(entries);

  static List<(int, Entry)> _index(List<Entry> entries) =>
      List.unmodifiable(entries.indexed.where((row) => !row.$2.untouched));

  final PaperSource source;
  final PaperOrigin origin;
  final String? remotePaperId;
  final bool? remoteNeedsRepair;
  bool get isSample => origin == PaperOrigin.sample;
  final List<(int, Entry)> indexed;
  Iterable<Entry> get entries => indexed.map((row) => row.$2);
}

enum Chapter {
  sets('math.sets.concept'),
  logicAndInequalities('math.algebra.inequalities'),
  functions('math.functions.concept'),
  exponents('math.algebra.exponents'),
  trigonometry('math.trigonometry.radians'),
  vectors('math.vectors.concept'),
  complex('math.algebra.complex_numbers'),
  solids('math.geometry.solids'),
  statistics('math.statistics.sampling'),
  probability('math.probability.events');

  const Chapter(this.firstNode);
  final String firstNode;

  Chapter? get next => this == values.last ? null : values[index + 1];
}

extension TaskContent on Allocation {
  Chapter? get lesson => school?.next ?? school;
  String get nodeId => lesson?.firstNode ?? task.nodeId!;
}

/// Whether today's plan has considered quizzes saved on this device.
///
/// Pending lasts until that read finishes, so the desk does not call a
/// returning student new before the scores are known.
enum SavedQuiz { pending, absent, restored }

final class StudyDay {
  const StudyDay({
    required this.date,
    this.covered = const {},
    this.budget = 45,
    this.completed = const {},
    this.reopenedByPaper = const {},
    this.skippedBeforePaper = const {},
    this.skipped = const {},
    this.spent = 0,
    this.paper,
    this.chapter,
    this.evidence,
    this.previous,
    this.paperNeedsRepair = false,
    this.reports = const [],
    this.savedQuiz = SavedQuiz.pending,
  });
  final DateTime date;
  final int budget;

  /// Work done on earlier days of the current round. Do not charge its
  /// minutes again or list it among today's completions.
  final Set<StudyTask> covered;
  final Set<StudyTask> completed;
  final Set<StudyTask> reopenedByPaper;
  // A new diagnosis can resume a skipped task for this paper only.
  final Set<StudyTask> skippedBeforePaper;
  final Set<StudyTask> skipped;
  final int spent;
  final Paper? paper;
  final Chapter? chapter;
  final QuizEvidence? evidence;
  final Plan? previous;
  final bool paperNeedsRepair;
  final List<String> reports;
  final SavedQuiz savedQuiz;
  Set<StudyTask> get finished => {
    ...covered.difference(reopenedByPaper),
    ...completed,
  };

  int? get percent => evidence?.percent;
  bool get repair => paperNeedsRepair || (evidence?.needsRepair ?? false);
  bool get hasPlanEvidence =>
      paper != null || percent != null || chapter != null;
  bool get awaitingQuizRecall =>
      savedQuiz == SavedQuiz.pending && !hasPlanEvidence;
  Chapter get school => chapter ?? Chapter.vectors;
  int? get applicableRepairPercent =>
      paperNeedsRepair && !finished.contains(StudyTask.practice)
      ? null
      : evidence?.repairPercent;
  Plan get plan => schedule(
    budget: budget - spent,
    needsRepair: repair,
    completed: finished,
    skipped: skipped,
    school: school,
    repairPercent: applicableRepairPercent,
    reviewPercent: evidence?.reviewPercent,
  );

  List<Plan> get week {
    final days = [plan];
    final projected = finished;
    while (days.length < 7) {
      projected.addAll(days.last.map((a) => a.task));
      days.add(
        schedule(
          budget: budget,
          needsRepair: repair,
          completed: projected,
          repairPercent: applicableRepairPercent,
          reviewPercent: evidence?.reviewPercent,
          school: school,
        ),
      );
    }
    return days;
  }

  int cost(StudyTask task) =>
      plan.where((a) => a.task == task).firstOrNull?.minutes ?? 0;

  StudyDay change({
    int? minutes,
    Set<StudyTask>? prior,
    Set<StudyTask>? done,
    Set<StudyTask>? reopened,
    Set<StudyTask>? skippedBeforePaper,
    Set<StudyTask>? deferred,
    int? used,
    Paper? submitted,
    Chapter? confirmed,
    QuizEvidence? evidence,
    bool? paperNeedsRepair,
    String? report,
    Plan? before,
    SavedQuiz? quiz,
  }) => StudyDay(
    date: date,
    covered: prior ?? covered,
    budget: minutes ?? budget,
    completed: done ?? completed,
    reopenedByPaper: reopened ?? reopenedByPaper,
    skippedBeforePaper: skippedBeforePaper ?? this.skippedBeforePaper,
    skipped: deferred ?? skipped,
    spent: used ?? spent,
    paper: submitted ?? paper,
    chapter: confirmed ?? chapter,
    evidence: evidence ?? this.evidence,
    previous: before ?? previous,
    paperNeedsRepair: paperNeedsRepair ?? this.paperNeedsRepair,
    reports: report == null ? reports : List.unmodifiable([...reports, report]),
    savedQuiz: quiz ?? savedQuiz,
  );

  StudyDay onDate(DateTime today) {
    if (today == date) return this;
    return StudyDay(
      date: today,
      budget: budget,
      chapter: chapter,
      covered: {...covered, ...completed, ...reopenedByPaper},
      reopenedByPaper: reopenedByPaper,
      paper: paper,
      paperNeedsRepair: paperNeedsRepair,
      reports: reports,
      evidence: evidence,
      savedQuiz: savedQuiz,
    )._startNextRoundIfDue();
  }

  StudyDay _startNextRoundIfDue() {
    final candidates = StudyTask.values.where(
      (task) => task != StudyTask.repair || repair,
    );
    final priorDone = covered.difference(reopenedByPaper);
    return priorDone.containsAll(candidates)
        ? change(prior: const {}, reopened: const {})
        : this;
  }

  StudyDay withoutPaper() {
    final deferred = {...skipped, ...skippedBeforePaper}
      ..removeAll(reopenedByPaper);
    if (!(evidence?.needsRepair ?? false)) deferred.remove(StudyTask.repair);
    return StudyDay(
      date: date,
      budget: budget,
      chapter: chapter,
      covered: covered,
      completed: {...completed, ...reopenedByPaper.difference(covered)},
      skipped: deferred,
      spent: spent,
      evidence: evidence,
      savedQuiz: savedQuiz,
    )._startNextRoundIfDue();
  }

  StudyDay withoutSavedQuiz() => StudyDay(
    date: date,
    covered: covered,
    budget: budget,
    completed: completed,
    reopenedByPaper: reopenedByPaper,
    skippedBeforePaper: skippedBeforePaper.difference({StudyTask.repair}),
    skipped: paperNeedsRepair
        ? skipped
        : skipped.difference({StudyTask.repair}),
    spent: spent,
    paper: paper,
    chapter: chapter,
    paperNeedsRepair: paperNeedsRepair,
    reports: reports,
    savedQuiz: SavedQuiz.absent,
  )._startNextRoundIfDue();
}
