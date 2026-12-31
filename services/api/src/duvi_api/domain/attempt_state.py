from dataclasses import dataclass

from duvi_api.domain.models import AttemptId, GradingOutcome, LearnerId, QuestionId


class AttemptConflictError(ValueError):
    """An attempt ID already identifies another answer for this learner."""


class InvalidAttemptTransitionError(ValueError):
    """Raised when an attempt receives an event disallowed in its current state."""


@dataclass(frozen=True, slots=True)
class AttemptSubmitted:
    attempt_id: AttemptId
    learner_id: LearnerId
    question_id: QuestionId
    selected_choice_index: int


@dataclass(frozen=True, slots=True)
class AttemptGrading:
    attempt_id: AttemptId
    learner_id: LearnerId
    question_id: QuestionId
    selected_choice_index: int


@dataclass(frozen=True, slots=True)
class AttemptGraded:
    attempt_id: AttemptId
    learner_id: LearnerId
    question_id: QuestionId
    outcome: GradingOutcome


@dataclass(frozen=True, slots=True)
class AttemptGradingFailed:
    attempt_id: AttemptId
    learner_id: LearnerId
    question_id: QuestionId
    error_code: str
    retry_count: int


AttemptState = AttemptSubmitted | AttemptGrading | AttemptGraded | AttemptGradingFailed


@dataclass(frozen=True, slots=True)
class StartGrading:
    pass


@dataclass(frozen=True, slots=True)
class CompleteGrading:
    outcome: GradingOutcome


@dataclass(frozen=True, slots=True)
class FailGrading:
    error_code: str


@dataclass(frozen=True, slots=True)
class RetryGrading:
    selected_choice_index: int


AttemptEvent = StartGrading | CompleteGrading | FailGrading | RetryGrading


def transition_attempt(state: AttemptState, event: AttemptEvent) -> AttemptState:
    match (state, event):
        case (AttemptSubmitted(), StartGrading()):
            return AttemptGrading(
                attempt_id=state.attempt_id,
                learner_id=state.learner_id,
                question_id=state.question_id,
                selected_choice_index=state.selected_choice_index,
            )
        case (AttemptGrading(), CompleteGrading(outcome=outcome)):
            return AttemptGraded(
                attempt_id=state.attempt_id,
                learner_id=state.learner_id,
                question_id=state.question_id,
                outcome=outcome,
            )
        case (AttemptGrading(), FailGrading(error_code=error_code)):
            return AttemptGradingFailed(
                attempt_id=state.attempt_id,
                learner_id=state.learner_id,
                question_id=state.question_id,
                error_code=error_code,
                retry_count=1,
            )
        case (AttemptGradingFailed(), RetryGrading(selected_choice_index=choice)):
            return AttemptGrading(
                attempt_id=state.attempt_id,
                learner_id=state.learner_id,
                question_id=state.question_id,
                selected_choice_index=choice,
            )
        case _:
            raise InvalidAttemptTransitionError(
                f"Cannot apply {type(event).__name__} in state {type(state).__name__}"
            )
