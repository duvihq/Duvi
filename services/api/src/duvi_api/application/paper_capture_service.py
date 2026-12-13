import hashlib
import uuid
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from typing import Protocol

from duvi_api.domain.diagnosis import TeacherMark
from duvi_api.domain.models import AssetKey, LearnerId
from duvi_api.domain.paper_capture import (
    DEFAULT_CONFIDENCE_THRESHOLD,
    MAX_PAGE_IMAGE_BYTES,
    CandidateId,
    CapturedPage,
    CaptureOrigin,
    FigureCropper,
    FigureStatus,
    PaperCapture,
    PaperCaptureStore,
    PaperConflictError,
    PaperId,
    PaperMarkingStatus,
    PaperNotFoundError,
    PaperSource,
    PaperStatus,
    PaperValidationError,
    PrivateObjectReader,
    PrivateObjectWriter,
    QuestionCandidate,
    RecognitionRun,
    RecognizedFigure,
)
from duvi_api.domain.paper_recognition_schema import (
    PaperRecognitionPage,
    PaperRecognitionRequest,
    PaperRecognizer,
    RawRecognizedCandidate,
    build_candidate,
)
from duvi_api.domain.paper_state import (
    add_manual_candidate,
    apply_recognition,
    attach_page,
    confirm_paper,
    create_paper,
    edit_candidate,
    remove_candidate,
    update_paper_metadata,
    validate_pages_for_recognition,
)
from duvi_api.domain.persistence import AssetReference
from duvi_api.domain.ports import AssetUrlSigner

_MEDIA_EXTENSIONS: dict[str, str] = {
    "image/png": "png",
    "image/jpeg": "jpg",
    "image/webp": "webp",
}


def _utc_now() -> datetime:
    return datetime.now(UTC)


def _new_hex_id() -> str:
    return uuid.uuid4().hex[:16]


def _owner_scope_hash(owner_id: LearnerId) -> str:
    return hashlib.sha256(str(owner_id).encode("utf-8")).hexdigest()[:16]


@dataclass(frozen=True, slots=True)
class ImageDimensions:
    width: int
    height: int


class ImageInspector(Protocol):
    def inspect(self, body: bytes, content_type: str) -> ImageDimensions: ...


@dataclass(frozen=True, slots=True)
class SignedPaperAsset:
    asset: AssetReference
    read_url: str
    expires_in_seconds: int


