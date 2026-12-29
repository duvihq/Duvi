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
    const initial = StudyDay();
    _settled = _recall(store, epoch, initial);
    return initial;
  }

  Future<void> _recall(
    QuizHistoryStore store,
    int epoch,
    StudyDay initial,
  ) async {
    final records = await _read(store);
    if (epoch != _epoch || !ref.mounted) return;
    // A paper can be opened and cleared while the read is pending, leaving
    // the same field values as startup. Only the untouched snapshot is safe.
    if (!identical(state, initial)) {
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
    state = state.withoutSavedQuiz();
  }

  void record(Paper paper) {
    final needsRepair = _paperNeedsRepair(paper);
    final base = state.withoutPaper();
    final done = {...base.completed};
    final skipped = {...base.skipped};
    if (needsRepair) {
      const reopened = [StudyTask.repair, StudyTask.practice];
      done.removeAll(reopened);
      skipped.removeAll(reopened);
    }
    state = base.change(
      submitted: paper,
      reopened: base.completed.difference(done),
      done: done,
      deferred: skipped,
      paperNeedsRepair: needsRepair,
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

  void grade(ScoreRecord record) {
    if (record.id == state.evidence?.id) return;
    final evidence = quizEvidence(record);
    if (evidence == null) return;
    final done = {...state.completed, StudyTask.practice};
    final skipped = {...state.skipped}..remove(StudyTask.practice);
    if (evidence.needsRepair) done.remove(StudyTask.repair);
    if (evidence.needsRepair || !state.paperNeedsRepair) {
      skipped.remove(StudyTask.repair);
    }
    if (evidence.reviewPercent case final score?
        when score < masteryThreshold) {
      done.remove(StudyTask.review);
      skipped.remove(StudyTask.review);
    }
    state = state.change(
      evidence: evidence,
      reopened: evidence.needsRepair ? const {} : null,
      used: state.spent + StudyTask.practice.minutes,
      deferred: skipped,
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
  void reset() => state = state.withoutPaper();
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

bool _paperNeedsRepair(Paper paper) =>
    paper.remoteNeedsRepair ??
    paper.entries.any((entry) => diagnose(entry) == Finding.midpoint);
