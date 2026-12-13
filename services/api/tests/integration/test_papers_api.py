from collections.abc import Generator, Iterator
from contextlib import contextmanager
from datetime import UTC, date, datetime, timedelta
from io import BytesIO
from pathlib import Path

import httpx
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from PIL import Image

from duvi_api.application.model_gateway import ModelGateway
from duvi_api.domain.model_adapter import ModelCallBounds
from duvi_api.domain.student_identity import IdentityRole, Principal
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.identity_memory import InMemoryIdentityStore
from duvi_api.infrastructure.model_fake import FakeModelProvider
from duvi_api.infrastructure.paper_storage import (
    InMemoryPaperCaptureStore,
    InMemoryPrivateAssetStore,
)
from duvi_api.interfaces.http.app import create_app
from duvi_api.interfaces.http.papers_schemas import PaperDto, PaperListDto, SignedAssetDto

CAPTURED_AT = "2026-12-13T09:15:00Z"


class _TokenVerifier:
    def __init__(self) -> None:
        self._principals: dict[str, Principal] = {}

    def register(
        self, token: str, subject: str, role: IdentityRole, birthdate: date | None = None
    ) -> dict[str, str]:
        self._principals[token] = Principal(subject, frozenset({role}), birthdate)
        return {"Authorization": f"Bearer {token}"}

    def verify(self, token: str) -> Principal | None:
        return self._principals.get(token)


def _png(shade: int = 100) -> bytes:
    buf = BytesIO()
    Image.new("RGB", (8, 8), (shade, shade, shade)).save(buf, format="PNG")
    return buf.getvalue()


def _two_page_payload(*, include_corrupted: bool = True) -> dict[str, object]:
    candidates: list[dict[str, object]] = []
    for num in range(1, 20):
        page_number = 1 if num <= 10 else 2
        figures: list[dict[str, object]] = []
        confidence = 0.94
        if num == 17:
            figures.append(
                {
                    "page_number": 2,
                    "description": "Triangle ABC with angle bisector AD",
                    "status": "ok",
                    "confidence": 0.93,
                    "bbox": {"x": 0.1, "y": 0.1, "width": 0.5, "height": 0.5},
                }
            )
        if num == 18 and include_corrupted:
            confidence = 0.72
            figures.append(
                {
                    "page_number": 2,
                    "description": "Blurred auxiliary figure",
                    "status": "corrupted",
                    "confidence": 0.31,
                    "bbox": None,
                }
            )
        candidates.append(
            {
                "question_number": str(num),
                "page_number": page_number,
                "printed_text": f"Self-authored math question {num}.",
                "formula_latex": rf"a_{{{num}}} = {num} + 1",
                "student_handwriting_latex": rf"a_{{{num}}} = {num}",
                "teacher_mark": "incorrect" if num in {17, 18} else "correct",
                "confidence": confidence,
                "formula_confidence": confidence,
                "handwriting_confidence": confidence,
                "figures": figures,
            }
        )
    return {"candidates": candidates}


def _grant_student(client: httpx.Client, headers: dict[str, str], name: str) -> None:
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


@pytest.fixture
def papers_api(
    tmp_path: Path,
) -> Iterator[tuple[httpx.Client, _TokenVerifier, FakeModelProvider]]:
    verifier = _TokenVerifier()
    provider = FakeModelProvider(responses=[_two_page_payload()])
    gateway = ModelGateway(
        provider=provider,
        default_bounds=ModelCallBounds(
            max_retries=1, backoff_base_seconds=0.0, backoff_max_seconds=0.0
        ),
    )
    settings = Settings(duvi_content_db=tmp_path / "console.sqlite3")
    app = create_app(
        settings,
        identity_store=InMemoryIdentityStore(),
        identity_verifier=verifier,
        model_gateway=gateway,
        paper_store=InMemoryPaperCaptureStore(),
        paper_assets=InMemoryPrivateAssetStore(),
    )
    with TestClient(app) as client:
        yield client, verifier, provider


