import re
from dataclasses import dataclass
from enum import StrEnum
from typing import cast

from duvi_api.domain.model_adapter import SchemaValidationError, TraceId
from duvi_api.domain.models import KnowledgeNodeId

_MAX_CAUSES = 3
_MAX_EVIDENCE_CHARS = 240
_MAX_NODE_ID_CHARS = 128
_MAX_CANDIDATE_NODES = 12
_CONCEPT_GAP_THRESHOLD = 0.6
_MODEL_APPLICATION_THRESHOLD = 0.85
_CANONICAL_NODE_ID_RE = re.compile(r"^[a-z0-9_]+(\.[a-z0-9_]+)+$")


class ErrorCause(StrEnum):
    CONCEPT_GAP = "concept_gap"
    MODEL_NOT_ACQUIRED = "model_not_acquired"
    COMPUTATION_SLIP = "computation_slip"
    MISREADING = "misreading"
    STEP_OMISSION = "step_omission"
    TIME_PRESSURE = "time_pressure"


class TeacherMark(StrEnum):
    CORRECT = "correct"
    INCORRECT = "incorrect"
    UNMARKED = "unmarked"


class ExplanationDepth(StrEnum):
    CONCEPT_REPAIR = "concept_repair"
    MODEL_APPLICATION = "model_application"
    COMPETITION_METHOD = "competition_method"


DIAGNOSIS_JSON_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "required": ["causes"],
    "properties": {
        "causes": {
            "type": "array",
            "maxItems": _MAX_CAUSES,
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": ["cause", "confidence", "evidence", "node_ids"],
                "properties": {
                    "cause": {"type": "string", "enum": [cause.value for cause in ErrorCause]},
                    "confidence": {"type": "number", "minimum": 0, "maximum": 1},
                    "evidence": {
                        "type": "string",
                        "minLength": 1,
                        "maxLength": _MAX_EVIDENCE_CHARS,
                    },
                    "node_ids": {
                        "type": "array",
                        "minItems": 1,
                        "maxItems": 6,
                        "items": {"type": "string"},
                    },
                },
            },
        }
    },
}


@dataclass(frozen=True, slots=True)
class AttemptEvidence:
    item_id: str
    question_latex: str
    student_step_latex: str
    teacher_mark: TeacherMark
    node_ids: tuple[KnowledgeNodeId, ...]

    def __post_init__(self) -> None:
        if not self.item_id.strip():
            raise ValueError("item_id must be non-empty")
        if not self.question_latex.strip() or not self.student_step_latex.strip():
            raise ValueError("Question and student step must be non-empty")
        if not self.node_ids or len(set(self.node_ids)) != len(self.node_ids):
            raise ValueError("Expected at least one node ID and no duplicates")

    def quotable_text(self) -> str:
        return f"{self.question_latex}\n{self.student_step_latex}"


@dataclass(frozen=True, slots=True)
class CauseHypothesis:
    cause: ErrorCause
    confidence: float
    evidence: str
    node_ids: tuple[KnowledgeNodeId, ...]

    def __post_init__(self) -> None:
        if not 0.0 <= self.confidence <= 1.0:
            raise ValueError("Confidence must be within [0, 1]")
        if not self.evidence.strip():
            raise ValueError("Evidence must be non-empty")
        if not self.node_ids or len(set(self.node_ids)) != len(self.node_ids):
            raise ValueError("A cause must name at least one node ID without duplicates")


@dataclass(frozen=True, slots=True)
class Diagnosis:
    causes: tuple[CauseHypothesis, ...]
    depth: ExplanationDepth
    depth_reason: str
    trace_id: TraceId
    available: bool = True

    def __post_init__(self) -> None:
        if not str(self.trace_id).strip():
            raise ValueError("trace_id must be non-empty")


def is_canonical_node_id(node_id: str) -> bool:
    return (
        len(node_id) <= _MAX_NODE_ID_CHARS and _CANONICAL_NODE_ID_RE.fullmatch(node_id) is not None
    )


def validate_canonical_node_ids(
    node_ids: tuple[KnowledgeNodeId, ...],
) -> tuple[KnowledgeNodeId, ...]:
    if not node_ids or len(node_ids) > _MAX_CANDIDATE_NODES:
        raise ValueError(f"Expected between 1 and {_MAX_CANDIDATE_NODES} canonical node IDs")
    normalized: list[KnowledgeNodeId] = []
    seen: set[KnowledgeNodeId] = set()
    for raw in node_ids:
        cleaned = str(raw).strip()
        if not is_canonical_node_id(cleaned):
            raise ValueError(f"Invalid canonical knowledge node ID '{raw}'")
        node = KnowledgeNodeId(cleaned)
        if node in seen:
            raise ValueError(f"Duplicate canonical knowledge node ID '{cleaned}'")
        seen.add(node)
        normalized.append(node)
    return tuple(normalized)


def normalize_quotable(text: str) -> str:
    return " ".join(text.casefold().split())


def _as_object(value: object, label: str) -> dict[str, object]:
    if not isinstance(value, dict):
        raise SchemaValidationError(f"{label} must be a JSON object")
    return cast("dict[str, object]", value)


def _as_array(value: object, label: str) -> list[object]:
    if not isinstance(value, list):
        raise SchemaValidationError(f"{label} must be a JSON array")
    return cast("list[object]", value)


