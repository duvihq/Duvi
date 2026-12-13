from datetime import timedelta
from typing import Annotated

from fastapi import APIRouter, FastAPI, HTTPException, Query

from duvi_api.application.assessment_service import AssessmentService, QuestionNotFoundError
from duvi_api.application.diagnosis_service import DiagnosisService
from duvi_api.domain.adaptive import EloLikeAdaptiveSelector, MultipleChoiceGrader
from duvi_api.domain.models import AttemptId, KnowledgeNodeId, LearnerId, QuestionId
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.in_memory import build_seed_stores
from duvi_api.infrastructure.model_observability import build_model_gateway
from duvi_api.infrastructure.storage import EdgeCdnUrlSigner
from duvi_api.interfaces.http.content_app import install_content
from duvi_api.interfaces.http.diagnosis_app import build_diagnosis_router
from duvi_api.interfaces.http.schemas import (
    CourseRecommendationDto,
    HealthResponse,
    NextQuestionResponse,
    QuestionDto,
    SubmitAttemptRequest,
    SubmitAttemptResponse,
)


def build_assessment_router(service: AssessmentService) -> APIRouter:
    router = APIRouter(prefix="/v1/assessment", tags=["assessment"])

    @router.get("/next-question", response_model=NextQuestionResponse)
    def get_next_question(
        learner_id: Annotated[str, Query(min_length=1, max_length=128)],
        node_id: Annotated[list[str] | None, Query()] = None,
    ) -> NextQuestionResponse:
        node_tuple = tuple(KnowledgeNodeId(n) for n in node_id) if node_id else None
        question = service.next_question(LearnerId(learner_id), node_tuple)
        return NextQuestionResponse(
            question=QuestionDto.from_domain(question) if question is not None else None
        )

    @router.post("/attempts", response_model=SubmitAttemptResponse)
    def submit_attempt(payload: SubmitAttemptRequest) -> SubmitAttemptResponse:
        try:
            result = service.submit_attempt(
                attempt_id=AttemptId(payload.attempt_id),
                learner_id=LearnerId(payload.learner_id),
                question_id=QuestionId(payload.question_id),
                selected_choice_index=payload.selected_choice_index,
            )
        except QuestionNotFoundError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc
        except ValueError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc

        outcome = result.attempt.outcome
        return SubmitAttemptResponse(
            attempt_id=str(result.attempt.attempt_id),
            status="graded",
            score=outcome.score,
            is_correct=outcome.is_correct,
            feedback=outcome.feedback,
            weak_node_ids=[str(node) for node in outcome.weak_node_ids],
            mastery_scores={str(k): v for k, v in result.mastery.node_scores.items()},
            recommendations=[
                CourseRecommendationDto.from_domain(rec) for rec in result.recommendations
            ],
        )

    return router


def create_app(settings: Settings | None = None) -> FastAPI:
    resolved_settings = settings or Settings()
    learning_store, lesson_store = build_seed_stores()
    service = AssessmentService(
        questions=learning_store,
        graph=learning_store,
        mastery_reader=learning_store,
        mastery_writer=learning_store,
        attempts=learning_store,
        selector=EloLikeAdaptiveSelector(),
        grader=MultipleChoiceGrader(),
        lessons=lesson_store,
        url_signer=EdgeCdnUrlSigner(resolved_settings.cdn_base_url),
        media_url_ttl=timedelta(seconds=resolved_settings.media_url_ttl_seconds),
    )

    app = FastAPI(title="Duvi API", version="0.1.0")
    app.state.model_gateway = build_model_gateway(resolved_settings)

    @app.get("/health", response_model=HealthResponse, tags=["system"])
    def health() -> HealthResponse:
        return HealthResponse(status="ok", service="duvi-api")

    app.include_router(build_assessment_router(service))
    app.include_router(
        build_diagnosis_router(
            DiagnosisService(
                gateway=app.state.model_gateway,
                mastery=learning_store,
            )
        )
    )
    install_content(
        app, resolved_settings.duvi_content_db, resolved_settings.duvi_content_credentials_file
    )
    return app


app = create_app()
