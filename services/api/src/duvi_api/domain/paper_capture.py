import math
import re
from collections.abc import Sequence
from dataclasses import dataclass
from datetime import datetime, timedelta
from enum import StrEnum
from typing import NewType, Protocol

from duvi_api.domain.diagnosis import TeacherMark
from duvi_api.domain.model_adapter import (
    ALLOWED_IMAGE_MEDIA_TYPES,
    MAX_MODEL_IMAGE_BYTES,
    ModelFailureKind,
    TraceId,
)
from duvi_api.domain.models import LearnerId
from duvi_api.domain.persistence import AssetReference

PaperId = NewType("PaperId", str)
CandidateId = NewType("CandidateId", str)

MAX_PAGES_PER_PAPER = 6
MAX_CANDIDATES_PER_PAPER = 40
MAX_PAGE_IMAGE_BYTES = MAX_MODEL_IMAGE_BYTES
MAX_TEXT_CHARS = 4000
MAX_DEVICE_CHARS = 128
DEFAULT_CONFIDENCE_THRESHOLD = 0.85

_SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
_CONTROL_CHAR_RE = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")


class PaperSource(StrEnum):
    EXAM = "exam"
    HOMEWORK = "homework"
    PRACTICE = "practice"


class CaptureOrigin(StrEnum):
    CAMERA = "camera"
    GALLERY = "gallery"


class PaperMarkingStatus(StrEnum):
    MARKED = "marked"
    UNMARKED = "unmarked"
    PARTIAL = "partial"


class PaperStatus(StrEnum):
    CAPTURING = "capturing"
    NEEDS_CONFIRMATION = "needs_confirmation"
    CONFIRMED = "confirmed"


class FigureStatus(StrEnum):
    OK = "ok"
    CORRUPTED = "corrupted"
    MISSING_CROP = "missing_crop"


class CandidateReviewState(StrEnum):
    READY_TO_CONFIRM = "ready_to_confirm"
    NEEDS_REVIEW = "needs_review"
    REVIEWED = "reviewed"


class PaperCaptureError(Exception):
    """Base error for paper capture and recognition domain failures."""


class PaperNotFoundError(PaperCaptureError):
    """Raised when a paper, candidate, or asset is missing or not owned by the caller."""


class PaperValidationError(PaperCaptureError):
    """Raised when input values violate domain invariants."""


class PaperConflictError(PaperCaptureError):
    """Raised when an operation is illegal in the paper's current lifecycle state."""

    def __init__(
        self,
        message: str,
        *,
        code: str = "invalid_paper_state",
        unreviewed_candidate_ids: tuple[CandidateId, ...] = (),
    ) -> None:
        super().__init__(message)
        self.code = code
        self.unreviewed_candidate_ids = unreviewed_candidate_ids


class PaperStorageUnavailableError(PaperCaptureError):
    """Raised when durable paper database or private object storage is not configured."""


def clean_transcription_text(text: str) -> str:
    return _CONTROL_CHAR_RE.sub("", text).strip()


def _require_aware(value: datetime, label: str) -> None:
    if value.utcoffset() is None:
        raise PaperValidationError(f"{label} must be a timezone-aware timestamp")


def _require_unit_interval(value: float, label: str) -> None:
    if not math.isfinite(value) or not 0.0 <= value <= 1.0:
        raise PaperValidationError(f"{label} must be a finite number within [0, 1]")


@dataclass(frozen=True, slots=True)
class NormalizedBoundingBox:
    x: float
    y: float
    width: float
    height: float

    def __post_init__(self) -> None:
        coords = (self.x, self.y, self.width, self.height)
        if not all(math.isfinite(v) for v in coords):
            raise PaperValidationError("Bounding box coordinates must be finite")
        if not (0.0 <= self.x < 1.0 and 0.0 <= self.y < 1.0):
            raise PaperValidationError("Bounding box origin must be within [0, 1)")
        if not (0.0 < self.width <= 1.0 and 0.0 < self.height <= 1.0):
            raise PaperValidationError("Bounding box dimensions must be within (0, 1]")
        if self.x + self.width > 1.0001 or self.y + self.height > 1.0001:
            raise PaperValidationError("Bounding box extends outside page bounds")


