from collections.abc import Callable
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, HTTPException, Path
from pydantic import BaseModel, ConfigDict, Field, field_validator

from duvi_api.application.diagnosis_service import (
    DiagnosisRequest,
    DiagnosisService,
    PaperCandidateDiagnosis,
    PaperCandidateDiagnosisRequest,
)
from duvi_api.domain.diagnosis import AttemptEvidence, Diagnosis, TeacherMark
from duvi_api.domain.models import KnowledgeNodeId, LearnerId
from duvi_api.domain.paper_capture import (
    CandidateId,
    PaperConflictError,
    PaperId,
    PaperNotFoundError,
    PaperStorageUnavailableError,
    PaperValidationError,
)
from duvi_api.interfaces.http.identity_app import PaperOwner

CanonicalNodeId = Annotated[
    str,
    Field(
        min_length=3,
        max_length=128,
        pattern=r"^[a-z0-9_]+(\.[a-z0-9_]+)+$",
    ),
]


class DiagnoseAttemptRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    item_id: Annotated[str, Field(min_length=1, max_length=128)]
    question_latex: Annotated[str, Field(min_length=1, max_length=4000)]
    student_step_latex: Annotated[str, Field(min_length=1, max_length=4000)]
    teacher_mark: Literal["correct", "incorrect", "unmarked"] = "unmarked"
    node_ids: Annotated[
        list[Annotated[str, Field(min_length=1, max_length=128)]],
        Field(min_length=1, max_length=12),
    ]


class DiagnosePaperCandidateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    node_ids: Annotated[
        list[CanonicalNodeId],
        Field(min_length=1, max_length=12),
    ]

    @field_validator("node_ids")
    @classmethod
    def unique_node_ids(cls, value: list[str]) -> list[str]:
        if len(set(value)) != len(value):
            raise ValueError("node_ids must not contain duplicates")
        return value


class CauseDto(BaseModel):
    cause: str
    confidence: float
    evidence: str
    node_ids: list[str]


class DiagnosisDto(BaseModel):
    available: bool
    causes: list[CauseDto]
    depth: str
    depth_reason: str
    trace_id: str

    @classmethod
    def from_domain(cls, result: Diagnosis) -> "DiagnosisDto":
        return cls(
            available=result.available,
            causes=[
                CauseDto(
                    cause=cause.cause.value,
                    confidence=cause.confidence,
                    evidence=cause.evidence,
                    node_ids=[str(node) for node in cause.node_ids],
                )
                for cause in result.causes
            ],
            depth=result.depth.value,
            depth_reason=result.depth_reason,
            trace_id=str(result.trace_id),
        )


class PaperCandidateDiagnosisDto(DiagnosisDto):
    paper_id: str
    candidate_id: str
    item_id: str
    teacher_mark: Literal["correct", "incorrect", "unmarked"]
    node_ids: list[str]
    question_latex: str
    student_step_latex: str

    @classmethod
    def from_candidate_domain(cls, result: PaperCandidateDiagnosis) -> "PaperCandidateDiagnosisDto":
        base = DiagnosisDto.from_domain(result.diagnosis)
        mark: Literal["correct", "incorrect", "unmarked"]
        if result.attempt.teacher_mark is TeacherMark.CORRECT:
            mark = "correct"
        elif result.attempt.teacher_mark is TeacherMark.INCORRECT:
            mark = "incorrect"
        else:
            mark = "unmarked"
        return cls(
            available=base.available,
            causes=base.causes,
            depth=base.depth,
            depth_reason=base.depth_reason,
            trace_id=base.trace_id,
            paper_id=str(result.paper_id),
            candidate_id=str(result.candidate_id),
            item_id=result.attempt.item_id,
            teacher_mark=mark,
            node_ids=[str(node) for node in result.attempt.node_ids],
            question_latex=result.attempt.question_latex,
            student_step_latex=result.attempt.student_step_latex,
        )


def _perform_candidate_diagnosis[T](operation: Callable[[], T]) -> T:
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
        raise HTTPException(
            status_code=409,
            detail={"code": exc.code, "message": str(exc)},
        ) from exc
    except (PaperValidationError, ValueError) as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc


def build_diagnosis_router(
    service: DiagnosisService,
    paper_access: Callable[..., LearnerId],
    *,
    paper_owner: Callable[..., PaperOwner] | None = None,
) -> APIRouter:
    if paper_owner is not None:
        resolved_owner = paper_owner
    else:

        def _owner_from_access(
            learner_id: Annotated[LearnerId, Depends(paper_access)],
        ) -> PaperOwner:
            return PaperOwner(learner_id=learner_id)

        resolved_owner = _owner_from_access

    router = APIRouter(
        prefix="/v1/diagnosis",
        tags=["diagnosis"],
        responses={
            401: {"description": "Student authentication required"},
            403: {"description": "Student role and current consent required"},
            404: {"description": "Student profile unavailable"},
        },
    )

    @router.post("/attempts", response_model=DiagnosisDto)
    def diagnose_attempt(
        payload: DiagnoseAttemptRequest, learner_id: Annotated[LearnerId, Depends(paper_access)]
    ) -> DiagnosisDto:
        try:
            result = service.diagnose(
                DiagnosisRequest(
                    learner_id=learner_id,
                    attempt=AttemptEvidence(
                        item_id=payload.item_id,
                        question_latex=payload.question_latex,
                        student_step_latex=payload.student_step_latex,
                        teacher_mark=TeacherMark(payload.teacher_mark),
                        node_ids=tuple(KnowledgeNodeId(node) for node in payload.node_ids),
                    ),
                )
            )
        except ValueError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc

        return DiagnosisDto.from_domain(result)

    @router.post(
        "/papers/{paper_id}/candidates/{candidate_id}",
        response_model=PaperCandidateDiagnosisDto,
        responses={
            404: {"description": "Paper, candidate, or student profile unavailable"},
            409: {"description": "Paper is not confirmed or candidate has no student step"},
            503: {"description": "Durable paper storage is not configured"},
        },
    )
    def diagnose_paper_candidate(
        paper_id: Annotated[str, Path(min_length=1, max_length=64)],
        candidate_id: Annotated[str, Path(min_length=1, max_length=64)],
        payload: DiagnosePaperCandidateRequest,
        owner: Annotated[PaperOwner, Depends(resolved_owner)],
    ) -> PaperCandidateDiagnosisDto:
        result = _perform_candidate_diagnosis(
            lambda: service.diagnose_paper_candidate(
                PaperCandidateDiagnosisRequest(
                    learner_id=owner.learner_id,
                    paper_id=PaperId(paper_id),
                    candidate_id=CandidateId(candidate_id),
                    node_ids=tuple(KnowledgeNodeId(node) for node in payload.node_ids),
                    owner_enrollment_id=owner.enrollment_id,
                )
            )
        )
        return PaperCandidateDiagnosisDto.from_candidate_domain(result)

    return router