def test_two_page_19_question_workflow_with_edit_corrupted_gate_and_confirm(
    papers_api: tuple[httpx.Client, _TokenVerifier, FakeModelProvider],
) -> None:
    client, verifier, _ = papers_api
    adult_birth = datetime.now(UTC).date() - timedelta(days=365 * 16)
    student = verifier.register("tok-a", "student-a", IdentityRole.STUDENT, adult_birth)
    _grant_student(client, student, "Lin")

    create_res = client.post(
        "/v1/papers",
        headers=student,
        json={
            "source": "exam",
            "marking_status": "marked",
            "device": "iPhone 15 / iOS 18",
            "captured_at": CAPTURED_AT,
        },
    )
    assert create_res.status_code == 201
    assert create_res.headers["Cache-Control"] == "no-store"
    paper = PaperDto.model_validate(create_res.json())
    assert paper.status == "capturing"
    assert paper.is_ready_for_diagnosis is False

    # Upload page 2 first, verify gap blocks recognition until page 1 arrives.
    p2_res = client.put(
        f"/v1/papers/{paper.paper_id}/pages/2",
        headers={**student, "Content-Type": "image/png"},
        params={"origin": "gallery"},
        content=_png(140),
    )
    assert p2_res.status_code == 200
    gap_res = client.post(f"/v1/papers/{paper.paper_id}/recognize", headers=student)
    assert gap_res.status_code == 409
    assert gap_res.json()["detail"]["code"] == "page_order_gap"

    p1_res = client.put(
        f"/v1/papers/{paper.paper_id}/pages/1",
        headers={**student, "Content-Type": "image/png"},
        params={"origin": "camera"},
        content=_png(80),
    )
    assert p1_res.status_code == 200
    uploaded = PaperDto.model_validate(p1_res.json())
    assert [p.page_number for p in uploaded.pages] == [1, 2]
    assert [p.origin for p in uploaded.pages] == ["camera", "gallery"]

    rec_res = client.post(f"/v1/papers/{paper.paper_id}/recognize", headers=student)
    assert rec_res.status_code == 200
    recognized = PaperDto.model_validate(rec_res.json())
    assert recognized.status == "needs_confirmation"
    assert recognized.is_ready_for_diagnosis is False
    assert len(recognized.candidates) == 19
    assert recognized.recognition is not None
    assert recognized.recognition.available is True
    assert recognized.recognition.trace_id.startswith("trc_")

    q17 = next(c for c in recognized.candidates if c.question_number == "17")
    q18 = next(c for c in recognized.candidates if c.question_number == "18")
    assert len(q17.figure_asset_keys) == 1
    assert q18.review_state == "needs_review"
    assert "corrupted_figure" in q18.review_reasons

    # Edit q17 transcription while preserving exact original formula.
    edit_res = client.patch(
        f"/v1/papers/{paper.paper_id}/candidates/{q17.candidate_id}",
        headers=student,
        json={"formula_latex": r"\frac{AB}{AC} = \frac{3}{5}"},
    )
    assert edit_res.status_code == 200
    edited_paper = PaperDto.model_validate(edit_res.json())
    edited_q17 = next(c for c in edited_paper.candidates if c.candidate_id == q17.candidate_id)
    assert edited_q17.is_edited is True
    assert edited_q17.original_formula_latex == "a_{17} = 17 + 1"
    assert edited_q17.formula_latex == r"\frac{AB}{AC} = \frac{3}{5}"

    # Confirming without explicitly reviewing corrupted q18 is blocked.
    blocked = client.post(f"/v1/papers/{paper.paper_id}/confirm", headers=student, json={})
    assert blocked.status_code == 409
    assert blocked.json()["detail"]["code"] == "confirmation_review_required"
    assert q18.candidate_id in blocked.json()["detail"]["unreviewed_candidate_ids"]

    # Explicit confirmation succeeds once q18 is acknowledged.
    confirm_res = client.post(
        f"/v1/papers/{paper.paper_id}/confirm",
        headers=student,
        json={"reviewed_candidate_ids": [q18.candidate_id], "source": "homework"},
    )
    assert confirm_res.status_code == 200
    confirmed = PaperDto.model_validate(confirm_res.json())
    assert confirmed.status == "confirmed"
    assert confirmed.is_ready_for_diagnosis is True
    assert confirmed.source == "homework"
    assert confirmed.confirmed_at is not None

    # Signed private URL works for owned figure asset, fails for foreign key.
    fig_asset = q17.figure_asset_keys[0]
    sign_res = client.get(
        f"/v1/papers/{paper.paper_id}/assets/sign",
        headers=student,
        params={"asset_key": fig_asset.asset_key, "version": fig_asset.version},
    )
    assert sign_res.status_code == 200
    assert sign_res.headers["Cache-Control"] == "no-store"
    signed = SignedAssetDto.model_validate(sign_res.json())
    assert fig_asset.asset_key in signed.read_url

    bad_asset = client.get(
        f"/v1/papers/{paper.paper_id}/assets/sign",
        headers=student,
        params={"asset_key": "papers/other/ppr_x/pages/page-01.png", "version": 1},
    )
    assert bad_asset.status_code == 404

    # Confirmed paper rejects further uploads and edits.
    assert (
        client.patch(
            f"/v1/papers/{paper.paper_id}/candidates/{q17.candidate_id}",
            headers=student,
            json={"printed_text": "late"},
        ).status_code
        == 409
    )


