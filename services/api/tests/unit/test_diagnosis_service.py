from datetime import UTC, datetime

import pytest

from duvi_api.application.diagnosis_service import (
    DiagnosisRequest,
    DiagnosisService,
    PaperCandidateDiagnosisRequest,
)
from duvi_api.application.model_gateway import ModelGateway
from duvi_api.domain.diagnosis import (
    AttemptEvidence,
    ErrorCause,
    ExplanationDepth,
    TeacherMark,
)
from duvi_api.domain.model_adapter import ModelCallBounds, ModelFailureKind, ModelPricing
from duvi_api.domain.models import KnowledgeNode, KnowledgeNodeId, LearnerId, MasterySnapshot
from duvi_api.domain.paper_capture import (
    CandidateId,
    CandidateReviewState,
    PaperCapture,
    PaperConflictError,
    PaperId,
    PaperMarkingStatus,
    PaperNotFoundError,
    PaperSource,
    PaperStatus,
    PaperStorageUnavailableError,
    QuestionCandidate,
)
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


class FixedKnowledgeGraph:
    def __init__(self, nodes: tuple[KnowledgeNode, ...]) -> None:
        self._nodes = {node.id: node for node in nodes}

    def get_node(self, node_id: KnowledgeNodeId) -> KnowledgeNode | None:
        return self._nodes.get(node_id)


class FixedPaperReader:
    def __init__(self, papers: dict[PaperId, PaperCapture]) -> None:
        self._papers = papers

    def get_paper(
        self,
        *,
        owner_id: LearnerId,
        paper_id: PaperId,
        owner_enrollment_id: str | None = None,
    ) -> PaperCapture:
        del owner_id, owner_enrollment_id
        paper = self._papers.get(paper_id)
        if paper is None:
            raise PaperNotFoundError(f"Paper '{paper_id}' not found")
        return paper


def _confirmed_paper(
    *,
    owner_id: str = "learner-01",
    enrollment_id: str | None = "enr-1",
    status: PaperStatus = PaperStatus.CONFIRMED,
    teacher_mark: TeacherMark = TeacherMark.INCORRECT,
    handwriting: str = STEP,
) -> PaperCapture:
    now = datetime(2026, 6, 1, 10, 0, tzinfo=UTC)
    candidate = QuestionCandidate(
        candidate_id=CandidateId("cnd_17"),
        question_number="17",
        page_number=1,
        printed_text=QUESTION,
        formula_latex="",
        student_handwriting_latex=handwriting,
        teacher_mark=teacher_mark,
        figures=(),
        figure_asset_keys=(),
        confidence=0.96,
        formula_confidence=0.96,
        handwriting_confidence=0.95,
        review_state=CandidateReviewState.REVIEWED,
        review_reasons=(),
        original_formula_latex="",
        original_student_handwriting_latex=handwriting,
    )
    return PaperCapture(
        paper_id=PaperId("ppr_1"),
        owner_id=LearnerId(owner_id),
        owner_enrollment_id=enrollment_id,
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="iOS",
        captured_at=now,
        status=status,
        pages=(),
        candidates=(candidate,),
        recognition=None,
        confirmed_at=now if status is PaperStatus.CONFIRMED else None,
        updated_at=now,
    )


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
    *,
    papers: FixedPaperReader | None = None,
    knowledge_graph: FixedKnowledgeGraph | None = None,
) -> tuple[DiagnosisService, InMemoryCostTracker, InMemoryTraceSink]:
    cost = InMemoryCostTracker()
    traces = InMemoryTraceSink()
    gateway = ModelGateway(
        provider=provider,
        cost_tracker=cost,
        trace_sink=traces,
    )
    mastery = FixedMastery(scores if scores is not None else {NODE: 0.9})
    return (
        DiagnosisService(
            gateway=gateway,
            mastery=mastery,
            papers=papers,
            knowledge_graph=knowledge_graph,
        ),
        cost,
        traces,
    )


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
    assert result.trace_id == trace.trace_id
    assert trace.task_name == "diagnosis"
    assert trace.prompt_version == "diagnosis.v1"
    assert trace.retrieval_ids == (str(NODE),)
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
    assert result.trace_id == traces.traces[-1].trace_id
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
    assert result.trace_id == traces.traces[-1].trace_id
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
    assert str(result.trace_id).startswith("trc_")
    assert provider.requests == []


def test_diagnose_paper_candidate_binds_confirmed_candidate_and_real_trace_id() -> None:
    paper = _confirmed_paper()
    provider = FakeModelProvider(responses=[_valid_response()])
    service, _, traces = _service(provider, papers=FixedPaperReader({paper.paper_id: paper}))

    bound = service.diagnose_paper_candidate(
        PaperCandidateDiagnosisRequest(
            learner_id=LearnerId("learner-01"),
            paper_id=paper.paper_id,
            candidate_id=CandidateId("cnd_17"),
            node_ids=(NODE,),
            owner_enrollment_id="enr-1",
        )
    )

    assert bound.paper_id == paper.paper_id
    assert bound.candidate_id == CandidateId("cnd_17")
    assert bound.attempt.item_id == "ppr_1:cnd_17"
    assert bound.attempt.teacher_mark is TeacherMark.INCORRECT
    assert bound.diagnosis.available is True
    assert bound.diagnosis.trace_id == traces.traces[-1].trace_id
    assert traces.traces[-1].retrieval_ids == (str(NODE),)


