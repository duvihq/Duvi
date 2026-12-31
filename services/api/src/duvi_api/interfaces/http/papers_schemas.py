from datetime import datetime
from typing import Annotated, Literal

from pydantic import AwareDatetime, BaseModel, ConfigDict, Field

from duvi_api.application.paper_capture_service import SignedPaperAsset
from duvi_api.domain.paper_capture import (
    CapturedPage,
    NormalizedBoundingBox,
    PaperCapture,
    QuestionCandidate,
    RecognitionRun,
    RecognizedFigure,
)
from duvi_api.domain.persistence import AssetReference


class StrictPaperRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class CreatePaperRequest(StrictPaperRequest):
    source: Literal["exam", "homework", "practice"]
    marking_status: Literal["marked", "unmarked", "partial"] = "marked"
    device: Annotated[str, Field(min_length=1, max_length=128)]
    captured_at: AwareDatetime


class UpdatePaperMetadataRequest(StrictPaperRequest):
    source: Literal["exam", "homework", "practice"] | None = None
    marking_status: Literal["marked", "unmarked", "partial"] | None = None


class EditCandidateRequest(StrictPaperRequest):
    printed_text: Annotated[str | None, Field(default=None, max_length=4000)] = None
    formula_latex: Annotated[str | None, Field(default=None, max_length=4000)] = None
    student_handwriting_latex: Annotated[str | None, Field(default=None, max_length=4000)] = None
    teacher_mark: Literal["correct", "incorrect", "unmarked"] | None = None


class AddCandidateRequest(StrictPaperRequest):
    question_number: Annotated[str, Field(min_length=1, max_length=32)]
    page_number: Annotated[int, Field(ge=1, le=6)]
    printed_text: Annotated[str, Field(default="", max_length=4000)] = ""
    formula_latex: Annotated[str, Field(default="", max_length=4000)] = ""
    student_handwriting_latex: Annotated[str, Field(default="", max_length=4000)] = ""
    teacher_mark: Literal["correct", "incorrect", "unmarked"] = "unmarked"


class ConfirmPaperRequest(StrictPaperRequest):
    reviewed_candidate_ids: Annotated[
        list[Annotated[str, Field(min_length=1, max_length=64)]],
        Field(default_factory=list, max_length=40),
    ]
    source: Literal["exam", "homework", "practice"] | None = None


class LogicalAssetDto(BaseModel):
    asset_key: str
    version: int

    @classmethod
    def from_domain(cls, ref: AssetReference) -> "LogicalAssetDto":
        return cls(asset_key=str(ref.asset_key), version=ref.version)


class BoundingBoxDto(BaseModel):
    x: float
    y: float
    width: float
    height: float

    @classmethod
    def from_domain(cls, bbox: NormalizedBoundingBox) -> "BoundingBoxDto":
        return cls(x=bbox.x, y=bbox.y, width=bbox.width, height=bbox.height)


class CapturedPageDto(BaseModel):
    page_number: int
    asset: LogicalAssetDto
    content_type: str
    byte_size: int
    sha256: str
    width: int
    height: int
    origin: str
    captured_at: datetime
    device: str

    @classmethod
    def from_domain(cls, page: CapturedPage) -> "CapturedPageDto":
        return cls(
            page_number=page.page_number,
            asset=LogicalAssetDto.from_domain(page.asset),
            content_type=page.content_type,
            byte_size=page.byte_size,
            sha256=page.sha256,
            width=page.width,
            height=page.height,
            origin=page.origin.value,
            captured_at=page.captured_at,
            device=page.device,
        )


class RecognizedFigureDto(BaseModel):
    figure_id: str
    page_number: int
    asset: LogicalAssetDto | None
    bbox: BoundingBoxDto | None
    description: str
    status: str
    confidence: float

    @classmethod
    def from_domain(cls, figure: RecognizedFigure) -> "RecognizedFigureDto":
        return cls(
            figure_id=figure.figure_id,
            page_number=figure.page_number,
            asset=LogicalAssetDto.from_domain(figure.asset) if figure.asset is not None else None,
            bbox=BoundingBoxDto.from_domain(figure.bbox) if figure.bbox is not None else None,
            description=figure.description,
            status=figure.status.value,
            confidence=figure.confidence,
        )


