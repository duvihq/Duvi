import json
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime
from functools import cache
from hashlib import sha256
from pathlib import Path
from typing import Annotated

from fastapi import APIRouter, Depends, FastAPI, Request, Response
from fastapi.responses import FileResponse, JSONResponse
from pydantic import Field
from starlette.middleware.trustedhost import TrustedHostMiddleware
from starlette.types import ExceptionHandler

from duvi_api.application.content_documents import DocumentImporter
from duvi_api.application.content_import import ContentImporter
from duvi_api.application.content_intake import IntakePreview
from duvi_api.domain.content_reuse import LearnerCopy, LearnerTextCache
from duvi_api.domain.content_review import (
    Actor,
    Conflict,
    ContentError,
    Decision,
    Edition,
    Forbidden,
    Missing,
    Review,
    Role,
    require_role,
)
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.content_docx import MissingDocxSections, WordPaperAdapter
from duvi_api.infrastructure.content_fallbacks import KeywordTagging, PastedTextRecognition
from duvi_api.infrastructure.content_store import ContentStore
from duvi_api.interfaces.http.content_docx import DOCX_MEDIA_TYPE, preview_docx
from duvi_api.interfaces.http.content_identity import ContentIdentity
from duvi_api.interfaces.http.content_math import MathPart, render_math
from duvi_api.interfaces.http.content_overview import OversightReport, record, triage, weekly
from duvi_api.interfaces.http.content_package import (
    ContentNodeKey,
    Line,
    Package,
    Prose,
    PublishedSolutionModel,
    Question,
    QuestionKey,
    Slug,
    Version,
)
from duvi_api.interfaces.http.content_policies import (
    DEFAULTS,
    BudgetEditors,
    Policy,
    StrictBody,
    authorize_edit,
    policy_roles,
)
from duvi_api.interfaces.http.content_sample import SAMPLE

STAFF = {Role.OPERATOR, Role.CURRICULUM, Role.SUPPORT}
CONSOLE = Path(__file__).with_name("content_console")
REPO_ROOT = CONSOLE.parents[6]
CLIENT_ASSETS = REPO_ROOT / "apps/client/assets"
CONSOLE_ASSETS = {
    "duvi.css": REPO_ROOT / "design/tokens/duvi.css",
    "app.png": CLIENT_ASSETS / "brand/app.png",
    "word.png": CLIENT_ASSETS / "brand/word.png",
    "scan-text.png": CLIENT_ASSETS / "icons/scan-text.png",
    "clipboard-check.png": CLIENT_ASSETS / "icons/clipboard-check.png",
    "notebook-pen.png": CLIENT_ASSETS / "icons/notebook-pen.png",
    "book-open.png": CLIENT_ASSETS / "icons/book-open.png",
    "chart-line.png": CLIENT_ASSETS / "icons/chart-line.png",
    "Kubai-LICENSE.txt": CLIENT_ASSETS / "icons/Kubai-LICENSE.txt",
}


class ReviewAction(StrictBody):
    decision: str
    reason: str = ""


class PreviewBody(StrictBody):
    source: Prose


class ReuseProbe(StrictBody):
    node: ContentNodeKey
    version: Version
    question_key: QuestionKey
    wrong_answer: Line


@dataclass(frozen=True, kw_only=True)
class ReviewSummary(Review):
    title: Line


def _no_store(response: Response) -> None:
    response.headers["Cache-Control"] = "no-store"


def _error_response(_: Request, error: Exception) -> JSONResponse:
    code = 422
    if isinstance(error, Forbidden):
        code = 403
    elif isinstance(error, Missing):
        code = 404
    elif isinstance(error, Conflict):
        code = 409
    body = {"detail": str(error)}
    if isinstance(error, MissingDocxSections):
        body["code"] = "docx_required_sections"
    return JSONResponse(body, status_code=code, headers={"Cache-Control": "no-store"})


def install_content_errors(app: FastAPI) -> None:
    handler: ExceptionHandler = _error_response
    app.add_exception_handler(ContentError, handler)


