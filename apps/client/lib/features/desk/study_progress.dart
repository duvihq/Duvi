import '../../core/domain/study_plan.dart';

const studySection = 'study';

String _key(DateTime date) => date.toIso8601String().split('T').first;

Map<String, Object?> studyProgress(StudyDay value) {
  // A paper can temporarily reopen completed work. Persist the state a
  // learner would see after closing that paper, never the paper or score.
  final day = value.withoutPaper();
  return {
    'date': _key(day.date),
    'budget': day.budget,
    if (day.chapter case final chapter?) 'chapter': chapter.name,
    'spent': day.spent,
    'completed': [for (final task in day.completed) task.name],
    'skipped': [for (final task in day.skipped) task.name],
    'covered': [for (final task in day.covered) task.name],
  };
}

Set<StudyTask>? _tasks(Object? raw) {
  if (raw is! List<Object?> || raw.length > StudyTask.values.length) {
    return null;
  }
  final tasks = StudyTask.values
      .where((task) => raw.contains(task.name))
      .toSet();
  return tasks.length == raw.length ? Set.unmodifiable(tasks) : null;
}

/// Keep the original date until recall so a missed node can still be due
/// after the other tasks were completed yesterday.
StudyDay readStudyProgress(Map<String, Object?> saved, DateTime today) {
  final budget = saved['budget'];
  final chapter = Chapter.values
      .where((c) => c.name == saved['chapter'])
      .firstOrNull;
  final settings = StudyDay(
    date: today,
    budget: budget is int && budget >= 15 && budget <= 90 ? budget : 45,
    chapter: chapter,
  );
  final stamp = saved['date'];
  if (stamp is! String || stamp.length != 10) return settings;
  final date = DateTime.tryParse(stamp);
  if (date == null || date.isAfter(today) || _key(date) != stamp) {
    return settings;
  }
  final spent = saved['spent'];
  final completed = _tasks(saved['completed']);
  final skipped = _tasks(saved['skipped']);
  final covered = _tasks(saved['covered'] ?? const []);
  if (spent is! int ||
      spent < 0 ||
      spent > Duration.minutesPerDay ||
      completed == null ||
      skipped == null ||
      covered == null ||
      completed.any(skipped.contains) ||
      covered.any(completed.contains) ||
      covered.any(skipped.contains)) {
    return settings;
  }
  return StudyDay(
    date: date,
    budget: settings.budget,
    chapter: chapter,
    spent: spent,
    completed: completed,
    skipped: skipped,
    covered: covered,
  );
}