def test_diagnose_paper_candidate_rejects_unconfigured_foreign_stale_and_unconfirmed() -> None:
    provider = FakeModelProvider(responses=[_valid_response()])
    unconfigured, _, _ = _service(provider)
    req = PaperCandidateDiagnosisRequest(
        learner_id=LearnerId("learner-01"),
        paper_id=PaperId("ppr_1"),
        candidate_id=CandidateId("cnd_17"),
        node_ids=(NODE,),
        owner_enrollment_id="enr-1",
    )
    with pytest.raises(PaperStorageUnavailableError):
        unconfigured.diagnose_paper_candidate(req)

    # Defense in depth when a reader returns a foreign owner or stale enrollment.
    foreign_paper = _confirmed_paper(owner_id="other-student")
    foreign_service, _, _ = _service(
        provider, papers=FixedPaperReader({foreign_paper.paper_id: foreign_paper})
    )
    with pytest.raises(PaperNotFoundError):
        foreign_service.diagnose_paper_candidate(req)

    stale_paper = _confirmed_paper(enrollment_id="enr-old")
    stale_service, _, _ = _service(
        provider, papers=FixedPaperReader({stale_paper.paper_id: stale_paper})
    )
    with pytest.raises(PaperNotFoundError):
        stale_service.diagnose_paper_candidate(req)

    unconfirmed = _confirmed_paper(status=PaperStatus.NEEDS_CONFIRMATION)
    unconfirmed_service, _, _ = _service(
        provider, papers=FixedPaperReader({unconfirmed.paper_id: unconfirmed})
    )
    with pytest.raises(PaperConflictError) as exc:
        unconfirmed_service.diagnose_paper_candidate(req)
    assert exc.value.code == "paper_not_confirmed"
    assert provider.requests == []


def test_diagnose_paper_candidate_enforces_knowledge_graph_nodes_and_prereqs() -> None:
    paper = _confirmed_paper()
    graph = FixedKnowledgeGraph(
        (
            KnowledgeNode(id=PREREQ, title="Triangle Similarity"),
            KnowledgeNode(id=NODE, title="Angle Bisector", prerequisite_ids=(PREREQ,)),
        )
    )
    provider = FakeModelProvider(responses=[_valid_response()])
    service, _, traces = _service(
        provider,
        scores={NODE: 0.95, PREREQ: 0.25},
        papers=FixedPaperReader({paper.paper_id: paper}),
        knowledge_graph=graph,
    )

    with pytest.raises(ValueError, match="Unknown canonical knowledge node"):
        service.diagnose_paper_candidate(
            PaperCandidateDiagnosisRequest(
                learner_id=LearnerId("learner-01"),
                paper_id=paper.paper_id,
                candidate_id=CandidateId("cnd_17"),
                node_ids=(KnowledgeNodeId("math.unknown.node"),),
                owner_enrollment_id="enr-1",
            )
        )
    assert provider.requests == []

    bound = service.diagnose_paper_candidate(
        PaperCandidateDiagnosisRequest(
            learner_id=LearnerId("learner-01"),
            paper_id=paper.paper_id,
            candidate_id=CandidateId("cnd_17"),
            node_ids=(NODE,),
            owner_enrollment_id="enr-1",
        )
    )
    assert bound.diagnosis.available is True
    assert bound.diagnosis.depth is ExplanationDepth.CONCEPT_REPAIR
    assert bound.diagnosis.trace_id == traces.traces[-1].trace_id


def test_diagnose_paper_candidate_degrades_with_real_trace_id_on_teacher_correct_conflict() -> None:
    paper = _confirmed_paper(teacher_mark=TeacherMark.CORRECT)
    provider = FakeModelProvider(default_response=_valid_response())
    service, _, traces = _service(provider, papers=FixedPaperReader({paper.paper_id: paper}))

    bound = service.diagnose_paper_candidate(
        PaperCandidateDiagnosisRequest(
            learner_id=LearnerId("learner-01"),
            paper_id=paper.paper_id,
            candidate_id=CandidateId("cnd_17"),
            node_ids=(NODE,),
            owner_enrollment_id="enr-1",
        )
    )

    assert bound.attempt.teacher_mark is TeacherMark.CORRECT
    assert bound.diagnosis.available is False
    assert bound.diagnosis.causes == ()
    assert bound.diagnosis.trace_id == traces.traces[-1].trace_id
    assert traces.traces[-1].degraded is True
    assert traces.traces[-1].failure_kind is ModelFailureKind.SCHEMA_VALIDATION
