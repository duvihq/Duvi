from collections.abc import Generator
from contextlib import contextmanager
from datetime import UTC, date, datetime, timedelta
from io import BytesIO
from pathlib import Path

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient
from PIL import Image

from duvi_api.application.diagnosis_service import DiagnosisService
from duvi_api.application.model_gateway import ModelGateway
from duvi_api.domain.diagnosis import ErrorCause
from duvi_api.domain.model_adapter import ModelCallBounds, ModelFailureKind
from duvi_api.domain.models import KnowledgeNode, KnowledgeNodeId, LearnerId
from duvi_api.domain.student_identity import IdentityRole, Principal
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.identity_memory import InMemoryIdentityStore
from duvi_api.infrastructure.in_memory import build_seed_stores
from duvi_api.infrastructure.model_fake import FakeModelProvider
from duvi_api.infrastructure.model_observability import InMemoryTraceSink
from duvi_api.infrastructure.paper_storage import (
    InMemoryPaperCaptureStore,
    InMemoryPrivateAssetStore,
)
from duvi_api.interfaces.http.app import create_app
from duvi_api.interfaces.http.diagnosis_app import (
    DiagnosisDto,
    PaperCandidateDiagnosisDto,
    build_diagnosis_router,
)
from duvi_api.interfaces.http.papers_schemas import PaperDto

NODE = "math.geometry.angle_bisector"
PREREQ = "math.geometry.triangle_similarity"
QUESTION = "In triangle ABC, AD bisects angle A and meets BC at D."
FORMULA = r"\frac{AB}{AC} = \frac{BD}{DC}"
WRONG_STEP = "Take midpoint D of BC so BD:DC = 1:1."


class _Verifier:
    def __init__(self) -> None:
        self._principals: dict[str, Principal] = {}

    def register(
        self, token: str, subject: str, role: IdentityRole, birthdate: date | None = None
    ) -> dict[str, str]:
        self._principals[token] = Principal(subject, frozenset({role}), birthdate)
        return {"Authorization": f"Bearer {token}"}

    def verify(self, token: str) -> Principal | None:
        return self._principals.get(token)


class _FixedGraph:
    def __init__(self, nodes: tuple[KnowledgeNode, ...]) -> None:
        self._nodes = {node.id: node for node in nodes}

    def get_node(self, node_id: KnowledgeNodeId) -> KnowledgeNode | None:
        return self._nodes.get(node_id)


def _png() -> bytes:
    buf = BytesIO()
    Image.new("RGB", (8, 8), (120, 120, 120)).save(buf, format="PNG")
    return buf.getvalue()


def _recognition_payload() -> dict[str, object]:
    return {
        "candidates": [
            {
                "question_number": "17",
                "page_number": 1,
                "printed_text": QUESTION,
                "formula_latex": r"AB = AC",
                "student_handwriting_latex": WRONG_STEP,
                "teacher_mark": "incorrect",
                "confidence": 0.95,
                "formula_confidence": 0.95,
                "handwriting_confidence": 0.94,
                "figures": [],
            },
            {
                "question_number": "18",
                "page_number": 1,
                "printed_text": "Verify AB/AC ratio.",
                "formula_latex": FORMULA,
                "student_handwriting_latex": "AB/AC = 3/5",
                "teacher_mark": "correct",
                "confidence": 0.96,
                "formula_confidence": 0.96,
                "handwriting_confidence": 0.96,
                "figures": [],
            },
            {
                "question_number": "19",
                "page_number": 1,
                "printed_text": "Unanswered geometry item.",
                "formula_latex": r"\angle A = 60^\circ",
                "student_handwriting_latex": "",
                "teacher_mark": "incorrect",
                "confidence": 0.94,
                "formula_confidence": 0.94,
                "handwriting_confidence": 0.94,
                "figures": [],
            },
        ]
    }


def _diagnosis_response(evidence: str = WRONG_STEP, node: str = NODE) -> dict[str, object]:
    return {
        "causes": [
            {
                "cause": ErrorCause.MODEL_NOT_ACQUIRED.value,
                "confidence": 0.91,
                "evidence": evidence,
                "node_ids": [node],
            }
        ]
    }


def _grant(client: httpx.Client, headers: dict[str, str], name: str) -> None:
    assert (
        client.put("/v1/identity/me", headers=headers, json={"display_name": name}).status_code
        == 200
    )
    assert (
        client.put(
            "/v1/identity/me/consent",
            headers=headers,
            json={"version": "1", "decision": "granted"},
        ).status_code
        == 200
    )


