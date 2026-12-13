import '../domain/assessment_session.dart';

abstract interface class NextQuestionFetcher {
  Future<AssessmentQuestion> fetchNextQuestion({required String learnerId});
}

abstract interface class AttemptSubmitter {
  Future<AttemptFeedback> submitAttempt({
    required String attemptId,
    required String learnerId,
    required String questionId,
    required int selectedChoiceIndex,
  });
}
