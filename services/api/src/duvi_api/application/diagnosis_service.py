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
    validate_canonical_node_ids,
    validate_causes,
)
from duvi_api.domain.model_adapter import ModelFailure, ModelPrompt, UntrustedInput
from duvi_api.domain.models import KnowledgeNodeId, LearnerId, MasterySnapshot
from duvi_api.domain.paper_capture import (
    CandidateId,
    PaperCapture,
    PaperId,
    PaperNotFoundError,
    PaperStorageUnavailableError,
)
from duvi_api.domain.paper_state import derive_confirmed_candidate_attempt
from duvi_api.domain.ports import KnowledgeGraphReader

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


class OwnedPaperReader(Protocol):
    def get_paper(
        self,
        *,
        owner_id: LearnerId,
        paper_id: PaperId,
        owner_enrollment_id: str | None = None,
    ) -> PaperCapture: ...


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


@dataclass(frozen=True, slots=True)
class PaperCandidateDiagnosisRequest:
    learner_id: LearnerId
    paper_id: PaperId
    candidate_id: CandidateId
    node_ids: tuple[KnowledgeNodeId, ...]
    owner_enrollment_id: str | None = None

    def __post_init__(self) -> None:
        if not self.learner_id.strip():
            raise ValueError("learner_id must be non-empty")
        if not self.paper_id.strip():
            raise ValueError("paper_id must be non-empty")
        if not self.candidate_id.strip():
            raise ValueError("candidate_id must be non-empty")
        if self.owner_enrollment_id is not None and not self.owner_enrollment_id.strip():
            raise ValueError("owner_enrollment_id must be non-empty when set")


@dataclass(frozen=True, slots=True)
class PaperCandidateDiagnosis:
    paper_id: PaperId
    candidate_id: CandidateId
    attempt: AttemptEvidence
    diagnosis: Diagnosis


class DiagnosisService:
    def __init__(
        self,
        *,
        gateway: ModelGateway,
        mastery: NodeMasteryReader,
        papers: OwnedPaperReader | None = None,
        knowledge_graph: KnowledgeGraphReader | None = None,
    ) -> None:
        self._gateway = gateway
        self._mastery = mastery
        self._papers = papers
        self._knowledge_graph = knowledge_graph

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
                trace_id=result.trace.trace_id,
            )
        return build_diagnosis(
            result.value,
            node_mastery=node_mastery,
            prerequisite_mastery=prerequisite_mastery,
            trace_id=result.trace.trace_id,
        )

    def diagnose_paper_candidate(
        self, request: PaperCandidateDiagnosisRequest
    ) -> PaperCandidateDiagnosis:
        if self._papers is None:
            raise PaperStorageUnavailableError("Paper capture store is not configured")

        validated_nodes = validate_canonical_node_ids(request.node_ids)
        if self._knowledge_graph is not None:
            for node_id in validated_nodes:
                if self._knowledge_graph.get_node(node_id) is None:
                    raise ValueError(f"Unknown canonical knowledge node '{node_id}'")

        paper = self._papers.get_paper(
            owner_id=request.learner_id,
            paper_id=request.paper_id,
            owner_enrollment_id=request.owner_enrollment_id,
        )
        # Defense in depth: never diagnose a paper that does not belong to the authenticated
        # student and current enrollment, even if an adapter fails to scope its read.
        if paper.owner_id != request.learner_id:
            raise PaperNotFoundError(f"Paper '{request.paper_id}' not found")
        if request.owner_enrollment_id is not None and paper.owner_enrollment_id not in {
            None,
            request.owner_enrollment_id,
        }:
            raise PaperNotFoundError(f"Paper '{request.paper_id}' not found")

        candidate, attempt = derive_confirmed_candidate_attempt(
            paper,
            candidate_id=request.candidate_id,
            node_ids=validated_nodes,
        )
        diagnosis = self.diagnose(DiagnosisRequest(learner_id=request.learner_id, attempt=attempt))
        return PaperCandidateDiagnosis(
            paper_id=paper.paper_id,
            candidate_id=candidate.candidate_id,
            attempt=attempt,
            diagnosis=diagnosis,
        )

    def _mastery_inputs(
        self,
        attempt: AttemptEvidence,
        mastery: MasterySnapshot,
    ) -> tuple[float, float]:
        prerequisite_nodes: list[KnowledgeNodeId] = list(attempt.node_ids)
        if self._knowledge_graph is not None:
            for node_id in attempt.node_ids:
                node = self._knowledge_graph.get_node(node_id)
                if node is not None:
                    prerequisite_nodes.extend(node.prerequisite_ids)
        return (
            mastery.score_for(attempt.node_ids[0]),
            min(mastery.score_for(node) for node in prerequisite_nodes),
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
        retrieval_ids=tuple(str(node) for node in attempt.node_ids),
    )