@dataclass(frozen=True, slots=True)
class CapturedPage:
    page_number: int
    asset: AssetReference
    content_type: str
    byte_size: int
    sha256: str
    width: int
    height: int
    origin: CaptureOrigin
    captured_at: datetime
    device: str

    def __post_init__(self) -> None:
        if not 1 <= self.page_number <= MAX_PAGES_PER_PAPER:
            raise PaperValidationError(f"page_number must be between 1 and {MAX_PAGES_PER_PAPER}")
        if self.content_type not in ALLOWED_IMAGE_MEDIA_TYPES:
            raise PaperValidationError(f"Unsupported page content_type '{self.content_type}'")
        if not 1 <= self.byte_size <= MAX_PAGE_IMAGE_BYTES:
            raise PaperValidationError(
                f"Page image size must be between 1 and {MAX_PAGE_IMAGE_BYTES} bytes"
            )
        if not _SHA256_RE.match(self.sha256):
            raise PaperValidationError("Page sha256 must be a 64-character lowercase hex digest")
        if self.width < 1 or self.height < 1:
            raise PaperValidationError("Page image dimensions must be positive")
        _require_aware(self.captured_at, "captured_at")
        if not self.device.strip() or len(self.device) > MAX_DEVICE_CHARS:
            raise PaperValidationError("device must be non-empty and bounded")


@dataclass(frozen=True, slots=True)
class RecognizedFigure:
    figure_id: str
    page_number: int
    asset: AssetReference | None
    bbox: NormalizedBoundingBox | None
    description: str
    status: FigureStatus
    confidence: float

    def __post_init__(self) -> None:
        if not self.figure_id.strip():
            raise PaperValidationError("figure_id must be non-empty")
        if not 1 <= self.page_number <= MAX_PAGES_PER_PAPER:
            raise PaperValidationError("figure page_number out of range")
        if not self.description.strip():
            raise PaperValidationError("figure description must be non-empty")
        _require_unit_interval(self.confidence, "figure confidence")
        if self.status is FigureStatus.CORRUPTED and self.asset is not None:
            raise PaperValidationError("A corrupted figure must not reference a stored asset")


@dataclass(frozen=True, slots=True)
class QuestionCandidate:
    candidate_id: CandidateId
    question_number: str
    page_number: int
    printed_text: str
    formula_latex: str
    student_handwriting_latex: str
    teacher_mark: TeacherMark
    figures: tuple[RecognizedFigure, ...]
    figure_asset_keys: tuple[AssetReference, ...]
    confidence: float
    formula_confidence: float
    handwriting_confidence: float
    review_state: CandidateReviewState
    review_reasons: tuple[str, ...]
    original_formula_latex: str
    original_student_handwriting_latex: str

    def __post_init__(self) -> None:
        if not self.candidate_id.strip():
            raise PaperValidationError("candidate_id must be non-empty")
        if not self.question_number.strip() or len(self.question_number) > 32:
            raise PaperValidationError("question_number must be non-empty and <= 32 characters")
        if not 1 <= self.page_number <= MAX_PAGES_PER_PAPER:
            raise PaperValidationError("candidate page_number out of range")
        if not self.printed_text.strip() and not self.formula_latex.strip():
            raise PaperValidationError("Candidate requires non-empty printed_text or formula_latex")
        for text, label in (
            (self.printed_text, "printed_text"),
            (self.formula_latex, "formula_latex"),
            (self.student_handwriting_latex, "student_handwriting_latex"),
        ):
            if len(text) > MAX_TEXT_CHARS:
                raise PaperValidationError(f"{label} exceeds {MAX_TEXT_CHARS} characters")
        _require_unit_interval(self.confidence, "confidence")
        _require_unit_interval(self.formula_confidence, "formula_confidence")
        _require_unit_interval(self.handwriting_confidence, "handwriting_confidence")

    @property
    def is_edited(self) -> bool:
        return (
            self.formula_latex != self.original_formula_latex
            or self.student_handwriting_latex != self.original_student_handwriting_latex
        )


@dataclass(frozen=True, slots=True)
class RecognitionRun:
    available: bool
    degraded: bool
    trace_id: TraceId
    provider: str
    model: str
    prompt_version: str
    confidence_threshold: float
    recognized_at: datetime
    failure_kind: ModelFailureKind | None = None
    warnings: tuple[str, ...] = ()

    def __post_init__(self) -> None:
        if not str(self.trace_id).strip():
            raise PaperValidationError("trace_id must be non-empty")
        _require_unit_interval(self.confidence_threshold, "confidence_threshold")
        _require_aware(self.recognized_at, "recognized_at")


