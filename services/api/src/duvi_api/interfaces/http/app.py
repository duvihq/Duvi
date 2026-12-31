import asyncio
from collections.abc import AsyncGenerator, Callable
from contextlib import asynccontextmanager
from datetime import UTC, datetime, timedelta
from typing import Annotated, Protocol

from fastapi import APIRouter, FastAPI, HTTPException, Query

from duvi_api.application.assessment_service import AssessmentService, QuestionNotFoundError
from duvi_api.application.diagnosis_service import DiagnosisService
from duvi_api.application.identity_ports import IdentityStore, IdentityTokenVerifier
from duvi_api.application.model_gateway import ModelGateway
from duvi_api.application.paper_capture_service import PaperCaptureService
from duvi_api.application.paper_lifecycle import PaperLifecycleService
from duvi_api.application.paper_recognition import GatewayPaperRecognizer
from duvi_api.application.student_identity import StudentIdentityService
from duvi_api.domain.adaptive import EloLikeAdaptiveSelector, MultipleChoiceGrader
from duvi_api.domain.attempt_state import AttemptConflictError
from duvi_api.domain.model_adapter import ModelCallBounds
from duvi_api.domain.models import AttemptId, KnowledgeNodeId, LearnerId, QuestionId
from duvi_api.domain.paper_capture import (
    ObjectPurgeQueue,
    PaperCaptureStore,
    PaperLifecycleStore,
    PrivateObjectDeleter,
    PrivateObjectReader,
    PrivateObjectWriter,
)
from duvi_api.domain.paper_recognition_schema import PaperRecognizer
from duvi_api.domain.ports import AssetUrlSigner, AttemptStore, KnowledgeGraphReader, MasteryReader
from duvi_api.domain.student_identity import IdentityPolicy
from duvi_api.infrastructure.asset_repository import configured_minio_assets
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.in_memory import build_seed_stores
from duvi_api.infrastructure.keycloak import KeycloakTokenVerifier
from duvi_api.infrastructure.model_observability import build_model_gateway
from duvi_api.infrastructure.paper_image import PillowImageAdapter
from duvi_api.infrastructure.paper_storage import UnconfiguredPrivateAssetStore
from duvi_api.infrastructure.postgres_identity import PostgresIdentityStore
from duvi_api.infrastructure.postgres_papers import PostgresPaperCaptureStore
from duvi_api.infrastructure.storage import EdgeCdnUrlSigner
from duvi_api.interfaces.http.content_app import install_content
from duvi_api.interfaces.http.diagnosis_app import build_diagnosis_router
from duvi_api.interfaces.http.identity_app import (
    build_identity_router,
    build_paper_access,
    build_paper_owner,
)
from duvi_api.interfaces.http.papers_app import build_papers_router
from duvi_api.interfaces.http.schemas import (
    CourseRecommendationDto,
    HealthResponse,
    NextQuestionResponse,
    QuestionDto,
    SubmitAttemptRequest,
    SubmitAttemptResponse,
)


class DemoProgress(AttemptStore, MasteryReader, Protocol):
    pass


class DurablePaperStore(PaperCaptureStore, PaperLifecycleStore, ObjectPurgeQueue, Protocol):
    pass


class PrivatePaperAssetStore(
    PrivateObjectWriter, PrivateObjectReader, PrivateObjectDeleter, AssetUrlSigner, Protocol
):
    pass


def _utc_now() -> datetime:
    return datetime.now(UTC)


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

    @router.post(
        "/attempts",
        response_model=SubmitAttemptResponse,
        responses={
            409: {"description": "Attempt ID already used for another answer by this learner"}
        },
    )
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
        except AttemptConflictError as exc:
            raise HTTPException(status_code=409, detail=str(exc)) from exc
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


def _build_private_paper_storage(
    settings: Settings,
) -> tuple[PrivatePaperAssetStore, bool]:
    assets = configured_minio_assets(settings)
    if assets is None:
        return UnconfiguredPrivateAssetStore(), False
    return assets, True


