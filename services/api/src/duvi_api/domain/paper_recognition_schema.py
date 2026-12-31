import math
from dataclasses import dataclass
from typing import Protocol, cast

from duvi_api.domain.diagnosis import TeacherMark
from duvi_api.domain.model_adapter import (
    ModelFailureKind,
    SchemaValidationError,
    TraceId,
)
from duvi_api.domain.paper_capture import (
    DEFAULT_CONFIDENCE_THRESHOLD,
    MAX_CANDIDATES_PER_PAPER,
    MAX_TEXT_CHARS,
    CandidateId,
    CandidateReviewState,
    FigureStatus,
    NormalizedBoundingBox,
    PaperMarkingStatus,
    PaperSource,
    PaperValidationError,
    QuestionCandidate,
    RecognizedFigure,
    clean_transcription_text,
)

_MAX_FIGURES_PER_CANDIDATE = 6
_MAX_DESCRIPTION_CHARS = 400
_MAX_WARNINGS = 10
_MAX_WARNING_CHARS = 240

PAPER_RECOGNITION_JSON_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "required": ["candidates"],
    "properties": {
        "candidates": {
            "type": "array",
            "minItems": 1,
            "maxItems": MAX_CANDIDATES_PER_PAPER,
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": [
                    "question_number",
                    "page_number",
                    "printed_text",
                    "formula_latex",
                    "student_handwriting_latex",
                    "teacher_mark",
                    "confidence",
                    "formula_confidence",
                    "handwriting_confidence",
                    "figures",
                ],
                "properties": {
                    "question_number": {"type": "string", "minLength": 1, "maxLength": 32},
                    "page_number": {"type": "integer", "minimum": 1, "maximum": 6},
                    "printed_text": {"type": "string", "maxLength": MAX_TEXT_CHARS},
                    "formula_latex": {"type": "string", "maxLength": MAX_TEXT_CHARS},
                    "student_handwriting_latex": {"type": "string", "maxLength": MAX_TEXT_CHARS},
                    "teacher_mark": {
                        "type": "string",
                        "enum": [mark.value for mark in TeacherMark],
                    },
                    "confidence": {"type": "number", "minimum": 0, "maximum": 1},
                    "formula_confidence": {"type": "number", "minimum": 0, "maximum": 1},
                    "handwriting_confidence": {"type": "number", "minimum": 0, "maximum": 1},
                    "figures": {
                        "type": "array",
                        "maxItems": _MAX_FIGURES_PER_CANDIDATE,
                        "items": {
                            "type": "object",
                            "additionalProperties": False,
                            "required": ["page_number", "description", "status", "confidence"],
                            "properties": {
                                "page_number": {"type": "integer", "minimum": 1, "maximum": 6},
                                "description": {
                                    "type": "string",
                                    "minLength": 1,
                                    "maxLength": _MAX_DESCRIPTION_CHARS,
                                },
                                "status": {"type": "string", "enum": ["ok", "corrupted"]},
                                "confidence": {"type": "number", "minimum": 0, "maximum": 1},
                                "bbox": {
                                    "anyOf": [
                                        {"type": "null"},
                                        {
                                            "type": "object",
                                            "additionalProperties": False,
                                            "required": ["x", "y", "width", "height"],
                                            "properties": {
                                                "x": {"type": "number", "minimum": 0, "maximum": 1},
                                                "y": {"type": "number", "minimum": 0, "maximum": 1},
                                                "width": {
                                                    "type": "number",
                                                    "exclusiveMinimum": 0,
                                                    "maximum": 1,
                                                },
                                                "height": {
                                                    "type": "number",
                                                    "exclusiveMinimum": 0,
                                                    "maximum": 1,
                                                },
                                            },
                                        },
                                    ]
                                },
                            },
                        },
                    },
                },
            },
        },
        "warnings": {
            "type": "array",
            "maxItems": _MAX_WARNINGS,
            "items": {"type": "string", "minLength": 1, "maxLength": _MAX_WARNING_CHARS},
        },
    },
}