class QuestionCandidateDto(BaseModel):
    candidate_id: str
    question_number: str
    page_number: int
    printed_text: str
    formula_latex: str
    student_handwriting_latex: str
    teacher_mark: str
    figures: list[RecognizedFigureDto]
    figure_asset_keys: list[LogicalAssetDto]
    confidence: float
    formula_confidence: float
    handwriting_confidence: float
    review_state: str
    review_reasons: list[str]
    original_formula_latex: str
    original_student_handwriting_latex: str
    is_edited: bool

    @classmethod
    def from_domain(cls, candidate: QuestionCandidate) -> "QuestionCandidateDto":
        return cls(
            candidate_id=str(candidate.candidate_id),
            question_number=candidate.question_number,
            page_number=candidate.page_number,
            printed_text=candidate.printed_text,
            formula_latex=candidate.formula_latex,
            student_handwriting_latex=candidate.student_handwriting_latex,
            teacher_mark=candidate.teacher_mark.value,
            figures=[RecognizedFigureDto.from_domain(fig) for fig in candidate.figures],
            figure_asset_keys=[
                LogicalAssetDto.from_domain(ref) for ref in candidate.figure_asset_keys
            ],
            confidence=candidate.confidence,
            formula_confidence=candidate.formula_confidence,
            handwriting_confidence=candidate.handwriting_confidence,
            review_state=candidate.review_state.value,
            review_reasons=list(candidate.review_reasons),
            original_formula_latex=candidate.original_formula_latex,
            original_student_handwriting_latex=candidate.original_student_handwriting_latex,
            is_edited=candidate.is_edited,
        )


class RecognitionRunDto(BaseModel):
    available: bool
    degraded: bool
    trace_id: str
    provider: str
    model: str
    prompt_version: str
    confidence_threshold: float
    recognized_at: datetime
    failure_kind: str | None
    warnings: list[str]

    @classmethod
    def from_domain(cls, run: RecognitionRun) -> "RecognitionRunDto":
        return cls(
            available=run.available,
            degraded=run.degraded,
            trace_id=str(run.trace_id),
            provider=run.provider,
            model=run.model,
            prompt_version=run.prompt_version,
            confidence_threshold=run.confidence_threshold,
            recognized_at=run.recognized_at,
            failure_kind=run.failure_kind.value if run.failure_kind is not None else None,
            warnings=list(run.warnings),
        )


class PaperDto(BaseModel):
    paper_id: str
    version: int
    source: str
    marking_status: str
    device: str
    captured_at: datetime
    status: str
    is_ready_for_diagnosis: bool
    pages: list[CapturedPageDto]
    candidates: list[QuestionCandidateDto]
    recognition: RecognitionRunDto | None
    confirmed_at: datetime | None
    updated_at: datetime

    @classmethod
    def from_domain(cls, paper: PaperCapture) -> "PaperDto":
        return cls(
            paper_id=str(paper.paper_id),
            version=paper.version,
            source=paper.source.value,
            marking_status=paper.marking_status.value,
            device=paper.device,
            captured_at=paper.captured_at,
            status=paper.status.value,
            is_ready_for_diagnosis=paper.is_ready_for_diagnosis,
            pages=[CapturedPageDto.from_domain(page) for page in paper.pages],
            candidates=[QuestionCandidateDto.from_domain(c) for c in paper.candidates],
            recognition=(
                RecognitionRunDto.from_domain(paper.recognition)
                if paper.recognition is not None
                else None
            ),
            confirmed_at=paper.confirmed_at,
            updated_at=paper.updated_at,
        )


class PaperListDto(BaseModel):
    papers: list[PaperDto]


class SignedAssetDto(BaseModel):
    asset_key: str
    version: int
    read_url: str
    expires_in_seconds: int

    @classmethod
    def from_domain(cls, signed: SignedPaperAsset) -> "SignedAssetDto":
        return cls(
            asset_key=str(signed.asset.asset_key),
            version=signed.asset.version,
            read_url=signed.read_url,
            expires_in_seconds=signed.expires_in_seconds,
        )
