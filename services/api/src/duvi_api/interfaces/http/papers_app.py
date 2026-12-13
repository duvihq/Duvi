from collections.abc import Callable
from contextlib import aclosing
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, HTTPException, Path, Query, Request
from pydantic import AwareDatetime
from starlette.concurrency import run_in_threadpool
from starlette.requests import ClientDisconnect

from duvi_api.application.paper_capture_service import PaperCaptureService
from duvi_api.domain.diagnosis import TeacherMark
from duvi_api.domain.model_adapter import ALLOWED_IMAGE_MEDIA_TYPES
from duvi_api.domain.models import AssetKey
from duvi_api.domain.paper_capture import (
    MAX_PAGE_IMAGE_BYTES,
    MAX_PAGES_PER_PAPER,
    CandidateId,
    CaptureOrigin,
    PaperConflictError,
    PaperId,
    PaperMarkingStatus,
    PaperNotFoundError,
    PaperSource,
    PaperStorageUnavailableError,
    PaperValidationError,
)
from duvi_api.domain.persistence import AssetReference
from duvi_api.interfaces.http.identity_app import PaperOwner
from duvi_api.interfaces.http.papers_schemas import (
    AddCandidateRequest,
    ConfirmPaperRequest,
    CreatePaperRequest,
    EditCandidateRequest,
    PaperDto,
    PaperListDto,
    SignedAssetDto,
    UpdatePaperMetadataRequest,
)

_PAGE_UPLOAD_OPENAPI: dict[str, object] = {
    "requestBody": {
        "required": True,
        "content": {
            "image/png": {"schema": {"type": "string", "format": "binary"}},
            "image/jpeg": {"schema": {"type": "string", "format": "binary"}},
            "image/webp": {"schema": {"type": "string", "format": "binary"}},
        },
    }
}


def _perform[T](operation: Callable[[], T]) -> T:
    try:
        return operation()
    except PaperStorageUnavailableError as exc:
        raise HTTPException(
            status_code=503,
            detail={"code": "paper_storage_unavailable", "message": str(exc)},
        ) from exc
    except PaperNotFoundError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc
    except PaperConflictError as exc:
        detail: dict[str, object] = {"code": exc.code, "message": str(exc)}
        if exc.unreviewed_candidate_ids:
            detail["unreviewed_candidate_ids"] = [str(cid) for cid in exc.unreviewed_candidate_ids]
        raise HTTPException(status_code=409, detail=detail) from exc
    except (PaperValidationError, ValueError) as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc


def _parse_content_type(raw_header: str | None) -> str:
    if not raw_header:
        return ""
    return raw_header.split(";", 1)[0].strip().lower()


def _validate_declared_content_length(request: Request, *, max_bytes: int) -> None:
    raw_headers = request.headers.getlist("content-length")
    if not raw_headers:
        return
    parsed_lengths: set[int] = set()
    for raw in raw_headers:
        cleaned = raw.strip()
        if not cleaned or not cleaned.isascii() or not cleaned.isdigit():
            raise HTTPException(status_code=400, detail="Invalid Content-Length header")
        parsed_lengths.add(int(cleaned))
    if len(parsed_lengths) != 1:
        raise HTTPException(status_code=400, detail="Conflicting Content-Length headers")
    declared_length = next(iter(parsed_lengths))
    if declared_length > max_bytes:
        raise HTTPException(
            status_code=413,
            detail=f"Page image exceeds maximum size of {max_bytes} bytes",
        )
    if declared_length == 0 and "transfer-encoding" not in request.headers:
        raise HTTPException(status_code=422, detail="Page image body must be non-empty")


async def _read_bounded_upload(request: Request, *, max_bytes: int) -> bytes:
    _validate_declared_content_length(request, max_bytes=max_bytes)
    chunks: list[bytes] = []
    total_bytes = 0
    try:
        async with aclosing(request.stream()) as stream:
            async for chunk in stream:
                if not chunk:
                    continue
                if total_bytes + len(chunk) > max_bytes:
                    chunks.clear()
                    raise HTTPException(
                        status_code=413,
                        detail=f"Page image exceeds maximum size of {max_bytes} bytes",
                    )
                chunks.append(chunk)
                total_bytes += len(chunk)
    except ClientDisconnect as exc:
        chunks.clear()
        raise HTTPException(status_code=400, detail="Upload stream disconnected") from exc
    if total_bytes == 0:
        raise HTTPException(status_code=422, detail="Page image body must be non-empty")
    if len(chunks) == 1:
        return chunks[0]
    return b"".join(chunks)


