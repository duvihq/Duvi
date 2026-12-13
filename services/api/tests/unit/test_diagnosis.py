from datetime import UTC, datetime

import pytest

from duvi_api.domain.diagnosis import (
    AttemptEvidence,
    CauseHypothesis,
    Diagnosis,
    ErrorCause,
    ExplanationDepth,
    TeacherMark,
    build_diagnosis,
    parse_causes,
    select_depth,
    unavailable_diagnosis,
    validate_canonical_node_ids,
    validate_causes,
)
from duvi_api.domain.model_adapter import SchemaValidationError, TraceId
from duvi_api.domain.models import KnowledgeNodeId, LearnerId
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
    QuestionCandidate,
)
from duvi_api.domain.paper_state import derive_confirmed_candidate_attempt

NODE = KnowledgeNodeId("math.geometry.angle_bisector")
PREREQ = KnowledgeNodeId("math.geometry.triangle_similarity")
TRACE = TraceId("trc_unit_test_01")

QUESTION = "In triangle ABC, AD bisects angle A and meets BC at D. Given BD=3, DC=5, find AB/AC."
STEP = "Take the midpoint D of BC, so BD:DC=1:1."


def _attempt(mark: TeacherMark = TeacherMark.INCORRECT) -> AttemptEvidence:
    return AttemptEvidence(
        item_id="q-bisector-01",
        question_latex=QUESTION,
        student_step_latex=STEP,
        teacher_mark=mark,
        node_ids=(NODE, PREREQ),
    )


def _cause(evidence: str = STEP) -> CauseHypothesis:
    return CauseHypothesis(
        cause=ErrorCause.MODEL_NOT_ACQUIRED,
        confidence=0.9,
        evidence=evidence,
        node_ids=(NODE,),
    )


def test_parse_causes_rejects_unknown_label() -> None:
    with pytest.raises(SchemaValidationError, match="Unknown cause label"):
        parse_causes(
            {
                "causes": [
                    {
                        "cause": "bad_luck",
                        "confidence": 0.5,
                        "evidence": STEP,
                        "node_ids": [str(NODE)],
                    }
                ]
            }
        )


def test_parse_causes_rejects_confidence_outside_unit_interval() -> None:
    with pytest.raises(SchemaValidationError, match=r"within \[0, 1\]"):
        parse_causes(
            {
                "causes": [
                    {
                        "cause": ErrorCause.CONCEPT_GAP.value,
                        "confidence": 1.5,
                        "evidence": STEP,
                        "node_ids": [str(NODE)],
                    }
                ]
            }
        )


def test_parse_causes_rejects_more_than_three() -> None:
    entry = {
        "cause": ErrorCause.CONCEPT_GAP.value,
        "confidence": 0.5,
        "evidence": STEP,
        "node_ids": [str(NODE)],
    }
    with pytest.raises(SchemaValidationError, match="At most 3 causes"):
        parse_causes({"causes": [entry] * 4})


def test_validate_rejects_unquoted_evidence() -> None:
    fabricated = _cause(evidence="The student divided by zero.")
    with pytest.raises(SchemaValidationError, match="does not quote the attempt"):
        validate_causes((fabricated,), _attempt())


def test_validate_accepts_evidence_quoting_the_step() -> None:
    assert validate_causes((_cause(),), _attempt()) == (_cause(),)


def test_validate_rejects_a_node_outside_the_attempt() -> None:
    stray = CauseHypothesis(
        cause=ErrorCause.CONCEPT_GAP,
        confidence=0.8,
        evidence=STEP,
        node_ids=(KnowledgeNodeId("math.algebra.sequences"),),
    )
    with pytest.raises(SchemaValidationError, match="outside the attempt"):
        validate_causes((stray,), _attempt())


def test_validate_rejects_contradicting_a_teacher_correct_mark() -> None:
    with pytest.raises(SchemaValidationError, match="contradicts a teacher-correct"):
        validate_causes((_cause(),), _attempt(TeacherMark.CORRECT))


def test_validate_allows_empty_causes_for_a_teacher_correct_mark() -> None:
    assert validate_causes((), _attempt(TeacherMark.CORRECT)) == ()


@pytest.mark.parametrize(
    ("node_mastery", "prerequisite_mastery", "expected"),
    [
        (0.9, 0.3, ExplanationDepth.CONCEPT_REPAIR),
        (0.8, 0.95, ExplanationDepth.MODEL_APPLICATION),
        (0.95, 0.95, ExplanationDepth.COMPETITION_METHOD),
    ],
)
def test_select_depth_uses_mastery_before_error_labels(
    node_mastery: float,
    prerequisite_mastery: float,
    expected: ExplanationDepth,
) -> None:
    depth, reason = select_depth(
        node_mastery=node_mastery,
        prerequisite_mastery=prerequisite_mastery,
        causes=(),
    )
    assert depth is expected
    assert reason


def test_select_depth_repairs_concepts_when_a_gap_is_named() -> None:
    gap = CauseHypothesis(
        cause=ErrorCause.CONCEPT_GAP,
        confidence=0.7,
        evidence=STEP,
        node_ids=(NODE,),
    )
    depth, _ = select_depth(node_mastery=0.95, prerequisite_mastery=0.95, causes=(gap,))
    assert depth is ExplanationDepth.CONCEPT_REPAIR


