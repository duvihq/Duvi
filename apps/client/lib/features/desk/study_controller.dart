import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/study_plan.dart';
import '../paper/diagnosis.dart';

final studyProvider = NotifierProvider<StudyController, StudyDay>(
  StudyController.new,
);

class StudyController extends Notifier<StudyDay> {
  @override
  StudyDay build() => const StudyDay();
  void record(Paper paper) {
    final needsRepair = paper.entries.any(
      (e) => diagnose(e) == Finding.midpoint,
    );
    final done = {...state.completed};
    if (needsRepair) done.removeAll([StudyTask.repair, StudyTask.practice]);
    state = state.change(
      submitted: paper,
      done: done,
      needsRepair: needsRepair || state.repair,
      before: state.plan,
    );
  }

  void adjust(int minutes) {
    if (minutes >= 15 && minutes <= 90) {
      state = state.change(minutes: minutes, before: state.plan);
    }
  }

  void complete(StudyTask task) {
    state = state.change(done: {...state.completed, task});
  }

  void grade(int earned, int maximum) {
    if (maximum <= 0 || earned < 0 || earned > maximum) return;
    final score = earned * 100 ~/ maximum;
    final done = {...state.completed, StudyTask.practice};
    if (score < 80) done.remove(StudyTask.repair);
    state = state.change(
      score: score,
      needsRepair: state.repair || score < 80,
      done: done,
      before: state.plan,
    );
  }

  void confirm(Chapter chapter) => state = state.change(confirmed: chapter);
  void report(String reason) => state = state.change(report: reason);
  void reset() => state = StudyDay(
    budget: state.budget,
    chapter: state.chapter,
    completed: state.completed,
    percent: state.percent,
    repair: state.percent != null && state.percent! < 80,
  );
}
