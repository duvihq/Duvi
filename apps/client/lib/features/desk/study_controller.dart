import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/study_plan.dart';
import '../../core/learning_progress.dart';
import '../paper/diagnosis.dart';
import '../quiz/quiz_history_store.dart';
import '../quiz/quiz_models.dart';
import 'saved_quiz.dart';
import 'study_progress.dart';

final studyClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

final quizHistoryProvider = Provider<QuizHistoryStore>(
  (ref) => const LocalQuizHistoryStore(),
);

final studyProvider = NotifierProvider<StudyController, StudyDay>(
  StudyController.new,
);

class StudyController extends Notifier<StudyDay> {
  int _epoch = 0;
  StudyDay? _untouched;
  Future<void> _settled = Future<void>.value();

  /// Completes when the startup history read has been applied or discarded.
  Future<void> get settled => _settled;

  @override
  StudyDay build() {
    ref.onDispose(() => _epoch++);
    final store = ref.watch(quizHistoryProvider);
    final epoch = ++_epoch;
    final today = _today();
    final saved = ref.watch(progressProvider).read(studySection);
    final previous = readStudyProgress(saved, today);
    final initial = previous.onDate(today);
    _untouched = initial;
    _settled = _recall(store, epoch, previous);
    return initial;
  }

  Future<void> _recall(
    QuizHistoryStore store,
    int epoch,
    StudyDay previous,
  ) async {
    final records = await _read(store);
    if (epoch != _epoch || !ref.mounted) return;
    // A paper can be opened and cleared while the read is pending, leaving
    // the same field values as startup. Only the untouched snapshot is safe.
    final unchanged = identical(state, _untouched);
    _untouched = null;
    if (!unchanged) {
      if (state.savedQuiz == SavedQuiz.pending) {
        state = state.change(quiz: SavedQuiz.absent);
      }
      return;
    }
    // Newest first, matching QuizHistoryStore.append.
    final recalled = records.isEmpty
        ? previous.withoutSavedQuiz()
        : restoreSavedQuiz(previous, records.first);
    state = recalled.onDate(_today());
  }

  DateTime _today() {
    final now = ref.read(studyClockProvider)().toLocal();
    return DateTime(now.year, now.month, now.day);
  }

  void _save(StudyDay next) {
    state = next;
    ref.read(progressProvider).save(studySection, studyProgress(next));
  }

  void refreshToday() {
    final next = state.onDate(_today());
    if (identical(next, state)) return;
    if (identical(state, _untouched)) {
      // Crossing midnight alone must not suppress pending score evidence.
      _untouched = next;
      state = next;
    } else {
      _save(next);
    }
  }

  void dropClearedQuiz() {
    _epoch++;
    _untouched = null;
    _save(state.withoutSavedQuiz().onDate(_today()));
  }

  void record(Paper paper) {
    refreshToday();
    final needsRepair = _paperNeedsRepair(paper);
    final base = state.withoutPaper();
    final reopen = <StudyTask>{
      if (needsRepair) ...[StudyTask.repair, StudyTask.practice],
    };
    state = base.change(
      submitted: paper,
      reopened: base.finished.intersection(reopen),
      skippedBeforePaper: base.skipped.intersection(reopen),
      done: base.completed.difference(reopen),
      deferred: base.skipped.difference(reopen),
      paperNeedsRepair: needsRepair,
      before: state.plan,
    );
  }

  void adjust(int minutes) {
    refreshToday();
    if (minutes >= 15 && minutes <= 90 && minutes != state.budget) {
      _save(state.change(minutes: minutes, before: state.plan));
    }
  }

  void complete(StudyTask task) {
    refreshToday();
    if (state.finished.contains(task)) return;
    _save(
      state.change(
        done: {...state.completed, task},
        prior: state.covered.difference({task}),
        reopened: state.reopenedByPaper.difference({task}),
        used: state.spent + state.cost(task),
        deferred: state.skipped.difference({task}),
        skippedBeforePaper: state.skippedBeforePaper.difference({task}),
        before: state.plan,
      ),
    );
  }

  void skip(StudyTask task) {
    refreshToday();
    if (state.cost(task) == 0) return;
    _save(state.change(deferred: {...state.skipped, task}, before: state.plan));
  }

  void restore(StudyTask task) {
    refreshToday();
    if (!state.skipped.contains(task)) return;
    _save(
      state.change(
        deferred: state.skipped.difference({task}),
        skippedBeforePaper: state.skippedBeforePaper.difference({task}),
        before: state.plan,
      ),
    );
  }

  void grade(ScoreRecord record) {
    refreshToday();
    if (record.id == state.evidence?.id) return;
    final evidence = quizEvidence(record);
    if (evidence == null) return;
    final reopen = <StudyTask>{
      if (evidence.needsRepair) StudyTask.repair,
      if (evidence.reviewPercent case final score?
          when score < masteryThreshold)
        StudyTask.review,
    };
    final changed = {...reopen, StudyTask.practice};
    final skipped = state.skipped.difference(changed);
    if (!state.paperNeedsRepair) skipped.remove(StudyTask.repair);
    _save(
      state.change(
        evidence: evidence,
        reopened: state.reopenedByPaper.difference(changed),
        skippedBeforePaper: state.skippedBeforePaper.difference(changed),
        prior: state.covered.difference(changed),
        used: state.spent + StudyTask.practice.minutes,
        deferred: skipped,
        done: {...state.completed.difference(reopen), StudyTask.practice},
        before: state.plan,
      ),
    );
  }

  void confirm(Chapter chapter) {
    refreshToday();
    if (state.chapter == chapter) return;
    final changed = <StudyTask>{if (chapter != state.school) StudyTask.preview};
    _save(
      state.change(
        confirmed: chapter,
        prior: state.covered.difference(changed),
        done: state.completed.difference(changed),
        deferred: state.skipped.difference(changed),
        before: state.plan,
      ),
    );
  }

  void report(String reason) {
    refreshToday();
    state = state.change(report: reason);
  }

  void reset() {
    refreshToday();
    state = state.withoutPaper();
  }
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