def parse_causes(payload: object) -> tuple[CauseHypothesis, ...]:
    raw_causes = _as_array(_as_object(payload, "Diagnosis payload").get("causes"), "causes")
    if len(raw_causes) > _MAX_CAUSES:
        raise SchemaValidationError(f"At most {_MAX_CAUSES} causes are allowed")

    hypotheses: list[CauseHypothesis] = []
    for item in raw_causes:
        raw = _as_object(item, "Each cause")
        hypotheses.append(
            CauseHypothesis(
                cause=_parse_cause(raw.get("cause")),
                confidence=_parse_confidence(raw.get("confidence")),
                evidence=_parse_evidence(raw.get("evidence")),
                node_ids=_parse_node_ids(raw.get("node_ids")),
            )
        )
    return tuple(hypotheses)


def _parse_cause(value: object) -> ErrorCause:
    if not isinstance(value, str):
        raise SchemaValidationError("Cause label must be a string")
    try:
        return ErrorCause(value)
    except ValueError as exc:
        raise SchemaValidationError(f"Unknown cause label '{value}'") from exc


def _parse_confidence(value: object) -> float:
    if isinstance(value, bool) or not isinstance(value, int | float):
        raise SchemaValidationError("Confidence must be a number")
    confidence = float(value)
    if not 0.0 <= confidence <= 1.0:
        raise SchemaValidationError("Confidence must be within [0, 1]")
    return confidence


def _parse_evidence(value: object) -> str:
    if not isinstance(value, str):
        raise SchemaValidationError("Evidence must be a string")
    evidence = value.strip()
    if not evidence or len(evidence) > _MAX_EVIDENCE_CHARS:
        raise SchemaValidationError("Evidence must be non-empty and bounded")
    return evidence


def _parse_node_ids(value: object) -> tuple[KnowledgeNodeId, ...]:
    items = _as_array(value, "node_ids")
    if not items:
        raise SchemaValidationError("A cause must name at least one node ID")
    node_ids: list[KnowledgeNodeId] = []
    for item in items:
        if not isinstance(item, str) or not item.strip():
            raise SchemaValidationError("Node IDs must be non-empty strings")
        node_ids.append(KnowledgeNodeId(item.strip()))
    if len(set(node_ids)) != len(node_ids):
        raise SchemaValidationError("Node IDs must be unique within a cause")
    return tuple(node_ids)


def validate_causes(
    causes: tuple[CauseHypothesis, ...],
    attempt: AttemptEvidence,
) -> tuple[CauseHypothesis, ...]:
    # A teacher-correct item has no defect to diagnose; contradicting the mark
    # destroys the trust the diagnosis depends on (PRD FR-3).
    if attempt.teacher_mark is TeacherMark.CORRECT and causes:
        raise SchemaValidationError("Diagnosis contradicts a teacher-correct answer")

    known = set(attempt.node_ids)
    quotable = normalize_quotable(attempt.quotable_text())
    for hypothesis in causes:
        if not set(hypothesis.node_ids) <= known:
            raise SchemaValidationError("Diagnosis names a node outside the attempt")
        if normalize_quotable(hypothesis.evidence) not in quotable:
            raise SchemaValidationError("Diagnosis evidence does not quote the attempt")
    return causes


def select_depth(
    *,
    node_mastery: float,
    prerequisite_mastery: float,
    causes: tuple[CauseHypothesis, ...],
) -> tuple[ExplanationDepth, str]:
    if not 0.0 <= node_mastery <= 1.0 or not 0.0 <= prerequisite_mastery <= 1.0:
        raise ValueError("Mastery values must be within [0, 1]")

    if prerequisite_mastery < _CONCEPT_GAP_THRESHOLD or any(
        hypothesis.cause is ErrorCause.CONCEPT_GAP for hypothesis in causes
    ):
        return (
            ExplanationDepth.CONCEPT_REPAIR,
            "Prerequisite mastery is below the concept-repair threshold.",
        )
    if node_mastery < _MODEL_APPLICATION_THRESHOLD or any(
        hypothesis.cause is ErrorCause.MODEL_NOT_ACQUIRED for hypothesis in causes
    ):
        return (
            ExplanationDepth.MODEL_APPLICATION,
            "Prerequisites hold, so the gap is in applying the solution model.",
        )
    return (
        ExplanationDepth.COMPETITION_METHOD,
        "Node and prerequisite mastery support a competition-grade method.",
    )


def build_diagnosis(
    causes: tuple[CauseHypothesis, ...],
    *,
    node_mastery: float,
    prerequisite_mastery: float,
    trace_id: TraceId,
) -> Diagnosis:
    depth, reason = select_depth(
        node_mastery=node_mastery,
        prerequisite_mastery=prerequisite_mastery,
        causes=causes,
    )
    return Diagnosis(
        causes=causes,
        depth=depth,
        depth_reason=reason,
        trace_id=trace_id,
        available=True,
    )


def unavailable_diagnosis(
    *,
    node_mastery: float,
    prerequisite_mastery: float,
    trace_id: TraceId,
) -> Diagnosis:
    # No cause is asserted when the judge is unavailable; an invented cause is
    # worse than an explicit gap the learner can retry.
    depth, reason = select_depth(
        node_mastery=node_mastery,
        prerequisite_mastery=prerequisite_mastery,
        causes=(),
    )
    return Diagnosis(
        causes=(),
        depth=depth,
        depth_reason=reason,
        trace_id=trace_id,
        available=False,
    )