@dataclass(frozen=True, slots=True)
class PaperCapture:
    paper_id: PaperId
    owner_id: LearnerId
    source: PaperSource
    marking_status: PaperMarkingStatus
    device: str
    captured_at: datetime
    status: PaperStatus
    pages: tuple[CapturedPage, ...]
    candidates: tuple[QuestionCandidate, ...]
    recognition: RecognitionRun | None
    confirmed_at: datetime | None
    updated_at: datetime
    version: int = 1
    owner_enrollment_id: str | None = None

    def __post_init__(self) -> None:
        if not self.paper_id.strip():
            raise PaperValidationError("paper_id must be non-empty")
        if not self.owner_id.strip():
            raise PaperValidationError("owner_id must be non-empty")
        if not self.device.strip() or len(self.device) > MAX_DEVICE_CHARS:
            raise PaperValidationError("device must be non-empty and bounded")
        if not 1 <= self.version <= 2_147_483_647:
            raise PaperValidationError("version must be a positive 32-bit integer")
        if self.owner_enrollment_id is not None and not self.owner_enrollment_id.strip():
            raise PaperValidationError("owner_enrollment_id must be non-empty when set")
        _require_aware(self.captured_at, "captured_at")
        _require_aware(self.updated_at, "updated_at")
        if self.status is PaperStatus.CONFIRMED and self.confirmed_at is None:
            raise PaperValidationError("Confirmed paper must record confirmed_at")
        if self.status is not PaperStatus.CONFIRMED and self.confirmed_at is not None:
            raise PaperValidationError("Unconfirmed paper must not have confirmed_at")

    @property
    def is_ready_for_diagnosis(self) -> bool:
        return self.status is PaperStatus.CONFIRMED

    def active_assets(self) -> tuple[AssetReference, ...]:
        assets: list[AssetReference] = [page.asset for page in self.pages]
        for candidate in self.candidates:
            assets.extend(candidate.figure_asset_keys)
        return tuple(assets)

    def owns_asset(self, ref: AssetReference) -> bool:
        return ref in self.active_assets()


@dataclass(frozen=True, slots=True)
class PendingObjectPurge:
    asset: AssetReference
    enqueued_at: datetime
    next_attempt_at: datetime
    attempts: int = 0
    last_error: str | None = None

    def __post_init__(self) -> None:
        _require_aware(self.enqueued_at, "enqueued_at")
        _require_aware(self.next_attempt_at, "next_attempt_at")
        if self.attempts < 0:
            raise PaperValidationError("attempts must be non-negative")


def next_purge_retry_at(
    *,
    now: datetime,
    attempts: int,
    base_seconds: int = 30,
    max_seconds: int = 3600,
) -> datetime:
    _require_aware(now, "now")
    exponent = max(0, min(attempts - 1, 20))
    delay_seconds = min(max_seconds, base_seconds * (2**exponent))
    return now + timedelta(seconds=delay_seconds)


class PaperCaptureStore(Protocol):
    def save(self, paper: PaperCapture) -> None: ...

    def get(self, paper_id: PaperId) -> PaperCapture | None: ...

    def list_by_owner(self, owner_id: LearnerId, *, limit: int) -> list[PaperCapture]: ...


class PaperLifecycleStore(Protocol):
    def list_all_by_owner(
        self, owner_id: LearnerId, *, owner_enrollment_id: str | None = None
    ) -> list[PaperCapture]: ...

    def delete_paper(
        self,
        owner_id: LearnerId,
        paper_id: PaperId,
        *,
        now: datetime,
        owner_enrollment_id: str | None = None,
    ) -> bool: ...

    def delete_by_owner(
        self,
        owner_id: LearnerId,
        *,
        now: datetime,
        owner_enrollment_id: str | None = None,
    ) -> int: ...

    def expire_papers(self, older_than: datetime, *, now: datetime) -> int: ...


class ObjectPurgeQueue(Protocol):
    def enqueue_purges(self, refs: Sequence[AssetReference], *, now: datetime) -> None: ...

    def claim_due_purges(
        self, *, now: datetime, lease_until: datetime, limit: int
    ) -> list[PendingObjectPurge]: ...

    def complete_purge(self, ref: AssetReference) -> None: ...

    def record_purge_failure(
        self,
        ref: AssetReference,
        *,
        attempts: int,
        next_attempt_at: datetime,
        last_error: str,
    ) -> None: ...

    def count_pending_purges(self) -> int: ...


class PrivateObjectWriter(Protocol):
    def put_object(self, ref: AssetReference, body: bytes, content_type: str) -> None: ...


class PrivateObjectReader(Protocol):
    def get_object(self, ref: AssetReference) -> tuple[bytes, str] | None: ...


class PrivateObjectDeleter(Protocol):
    def delete_object(self, ref: AssetReference) -> None: ...


class FigureCropper(Protocol):
    def crop(
        self, image_bytes: bytes, content_type: str, bbox: NormalizedBoundingBox
    ) -> tuple[bytes, str] | None: ...