def create_app(
    settings: Settings | None = None,
    *,
    demo_progress: DemoProgress | None = None,
    identity_store: IdentityStore | None = None,
    identity_verifier: IdentityTokenVerifier | None = None,
    model_gateway: ModelGateway | None = None,
    paper_store: DurablePaperStore | None = None,
    paper_assets: PrivatePaperAssetStore | None = None,
    paper_recognizer: PaperRecognizer | None = None,
    knowledge_graph: KnowledgeGraphReader | None = None,
    clock: Callable[[], datetime] = _utc_now,
) -> FastAPI:
    resolved_settings = settings or Settings()
    configured_database = resolved_settings.database_url
    database_dsn = (
        configured_database.get_secret_value() if configured_database is not None else None
    )
    if (
        identity_verifier is None
        and resolved_settings.duvi_keycloak_issuer is not None
        and resolved_settings.duvi_keycloak_audience is not None
    ):
        identity_verifier = KeycloakTokenVerifier(
            resolved_settings.duvi_keycloak_issuer, resolved_settings.duvi_keycloak_audience
        )
    if demo_progress is not None and (
        identity_verifier is not None or resolved_settings.app_env not in {"development", "test"}
    ):
        raise ValueError("Demo progress requires an isolated development or test app.")
    if identity_store is None:
        if identity_verifier is not None and database_dsn is None:
            raise ValueError("DATABASE_URL is required when student identity is enabled")
        identity_store = PostgresIdentityStore(database_dsn)
    if paper_store is None:
        if identity_verifier is not None and database_dsn is None:
            raise ValueError("DATABASE_URL is required for durable paper capture storage")
        resolved_paper_store: DurablePaperStore = PostgresPaperCaptureStore(database_dsn)
    else:
        resolved_paper_store = paper_store

    if paper_assets is not None:
        resolved_paper_assets = paper_assets
        paper_storage_configured = True
    else:
        resolved_paper_assets, paper_storage_configured = _build_private_paper_storage(
            resolved_settings
        )

    paper_lifecycle = PaperLifecycleService(
        lifecycle_store=resolved_paper_store,
        purge_queue=resolved_paper_store,
        object_deleter=resolved_paper_assets,
        retention_days=resolved_settings.duvi_paper_retention_days,
        clock=clock,
    )
    identity = StudentIdentityService(
        identity_store,
        IdentityPolicy(
            guardian_consent_age=resolved_settings.duvi_guardian_consent_age,
            consent_version=resolved_settings.duvi_consent_version,
            invite_valid_minutes=resolved_settings.duvi_guardian_invite_minutes,
            inactive_identity_days=resolved_settings.duvi_identity_retention_days,
        ),
        clock,
        removal_listener=paper_lifecycle,
    )

    @asynccontextmanager
    async def lifespan(_: FastAPI) -> AsyncGenerator[None]:
        stop = asyncio.Event()

        async def maintain_retention_and_purges() -> None:
            while not stop.is_set():
                await asyncio.to_thread(identity.expire)
                await asyncio.to_thread(paper_lifecycle.run_maintenance)
                try:
                    await asyncio.wait_for(stop.wait(), timeout=300)
                except TimeoutError:
                    continue

        async with asyncio.TaskGroup() as tasks:
            if identity_verifier is not None:
                tasks.create_task(maintain_retention_and_purges())
            try:
                yield
            finally:
                stop.set()

    learning_store, lesson_store = build_seed_stores()
    progress = learning_store if demo_progress is None else demo_progress
    service = AssessmentService(
        questions=learning_store,
        graph=learning_store,
        mastery_reader=progress,
        attempts=progress,
        selector=EloLikeAdaptiveSelector(),
        grader=MultipleChoiceGrader(),
        lessons=lesson_store,
        url_signer=EdgeCdnUrlSigner(resolved_settings.cdn_base_url),
        media_url_ttl=timedelta(seconds=resolved_settings.media_url_ttl_seconds),
    )

    app = FastAPI(title="Duvi API", version="0.1.0", lifespan=lifespan)
    gateway = model_gateway or build_model_gateway(resolved_settings)
    app.state.model_gateway = gateway
    app.state.paper_lifecycle = paper_lifecycle
    paper_access = build_paper_access(identity, identity_verifier)
    paper_owner = build_paper_owner(identity, identity_verifier)
    recognizer = paper_recognizer or GatewayPaperRecognizer(
        gateway=gateway,
        vision_model=resolved_settings.llm_vision_model,
        bounds=ModelCallBounds(
            timeout_seconds=resolved_settings.llm_vision_timeout_seconds,
            max_output_tokens=resolved_settings.llm_vision_max_output_tokens,
            max_retries=resolved_settings.llm_max_retries,
            max_cost_usd=resolved_settings.llm_vision_max_cost_usd,
        ),
    )
    image_adapter = PillowImageAdapter()
    paper_service = PaperCaptureService(
        store=resolved_paper_store,
        object_writer=resolved_paper_assets,
        object_reader=resolved_paper_assets,
        url_signer=resolved_paper_assets,
        recognizer=recognizer,
        figure_cropper=image_adapter,
        image_inspector=image_adapter,
        confidence_threshold=resolved_settings.paper_recognition_confidence_threshold,
        media_url_ttl=timedelta(seconds=resolved_settings.media_url_ttl_seconds),
        clock=clock,
        lifecycle=paper_lifecycle,
    )

    @app.get("/health", response_model=HealthResponse, tags=["system"])
    def health() -> HealthResponse:
        return HealthResponse(status="ok", service="duvi-api")

    app.include_router(build_assessment_router(service))
    app.include_router(
        build_diagnosis_router(
            DiagnosisService(
                gateway=gateway,
                mastery=progress,
                papers=paper_service,
                knowledge_graph=knowledge_graph,
            ),
            paper_access,
            paper_owner=paper_owner,
        )
    )
    app.include_router(
        build_papers_router(
            paper_service,
            paper_owner,
            storage_configured=paper_storage_configured,
        )
    )
    app.include_router(
        build_identity_router(identity, identity_verifier, paper_lifecycle=paper_lifecycle)
    )
    install_content(
        app, resolved_settings.duvi_content_db, resolved_settings.duvi_content_credentials_file
    )
    return app


app = create_app()
