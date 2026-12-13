enum StudyTask {
  review('math.vectors.operations', 10),
  repair('math.geometry.angle_bisector', 12),
  practice('math.geometry.angle_bisector', 15),
  preview('math.geometry.solids', 8);

  const StudyTask(this.nodeId, this.minutes);
  final String nodeId;
  final int minutes;
}

typedef Allocation = ({StudyTask task, int minutes});
typedef Plan = List<Allocation>;

int total(Plan items) => items.fold(0, (n, item) => n + item.minutes);

Plan schedule({
  required int budget,
  required bool needsRepair,
  required Set<StudyTask> completed,
  int? scorePercent,
  List<StudyTask>? ranking,
}) {
  final candidates = [
    if (needsRepair) StudyTask.repair,
    StudyTask.review,
    StudyTask.practice,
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
    if (completed.contains(task)) continue;
    final blocked =
        task == StudyTask.practice &&
        needsRepair &&
        !completed.contains(StudyTask.repair) &&
        !result.any((a) => a.task == StudyTask.repair);
    final minutes = switch (task) {
      StudyTask.repair when (scorePercent ?? 0) >= 80 => 5,
      StudyTask.review when (scorePercent ?? 0) >= 80 => 6,
      _ => task.minutes,
    };
    if (blocked || total(result) + minutes > budget) {
      if (order != null) {
        return schedule(
          budget: budget,
          needsRepair: needsRepair,
          completed: completed,
          scorePercent: scorePercent,
        );
      }
      continue;
    }
    result.add((task: task, minutes: minutes));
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

final class Paper {
  Paper(this.source, List<Entry> entries)
    : indexed = List.unmodifiable(
        entries.indexed.where((row) => !row.$2.untouched),
      );
  final PaperSource source;
  final List<(int, Entry)> indexed;
  Iterable<Entry> get entries => indexed.map((row) => row.$2);
}

enum Chapter {
  sets,
  logicAndInequalities,
  functions,
  exponents,
  trigonometry,
  vectors,
  solids,
  statistics,
  probability;

  Chapter? get next => this == values.last ? null : values[index + 1];
}

final class StudyDay {
  const StudyDay({
    this.budget = 45,
    this.completed = const {},
    this.paper,
    this.chapter,
    this.percent,
    this.previous,
    this.repair = false,
    this.reports = const [],
  });
  final int budget;
  final Set<StudyTask> completed;
  final Paper? paper;
  final Chapter? chapter;
  final int? percent;
  final Plan? previous;
  final bool repair;
  final List<String> reports;
  bool get hasDiagnosis => paper != null || percent != null;
  Plan get plan => hasDiagnosis
      ? schedule(
          budget: budget,
          needsRepair: repair,
          completed: completed,
          scorePercent: percent,
        )
      : const [];
  StudyDay change({
    int? minutes,
    Set<StudyTask>? done,
    Paper? submitted,
    Chapter? confirmed,
    int? score,
    bool? needsRepair,
    String? report,
    Plan? before,
  }) => StudyDay(
    budget: minutes ?? budget,
    completed: done ?? completed,
    paper: submitted ?? paper,
    chapter: confirmed ?? chapter,
    percent: score ?? percent,
    previous: before ?? previous,
    repair: needsRepair ?? repair,
    reports: report == null ? reports : List.unmodifiable([...reports, report]),
  );
}