def test_unavailable_diagnosis_asserts_no_cause() -> None:
    result = unavailable_diagnosis(node_mastery=0.9, prerequisite_mastery=0.9, trace_id=TRACE)
    assert result.available is False
    assert result.causes == ()
    assert result.depth is ExplanationDepth.COMPETITION_METHOD
    assert result.trace_id == TRACE


def test_build_diagnosis_keeps_ranked_causes_and_depth() -> None:
    result = build_diagnosis(
        (_cause(),),
        node_mastery=0.9,
        prerequisite_mastery=0.9,
        trace_id=TRACE,
    )
    assert result.available is True
    assert result.causes[0].cause is ErrorCause.MODEL_NOT_ACQUIRED
    assert result.depth is ExplanationDepth.MODEL_APPLICATION
    assert result.trace_id == TRACE


def test_diagnosis_rejects_blank_trace_id() -> None:
    with pytest.raises(ValueError, match="trace_id must be non-empty"):
        Diagnosis(
            causes=(),
            depth=ExplanationDepth.MODEL_APPLICATION,
            depth_reason="reason",
            trace_id=TraceId("   "),
            available=False,
        )


@pytest.mark.parametrize(
    "bad_nodes",
    [
        (),
        (KnowledgeNodeId("algebra"),),
        (KnowledgeNodeId("Math.Geometry.Bisector"),),
        (KnowledgeNodeId("math..bisector"),),
        (KnowledgeNodeId("math.angle-bisector"),),
        (
            KnowledgeNodeId("math.geometry.angle_bisector"),
            KnowledgeNodeId("math.geometry.angle_bisector"),
        ),
    ],
)
def test_validate_canonical_node_ids_rejects_invalid_or_duplicate_ids(
    bad_nodes: tuple[KnowledgeNodeId, ...],
) -> None:
    with pytest.raises(ValueError):
        validate_canonical_node_ids(bad_nodes)


def test_validate_canonical_node_ids_accepts_canonical_nodes() -> None:
    assert validate_canonical_node_ids((NODE, PREREQ)) == (NODE, PREREQ)


def _paper(*, status: PaperStatus, handwriting: str = STEP) -> PaperCapture:
    now = datetime(2026, 6, 1, 10, 0, tzinfo=UTC)
    candidate = QuestionCandidate(
        candidate_id=CandidateId("cnd_1"),
        question_number="17",
        page_number=1,
        printed_text=QUESTION,
        formula_latex=r"\frac{AB}{AC}=\frac{BD}{DC}",
        student_handwriting_latex=handwriting,
        teacher_mark=TeacherMark.INCORRECT,
        figures=(),
        figure_asset_keys=(),
        confidence=0.95,
        formula_confidence=0.95,
        handwriting_confidence=0.95,
        review_state=CandidateReviewState.REVIEWED,
        review_reasons=(),
        original_formula_latex=r"\frac{AB}{AC}=\frac{BD}{DC}",
        original_student_handwriting_latex=handwriting,
    )
    return PaperCapture(
        paper_id=PaperId("ppr_1"),
        owner_id=LearnerId("student-1"),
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


def test_derive_confirmed_candidate_attempt_derives_evidence_and_teacher_mark() -> None:
    candidate, attempt = derive_confirmed_candidate_attempt(
        _paper(status=PaperStatus.CONFIRMED),
        candidate_id=CandidateId("cnd_1"),
        node_ids=(NODE, PREREQ),
    )
    assert candidate.candidate_id == CandidateId("cnd_1")
    assert attempt.item_id == "ppr_1:cnd_1"
    assert QUESTION in attempt.question_latex
    assert r"\frac{AB}{AC}=\frac{BD}{DC}" in attempt.question_latex
    assert attempt.student_step_latex == STEP
    assert attempt.teacher_mark is TeacherMark.INCORRECT
    assert attempt.node_ids == (NODE, PREREQ)


@pytest.mark.parametrize("status", [PaperStatus.CAPTURING, PaperStatus.NEEDS_CONFIRMATION])
def test_derive_confirmed_candidate_attempt_rejects_unconfirmed_paper(
    status: PaperStatus,
) -> None:
    with pytest.raises(PaperConflictError) as exc:
        derive_confirmed_candidate_attempt(
            _paper(status=status),
            candidate_id=CandidateId("cnd_1"),
            node_ids=(NODE,),
        )
    assert exc.value.code == "paper_not_confirmed"


def test_derive_confirmed_candidate_attempt_rejects_missing_candidate_and_blank_step() -> None:
    with pytest.raises(PaperNotFoundError):
        derive_confirmed_candidate_attempt(
            _paper(status=PaperStatus.CONFIRMED),
            candidate_id=CandidateId("cnd_missing"),
            node_ids=(NODE,),
        )

    with pytest.raises(PaperConflictError) as exc:
        derive_confirmed_candidate_attempt(
            _paper(status=PaperStatus.CONFIRMED, handwriting="   "),
            candidate_id=CandidateId("cnd_1"),
            node_ids=(NODE,),
        )
    assert exc.value.code == "candidate_student_step_required"


def test_attempt_evidence_rejects_empty_nodes() -> None:
    with pytest.raises(ValueError, match="at least one node"):
        AttemptEvidence(
            item_id="q",
            question_latex=QUESTION,
            student_step_latex=STEP,
            teacher_mark=TeacherMark.INCORRECT,
            node_ids=(),
        )