@contextmanager
def _open_client(app: FastAPI) -> Generator[httpx.Client]:
    with TestClient(app) as client:
        yield client


def _make_gateway(
    provider: FakeModelProvider, traces: InMemoryTraceSink | None = None
) -> ModelGateway:
    return ModelGateway(
        provider=provider,
        default_bounds=ModelCallBounds(
            max_retries=0, backoff_base_seconds=0.0, backoff_max_seconds=0.0
        ),
        trace_sink=traces,
    )


def _create_recognized_paper(
    client: httpx.Client, headers: dict[str, str], captured_at: datetime
) -> PaperDto:
    created = PaperDto.model_validate(
        client.post(
            "/v1/papers",
            headers=headers,
            json={
                "source": "exam",
                "marking_status": "marked",
                "device": "iPhone 15",
                "captured_at": captured_at.isoformat(),
            },
        ).json()
    )
    assert (
        client.put(
            f"/v1/papers/{created.paper_id}/pages/1",
            headers={**headers, "Content-Type": "image/png"},
            content=_png(),
        ).status_code
        == 200
    )
    rec = client.post(f"/v1/papers/{created.paper_id}/recognize", headers=headers)
    assert rec.status_code == 200
    return PaperDto.model_validate(rec.json())


def test_confirmed_candidate_diagnosis_binds_server_evidence_marks_and_real_traces(
    tmp_path: Path,
) -> None:
    now = datetime(2026, 6, 1, 10, 0, tzinfo=UTC)
    verifier = _Verifier()
    student_a = verifier.register("tok-a", "student-a", IdentityRole.STUDENT, date(2008, 1, 1))
    student_b = verifier.register("tok-b", "student-b", IdentityRole.STUDENT, date(2008, 1, 1))
    guardian = verifier.register("tok-g", "guardian-1", IdentityRole.GUARDIAN, None)

    traces = InMemoryTraceSink()
    provider = FakeModelProvider(
        responses=[
            _recognition_payload(),
            _diagnosis_response(),
            {"causes": []},
            _diagnosis_response(evidence="AB/AC = 3/5"),
            "",
        ]
    )
    app = create_app(
        Settings(duvi_content_db=tmp_path / "console.sqlite3", duvi_paper_retention_days=7),
        identity_store=InMemoryIdentityStore(),
        identity_verifier=verifier,
        model_gateway=_make_gateway(provider, traces),
        paper_store=InMemoryPaperCaptureStore(),
        paper_assets=InMemoryPrivateAssetStore(),
        clock=lambda: now,
    )

    with _open_client(app) as client:
        _grant(client, student_a, "Lin")
        _grant(client, student_b, "Bo")

        recognized = _create_recognized_paper(client, student_a, now)
        q17 = next(c for c in recognized.candidates if c.question_number == "17")
        q18 = next(c for c in recognized.candidates if c.question_number == "18")
        q19 = next(c for c in recognized.candidates if c.question_number == "19")

        # Edit q17 formula before confirming so server-derived evidence uses confirmed text.
        assert (
            client.patch(
                f"/v1/papers/{recognized.paper_id}/candidates/{q17.candidate_id}",
                headers=student_a,
                json={"formula_latex": FORMULA},
            ).status_code
            == 200
        )

        # Unconfirmed paper is rejected for owner (409) and hidden from foreign student (404).
        pre_req_count = len(provider.requests)
        endpoint = f"/v1/diagnosis/papers/{recognized.paper_id}/candidates/{q17.candidate_id}"
        unconfirmed = client.post(endpoint, headers=student_a, json={"node_ids": [NODE]})
        assert unconfirmed.status_code == 409
        assert unconfirmed.json()["detail"]["code"] == "paper_not_confirmed"
        assert (
            client.post(endpoint, headers=student_b, json={"node_ids": [NODE]}).status_code == 404
        )
        assert len(provider.requests) == pre_req_count

        # Confirm the paper.
        assert (
            client.post(
                f"/v1/papers/{recognized.paper_id}/confirm", headers=student_a, json={}
            ).status_code
            == 200
        )

        # Auth, role, foreign-owner, spoofed-field, non-canonical-node, and blank-step guards.
        assert client.post(endpoint, json={"node_ids": [NODE]}).status_code == 401
        assert client.post(endpoint, headers=guardian, json={"node_ids": [NODE]}).status_code == 403
        assert (
            client.post(endpoint, headers=student_b, json={"node_ids": [NODE]}).status_code == 404
        )
        bad_bodies: tuple[dict[str, object], ...] = (
            {"node_ids": ["algebra"]},
            {"node_ids": ["MATH.GEOMETRY"]},
            {"node_ids": ["math.angle-bisector"]},
            {"node_ids": [NODE, NODE]},
            {"node_ids": []},
            {"node_ids": [NODE], "teacher_mark": "incorrect"},
            {"node_ids": [NODE], "question_latex": "spoofed"},
            {"node_ids": [NODE], "student_step_latex": "spoofed"},
            {"node_ids": [NODE], "learner_id": "student-b"},
        )
        for bad_body in bad_bodies:
            assert client.post(endpoint, headers=student_a, json=bad_body).status_code == 422

        blank_res = client.post(
            f"/v1/diagnosis/papers/{recognized.paper_id}/candidates/{q19.candidate_id}",
            headers=student_a,
            json={"node_ids": [NODE]},
        )
        assert blank_res.status_code == 409
        assert blank_res.json()["detail"]["code"] == "candidate_student_step_required"
        assert len(provider.requests) == pre_req_count

        # Happy path: server derives confirmed edited formula, step, and teacher mark.
        diag_res = client.post(endpoint, headers=student_a, json={"node_ids": [NODE, PREREQ]})
        assert diag_res.status_code == 200
        assert diag_res.headers["Cache-Control"] == "no-store"
        body = PaperCandidateDiagnosisDto.model_validate(diag_res.json())
        assert body.available is True
        assert body.paper_id == recognized.paper_id
        assert body.candidate_id == q17.candidate_id
        assert body.item_id == f"{recognized.paper_id}:{q17.candidate_id}"
        assert body.teacher_mark == "incorrect"
        assert body.node_ids == [NODE, PREREQ]
        assert QUESTION in body.question_latex and FORMULA in body.question_latex
        assert body.student_step_latex == WRONG_STEP
        assert body.causes[0].evidence == WRONG_STEP
        assert body.trace_id == str(traces.traces[-1].trace_id)
        assert body.trace_id.startswith("trc_") and traces.traces[-1].degraded is False

        # Teacher-correct candidate respects server mark and degrades on contradiction with trace.
        q18_endpoint = f"/v1/diagnosis/papers/{recognized.paper_id}/candidates/{q18.candidate_id}"
        correct_body = PaperCandidateDiagnosisDto.model_validate(
            client.post(q18_endpoint, headers=student_a, json={"node_ids": [NODE]}).json()
        )
        assert correct_body.available is True and correct_body.teacher_mark == "correct"
        assert correct_body.causes == [] and correct_body.trace_id == str(
            traces.traces[-1].trace_id
        )

        contradicted = PaperCandidateDiagnosisDto.model_validate(
            client.post(q18_endpoint, headers=student_a, json={"node_ids": [NODE]}).json()
        )
        assert contradicted.available is False and contradicted.causes == []
        assert contradicted.trace_id == str(traces.traces[-1].trace_id)
        assert traces.traces[-1].degraded is True
        assert traces.traces[-1].failure_kind is ModelFailureKind.SCHEMA_VALIDATION

        # Degraded provider failure still returns a real gateway trace_id.
        degraded = PaperCandidateDiagnosisDto.model_validate(
            client.post(endpoint, headers=student_a, json={"node_ids": [NODE]}).json()
        )
        assert degraded.available is False and degraded.causes == []
        assert degraded.trace_id == str(traces.traces[-1].trace_id)
        assert traces.traces[-1].failure_kind is ModelFailureKind.INVALID_JSON

        # Missing candidate returns 404; standalone contract still works with real trace_id.
        assert (
            client.post(
                f"/v1/diagnosis/papers/{recognized.paper_id}/candidates/cnd_missing",
                headers=student_a,
                json={"node_ids": [NODE]},
            ).status_code
            == 404
        )
        standalone = client.post(
            "/v1/diagnosis/attempts",
            headers=student_a,
            json={
                "item_id": "standalone-1",
                "question_latex": QUESTION,
                "student_step_latex": WRONG_STEP,
                "teacher_mark": "incorrect",
                "node_ids": ["algebra"],
            },
        )
        assert standalone.status_code == 200
        assert DiagnosisDto.model_validate(standalone.json()).trace_id == str(
            traces.traces[-1].trace_id
        )

        # Advancing clock past paper retention expires the paper and rejects diagnosis with 404.
        calls_before_expiry = len(provider.requests)
        now += timedelta(days=7)
        assert (
            client.post(endpoint, headers=student_a, json={"node_ids": [NODE]}).status_code == 404
        )
        assert len(provider.requests) == calls_before_expiry


