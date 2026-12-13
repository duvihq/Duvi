from collections.abc import Generator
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
from duvi_api.domain.models import AssetKey
from duvi_api.domain.persistence import AssetReference
from duvi_api.domain.student_identity import IdentityRole, Principal
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.identity_memory import InMemoryIdentityStore
from duvi_api.infrastructure.model_fake import FakeModelProvider
from duvi_api.infrastructure.paper_storage import (
    InMemoryPaperCaptureStore,
    InMemoryPrivateAssetStore,
)
from duvi_api.interfaces.http.app import create_app
from duvi_api.interfaces.http.identity_schemas import IdentityExportDto
from duvi_api.interfaces.http.papers_schemas import PaperDto, PaperListDto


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


class _ToggleableAssetStore(InMemoryPrivateAssetStore):
    def __init__(self) -> None:
        super().__init__()
        self.fail_deletes = False

    def delete_object(self, ref: AssetReference) -> None:
        if self.fail_deletes:
            raise OSError("object storage temporarily unreachable")
        super().delete_object(ref)


def _png(shade: int = 110) -> bytes:
    buffer = BytesIO()
    Image.new("RGB", (8, 8), (shade,) * 3).save(buffer, format="PNG")
    return buffer.getvalue()


def _recognition_payload() -> dict[str, object]:
    return {
        "candidates": [
            {
                "question_number": "1",
                "page_number": 1,
                "printed_text": "Solve 2x = 6.",
                "formula_latex": "2x = 6",
                "student_handwriting_latex": "x = 4",
                "teacher_mark": "incorrect",
                "confidence": 0.95,
                "formula_confidence": 0.96,
                "handwriting_confidence": 0.94,
                "figures": [
                    {
                        "page_number": 1,
                        "description": "Number line diagram",
                        "status": "ok",
                        "confidence": 0.91,
                        "bbox": {"x": 0.0, "y": 0.0, "width": 0.5, "height": 0.5},
                    }
                ],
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


def test_app_fails_closed_when_database_or_object_storage_is_unconfigured(tmp_path: Path) -> None:
    verifier = _Verifier()
    adult_birth = date(2008, 1, 1)
    student = verifier.register("tok-a", "student-a", IdentityRole.STUDENT, adult_birth)

    # Auth enabled without DATABASE_URL fails fast on startup.
    with pytest.raises(ValueError, match="DATABASE_URL"):
        create_app(
            Settings(duvi_content_db=tmp_path / "console.sqlite3"),
            identity_verifier=verifier,
        )

    # Injected identity store without DATABASE_URL or paper_store also fails fast.
    with pytest.raises(ValueError, match="DATABASE_URL"):
        create_app(
            Settings(duvi_content_db=tmp_path / "console.sqlite3"),
            identity_store=InMemoryIdentityStore(),
            identity_verifier=verifier,
        )

    # Configured paper store without STORAGE_* fails closed with 503 on every /v1/papers route.
    app = create_app(
        Settings(duvi_content_db=tmp_path / "console.sqlite3"),
        identity_store=InMemoryIdentityStore(),
        identity_verifier=verifier,
        paper_store=InMemoryPaperCaptureStore(),
    )
    with _open_client(app) as client:
        # Unauthenticated still gets 401; unconsented still gets 403.
        assert client.get("/v1/papers").status_code == 401
        assert (
            client.put("/v1/identity/me", headers=student, json={"display_name": "Lin"}).status_code
            == 200
        )
        assert client.get("/v1/papers", headers=student).status_code == 403
        _grant(client, student, "Lin")

        list_res = client.get("/v1/papers", headers=student)
        assert list_res.status_code == 503
        assert list_res.json()["detail"]["code"] == "paper_storage_unavailable"

        create_res = client.post(
            "/v1/papers",
            headers=student,
            json={
                "source": "exam",
                "marking_status": "marked",
                "device": "iOS",
                "captured_at": "2026-12-13T09:15:00Z",
            },
        )
        assert create_res.status_code == 503
        assert create_res.json()["detail"]["code"] == "paper_storage_unavailable"


def test_export_retention_profile_deletion_retry_and_re_enrollment_over_http(
    tmp_path: Path,
) -> None:
    now = datetime(2026, 6, 1, 10, 0, tzinfo=UTC)
    verifier = _Verifier()
    student = verifier.register("tok-a", "student-a", IdentityRole.STUDENT, date(2008, 1, 1))
    other = verifier.register("tok-b", "student-b", IdentityRole.STUDENT, date(2008, 1, 1))

    paper_store = InMemoryPaperCaptureStore()
    assets = _ToggleableAssetStore()
    gateway = ModelGateway(
        provider=FakeModelProvider(responses=[_recognition_payload(), _recognition_payload()]),
        default_bounds=ModelCallBounds(backoff_base_seconds=0.0, backoff_max_seconds=0.0),
    )
    app = create_app(
        Settings(
            duvi_content_db=tmp_path / "console.sqlite3",
            duvi_identity_retention_days=30,
            duvi_paper_retention_days=7,
        ),
        identity_store=InMemoryIdentityStore(),
        identity_verifier=verifier,
        model_gateway=gateway,
        paper_store=paper_store,
        paper_assets=assets,
        clock=lambda: now,
    )

    with _open_client(app) as client:
        _grant(client, student, "Lin")
        _grant(client, other, "Bo")

        policy = client.get("/v1/identity/policy", headers=student).json()
        assert policy["paper_retention_days"] == 7

        create_body = {
            "source": "exam",
            "marking_status": "marked",
            "device": "iPhone 15",
            "captured_at": now.isoformat(),
        }
        p1 = PaperDto.model_validate(
            client.post("/v1/papers", headers=student, json=create_body).json()
        )
        assert p1.version == 1
        p1 = PaperDto.model_validate(
            client.put(
                f"/v1/papers/{p1.paper_id}/pages/1",
                headers={**student, "Content-Type": "image/png"},
                content=_png(90),
            ).json()
        )
        assert p1.version == 2
        p1 = PaperDto.model_validate(
            client.post(f"/v1/papers/{p1.paper_id}/recognize", headers=student).json()
        )
        assert p1.version == 3
        p1_page_ref = p1.pages[0].asset
        p1_fig_ref = p1.candidates[0].figure_asset_keys[0]

        # Student B cannot delete Student A's paper.
        assert client.delete(f"/v1/papers/{p1.paper_id}", headers=other).status_code == 404

        # Export includes papers even after consent is withdrawn, and does not extend expiry.
        assert (
            client.put(
                "/v1/identity/me/consent",
                headers=student,
                json={"version": "1", "decision": "withdrawn"},
            ).status_code
            == 200
        )
        assert client.get("/v1/papers", headers=student).status_code == 403
        exported = IdentityExportDto.model_validate(
            client.get("/v1/identity/me/export", headers=student).json()
        )
        assert [p.paper_id for p in exported.papers] == [p1.paper_id]
        assert exported.papers[0].pages[0].asset.asset_key == p1_page_ref.asset_key

        # Advance past paper retention (7 days) without modifying paper -> expires & purges.
        now += timedelta(days=7)
        exported_after = IdentityExportDto.model_validate(
            client.get("/v1/identity/me/export", headers=student).json()
        )
        assert exported_after.papers == []
        assert app.state.paper_lifecycle.purge_pending_objects().purged == 2

        # Re-grant consent, create a second paper, and simulate outage during profile delete.
        assert (
            client.put(
                "/v1/identity/me/consent",
                headers=student,
                json={"version": "1", "decision": "granted"},
            ).status_code
            == 200
        )
        p2 = PaperDto.model_validate(
            client.post("/v1/papers", headers=student, json=create_body).json()
        )
        p2 = PaperDto.model_validate(
            client.put(
                f"/v1/papers/{p2.paper_id}/pages/1",
                headers={**student, "Content-Type": "image/png"},
                content=_png(150),
            ).json()
        )
        p2_asset = AssetReference(
            asset_key=AssetKey(p2.pages[0].asset.asset_key),
            version=p2.pages[0].asset.version,
        )
        assets.fail_deletes = True
        assert client.delete("/v1/identity/me", headers=student).status_code == 200
        assert paper_store.count_pending_purges() == 1
        assert assets.get_object(p2_asset) is not None

        # Re-enroll same student subject immediately while old object purge is still pending.
        _grant(client, student, "Lin Reenrolled")
        assert (
            PaperListDto.model_validate(client.get("/v1/papers", headers=student).json()).papers
            == []
        )
        assert client.get(f"/v1/papers/{p2.paper_id}", headers=student).status_code == 404
        assert (
            client.get(
                f"/v1/papers/{p2.paper_id}/assets/sign",
                headers=student,
                params={"asset_key": p2.pages[0].asset.asset_key, "version": 1},
            ).status_code
            == 404
        )
        re_export = IdentityExportDto.model_validate(
            client.get("/v1/identity/me/export", headers=student).json()
        )
        assert re_export.papers == []

        # Create a brand new paper under the new enrollment.
        p3 = PaperDto.model_validate(
            client.post("/v1/papers", headers=student, json=create_body).json()
        )
        p3 = PaperDto.model_validate(
            client.put(
                f"/v1/papers/{p3.paper_id}/pages/1",
                headers={**student, "Content-Type": "image/png"},
                content=_png(200),
            ).json()
        )
        p3_asset = AssetReference(
            asset_key=AssetKey(p3.pages[0].asset.asset_key),
            version=p3.pages[0].asset.version,
        )

        # Object storage recovers; maintenance retries and purges ONLY old p2 object, keeping p3!
        assets.fail_deletes = False
        now += timedelta(seconds=31)
        report = app.state.paper_lifecycle.run_maintenance()
        assert report.purge.purged == 1
        assert report.purge.remaining == 0
        assert assets.get_object(p2_asset) is None
        assert assets.get_object(p3_asset) is not None
        assert p1_fig_ref.asset_key != p3.pages[0].asset.asset_key