class PaperCaptureService:
    """Use cases for multi-page paper capture, recognition, editing, and confirmation."""

    def __init__(
        self,
        *,
        store: PaperCaptureStore,
        object_writer: PrivateObjectWriter,
        object_reader: PrivateObjectReader,
        url_signer: AssetUrlSigner,
        recognizer: PaperRecognizer,
        figure_cropper: FigureCropper,
        image_inspector: ImageInspector,
        confidence_threshold: float = DEFAULT_CONFIDENCE_THRESHOLD,
        media_url_ttl: timedelta = timedelta(seconds=900),
        clock: Callable[[], datetime] = _utc_now,
        id_factory: Callable[[], str] = _new_hex_id,
    ) -> None:
        self._store = store
        self._object_writer = object_writer
        self._object_reader = object_reader
        self._url_signer = url_signer
        self._recognizer = recognizer
        self._figure_cropper = figure_cropper
        self._image_inspector = image_inspector
        self._confidence_threshold = confidence_threshold
        self._media_url_ttl = media_url_ttl
        self._clock = clock
        self._id_factory = id_factory

    def create_paper(
        self,
        *,
        owner_id: LearnerId,
        source: PaperSource,
        marking_status: PaperMarkingStatus,
        device: str,
        captured_at: datetime,
    ) -> PaperCapture:
        paper = create_paper(
            paper_id=PaperId(f"ppr_{self._id_factory()}"),
            owner_id=owner_id,
            source=source,
            marking_status=marking_status,
            device=device,
            captured_at=captured_at,
            now=self._clock(),
        )
        self._store.save(paper)
        return paper

    def get_paper(self, *, owner_id: LearnerId, paper_id: PaperId) -> PaperCapture:
        return self._load_owned_paper(owner_id, paper_id)

    def list_papers(self, *, owner_id: LearnerId, limit: int = 20) -> list[PaperCapture]:
        return self._store.list_by_owner(owner_id, limit=limit)

    def update_metadata(
        self,
        *,
        owner_id: LearnerId,
        paper_id: PaperId,
        source: PaperSource | None = None,
        marking_status: PaperMarkingStatus | None = None,
    ) -> PaperCapture:
        paper = self._load_owned_paper(owner_id, paper_id)
        updated = update_paper_metadata(
            paper,
            source=source,
            marking_status=marking_status,
            now=self._clock(),
        )
        self._store.save(updated)
        return updated

    def upload_page(
        self,
        *,
        owner_id: LearnerId,
        paper_id: PaperId,
        page_number: int,
        origin: CaptureOrigin,
        content_type: str,
        body: bytes,
        device: str | None = None,
        captured_at: datetime | None = None,
    ) -> PaperCapture:
        paper = self._load_owned_paper(owner_id, paper_id)
        if paper.status is PaperStatus.CONFIRMED:
            raise PaperConflictError(
                "Cannot upload pages after paper confirmation",
                code="paper_already_confirmed",
            )
        if not body or len(body) > MAX_PAGE_IMAGE_BYTES:
            raise PaperValidationError(
                f"Page image must be between 1 and {MAX_PAGE_IMAGE_BYTES} bytes"
            )
        ext = _MEDIA_EXTENSIONS.get(content_type)
        if ext is None:
            raise PaperValidationError(f"Unsupported page content_type '{content_type}'")

        dimensions = self._image_inspector.inspect(body, content_type)
        existing = next((p for p in paper.pages if p.page_number == page_number), None)
        version = existing.asset.version + 1 if existing is not None else 1
        asset_key = AssetKey(
            f"papers/{_owner_scope_hash(owner_id)}/{paper.paper_id}/pages/"
            f"page-{page_number:02d}.{ext}"
        )
        ref = AssetReference(asset_key=asset_key, version=version)
        page = CapturedPage(
            page_number=page_number,
            asset=ref,
            content_type=content_type,
            byte_size=len(body),
            sha256=hashlib.sha256(body).hexdigest(),
            width=dimensions.width,
            height=dimensions.height,
            origin=origin,
            captured_at=captured_at or paper.captured_at,
            device=device or paper.device,
        )
        self._object_writer.put_object(ref, body, content_type)
        updated = attach_page(paper, page, now=self._clock())
        self._store.save(updated)
        return updated

    def recognize_paper(self, *, owner_id: LearnerId, paper_id: PaperId) -> PaperCapture:
        paper = self._load_owned_paper(owner_id, paper_id)
        ordered_pages = validate_pages_for_recognition(paper)

        page_payloads: dict[int, tuple[bytes, str]] = {}
        recognition_pages: list[PaperRecognitionPage] = []
        for page in ordered_pages:
            stored = self._object_reader.get_object(page.asset)
            if stored is None:
                raise PaperConflictError(
                    f"Stored image for page {page.page_number} is unavailable; re-upload the page",
                    code="page_asset_missing",
                )
            image_bytes, stored_content_type = stored
            page_payloads[page.page_number] = (image_bytes, stored_content_type)
            recognition_pages.append(
                PaperRecognitionPage(
                    page_number=page.page_number,
                    media_type=stored_content_type,
                    image_bytes=image_bytes,
                )
            )

        outcome = self._recognizer.recognize(
            PaperRecognitionRequest(
                source=paper.source,
                marking_status=paper.marking_status,
                pages=tuple(recognition_pages),
            )
        )
        now = self._clock()
        run = RecognitionRun(
            available=outcome.available,
            degraded=outcome.degraded,
            trace_id=outcome.trace_id,
            provider=outcome.provider,
            model=outcome.model,
            prompt_version=outcome.prompt_version,
            confidence_threshold=self._confidence_threshold,
            recognized_at=now,
            failure_kind=outcome.failure_kind,
            warnings=outcome.warnings,
        )
        candidates = (
            self._materialize_candidates(
                owner_id=owner_id,
                paper_id=paper.paper_id,
                raw_candidates=outcome.candidates,
                page_payloads=page_payloads,
            )
            if outcome.available
            else ()
        )
        updated = apply_recognition(paper, candidates=candidates, run=run, now=now)
        self._store.save(updated)
        return updated

    def edit_candidate(
        self,
        *,
        owner_id: LearnerId,
        paper_id: PaperId,
        candidate_id: CandidateId,
        printed_text: str | None = None,
        formula_latex: str | None = None,
        student_handwriting_latex: str | None = None,
        teacher_mark: TeacherMark | None = None,
    ) -> PaperCapture:
        paper = self._load_owned_paper(owner_id, paper_id)
        updated = edit_candidate(
            paper,
            candidate_id,
            printed_text=printed_text,
            formula_latex=formula_latex,
            student_handwriting_latex=student_handwriting_latex,
            teacher_mark=teacher_mark,
            now=self._clock(),
        )
        self._store.save(updated)
        return updated

    def add_candidate(
        self,
        *,
        owner_id: LearnerId,
        paper_id: PaperId,
        question_number: str,
        page_number: int,
        printed_text: str,
        formula_latex: str,
        student_handwriting_latex: str,
        teacher_mark: TeacherMark,
    ) -> PaperCapture:
        paper = self._load_owned_paper(owner_id, paper_id)
        updated = add_manual_candidate(
            paper,
            candidate_id=CandidateId(f"cnd_{self._id_factory()}"),
            question_number=question_number,
            page_number=page_number,
            printed_text=printed_text,
            formula_latex=formula_latex,
            student_handwriting_latex=student_handwriting_latex,
            teacher_mark=teacher_mark,
            now=self._clock(),
        )
        self._store.save(updated)
        return updated

    def remove_candidate(
        self,
        *,
        owner_id: LearnerId,
        paper_id: PaperId,
        candidate_id: CandidateId,
    ) -> PaperCapture:
        paper = self._load_owned_paper(owner_id, paper_id)
        updated = remove_candidate(paper, candidate_id, now=self._clock())
        self._store.save(updated)
        return updated

    def confirm_paper(
        self,
        *,
        owner_id: LearnerId,
        paper_id: PaperId,
        reviewed_candidate_ids: frozenset[CandidateId] = frozenset(),
        source: PaperSource | None = None,
    ) -> PaperCapture:
        paper = self._load_owned_paper(owner_id, paper_id)
        updated = confirm_paper(
            paper,
            reviewed_candidate_ids=reviewed_candidate_ids,
            source=source,
            now=self._clock(),
        )
        self._store.save(updated)
        return updated

    def sign_asset(
        self,
        *,
        owner_id: LearnerId,
        paper_id: PaperId,
        ref: AssetReference,
    ) -> SignedPaperAsset:
        paper = self._load_owned_paper(owner_id, paper_id)
        if not paper.owns_asset(ref):
            raise PaperNotFoundError("Requested asset does not belong to this paper")
        url = self._url_signer.sign_read_url(ref.asset_key, ref.version, self._media_url_ttl)
        return SignedPaperAsset(
            asset=ref,
            read_url=url,
            expires_in_seconds=int(self._media_url_ttl.total_seconds()),
        )

    def _load_owned_paper(self, owner_id: LearnerId, paper_id: PaperId) -> PaperCapture:
        paper = self._store.get(paper_id)
        if paper is None or paper.owner_id != owner_id:
            raise PaperNotFoundError(f"Paper '{paper_id}' not found")
        return paper

    def _materialize_candidates(
        self,
        *,
        owner_id: LearnerId,
        paper_id: PaperId,
        raw_candidates: tuple[RawRecognizedCandidate, ...],
        page_payloads: dict[int, tuple[bytes, str]],
    ) -> tuple[QuestionCandidate, ...]:
        owner_hash = _owner_scope_hash(owner_id)
        materialized: list[QuestionCandidate] = []
        for raw in raw_candidates:
            candidate_id = CandidateId(f"cnd_{self._id_factory()}")
            figures: list[RecognizedFigure] = []
            for idx, raw_fig in enumerate(raw.figures, start=1):
                fig_id = f"fig_{self._id_factory()}"
                if raw_fig.status is FigureStatus.CORRUPTED or raw_fig.bbox is None:
                    figures.append(
                        RecognizedFigure(
                            figure_id=fig_id,
                            page_number=raw_fig.page_number,
                            asset=None,
                            bbox=raw_fig.bbox,
                            description=raw_fig.description,
                            status=FigureStatus.CORRUPTED,
                            confidence=raw_fig.confidence,
                        )
                    )
                    continue

                page_bytes, page_media_type = page_payloads[raw_fig.page_number]
                cropped = self._figure_cropper.crop(page_bytes, page_media_type, raw_fig.bbox)
                if cropped is None:
                    figures.append(
                        RecognizedFigure(
                            figure_id=fig_id,
                            page_number=raw_fig.page_number,
                            asset=None,
                            bbox=raw_fig.bbox,
                            description=raw_fig.description,
                            status=FigureStatus.MISSING_CROP,
                            confidence=raw_fig.confidence,
                        )
                    )
                    continue

                cropped_bytes, cropped_media_type = cropped
                crop_ext = _MEDIA_EXTENSIONS.get(cropped_media_type, "png")
                fig_ref = AssetReference(
                    asset_key=AssetKey(
                        f"papers/{owner_hash}/{paper_id}/figures/"
                        f"{candidate_id}-fig-{idx:02d}.{crop_ext}"
                    ),
                    version=1,
                )
                self._object_writer.put_object(fig_ref, cropped_bytes, cropped_media_type)
                figures.append(
                    RecognizedFigure(
                        figure_id=fig_id,
                        page_number=raw_fig.page_number,
                        asset=fig_ref,
                        bbox=raw_fig.bbox,
                        description=raw_fig.description,
                        status=FigureStatus.OK,
                        confidence=raw_fig.confidence,
                    )
                )

            materialized.append(
                build_candidate(
                    candidate_id=candidate_id,
                    raw=raw,
                    figures=tuple(figures),
                    threshold=self._confidence_threshold,
                )
            )
        return tuple(materialized)
