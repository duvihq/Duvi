import pytest

from duvi_api.domain.diagnosis import (
    AttemptEvidence,
    CauseHypothesis,
    ErrorCause,
    ExplanationDepth,
    TeacherMark,
    build_diagnosis,
    parse_causes,
    select_depth,
    unavailable_diagnosis,
    validate_causes,
)
from duvi_api.domain.model_adapter import SchemaValidationError
from duvi_api.domain.models import KnowledgeNodeId

NODE = KnowledgeNodeId("math.geometry.angle_bisector")
PREREQ = KnowledgeNodeId("math.geometry.triangle_similarity")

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
    result = unavailable_diagnosis(node_mastery=0.9, prerequisite_mastery=0.9)
    assert result.available is False
    assert result.causes == ()
    assert result.depth is ExplanationDepth.COMPETITION_METHOD


def test_build_diagnosis_keeps_ranked_causes_and_depth() -> None:
    result = build_diagnosis(
        (_cause(),),
        node_mastery=0.9,
        prerequisite_mastery=0.9,
    )
    assert result.available is True
    assert result.causes[0].cause is ErrorCause.MODEL_NOT_ACQUIRED
    assert result.depth is ExplanationDepth.MODEL_APPLICATION


def test_attempt_evidence_rejects_empty_nodes() -> None:
    with pytest.raises(ValueError, match="at least one node"):
        AttemptEvidence(
            item_id="q",
            question_latex=QUESTION,
            student_step_latex=STEP,
            teacher_mark=TeacherMark.INCORRECT,
            node_ids=(),
        )