def test_per_request_consent_and_student_ownership_enforcement(
    papers_api: tuple[httpx.Client, _TokenVerifier, FakeModelProvider],
) -> None:
    client, verifier, _ = papers_api
    adult_birth = datetime.now(UTC).date() - timedelta(days=365 * 16)
    minor_birth = datetime.now(UTC).date() - timedelta(days=365 * 12)
    student_a = verifier.register("tok-a", "student-a", IdentityRole.STUDENT, adult_birth)
    student_b = verifier.register("tok-b", "student-b", IdentityRole.STUDENT, adult_birth)
    minor = verifier.register("tok-minor", "minor-1", IdentityRole.STUDENT, minor_birth)
    guardian = verifier.register("tok-guard", "guardian-1", IdentityRole.GUARDIAN, None)

    create_body = {
        "source": "exam",
        "marking_status": "marked",
        "device": "iOS",
        "captured_at": CAPTURED_AT,
    }
    assert client.post("/v1/papers", json=create_body).status_code == 401
    assert client.post("/v1/papers", headers=guardian, json=create_body).status_code == 403
    assert client.post("/v1/papers", headers=student_a, json=create_body).status_code == 404

    # Minor without guardian consent is blocked.
    assert (
        client.put("/v1/identity/me", headers=minor, json={"display_name": "Kai"}).status_code
        == 200
    )
    assert client.post("/v1/papers", headers=minor, json=create_body).status_code == 403

    _grant_student(client, student_a, "Lin")
    _grant_student(client, student_b, "Bo")

    # Spoofed owner_id / learner_id rejected by strict schema.
    assert (
        client.post(
            "/v1/papers", headers=student_a, json={**create_body, "learner_id": "student-b"}
        ).status_code
        == 422
    )

    paper_id = client.post("/v1/papers", headers=student_a, json=create_body).json()["paper_id"]
    p1 = client.put(
        f"/v1/papers/{paper_id}/pages/1",
        headers={**student_a, "Content-Type": "image/png"},
        content=_png(),
    )
    assert p1.status_code == 200
    asset_key = p1.json()["pages"][0]["asset"]["asset_key"]

    # Student B cannot view, list, upload, recognize, or sign Student A's paper.
    assert (
        PaperListDto.model_validate(client.get("/v1/papers", headers=student_b).json()).papers == []
    )
    assert client.get(f"/v1/papers/{paper_id}", headers=student_b).status_code == 404
    assert (
        client.put(
            f"/v1/papers/{paper_id}/pages/1",
            headers={**student_b, "Content-Type": "image/png"},
            content=_png(),
        ).status_code
        == 404
    )
    assert client.post(f"/v1/papers/{paper_id}/recognize", headers=student_b).status_code == 404
    assert (
        client.get(
            f"/v1/papers/{paper_id}/assets/sign",
            headers=student_b,
            params={"asset_key": asset_key, "version": 1},
        ).status_code
        == 404
    )

    # Withdrawing consent immediately blocks every subsequent paper route.
    assert (
        client.put(
            "/v1/identity/me/consent",
            headers=student_a,
            json={"version": "1", "decision": "withdrawn"},
        ).status_code
        == 200
    )
    assert client.get(f"/v1/papers/{paper_id}", headers=student_a).status_code == 403
    assert client.post(f"/v1/papers/{paper_id}/recognize", headers=student_a).status_code == 403
    assert (
        client.get(
            f"/v1/papers/{paper_id}/assets/sign",
            headers=student_a,
            params={"asset_key": asset_key, "version": 1},
        ).status_code
        == 403
    )


