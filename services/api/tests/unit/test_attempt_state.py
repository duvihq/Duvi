import pytest

from duvi_api.domain.attempt_state import (
    AttemptGraded,
    AttemptGrading,
    AttemptGradingFailed,
    AttemptSubmitted,
    CompleteGrading,
    FailGrading,
    InvalidAttemptTransitionError,
    RetryGrading,
    StartGrading,
    transition_attempt,
)
from duvi_api.domain.models import AttemptId, GradingOutcome, LearnerId, QuestionId


def _submitted() -> AttemptSubmitted:
    return AttemptSubmitted(
        attempt_id=AttemptId("att-1"),
        learner_id=LearnerId("learner-1"),
        question_id=QuestionId("q-1"),
        selected_choice_index=1,
    )


def test_happy_path_submitted_to_grading_to_graded() -> None:
    grading = transition_attempt(_submitted(), StartGrading())
    assert isinstance(grading, AttemptGrading)

    outcome = GradingOutcome(score=1.0, is_correct=True, weak_node_ids=(), feedback="Correct.")
    graded = transition_attempt(grading, CompleteGrading(outcome=outcome))
    assert isinstance(graded, AttemptGraded)
    assert graded.outcome == outcome


def test_failure_and_retry_path() -> None:
    grading = transition_attempt(_submitted(), StartGrading())
    failed = transition_attempt(grading, FailGrading(error_code="llm_timeout"))
    assert isinstance(failed, AttemptGradingFailed)
    assert failed.error_code == "llm_timeout"

    retrying = transition_attempt(failed, RetryGrading(selected_choice_index=1))
    assert isinstance(retrying, AttemptGrading)


def test_illegal_transitions_raise_explicitly() -> None:
    submitted = _submitted()
    outcome = GradingOutcome(score=1.0, is_correct=True, weak_node_ids=(), feedback="Correct.")

    with pytest.raises(InvalidAttemptTransitionError):
        transition_attempt(submitted, CompleteGrading(outcome=outcome))

    grading = transition_attempt(submitted, StartGrading())
    graded = transition_attempt(grading, CompleteGrading(outcome=outcome))

    with pytest.raises(InvalidAttemptTransitionError):
        transition_attempt(graded, StartGrading())
