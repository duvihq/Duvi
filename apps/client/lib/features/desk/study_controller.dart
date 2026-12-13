import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/study_plan.dart';
import '../paper/diagnosis.dart';
import '../quiz/quiz_history_store.dart';
import '../quiz/quiz_models.dart';
import 'saved_quiz.dart';

final quizHistoryProvider = Provider<QuizHistoryStore>(
  (ref) => const LocalQuizHistoryStore(),
);

final studyProvider = NotifierProvider<StudyController, StudyDay>(
  StudyController.new,
);

class StudyController extends Notifier<StudyDay> {
  int _epoch = 0;
  Future<void> _settled = Future<void>.value();

  /// Completes when the startup history read has been applied or discarded.
  Future<void> get settled => _settled;

  @override
  StudyDay build() {
    ref.onDispose(() => _epoch++);
    final store = ref.watch(quizHistoryProvider);
    final epoch = ++_epoch;
    _settled = _recall(store, epoch);
    return const StudyDay();
  }

  Future<void> _recall(QuizHistoryStore store, int epoch) async {
    final records = await _read(store);
    if (epoch != _epoch || !ref.mounted) return;
    if (!_idle(state)) {
      if (state.savedQuiz == SavedQuiz.pending) {
        state = state.change(quiz: SavedQuiz.absent);
      }
      return;
    }
    // Newest first, matching QuizHistoryStore.append.
    state = records.isEmpty
        ? state.change(quiz: SavedQuiz.absent)
        : restoreSavedQuiz(state, records.first);
  }

  void dropClearedQuiz() {
    _epoch++;
    final paper = state.paper;
    state = state.withoutSavedQuiz(
      repair: paper != null && _paperNeedsRepair(paper),
    );
  }

  void record(Paper paper) {
    final needsRepair = _paperNeedsRepair(paper);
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
    savedQuiz: state.savedQuiz,
  );
}

Future<List<ScoreRecord>> _read(QuizHistoryStore store) async {
  if (!_widgetsReady) return const [];
  try {
    return await store.read();
  } on Object {
    // Missing plugins and corrupt files are empty history, not a new plan.
    return const [];
  }
}

bool get _widgetsReady {
  Object? binding;
  try {
    binding = WidgetsBinding.instance;
  } on Object {
    binding = null;
  }
  return binding != null;
}

bool _idle(StudyDay day) =>
    day.budget == 45 &&
    day.completed.isEmpty &&
    day.reopenedByPaper.isEmpty &&
    day.skipped.isEmpty &&
    day.spent == 0 &&
    day.paper == null &&
    day.chapter == null &&
    day.percent == null &&
    day.previous == null &&
    !day.repair &&
    day.reports.isEmpty;

bool _paperNeedsRepair(Paper paper) =>
    paper.remoteNeedsRepair ??
    paper.entries.any((entry) => diagnose(entry) == Finding.midpoint);