def create_content_router(
    get_store: Callable[[], ContentStore],
    actor_provider: Callable[..., Actor],
    *,
    budget_editors: BudgetEditors = BudgetEditors.SHARED,
    clock: Callable[[], datetime] = lambda: datetime.now(UTC),
    previewer: IntakePreview | None = None,
    document_importer: DocumentImporter | None = None,
) -> APIRouter:
    router = APIRouter(prefix="/content", tags=["content"], dependencies=[Depends(_no_store)])
    identity = Depends(actor_provider)
    intake = previewer or IntakePreview(PastedTextRecognition(), KeywordTagging())
    documents = document_importer or WordPaperAdapter()
    text_cache = LearnerTextCache()

    @router.get("/identity")
    def current_identity(actor: Actor = identity) -> Actor:
        return actor

    @router.post("/console/math", include_in_schema=False)
    def console_math(
        sources: Annotated[list[Prose], Field(max_length=128)], actor: Actor = identity
    ) -> list[list[MathPart]]:
        require_role(actor, {Role.STUDENT, *STAFF})
        return [render_math(source) for source in sources]

    @router.get("/sample")
    def sample(actor: Actor = identity) -> Package:
        require_role(actor, STAFF)
        return SAMPLE

    @router.post("/preview")
    def preview(body: PreviewBody, actor: Actor = identity) -> dict[str, object]:
        require_role(actor, {Role.OPERATOR, Role.CURRICULUM})
        transcript, tags = intake.preview(body.source)
        return {"transcript": transcript, "suggested_tags": tags}

    @router.post("/packages")
    def import_package(package: Package, actor: Actor = identity) -> Review:
        return ContentImporter(get_store()).import_package(
            actor,
            Edition(package.package, package.version),
            package.model_dump_json(),
            package.entries(),
        )

    @router.post(
        "/documents/{package}/{version}/preview",
        openapi_extra={
            "requestBody": {
                "required": True,
                "content": {DOCX_MEDIA_TYPE: {"schema": {"type": "string", "format": "binary"}}},
            }
        },
    )
    async def document_preview(
        request: Request,
        package: Slug,
        version: Version,
        actor: Actor = identity,
    ) -> Package:
        require_role(actor, {Role.OPERATOR, Role.CURRICULUM})
        return await preview_docx(request, documents, package, version)

    @router.get("/packages")
    def reviews(actor: Actor = identity) -> list[ReviewSummary]:
        require_role(actor, STAFF)
        return [
            ReviewSummary(
                review.edition,
                review.digest,
                review.status,
                review.reviewer_id,
                review.published_at,
                title=title,
            )
            for review, title in get_store().list_reviews()
        ]

    @router.get("/packages/{package}/{version}")
    def detail(package: Slug, version: Version, actor: Actor = identity) -> dict[str, object]:
        require_role(actor, STAFF)
        review, payload, history = get_store().detail(Edition(package, version))
        manifest = Package.model_validate_json(payload)
        return {
            "review": review,
            "manifest": manifest,
            "history": history,
            "reuse_keys": [{"tier": item.tier, "key": item.key} for item in manifest.entries()],
        }

    @router.post("/packages/{package}/{version}/decisions")
    def decide(
        package: Slug,
        version: Version,
        body: ReviewAction,
        actor: Actor = identity,
    ) -> Review:
        try:
            decision = Decision(body.decision)
        except ValueError as error:
            raise ContentError("Unknown review decision.") from error
        if len(body.reason) > 500:
            raise ContentError("Decision reason must be 500 characters or fewer.")
        store = get_store()
        edition = Edition(package, version)
        if decision == Decision.APPROVE:
            require_role(actor, {Role.CURRICULUM})
            _, payload, _ = store.detail(edition)
            if any(
                isinstance(item, Question)
                and (
                    "unmapped" in item.nodes
                    or item.validation_record == "docx-pending-verification"
                )
                for item in Package.model_validate_json(payload).artifacts
            ):
                raise ContentError(
                    "Resolve node mappings and validation records in a new edition before approval."
                )
        return store.decide(edition, decision, actor, body.reason, clock())

    @router.get("/policies")
    def policies(actor: Actor = identity) -> list[dict[str, object]]:
        with get_store().connection() as db:
            values: dict[str, str] = dict(db.execute("SELECT key, payload FROM policy_values"))
        return [
            {
                "setting": json.loads(values[policy.key])
                if policy.key in values
                else policy.model_dump(),
                "editors": sorted(policy_roles(policy.key, budget_editors)),
                "editable": actor.role in policy_roles(policy.key, budget_editors),
            }
            for policy in DEFAULTS
        ]

    @router.put("/policies")
    def change_policy(policy: Policy, actor: Actor = identity) -> Policy:
        authorize_edit(actor, policy, budget_editors)
        with get_store().connection() as db:
            db.execute(
                "INSERT INTO policy_values VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET "
                "payload = excluded.payload",
                (policy.key, policy.model_dump_json()),
            )
        return policy

    @router.get("/oversight")
    def reports(actor: Actor = identity) -> dict[str, object]:
        require_role(actor, STAFF)
        return weekly(get_store(), clock())

    @router.post("/oversight")
    def submit_report(body: OversightReport, actor: Actor = identity) -> dict[str, int | str]:
        require_role(actor, {Role.STUDENT} if body.kind == "override" else {Role.STUDENT, *STAFF})
        return record(get_store(), actor, body, clock())

    @router.post("/oversight/{report_id}/triage")
    def triage_report(report_id: int, actor: Actor = identity) -> dict[str, str]:
        require_role(actor, {Role.SUPPORT})
        return triage(get_store(), report_id, clock())

    @router.get("/lessons/{node}/{version}")
    def lesson(
        node: ContentNodeKey, version: Version, actor: Actor = identity
    ) -> dict[str, object]:
        require_role(actor, {Role.STUDENT, *STAFF})
        lesson_content: dict[str, object] = json.loads(
            get_store().published_payload(1, f"{node}:{version}")
        )
        return lesson_content

    @router.get("/models/{node}/{model_id}/{version}")
    def solution_model(
        node: ContentNodeKey, model_id: Slug, version: Version, actor: Actor = identity
    ) -> PublishedSolutionModel:
        require_role(actor, {Role.STUDENT, *STAFF})
        return PublishedSolutionModel.model_validate_json(
            get_store().published_payload(1, f"model:{node}:{model_id}:{version}")
        )

    @router.get("/questions/{key}")
    def question_prompt(key: str, actor: Actor = identity) -> dict[str, object]:
        require_role(actor, {Role.STUDENT, *STAFF})
        question = json.loads(get_store().published_payload(2, key))
        return {name: question[name] for name in ("id", "nodes", "prompt_latex", "figures")}

    @router.post("/reuse/check")
    def reuse_check(body: ReuseProbe, actor: Actor = identity) -> dict[str, object]:
        require_role(actor, {Role.STUDENT})
        store = get_store()
        lesson_key = f"{body.node}:{body.version}"
        store.published_payload(1, lesson_key)
        question = json.loads(store.published_payload(2, body.question_key))
        if body.node not in question["nodes"]:
            raise ContentError("The published question does not reference this node.")
        now = clock()
        context = f"{body.question_key}:{body.wrong_answer}"
        copy = text_cache.get(actor.id, context, now)
        hit = copy is not None
        if copy is None:
            trace = sha256(context.encode()).hexdigest()
            copy = LearnerCopy(
                "Check which inverse operation preserves the equation.",
                body.wrong_answer,
                trace,
            )
            text_cache.put(actor.id, context, copy, now)
        return {
            "shared_lesson_key": lesson_key,
            "shared_question_key": body.question_key,
            "personal_text_cache_hit": hit,
            "explanation": copy,
        }

    return router


