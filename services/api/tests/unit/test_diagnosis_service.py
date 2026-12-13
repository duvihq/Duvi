import pytest

from duvi_api.application.diagnosis_service import DiagnosisRequest, DiagnosisService
from duvi_api.application.model_gateway import ModelGateway
from duvi_api.domain.diagnosis import (
    AttemptEvidence,
    ErrorCause,
    ExplanationDepth,
    TeacherMark,
)
from duvi_api.domain.model_adapter import ModelCallBounds, ModelFailureKind, ModelPricing
from duvi_api.domain.models import KnowledgeNodeId, LearnerId, MasterySnapshot
from duvi_api.infrastructure.model_fake import FakeModelProvider
from duvi_api.infrastructure.model_observability import (
    InMemoryCostTracker,
    InMemoryTraceSink,
)

NODE = KnowledgeNodeId("math.geometry.angle_bisector")
PREREQ = KnowledgeNodeId("math.geometry.triangle_similarity")
QUESTION = "In triangle ABC, AD bisects angle A and meets BC at D. Given BD=3, DC=5, find AB/AC."
STEP = "Take the midpoint D of BC, so BD:DC=1:1."


class FixedMastery:
    def __init__(self, scores: dict[KnowledgeNodeId, float]) -> None:
        self._scores = scores

    def get_snapshot(self, learner_id: LearnerId) -> MasterySnapshot:
        return MasterySnapshot(learner_id=learner_id, node_scores=dict(self._scores))


def _attempt(
    mark: TeacherMark = TeacherMark.INCORRECT,
    node_ids: tuple[KnowledgeNodeId, ...] = (NODE,),
) -> AttemptEvidence:
    return AttemptEvidence(
        item_id="q-bisector-01",
        question_latex=QUESTION,
        student_step_latex=STEP,
        teacher_mark=mark,
        node_ids=node_ids,
    )


def _service(
    provider: FakeModelProvider,
    scores: dict[KnowledgeNodeId, float] | None = None,
) -> tuple[DiagnosisService, InMemoryCostTracker, InMemoryTraceSink]:
    cost = InMemoryCostTracker()
    traces = InMemoryTraceSink()
    gateway = ModelGateway(
        provider=provider,
        cost_tracker=cost,
        trace_sink=traces,
    )
    mastery = FixedMastery(scores if scores is not None else {NODE: 0.9})
    return DiagnosisService(gateway=gateway, mastery=mastery), cost, traces


def _request(
    mark: TeacherMark = TeacherMark.INCORRECT,
    node_ids: tuple[KnowledgeNodeId, ...] = (NODE,),
) -> DiagnosisRequest:
    return DiagnosisRequest(learner_id=LearnerId("learner-01"), attempt=_attempt(mark, node_ids))


def _valid_response() -> dict[str, object]:
    return {
        "causes": [
            {
                "cause": ErrorCause.MODEL_NOT_ACQUIRED.value,
                "confidence": 0.88,
                "evidence": STEP,
                "node_ids": [str(NODE)],
            }
        ]
    }


def test_diagnose_returns_validated_causes_and_traces_the_call() -> None:
    provider = FakeModelProvider(responses=[_valid_response()])
    service, cost, traces = _service(provider)

    result = service.diagnose(_request())

    assert result.available is True
    assert result.causes[0].cause is ErrorCause.MODEL_NOT_ACQUIRED
    assert result.depth is ExplanationDepth.MODEL_APPLICATION
    assert len(traces.traces) == 1
    trace = traces.traces[0]
    assert trace.task_name == "diagnosis"
    assert trace.prompt_version == "diagnosis.v1"
    assert trace.degraded is False
    assert cost.total_cost_usd > 0


def test_diagnose_sends_the_attempt_as_isolated_untrusted_data() -> None:
    provider = FakeModelProvider(responses=[_valid_response()])
    service, _, _ = _service(provider)

    service.diagnose(_request())

    request = provider.requests[0]
    assert "<untrusted_data" in request.user_message
    assert STEP in request.user_message
    assert STEP not in request.system_message
    assert request.json_schema_name == "diagnosis"


def test_diagnose_degrades_when_the_provider_fails() -> None:
    provider = FakeModelProvider(
        responses=[],
        default_response="",
    )
    service, _, traces = _service(provider)

    result = service.diagnose(_request())

    assert result.available is False
    assert result.causes == ()
    assert traces.traces[-1].degraded is True
    assert traces.traces[-1].failure_kind is ModelFailureKind.INVALID_JSON


def test_diagnose_rejects_fabricated_evidence_and_degrades() -> None:
    fabricated = {
        "causes": [
            {
                "cause": ErrorCause.COMPUTATION_SLIP.value,
                "confidence": 0.7,
                "evidence": "The student divided by zero on line four.",
                "node_ids": [str(NODE)],
            }
        ]
    }
    provider = FakeModelProvider(default_response=fabricated)
    service, _, traces = _service(provider)

    result = service.diagnose(_request())

    assert result.available is False
    assert result.causes == ()
    assert traces.traces[-1].failure_kind is ModelFailureKind.SCHEMA_VALIDATION


def test_diagnose_never_contradicts_a_teacher_correct_mark() -> None:
    provider = FakeModelProvider(responses=[_valid_response()])
    service, _, _ = _service(provider)

    result = service.diagnose(_request(TeacherMark.CORRECT))

    assert result.available is False
    assert result.causes == ()


def test_diagnose_selects_concept_repair_for_a_weak_prerequisite() -> None:
    provider = FakeModelProvider(responses=[_valid_response()])
    service, _, _ = _service(provider, scores={NODE: 0.9, PREREQ: 0.3})

    result = service.diagnose(_request(node_ids=(NODE, PREREQ)))

    assert result.available is True
    assert result.depth is ExplanationDepth.CONCEPT_REPAIR


def test_diagnosis_request_rejects_an_empty_learner_id() -> None:
    with pytest.raises(ValueError, match="learner_id must be non-empty"):
        DiagnosisRequest(learner_id=LearnerId("  "), attempt=_attempt())


def test_gateway_respects_a_cost_cap_without_calling_the_provider() -> None:
    provider = FakeModelProvider(
        responses=[_valid_response()],
        pricing=ModelPricing(
            input_per_million_usd=1000.0,
            output_per_million_usd=1000.0,
        ),
    )
    gateway = ModelGateway(
        provider=provider,
        default_bounds=ModelCallBounds(max_cost_usd=0.0000001),
    )
    service = DiagnosisService(gateway=gateway, mastery=FixedMastery({NODE: 0.9}))

    result = service.diagnose(_request())

    assert result.available is False
    assert provider.requests == []