def test_reenrollment_consent_graph_cross_paper_and_unconfigured_storage(
    tmp_path: Path,
) -> None:
    now = datetime(2026, 6, 1, 10, 0, tzinfo=UTC)
    verifier = _Verifier()
    student = verifier.register("tok-a", "student-a", IdentityRole.STUDENT, date(2008, 1, 1))
    traces = InMemoryTraceSink()
    provider = FakeModelProvider(
        responses=[_recognition_payload(), _recognition_payload(), _diagnosis_response()]
    )
    graph = _FixedGraph(
        (
            KnowledgeNode(id=KnowledgeNodeId(PREREQ), title="Triangle Similarity"),
            KnowledgeNode(
                id=KnowledgeNodeId(NODE),
                title="Angle Bisector",
                prerequisite_ids=(KnowledgeNodeId(PREREQ),),
            ),
        )
    )
    app = create_app(
        Settings(duvi_content_db=tmp_path / "console.sqlite3"),
        identity_store=InMemoryIdentityStore(),
        identity_verifier=verifier,
        model_gateway=_make_gateway(provider, traces),
        paper_store=InMemoryPaperCaptureStore(),
        paper_assets=InMemoryPrivateAssetStore(),
        knowledge_graph=graph,
        clock=lambda: now,
    )

    with _open_client(app) as client:
        _grant(client, student, "Lin")

        # Capturing (unrecognized) paper returns 409 paper_not_confirmed.
        capturing = PaperDto.model_validate(
            client.post(
                "/v1/papers",
                headers=student,
                json={
                    "source": "homework",
                    "marking_status": "marked",
                    "device": "iOS",
                    "captured_at": now.isoformat(),
                },
            ).json()
        )
        cap_res = client.post(
            f"/v1/diagnosis/papers/{capturing.paper_id}/candidates/cnd_any",
            headers=student,
            json={"node_ids": [NODE]},
        )
        assert cap_res.status_code == 409
        assert cap_res.json()["detail"]["code"] == "paper_not_confirmed"

        p1 = _create_recognized_paper(client, student, now)
        p2 = _create_recognized_paper(client, student, now)
        assert (
            client.post(f"/v1/papers/{p1.paper_id}/confirm", headers=student, json={}).status_code
            == 200
        )
        assert (
            client.post(f"/v1/papers/{p2.paper_id}/confirm", headers=student, json={}).status_code
            == 200
        )
        q17 = next(c for c in p1.candidates if c.question_number == "17")
        endpoint = f"/v1/diagnosis/papers/{p1.paper_id}/candidates/{q17.candidate_id}"

        # Candidate from p2 cannot be diagnosed under p1; unknown graph node returns 422.
        assert (
            client.post(
                f"/v1/diagnosis/papers/{p1.paper_id}/candidates/{p2.candidates[0].candidate_id}",
                headers=student,
                json={"node_ids": [NODE]},
            ).status_code
            == 404
        )
        assert (
            client.post(
                endpoint, headers=student, json={"node_ids": ["math.unknown.topic"]}
            ).status_code
            == 422
        )

        ok = client.post(endpoint, headers=student, json={"node_ids": [NODE]})
        assert ok.status_code == 200
        assert ok.json()["trace_id"] == str(traces.traces[-1].trace_id)

        # Consent withdrawal blocks with 403; delete + re-enroll blocks old paper with 404.
        assert (
            client.put(
                "/v1/identity/me/consent",
                headers=student,
                json={"version": "1", "decision": "withdrawn"},
            ).status_code
            == 200
        )
        assert client.post(endpoint, headers=student, json={"node_ids": [NODE]}).status_code == 403
        assert client.delete("/v1/identity/me", headers=student).status_code == 200
        _grant(client, student, "Lin Reenrolled")
        assert client.post(endpoint, headers=student, json={"node_ids": [NODE]}).status_code == 404

    # Unconfigured durable paper store fails closed with 503.
    learning_store, _ = build_seed_stores()
    bare = FastAPI()
    bare.include_router(
        build_diagnosis_router(
            DiagnosisService(gateway=_make_gateway(FakeModelProvider()), mastery=learning_store),
            lambda: LearnerId("student-a"),
        )
    )
    with _open_client(bare) as client:
        res = client.post(
            "/v1/diagnosis/papers/ppr_1/candidates/cnd_1",
            json={"node_ids": [NODE]},
        )
        assert res.status_code == 503
        assert res.json()["detail"]["code"] == "paper_storage_unavailable"