@dataclass(frozen=True, slots=True)
class RawRecognizedFigure:
    page_number: int
    description: str
    status: FigureStatus
    confidence: float
    bbox: NormalizedBoundingBox | None


@dataclass(frozen=True, slots=True)
class RawRecognizedCandidate:
    question_number: str
    page_number: int
    printed_text: str
    formula_latex: str
    student_handwriting_latex: str
    teacher_mark: TeacherMark
    confidence: float
    formula_confidence: float
    handwriting_confidence: float
    figures: tuple[RawRecognizedFigure, ...]


@dataclass(frozen=True, slots=True)
class RawPaperRecognition:
    candidates: tuple[RawRecognizedCandidate, ...]
    warnings: tuple[str, ...] = ()


@dataclass(frozen=True, slots=True)
class PaperRecognitionPage:
    page_number: int
    media_type: str
    image_bytes: bytes


@dataclass(frozen=True, slots=True)
class PaperRecognitionRequest:
    source: PaperSource
    marking_status: PaperMarkingStatus
    pages: tuple[PaperRecognitionPage, ...]


@dataclass(frozen=True, slots=True)
class PaperRecognitionOutcome:
    available: bool
    degraded: bool
    trace_id: TraceId
    provider: str
    model: str
    prompt_version: str
    candidates: tuple[RawRecognizedCandidate, ...]
    warnings: tuple[str, ...] = ()
    failure_kind: ModelFailureKind | None = None


class PaperRecognizer(Protocol):
    def recognize(self, request: PaperRecognitionRequest) -> PaperRecognitionOutcome: ...


def _as_object(value: object, label: str) -> dict[str, object]:
    if not isinstance(value, dict):
        raise SchemaValidationError(f"{label} must be a JSON object")
    return cast("dict[str, object]", value)


def _as_array(value: object, label: str) -> list[object]:
    if not isinstance(value, list):
        raise SchemaValidationError(f"{label} must be a JSON array")
    return cast("list[object]", value)


def _reject_extra_keys(obj: dict[str, object], allowed: frozenset[str], label: str) -> None:
    extra = set(obj) - allowed
    if extra:
        raise SchemaValidationError(f"{label} contains unexpected keys: {sorted(extra)}")


def _parse_int(value: object, label: str) -> int:
    if isinstance(value, bool) or not isinstance(value, int):
        raise SchemaValidationError(f"{label} must be an integer")
    return value


def _parse_unit_float(value: object, label: str) -> float:
    if isinstance(value, bool) or not isinstance(value, int | float):
        raise SchemaValidationError(f"{label} must be a number")
    number = float(value)
    if not math.isfinite(number) or not 0.0 <= number <= 1.0:
        raise SchemaValidationError(f"{label} must be within [0, 1]")
    return number


def _parse_string(value: object, label: str, *, max_length: int, allow_empty: bool) -> str:
    if not isinstance(value, str):
        raise SchemaValidationError(f"{label} must be a string")
    cleaned = clean_transcription_text(value)
    if not allow_empty and not cleaned:
        raise SchemaValidationError(f"{label} must be non-empty")
    if len(cleaned) > max_length:
        raise SchemaValidationError(f"{label} exceeds {max_length} characters")
    return cleaned


def _parse_teacher_mark(value: object) -> TeacherMark:
    if not isinstance(value, str):
        raise SchemaValidationError("teacher_mark must be a string")
    try:
        return TeacherMark(value)
    except ValueError as exc:
        raise SchemaValidationError(f"Unknown teacher_mark '{value}'") from exc


def _parse_bbox(value: object) -> NormalizedBoundingBox | None:
    if value is None:
        return None
    raw = _as_object(value, "figure.bbox")
    _reject_extra_keys(raw, frozenset({"x", "y", "width", "height"}), "figure.bbox")
    x = _parse_unit_float(raw.get("x"), "figure.bbox.x")
    y = _parse_unit_float(raw.get("y"), "figure.bbox.y")
    width = _parse_unit_float(raw.get("width"), "figure.bbox.width")
    height = _parse_unit_float(raw.get("height"), "figure.bbox.height")
    try:
        return NormalizedBoundingBox(x=x, y=y, width=width, height=height)
    except PaperValidationError as exc:
        raise SchemaValidationError(str(exc)) from exc


