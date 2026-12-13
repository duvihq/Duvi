final class AssessmentQuestion {
  const AssessmentQuestion({
    required this.id,
    required this.knowledgeNodeId,
    required this.prompt,
    required this.choices,
    required this.difficulty,
    required this.wikiCardSlug,
  });

  final String id;
  final String knowledgeNodeId;
  final String prompt;
  final List<String> choices;
  final double difficulty;
  final String wikiCardSlug;
}

final class CourseRecommendationItem {
  const CourseRecommendationItem({
    required this.lessonId,
    required this.title,
    required this.knowledgeNodeId,
    required this.mediaUrl,
    required this.reason,
  });

  final String lessonId;
  final String title;
  final String knowledgeNodeId;
  final String mediaUrl;
  final String reason;
}

final class AttemptFeedback {
  const AttemptFeedback({
    required this.attemptId,
    required this.isCorrect,
    required this.score,
    required this.feedback,
    required this.recommendations,
  });

  final String attemptId;
  final bool isCorrect;
  final double score;
  final String feedback;
  final List<CourseRecommendationItem> recommendations;
}

final class InvalidSessionTransitionException implements Exception {
  const InvalidSessionTransitionException(this.message);

  final String message;

  @override
  String toString() => 'InvalidSessionTransitionException: $message';
}

sealed class AssessmentState {
  const AssessmentState();
}

final class AssessmentIdle extends AssessmentState {
  const AssessmentIdle();
}

final class AssessmentLoadingQuestion extends AssessmentState {
  const AssessmentLoadingQuestion({required this.requestId});

  final String requestId;
}

final class AssessmentPresenting extends AssessmentState {
  const AssessmentPresenting({
    required this.question,
    this.selectedChoiceIndex,
  });

  final AssessmentQuestion question;
  final int? selectedChoiceIndex;
}

final class AssessmentSubmitting extends AssessmentState {
  const AssessmentSubmitting({
    required this.attemptId,
    required this.question,
    required this.selectedChoiceIndex,
  });

  final String attemptId;
  final AssessmentQuestion question;
  final int selectedChoiceIndex;
}

final class AssessmentReviewingFeedback extends AssessmentState {
  const AssessmentReviewingFeedback({
    required this.question,
    required this.selectedChoiceIndex,
    required this.feedback,
  });

  final AssessmentQuestion question;
  final int selectedChoiceIndex;
  final AttemptFeedback feedback;
}

final class AssessmentRecoverableError extends AssessmentState {
  const AssessmentRecoverableError({
    required this.code,
    required this.message,
  });

  final String code;
  final String message;
}

sealed class AssessmentEvent {
  const AssessmentEvent();
}

final class RequestNextQuestion extends AssessmentEvent {
  const RequestNextQuestion({required this.requestId});

  final String requestId;
}

final class QuestionLoaded extends AssessmentEvent {
  const QuestionLoaded({required this.requestId, required this.question});

  final String requestId;
  final AssessmentQuestion question;
}

final class SelectChoice extends AssessmentEvent {
  const SelectChoice(this.choiceIndex);

  final int choiceIndex;
}

final class SubmitSelectedChoice extends AssessmentEvent {
  const SubmitSelectedChoice({required this.attemptId});

  final String attemptId;
}

final class FeedbackReceived extends AssessmentEvent {
  const FeedbackReceived(this.feedback);

  final AttemptFeedback feedback;
}

final class SessionFailed extends AssessmentEvent {
  const SessionFailed({required this.code, required this.message});

  final String code;
  final String message;
}

AssessmentState transitionAssessment(
  AssessmentState state,
  AssessmentEvent event,
) {
  return switch ((state, event)) {
    (AssessmentIdle(), RequestNextQuestion(:final requestId)) =>
      AssessmentLoadingQuestion(requestId: requestId),
    (AssessmentReviewingFeedback(), RequestNextQuestion(:final requestId)) =>
      AssessmentLoadingQuestion(requestId: requestId),
    (AssessmentRecoverableError(), RequestNextQuestion(:final requestId)) =>
      AssessmentLoadingQuestion(requestId: requestId),
    (
      AssessmentLoadingQuestion(requestId: final expected),
      QuestionLoaded(requestId: final incoming, :final question),
    ) =>
      expected == incoming
          ? AssessmentPresenting(question: question)
          : state,
    (AssessmentPresenting(:final question), SelectChoice(:final choiceIndex)) =>
      choiceIndex >= 0 && choiceIndex < question.choices.length
          ? AssessmentPresenting(
              question: question,
              selectedChoiceIndex: choiceIndex,
            )
          : throw InvalidSessionTransitionException(
              'Choice index $choiceIndex out of bounds',
            ),
    (
      AssessmentPresenting(:final question, selectedChoiceIndex: final choice?),
      SubmitSelectedChoice(:final attemptId),
    ) =>
      AssessmentSubmitting(
        attemptId: attemptId,
        question: question,
        selectedChoiceIndex: choice,
      ),
    (
      AssessmentSubmitting(
        attemptId: final expected,
        :final question,
        :final selectedChoiceIndex,
      ),
      FeedbackReceived(:final feedback),
    ) =>
      expected == feedback.attemptId
          ? AssessmentReviewingFeedback(
              question: question,
              selectedChoiceIndex: selectedChoiceIndex,
              feedback: feedback,
            )
          : state,
    (AssessmentLoadingQuestion(), SessionFailed(:final code, :final message)) =>
      AssessmentRecoverableError(code: code, message: message),
    (AssessmentSubmitting(), SessionFailed(:final code, :final message)) =>
      AssessmentRecoverableError(code: code, message: message),
    _ => throw InvalidSessionTransitionException(
        'Cannot apply ${event.runtimeType} in state ${state.runtimeType}',
      ),
  };
}
