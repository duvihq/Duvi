import 'package:duvi_client/core/domain/assessment_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleQuestion = AssessmentQuestion(
    id: 'q-1',
    knowledgeNodeId: 'math.linear',
    prompt: '2x = 6',
    choices: ['2', '3', '4'],
    difficulty: 0.4,
    wikiCardSlug: 'math-linear-equations',
  );

  const sampleFeedback = AttemptFeedback(
    attemptId: 'att-1',
    isCorrect: true,
    score: 1.0,
    feedback: 'Correct.',
    recommendations: [],
  );

  test('happy path transitions cleanly through all assessment states', () {
    final loading = transitionAssessment(
      const AssessmentIdle(),
      const RequestNextQuestion(requestId: 'req-1'),
    );
    expect(loading, isA<AssessmentLoadingQuestion>());

    final presenting = transitionAssessment(
      loading,
      const QuestionLoaded(requestId: 'req-1', question: sampleQuestion),
    );
    expect(presenting, isA<AssessmentPresenting>());

    final selected = transitionAssessment(presenting, const SelectChoice(1));
    expect((selected as AssessmentPresenting).selectedChoiceIndex, 1);

    final submitting = transitionAssessment(
      selected,
      const SubmitSelectedChoice(attemptId: 'att-1'),
    );
    expect(submitting, isA<AssessmentSubmitting>());

    final reviewing = transitionAssessment(
      submitting,
      const FeedbackReceived(sampleFeedback),
    );
    expect(reviewing, isA<AssessmentReviewingFeedback>());
  });

  test('ignores stale responses with mismatched request or attempt ids', () {
    const loading = AssessmentLoadingQuestion(requestId: 'req-2');
    final unchanged = transitionAssessment(
      loading,
      const QuestionLoaded(requestId: 'req-1', question: sampleQuestion),
    );
    expect(unchanged, same(loading));
  });

  test('rejects double submit and out-of-bounds choices', () {
    const presenting = AssessmentPresenting(question: sampleQuestion);
    expect(
      () => transitionAssessment(
        presenting,
        const SubmitSelectedChoice(attemptId: 'att-1'),
      ),
      throwsA(isA<InvalidSessionTransitionException>()),
    );
    expect(
      () => transitionAssessment(presenting, const SelectChoice(9)),
      throwsA(isA<InvalidSessionTransitionException>()),
    );
  });
}
