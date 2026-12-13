import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/assessment_session.dart';
import '../../core/ports/assessment_ports.dart';

final class StubAssessmentGateway
    implements NextQuestionFetcher, AttemptSubmitter {
  int _cursor = 0;

  static const List<AssessmentQuestion> _seedQuestions = [
    AssessmentQuestion(
      id: 'q-lin-02',
      knowledgeNodeId: 'math.algebra.linear_equations',
      prompt: 'Solve for x: 3(x - 2) = 12',
      choices: ['2', '4', '6', '8'],
      difficulty: 0.55,
      wikiCardSlug: 'math-linear-equations',
    ),
    AssessmentQuestion(
      id: 'q-lin-01',
      knowledgeNodeId: 'math.algebra.linear_equations',
      prompt: 'Solve for x: 2x + 4 = 10',
      choices: ['2', '3', '4', '7'],
      difficulty: 0.35,
      wikiCardSlug: 'math-linear-equations',
    ),
  ];

  @override
  Future<AssessmentQuestion> fetchNextQuestion({
    required String learnerId,
  }) async {
    final question = _seedQuestions[_cursor % _seedQuestions.length];
    _cursor++;
    return question;
  }

  @override
  Future<AttemptFeedback> submitAttempt({
    required String attemptId,
    required String learnerId,
    required String questionId,
    required int selectedChoiceIndex,
  }) async {
    final isCorrect =
        (questionId == 'q-lin-02' && selectedChoiceIndex == 2) ||
        (questionId == 'q-lin-01' && selectedChoiceIndex == 1);
    return AttemptFeedback(
      attemptId: attemptId,
      isCorrect: isCorrect,
      score: isCorrect ? 1.0 : 0.0,
      feedback: isCorrect
          ? 'Correct answer.'
          : 'Review concept card "math-linear-equations".',
      recommendations: isCorrect
          ? const []
          : const [
              CourseRecommendationItem(
                lessonId: 'les-lin-01',
                title: 'Balancing Single-Variable Linear Equations',
                knowledgeNodeId: 'math.algebra.linear_equations',
                mediaUrl:
                    'https://cdn.duvi.local/courses/algebra-foundations/v1/linear-equations.mp4',
                reason: 'Targeted remediation for math.algebra.linear_equations',
              ),
            ],
    );
  }
}

final nextQuestionFetcherProvider = Provider<NextQuestionFetcher>(
  (_) => StubAssessmentGateway(),
);

final attemptSubmitterProvider = Provider<AttemptSubmitter>(
  (_) => StubAssessmentGateway(),
);

final assessmentControllerProvider =
    NotifierProvider<AssessmentController, AssessmentState>(
      AssessmentController.new,
    );

final class AssessmentController extends Notifier<AssessmentState> {
  int _sequence = 0;

  @override
  AssessmentState build() => const AssessmentIdle();

  Future<void> loadNextQuestion({required String learnerId}) async {
    final requestId = 'req-${++_sequence}';
    state = transitionAssessment(state, RequestNextQuestion(requestId: requestId));

    try {
      final question = await ref
          .read(nextQuestionFetcherProvider)
          .fetchNextQuestion(learnerId: learnerId);
      state = transitionAssessment(
        state,
        QuestionLoaded(requestId: requestId, question: question),
      );
    } on Object {
      state = transitionAssessment(
        state,
        const SessionFailed(
          code: 'question_fetch_failed',
          message: 'Unable to load the next adaptive question.',
        ),
      );
    }
  }

  void selectChoice(int choiceIndex) {
    state = transitionAssessment(state, SelectChoice(choiceIndex));
  }

  Future<void> submitAnswer({required String learnerId}) async {
    final current = state;
    if (current is! AssessmentPresenting || current.selectedChoiceIndex == null) {
      return;
    }

    final attemptId = 'att-${++_sequence}';
    final choiceIndex = current.selectedChoiceIndex!;
    state = transitionAssessment(
      current,
      SubmitSelectedChoice(attemptId: attemptId),
    );

    try {
      final feedback = await ref.read(attemptSubmitterProvider).submitAttempt(
            attemptId: attemptId,
            learnerId: learnerId,
            questionId: current.question.id,
            selectedChoiceIndex: choiceIndex,
          );
      state = transitionAssessment(state, FeedbackReceived(feedback));
    } on Object {
      state = transitionAssessment(
        state,
        const SessionFailed(
          code: 'attempt_submit_failed',
          message: 'Unable to submit your attempt. Please try again.',
        ),
      );
    }
  }
}
