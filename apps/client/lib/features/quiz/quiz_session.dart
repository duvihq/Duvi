import 'quiz_models.dart';

sealed class QuizState {
  const QuizState();
}

class QuizLoading extends QuizState {
  const QuizLoading();
}

class QuizLoadFailed extends QuizState {
  const QuizLoadFailed();
}

class QuizIntro extends QuizState {
  const QuizIntro(this.questions, this.history, this.sequence);
  final List<QuizQuestion> questions;
  final List<ScoreRecord> history;
  final int sequence;
}

class QuizAnswering extends QuizState {
  const QuizAnswering(this.run, this.answers);
  final QuizRun run;
  final Map<String, String> answers;
  bool get complete => run.current.criteria.every((c) {
    if (c.choices.isEmpty) {
      return parseQuizNumber(answers[c.id] ?? '') != null;
    }
    final index = int.tryParse(answers[c.id] ?? '');
    return index != null && index >= 0 && index < c.choices.length;
  });
}

class QuizReviewing extends QuizState {
  const QuizReviewing(this.run, this.score);
  final QuizRun run;
  final QuestionScore score;
}

enum SaveStatus { saving, saved, failed, checking, removed, unverified }

class QuizFinished extends QuizState {
  const QuizFinished(this.run, this.record, this.saveStatus);
  final QuizRun run;
  final ScoreRecord record;
  final SaveStatus saveStatus;
}

class QuizRun {
  const QuizRun(this.questions, this.history, this.sequence, this.scores);
  final List<QuizQuestion> questions;
  final List<ScoreRecord> history;
  final int sequence;
  final List<QuestionScore> scores;
  QuizQuestion get current => questions[scores.length];
}

QuizAnswering startQuiz(QuizIntro intro) => QuizAnswering(
  QuizRun(intro.questions, intro.history, intro.sequence, const []),
  const {},
);

QuizAnswering answerQuiz(QuizAnswering state, String id, String value) {
  if (!state.run.current.criteria.any((c) => c.id == id)) {
    throw ArgumentError.value(id, 'id');
  }
  return QuizAnswering(
    state.run,
    Map.unmodifiable({...state.answers, id: value}),
  );
}

QuizReviewing submitQuiz(QuizAnswering state) {
  if (!state.complete) throw StateError('All criteria need valid answers.');
  return QuizReviewing(
    state.run,
    gradeQuestion(state.run.current, state.answers),
  );
}

QuizRun acceptQuizScore(QuizReviewing state) => QuizRun(
  state.run.questions,
  state.run.history,
  state.run.sequence,
  List.unmodifiable([...state.run.scores, state.score]),
);