@contextmanager
def _open_client(app: FastAPI) -> Generator[httpx.Client]:
    with TestClient(app) as client:
        yield client


def test_upload_validation_and_degraded_manual_fallback_over_http(tmp_path: Path) -> None:
    verifier = _TokenVerifier()
    adult_birth = datetime.now(UTC).date() - timedelta(days=365 * 16)
    student = verifier.register("tok-a", "student-a", IdentityRole.STUDENT, adult_birth)
    gateway = ModelGateway(
        provider=FakeModelProvider(),
        default_bounds=ModelCallBounds(
            max_retries=0, backoff_base_seconds=0.0, backoff_max_seconds=0.0
        ),
    )
    app = create_app(
        Settings(duvi_content_db=tmp_path / "console.sqlite3"),
        identity_store=InMemoryIdentityStore(),
        identity_verifier=verifier,
        model_gateway=gateway,
        paper_store=InMemoryPaperCaptureStore(),
        paper_assets=InMemoryPrivateAssetStore(),
    )
    with _open_client(app) as client:
        _grant_student(client, student, "Lin")
        paper_id = client.post(
            "/v1/papers",
            headers=student,
            json={
                "source": "homework",
                "marking_status": "unmarked",
                "device": "iOS",
                "captured_at": CAPTURED_AT,
            },
        ).json()["paper_id"]

        assert (
            client.put(
                f"/v1/papers/{paper_id}/pages/1",
                headers={**student, "Content-Type": "application/pdf"},
                content=b"%PDF-1.7",
            ).status_code
            == 415
        )
        assert (
            client.put(
                f"/v1/papers/{paper_id}/pages/1",
                headers={**student, "Content-Type": "image/png"},
                content=b"not-a-png",
            ).status_code
            == 422
        )
        assert (
            client.put(
                f"/v1/papers/{paper_id}/pages/1",
                headers={**student, "Content-Type": "image/png"},
                content=b"",
            ).status_code
            == 422
        )
        assert (
            client.put(
                f"/v1/papers/{paper_id}/pages/1",
                headers={**student, "Content-Type": "image/png"},
                content=b"\x89PNG" + b"\x00" * (8 * 1024 * 1024),
            ).status_code
            == 413
        )
        assert (
            client.put(
                f"/v1/papers/{paper_id}/pages/1",
                headers={**student, "Content-Type": "image/png"},
                content=_png(),
            ).status_code
            == 200
        )

        degraded = PaperDto.model_validate(
            client.post(f"/v1/papers/{paper_id}/recognize", headers=student).json()
        )
        assert degraded.status == "needs_confirmation"
        assert degraded.recognition is not None
        assert degraded.recognition.available is False
        assert degraded.recognition.degraded is True
        assert degraded.candidates == []

        assert (
            client.post(f"/v1/papers/{paper_id}/confirm", headers=student, json={}).status_code
            == 409
        )

        add_res = client.post(
            f"/v1/papers/{paper_id}/candidates",
            headers=student,
            json={
                "question_number": "1",
                "page_number": 1,
                "printed_text": "Manual fallback question.",
                "formula_latex": "x^2 = 9",
                "student_handwriting_latex": "x = 3",
                "teacher_mark": "incorrect",
            },
        )
        assert add_res.status_code == 201
        confirm_res = client.post(f"/v1/papers/{paper_id}/confirm", headers=student, json={})
        assert confirm_res.status_code == 200
        assert confirm_res.json()["status"] == "confirmed"