def install_content(app: FastAPI, database: Path, credentials_file: Path | None) -> None:
    @cache
    def get_store() -> ContentStore:
        database.parent.mkdir(parents=True, exist_ok=True)
        return ContentStore(database)

    app.include_router(create_content_router(get_store, ContentIdentity(credentials_file)))
    install_content_errors(app)

    app.add_api_route("/curriculum/", _console_index, include_in_schema=False)

    @app.get("/curriculum/console.css", include_in_schema=False)
    def css() -> FileResponse:
        return FileResponse(CONSOLE / "console.css")

    @app.get("/curriculum/console.js", include_in_schema=False)
    def script() -> FileResponse:
        return FileResponse(CONSOLE / "console.js")

    @app.get("/curriculum/zh-CN.json", include_in_schema=False)
    def catalog() -> FileResponse:
        return FileResponse(CONSOLE / "zh-CN.json")

    @app.get("/curriculum/assets/{name}", include_in_schema=False)
    def console_asset(name: str) -> FileResponse:
        asset = CONSOLE_ASSETS.get(name)
        if asset is None or not asset.is_file():
            raise Missing("Console asset not found.")
        return FileResponse(asset)


def _console_index() -> FileResponse:
    return FileResponse(
        CONSOLE / "index.html",
        headers={
            "Content-Security-Policy": (
                "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; "
                "connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
            ),
            "Referrer-Policy": "no-referrer",
        },
    )


def create_console_app(database: Path, credentials_file: Path | None = None) -> FastAPI:
    instance = FastAPI(title="Duvi Content Console")
    instance.add_middleware(
        TrustedHostMiddleware, allowed_hosts=["localhost", "127.0.0.1", "testserver"]
    )
    install_content(instance, database, credentials_file)
    instance.add_api_route("/", _console_index, include_in_schema=False)
    return instance


_settings = Settings()
app = create_console_app(_settings.duvi_content_db, _settings.duvi_content_credentials_file)
