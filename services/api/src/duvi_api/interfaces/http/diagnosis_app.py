from collections.abc import Callable
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, ConfigDict, Field

from duvi_api.application.diagnosis_service import DiagnosisRequest, DiagnosisService
from duvi_api.domain.diagnosis import AttemptEvidence, TeacherMark
from duvi_api.domain.models import KnowledgeNodeId, LearnerId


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


def build_diagnosis_router(
    service: DiagnosisService, paper_access: Callable[..., LearnerId]
) -> APIRouter:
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

        return DiagnosisDto(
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
        )

    return router