def _parse_figure(value: object, valid_pages: frozenset[int]) -> RawRecognizedFigure:
    raw = _as_object(value, "figure")
    _reject_extra_keys(
        raw,
        frozenset({"page_number", "description", "status", "confidence", "bbox"}),
        "figure",
    )
    page_number = _parse_int(raw.get("page_number"), "figure.page_number")
    if page_number not in valid_pages:
        raise SchemaValidationError(f"figure.page_number {page_number} is not an uploaded page")
    description = _parse_string(
        raw.get("description"),
        "figure.description",
        max_length=_MAX_DESCRIPTION_CHARS,
        allow_empty=False,
    )
    status_raw = raw.get("status")
    if status_raw not in {FigureStatus.OK.value, FigureStatus.CORRUPTED.value}:
        raise SchemaValidationError("figure.status must be 'ok' or 'corrupted'")
    status = FigureStatus(status_raw)
    confidence = _parse_unit_float(raw.get("confidence"), "figure.confidence")
    bbox = _parse_bbox(raw.get("bbox"))
    if status is FigureStatus.OK and bbox is None:
        raise SchemaValidationError("figure.bbox is required when figure.status is 'ok'")
    return RawRecognizedFigure(
        page_number=page_number,
        description=description,
        status=status,
        confidence=confidence,
        bbox=bbox,
    )


def _parse_candidate(value: object, valid_pages: frozenset[int]) -> RawRecognizedCandidate:
    raw = _as_object(value, "candidate")
    _reject_extra_keys(
        raw,
        frozenset(
            {
                "question_number",
                "page_number",
                "printed_text",
                "formula_latex",
                "student_handwriting_latex",
                "teacher_mark",
                "confidence",
                "formula_confidence",
                "handwriting_confidence",
                "figures",
            }
        ),
        "candidate",
    )
    question_number = _parse_string(
        raw.get("question_number"), "question_number", max_length=32, allow_empty=False
    )
    page_number = _parse_int(raw.get("page_number"), "page_number")
    if page_number not in valid_pages:
        raise SchemaValidationError(f"page_number {page_number} is not an uploaded page")
    printed_text = _parse_string(
        raw.get("printed_text"), "printed_text", max_length=MAX_TEXT_CHARS, allow_empty=True
    )
    formula_latex = _parse_string(
        raw.get("formula_latex"), "formula_latex", max_length=MAX_TEXT_CHARS, allow_empty=True
    )
    if not printed_text and not formula_latex:
        raise SchemaValidationError("candidate must provide printed_text or formula_latex")
    handwriting = _parse_string(
        raw.get("student_handwriting_latex"),
        "student_handwriting_latex",
        max_length=MAX_TEXT_CHARS,
        allow_empty=True,
    )
    teacher_mark = _parse_teacher_mark(raw.get("teacher_mark"))
    confidence = _parse_unit_float(raw.get("confidence"), "confidence")
    formula_confidence = _parse_unit_float(raw.get("formula_confidence"), "formula_confidence")
    handwriting_confidence = _parse_unit_float(
        raw.get("handwriting_confidence"), "handwriting_confidence"
    )
    raw_figures = _as_array(raw.get("figures"), "figures")
    if len(raw_figures) > _MAX_FIGURES_PER_CANDIDATE:
        raise SchemaValidationError(f"At most {_MAX_FIGURES_PER_CANDIDATE} figures per candidate")
    figures = tuple(_parse_figure(fig, valid_pages) for fig in raw_figures)
    return RawRecognizedCandidate(
        question_number=question_number,
        page_number=page_number,
        printed_text=printed_text,
        formula_latex=formula_latex,
        student_handwriting_latex=handwriting,
        teacher_mark=teacher_mark,
        confidence=confidence,
        formula_confidence=formula_confidence,
        handwriting_confidence=handwriting_confidence,
        figures=figures,
    )


