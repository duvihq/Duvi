import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/study_plan.dart';
import '../paper/diagnosis.dart';

final studyProvider = NotifierProvider<StudyController, StudyDay>(
  StudyController.new,
);

class StudyController extends Notifier<StudyDay> {
  @override
  StudyDay build() => const StudyDay();
  void record(Paper paper, {bool? overrideNeedsRepair}) {
    final needsRepair =
        overrideNeedsRepair ??
        paper.entries.any((e) => diagnose(e) == Finding.midpoint);
    final done = {...state.completed};
    final skipped = {...state.skipped};
    if (needsRepair) {
      const reopened = [StudyTask.repair, StudyTask.practice];
      done.removeAll(reopened);
      skipped.removeAll(reopened);
    }
    state = state.change(
      submitted: paper,
      reopened: {...state.reopenedByPaper, ...state.completed.difference(done)},
      done: done,
      deferred: skipped,
      needsRepair: needsRepair || state.repair,
      before: state.plan,
    );
  }

  void adjust(int minutes) {
    if (minutes >= 15 && minutes <= 90 && minutes != state.budget) {
      state = state.change(minutes: minutes, before: state.plan);
    }
  }

  void complete(StudyTask task) {
    state = state.change(
      done: {...state.completed, task},
      used: state.spent + state.cost(task),
      deferred: {...state.skipped}..remove(task),
      before: state.plan,
    );
  }

  void skip(StudyTask task) {
    if (state.cost(task) == 0) return;
    state = state.change(
      deferred: {...state.skipped, task},
      before: state.plan,
    );
  }

  void restore(StudyTask task) {
    state = state.change(
      deferred: {...state.skipped}..remove(task),
      before: state.plan,
    );
  }

  void grade(int earned, int maximum) {
    if (maximum <= 0 || earned < 0 || earned > maximum) return;
    final score = earned * 100 ~/ maximum;
    final done = {...state.completed, StudyTask.practice};
    final skipped = {...state.skipped}..remove(StudyTask.practice);
    if (score < 80) {
      done.remove(StudyTask.repair);
      skipped.remove(StudyTask.repair);
    }
    state = state.change(
      score: score,
      reopened: score < 80 ? const {} : null,
      used: state.spent + StudyTask.practice.minutes,
      deferred: skipped,
      needsRepair: state.repair || score < 80,
      done: done,
      before: state.plan,
    );
  }

  void confirm(Chapter chapter) {
    if (state.chapter == chapter) return;
    final changed = chapter != state.school;
    state = state.change(
      confirmed: chapter,
      done: changed ? ({...state.completed}..remove(StudyTask.preview)) : null,
      deferred: changed
          ? ({...state.skipped}..remove(StudyTask.preview))
          : null,
      before: state.plan,
    );
  }

  void report(String reason) => state = state.change(report: reason);
  void reset() => state = StudyDay(
    budget: state.budget,
    chapter: state.chapter,
    completed: {...state.completed, ...state.reopenedByPaper},
    skipped: state.skipped.difference(state.reopenedByPaper),
    spent: state.spent,
    percent: state.percent,
    repair: state.percent != null && state.percent! < 80,
  );
}