def build_papers_router(
    service: PaperCaptureService,
    paper_owner: Callable[..., PaperOwner],
    *,
    storage_configured: bool = True,
) -> APIRouter:
    def require_owner(owner: Annotated[PaperOwner, Depends(paper_owner)]) -> PaperOwner:
        if not storage_configured:
            raise HTTPException(
                status_code=503,
                detail={
                    "code": "paper_storage_unavailable",
                    "message": "Private paper object storage is not configured",
                },
            )
        return owner

    router = APIRouter(
        prefix="/v1/papers",
        tags=["papers"],
        responses={
            401: {"description": "Student authentication required"},
            403: {"description": "Student role and current consent required"},
            404: {"description": "Paper, candidate, asset, or student profile unavailable"},
            503: {"description": "Durable paper storage is not configured"},
        },
    )

    @router.post("", response_model=PaperDto, status_code=201)
    def create_paper_capture(
        payload: CreatePaperRequest,
        owner: Annotated[PaperOwner, Depends(require_owner)],
    ) -> PaperDto:
        paper = _perform(
            lambda: service.create_paper(
                owner_id=owner.learner_id,
                source=PaperSource(payload.source),
                marking_status=PaperMarkingStatus(payload.marking_status),
                device=payload.device,
                captured_at=payload.captured_at,
                owner_enrollment_id=owner.enrollment_id,
            )
        )
        return PaperDto.from_domain(paper)

    @router.get("", response_model=PaperListDto)
    def list_paper_captures(
        owner: Annotated[PaperOwner, Depends(require_owner)],
        limit: Annotated[int, Query(ge=1, le=100)] = 20,
    ) -> PaperListDto:
        papers = _perform(
            lambda: service.list_papers(
                owner_id=owner.learner_id,
                limit=limit,
                owner_enrollment_id=owner.enrollment_id,
            )
        )
        return PaperListDto(papers=[PaperDto.from_domain(paper) for paper in papers])

    @router.get("/{paper_id}", response_model=PaperDto)
    def get_paper_capture(
        paper_id: Annotated[str, Path(min_length=1, max_length=64)],
        owner: Annotated[PaperOwner, Depends(require_owner)],
    ) -> PaperDto:
        paper = _perform(
            lambda: service.get_paper(
                owner_id=owner.learner_id,
                paper_id=PaperId(paper_id),
                owner_enrollment_id=owner.enrollment_id,
            )
        )
        return PaperDto.from_domain(paper)

    @router.delete("/{paper_id}", status_code=204)
    def delete_paper_capture(
        paper_id: Annotated[str, Path(min_length=1, max_length=64)],
        owner: Annotated[PaperOwner, Depends(require_owner)],
    ) -> None:
        _perform(
            lambda: service.delete_paper(
                owner_id=owner.learner_id,
                paper_id=PaperId(paper_id),
                owner_enrollment_id=owner.enrollment_id,
            )
        )

    @router.patch("/{paper_id}", response_model=PaperDto)
    def update_paper_capture_metadata(
        paper_id: Annotated[str, Path(min_length=1, max_length=64)],
        payload: UpdatePaperMetadataRequest,
        owner: Annotated[PaperOwner, Depends(require_owner)],
    ) -> PaperDto:
        paper = _perform(
            lambda: service.update_metadata(
                owner_id=owner.learner_id,
                paper_id=PaperId(paper_id),
                source=PaperSource(payload.source) if payload.source is not None else None,
                marking_status=(
                    PaperMarkingStatus(payload.marking_status)
                    if payload.marking_status is not None
                    else None
                ),
                owner_enrollment_id=owner.enrollment_id,
            )
        )
        return PaperDto.from_domain(paper)

    @router.put(
        "/{paper_id}/pages/{page_number}",
        response_model=PaperDto,
        openapi_extra=_PAGE_UPLOAD_OPENAPI,
    )
    async def upload_paper_page(
        request: Request,
        paper_id: Annotated[str, Path(min_length=1, max_length=64)],
        page_number: Annotated[int, Path(ge=1, le=MAX_PAGES_PER_PAPER)],
        owner: Annotated[PaperOwner, Depends(require_owner)],
        origin: Literal["camera", "gallery"] = "camera",
        device: Annotated[str | None, Query(min_length=1, max_length=128)] = None,
        captured_at: AwareDatetime | None = None,
    ) -> PaperDto:
        content_type = _parse_content_type(request.headers.get("content-type"))
        if content_type not in ALLOWED_IMAGE_MEDIA_TYPES:
            raise HTTPException(
                status_code=415,
                detail="Upload a PNG, JPEG, or WebP page image",
            )
        body = await _read_bounded_upload(request, max_bytes=MAX_PAGE_IMAGE_BYTES)

        def _save() -> PaperDto:
            paper = _perform(
                lambda: service.upload_page(
                    owner_id=owner.learner_id,
                    paper_id=PaperId(paper_id),
                    page_number=page_number,
                    origin=CaptureOrigin(origin),
                    content_type=content_type,
                    body=body,
                    device=device,
                    captured_at=captured_at,
                    owner_enrollment_id=owner.enrollment_id,
                )
            )
            return PaperDto.from_domain(paper)

        return await run_in_threadpool(_save)

    @router.post("/{paper_id}/recognize", response_model=PaperDto)
    def recognize_paper_capture(
        paper_id: Annotated[str, Path(min_length=1, max_length=64)],
        owner: Annotated[PaperOwner, Depends(require_owner)],
    ) -> PaperDto:
        paper = _perform(
            lambda: service.recognize_paper(
                owner_id=owner.learner_id,
                paper_id=PaperId(paper_id),
                owner_enrollment_id=owner.enrollment_id,
            )
        )
        return PaperDto.from_domain(paper)

    @router.post("/{paper_id}/candidates", response_model=PaperDto, status_code=201)
    def add_paper_candidate(
        paper_id: Annotated[str, Path(min_length=1, max_length=64)],
        payload: AddCandidateRequest,
        owner: Annotated[PaperOwner, Depends(require_owner)],
    ) -> PaperDto:
        paper = _perform(
            lambda: service.add_candidate(
                owner_id=owner.learner_id,
                paper_id=PaperId(paper_id),
                question_number=payload.question_number,
                page_number=payload.page_number,
                printed_text=payload.printed_text,
                formula_latex=payload.formula_latex,
                student_handwriting_latex=payload.student_handwriting_latex,
                teacher_mark=TeacherMark(payload.teacher_mark),
                owner_enrollment_id=owner.enrollment_id,
            )
        )
        return PaperDto.from_domain(paper)

    @router.patch("/{paper_id}/candidates/{candidate_id}", response_model=PaperDto)
    def edit_paper_candidate(
        paper_id: Annotated[str, Path(min_length=1, max_length=64)],
        candidate_id: Annotated[str, Path(min_length=1, max_length=64)],
        payload: EditCandidateRequest,
        owner: Annotated[PaperOwner, Depends(require_owner)],
    ) -> PaperDto:
        paper = _perform(
            lambda: service.edit_candidate(
                owner_id=owner.learner_id,
                paper_id=PaperId(paper_id),
                candidate_id=CandidateId(candidate_id),
                printed_text=payload.printed_text,
                formula_latex=payload.formula_latex,
                student_handwriting_latex=payload.student_handwriting_latex,
                teacher_mark=(
                    TeacherMark(payload.teacher_mark) if payload.teacher_mark is not None else None
                ),
                owner_enrollment_id=owner.enrollment_id,
            )
        )
        return PaperDto.from_domain(paper)

    @router.delete("/{paper_id}/candidates/{candidate_id}", response_model=PaperDto)
    def delete_paper_candidate(
        paper_id: Annotated[str, Path(min_length=1, max_length=64)],
        candidate_id: Annotated[str, Path(min_length=1, max_length=64)],
        owner: Annotated[PaperOwner, Depends(require_owner)],
    ) -> PaperDto:
        paper = _perform(
            lambda: service.remove_candidate(
                owner_id=owner.learner_id,
                paper_id=PaperId(paper_id),
                candidate_id=CandidateId(candidate_id),
                owner_enrollment_id=owner.enrollment_id,
            )
        )
        return PaperDto.from_domain(paper)

    @router.post("/{paper_id}/confirm", response_model=PaperDto)
    def confirm_paper_capture(
        paper_id: Annotated[str, Path(min_length=1, max_length=64)],
        payload: ConfirmPaperRequest,
        owner: Annotated[PaperOwner, Depends(require_owner)],
    ) -> PaperDto:
        paper = _perform(
            lambda: service.confirm_paper(
                owner_id=owner.learner_id,
                paper_id=PaperId(paper_id),
                reviewed_candidate_ids=frozenset(
                    CandidateId(cid) for cid in payload.reviewed_candidate_ids
                ),
                source=PaperSource(payload.source) if payload.source is not None else None,
                owner_enrollment_id=owner.enrollment_id,
            )
        )
        return PaperDto.from_domain(paper)

    @router.get("/{paper_id}/assets/sign", response_model=SignedAssetDto)
    def sign_paper_asset_url(
        paper_id: Annotated[str, Path(min_length=1, max_length=64)],
        asset_key: Annotated[str, Query(min_length=1, max_length=256)],
        owner: Annotated[PaperOwner, Depends(require_owner)],
        version: Annotated[int, Query(ge=1, le=2_147_483_647)] = 1,
    ) -> SignedAssetDto:
        signed = _perform(
            lambda: service.sign_asset(
                owner_id=owner.learner_id,
                paper_id=PaperId(paper_id),
                ref=AssetReference(asset_key=AssetKey(asset_key), version=version),
                owner_enrollment_id=owner.enrollment_id,
            )
        )
        return SignedAssetDto.from_domain(signed)

    return router