def parse_recognition_payload(
    payload: object, *, valid_page_numbers: frozenset[int]
) -> RawPaperRecognition:
    if not valid_page_numbers:
        raise SchemaValidationError("valid_page_numbers must be non-empty")
    root = _as_object(payload, "Recognition payload")
    _reject_extra_keys(root, frozenset({"candidates", "warnings"}), "Recognition payload")
    raw_candidates = _as_array(root.get("candidates"), "candidates")
    if not 1 <= len(raw_candidates) <= MAX_CANDIDATES_PER_PAPER:
        raise SchemaValidationError(
            f"candidates must contain between 1 and {MAX_CANDIDATES_PER_PAPER} items"
        )
    candidates: list[RawRecognizedCandidate] = []
    seen_numbers: set[str] = set()
    for item in raw_candidates:
        parsed = _parse_candidate(item, valid_page_numbers)
        if parsed.question_number in seen_numbers:
            raise SchemaValidationError(
                f"Duplicate question_number '{parsed.question_number}' in recognition output"
            )
        seen_numbers.add(parsed.question_number)
        candidates.append(parsed)

    warnings: list[str] = []
    if "warnings" in root and root["warnings"] is not None:
        raw_warnings = _as_array(root["warnings"], "warnings")
        if len(raw_warnings) > _MAX_WARNINGS:
            raise SchemaValidationError(f"At most {_MAX_WARNINGS} warnings are allowed")
        for warning in raw_warnings:
            warnings.append(
                _parse_string(warning, "warning", max_length=_MAX_WARNING_CHARS, allow_empty=False)
            )
    return RawPaperRecognition(candidates=tuple(candidates), warnings=tuple(warnings))


def evaluate_candidate_review(
    *,
    confidence: float,
    formula_confidence: float,
    handwriting_confidence: float,
    figures: tuple[RecognizedFigure, ...],
    threshold: float = DEFAULT_CONFIDENCE_THRESHOLD,
) -> tuple[CandidateReviewState, tuple[str, ...]]:
    reasons: list[str] = []
    if min(confidence, formula_confidence, handwriting_confidence) < threshold:
        reasons.append("low_confidence")
    if any(figure.status is FigureStatus.CORRUPTED for figure in figures):
        reasons.append("corrupted_figure")
    if any(figure.status is FigureStatus.MISSING_CROP for figure in figures):
        reasons.append("figure_crop_unavailable")
    if any(
        figure.status is FigureStatus.OK and figure.confidence < threshold for figure in figures
    ):
        reasons.append("low_figure_confidence")
    if reasons:
        return CandidateReviewState.NEEDS_REVIEW, tuple(reasons)
    return CandidateReviewState.READY_TO_CONFIRM, ()


def build_candidate(
    *,
    candidate_id: CandidateId,
    raw: RawRecognizedCandidate,
    figures: tuple[RecognizedFigure, ...],
    threshold: float = DEFAULT_CONFIDENCE_THRESHOLD,
) -> QuestionCandidate:
    review_state, review_reasons = evaluate_candidate_review(
        confidence=raw.confidence,
        formula_confidence=raw.formula_confidence,
        handwriting_confidence=raw.handwriting_confidence,
        figures=figures,
        threshold=threshold,
    )
    asset_keys = tuple(figure.asset for figure in figures if figure.asset is not None)
    return QuestionCandidate(
        candidate_id=candidate_id,
        question_number=raw.question_number,
        page_number=raw.page_number,
        printed_text=raw.printed_text,
        formula_latex=raw.formula_latex,
        student_handwriting_latex=raw.student_handwriting_latex,
        teacher_mark=raw.teacher_mark,
        figures=figures,
        figure_asset_keys=asset_keys,
        confidence=raw.confidence,
        formula_confidence=raw.formula_confidence,
        handwriting_confidence=raw.handwriting_confidence,
        review_state=review_state,
        review_reasons=review_reasons,
        original_formula_latex=raw.formula_latex,
        original_student_handwriting_latex=raw.student_handwriting_latex,
    )
