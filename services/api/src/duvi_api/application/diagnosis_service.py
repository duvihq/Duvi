from dataclasses import dataclass
from typing import Protocol

from duvi_api.application.model_gateway import ModelGateway
from duvi_api.domain.diagnosis import (
    DIAGNOSIS_JSON_SCHEMA,
    AttemptEvidence,
    CauseHypothesis,
    Diagnosis,
    build_diagnosis,
    parse_causes,
    unavailable_diagnosis,
    validate_causes,
)
from duvi_api.domain.model_adapter import ModelFailure, ModelPrompt, UntrustedInput
from duvi_api.domain.models import LearnerId, MasterySnapshot

PROMPT_VERSION = "diagnosis.v1"

_SYSTEM_INSTRUCTION = (
    "You are a mathematics diagnostic judge for a Chinese senior-high exam "
    "preparation product. Identify the most likely error causes for one wrong "
    "answer. Every cause must quote the exact step text you observed; never "
    "invent a step. Reference only the knowledge nodes named as candidates. "
    "Rank causes by confidence. If the teacher marked the answer correct, "
    "return an empty causes array."
)

_TASK_INSTRUCTION = (
    "Diagnose the attempted item. Return at most three causes ordered by "
    "descending confidence. Candidate knowledge nodes are listed in the data "
    "block; use only those identifiers."
)


class NodeMasteryReader(Protocol):
    def get_snapshot(self, learner_id: LearnerId) -> MasterySnapshot: ...


class DiagnosisSchema:
    """Binds the shared strict schema to one attempt so validation can quote it."""

    def __init__(self, attempt: AttemptEvidence) -> None:
        self._attempt = attempt

    @property
    def name(self) -> str:
        return "diagnosis"

    @property
    def json_schema(self) -> dict[str, object]:
        return DIAGNOSIS_JSON_SCHEMA

    def validate(self, payload: object) -> tuple[CauseHypothesis, ...]:
        return validate_causes(parse_causes(payload), self._attempt)


@dataclass(frozen=True, slots=True)
class DiagnosisRequest:
    learner_id: LearnerId
    attempt: AttemptEvidence

    def __post_init__(self) -> None:
        if not self.learner_id.strip():
            raise ValueError("learner_id must be non-empty")


class DiagnosisService:
    def __init__(self, *, gateway: ModelGateway, mastery: NodeMasteryReader) -> None:
        self._gateway = gateway
        self._mastery = mastery

    def diagnose(self, request: DiagnosisRequest) -> Diagnosis:
        attempt = request.attempt
        node_mastery, prerequisite_mastery = self._mastery_inputs(
            attempt=attempt,
            mastery=self._mastery.get_snapshot(request.learner_id),
        )
        result = self._gateway.invoke_structured_with_fallback(
            task_name="diagnosis",
            prompt=_build_prompt(attempt),
            schema=DiagnosisSchema(attempt),
            fallback=_no_causes,
        )
        if result.degraded:
            return unavailable_diagnosis(
                node_mastery=node_mastery,
                prerequisite_mastery=prerequisite_mastery,
            )
        return build_diagnosis(
            result.value,
            node_mastery=node_mastery,
            prerequisite_mastery=prerequisite_mastery,
        )

    @staticmethod
    def _mastery_inputs(
        attempt: AttemptEvidence,
        mastery: MasterySnapshot,
    ) -> tuple[float, float]:
        # The weakest declared node stands in for prerequisite readiness until
        # the knowledge graph exposes prerequisite edges for bank questions.
        return (
            mastery.score_for(attempt.node_ids[0]),
            min(mastery.score_for(node) for node in attempt.node_ids),
        )


def _no_causes(_failure: ModelFailure) -> tuple[CauseHypothesis, ...]:
    return ()


def _build_prompt(attempt: AttemptEvidence) -> ModelPrompt:
    return ModelPrompt(
        system_instruction=_SYSTEM_INSTRUCTION,
        task_instruction=_TASK_INSTRUCTION,
        prompt_version=PROMPT_VERSION,
        untrusted_inputs=(
            UntrustedInput(
                label="candidate_nodes",
                content="\n".join(str(node) for node in attempt.node_ids),
            ),
            UntrustedInput(label="question", content=attempt.question_latex),
            UntrustedInput(label="student_step", content=attempt.student_step_latex),
            UntrustedInput(label="teacher_mark", content=attempt.teacher_mark.value),
        ),
    )
