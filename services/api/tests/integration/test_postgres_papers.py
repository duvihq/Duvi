import os
from collections.abc import Generator, Iterator
from contextlib import contextmanager
from dataclasses import replace
from datetime import UTC, date, datetime, timedelta
from hashlib import sha256
from importlib.resources import files
from io import BytesIO
from pathlib import Path
from uuid import uuid4

import httpx
import psycopg
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from minio import Minio
from PIL import Image
from psycopg import sql
from psycopg.conninfo import make_conninfo
from psycopg.errors import CheckViolation
from pydantic import SecretStr

from duvi_api.application.model_gateway import ModelGateway
from duvi_api.application.paper_lifecycle import PaperLifecycleService
from duvi_api.application.student_identity import StudentIdentityService
from duvi_api.domain.model_adapter import ModelCallBounds
from duvi_api.domain.models import AssetKey, LearnerId
from duvi_api.domain.paper_capture import (
    CapturedPage,
    CaptureOrigin,
    PaperConflictError,
    PaperId,
    PaperMarkingStatus,
    PaperNotFoundError,
    PaperSource,
)
from duvi_api.domain.paper_state import attach_page, create_paper
from duvi_api.domain.persistence import AssetReference
from duvi_api.domain.student_identity import (
    IdentityPolicy,
    IdentityRole,
    Principal,
)
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.migrations import migrate
from duvi_api.infrastructure.model_fake import FakeModelProvider
from duvi_api.infrastructure.paper_storage import InMemoryPrivateAssetStore
from duvi_api.infrastructure.postgres_identity import PostgresIdentityStore
from duvi_api.infrastructure.postgres_papers import PostgresPaperCaptureStore
from duvi_api.interfaces.http.app import create_app
from duvi_api.interfaces.http.identity_schemas import IdentityExportDto
from duvi_api.interfaces.http.papers_schemas import PaperDto, PaperListDto, SignedAssetDto

STUDENT_A = Principal("student-a", frozenset({IdentityRole.STUDENT}), date(2008, 1, 1))
STUDENT_B = Principal("student-b", frozenset({IdentityRole.STUDENT}), date(2008, 2, 2))


class _TestVerifier:
    def verify(self, token: str) -> Principal | None:
        return {STUDENT_A.subject: STUDENT_A, STUDENT_B.subject: STUDENT_B}.get(token)


class _FlakyDeleter(InMemoryPrivateAssetStore):
    def __init__(self) -> None:
        super().__init__()
        self.fail_deletes = False

    def delete_object(self, ref: AssetReference) -> None:
        if self.fail_deletes:
            raise OSError("transient minio failure")
        super().delete_object(ref)


@contextmanager
def _open_client(app: FastAPI) -> Generator[httpx.Client]:
    with TestClient(app) as client:
        yield client


def _png(shade: int = 120) -> bytes:
    buffer = BytesIO()
    Image.new("RGB", (8, 8), (shade,) * 3).save(buffer, format="PNG")
    return buffer.getvalue()


def _payload() -> dict[str, object]:
    return {
        "candidates": [
            {
                "question_number": "1",
                "page_number": 1,
                "printed_text": "Triangle ABC angle sum.",
                "formula_latex": r"\angle A + \angle B + \angle C = 180^\circ",
                "student_handwriting_latex": r"\angle A = 60^\circ",
                "teacher_mark": "incorrect",
                "confidence": 0.94,
                "formula_confidence": 0.95,
                "handwriting_confidence": 0.92,
                "figures": [
                    {
                        "page_number": 1,
                        "description": "Triangle ABC diagram",
                        "status": "ok",
                        "confidence": 0.93,
                        "bbox": {"x": 0.0, "y": 0.0, "width": 0.5, "height": 0.5},
                    }
                ],
            }
        ],
        "warnings": ["slight page tilt"],
    }


@pytest.fixture
def papers_database() -> Iterator[str]:
    url = os.environ.get("DUVI_TEST_DATABASE_URL")
    if not url:
        pytest.skip("Set DUVI_TEST_DATABASE_URL to run PostgreSQL paper capture tests.")
    name = f"duvi_papers_test_{uuid4().hex}"
    with psycopg.connect(url, autocommit=True) as db:
        db.execute(sql.SQL("CREATE SCHEMA {}").format(sql.Identifier(name)))
        try:
            isolated = make_conninfo(url, options=f"-c search_path={name},public")
            assert "0004_paper_captures.sql" in migrate(isolated)
            assert migrate(isolated) == ()
            yield isolated
        finally:
            db.execute(sql.SQL("DROP SCHEMA {} CASCADE").format(sql.Identifier(name)))


def test_forward_migration_0004_preserves_existing_students() -> None:
    url = os.environ.get("DUVI_TEST_DATABASE_URL")
    if not url:
        pytest.skip("Set DUVI_TEST_DATABASE_URL to run PostgreSQL forward migration test.")
    name = f"duvi_fwd_test_{uuid4().hex}"
    resources = files("duvi_api.infrastructure").joinpath("sql")
    with psycopg.connect(url, autocommit=True) as admin:
        admin.execute(sql.SQL("CREATE SCHEMA {}").format(sql.Identifier(name)))
        try:
            isolated = make_conninfo(url, options=f"-c search_path={name},public")
            with psycopg.connect(isolated) as db:
                db.execute(
                    "CREATE TABLE duvi_migrations ("
                    "name text PRIMARY KEY, checksum text NOT NULL, "
                    "applied_at timestamptz NOT NULL DEFAULT now())"
                )
                for mig in (
                    "0001_learning.sql",
                    "0002_seed_concept_card.sql",
                    "0003_student_identity.sql",
                ):
                    source = resources.joinpath(mig).read_bytes()
                    db.execute(source)
                    db.execute(
                        "INSERT INTO duvi_migrations (name, checksum) VALUES (%s, %s)",
                        (mig, sha256(source).hexdigest()),
                    )
                db.execute(
                    "INSERT INTO student_identities "
                    "(student_subject, display_name, birthdate, updated_at) "
                    "VALUES ('legacy-student', 'Mei', '2008-05-01', now())"
                )
            assert migrate(isolated) == ("0004_paper_captures.sql",)
            assert migrate(isolated) == ()
            with PostgresIdentityStore(isolated).transaction() as records:
                legacy = records.get("legacy-student")
                assert legacy is not None
                assert legacy.display_name == "Mei"
                assert len(legacy.enrollment_id) == 36
        finally:
            admin.execute(sql.SQL("DROP SCHEMA {} CASCADE").format(sql.Identifier(name)))


def test_postgres_strict_owner_version_triggers_and_durable_purge_retries(
    papers_database: str,
) -> None:
    now = datetime(2026, 6, 1, 10, 0, tzinfo=UTC)
    id_store = PostgresIdentityStore(papers_database)
    paper_store = PostgresPaperCaptureStore(papers_database)
    assets = _FlakyDeleter()
    lifecycle = PaperLifecycleService(
        lifecycle_store=paper_store,
        purge_queue=paper_store,
        object_deleter=assets,
        retention_days=14,
        clock=lambda: now,
    )
    identity = StudentIdentityService(
        id_store,
        IdentityPolicy(14, "1", 30, 365),
        lambda: now,
        removal_listener=lifecycle,
    )
    prof_a = identity.save_profile(STUDENT_A, "Lin")
    prof_b = identity.save_profile(STUDENT_B, "Bo")

    p1 = create_paper(
        paper_id=PaperId("ppr_pg_1"),
        owner_id=LearnerId(STUDENT_A.subject),
        source=PaperSource.EXAM,
        marking_status=PaperMarkingStatus.MARKED,
        device="iPhone 15",
        captured_at=now,
        now=now,
        owner_enrollment_id=prof_a.enrollment_id,
    )
    paper_store.save(p1)
    assert paper_store.get(p1.paper_id) == p1

    # Duplicate v1 and stale/wrong-owner updates are rejected.
    with pytest.raises(PaperConflictError) as dup:
        paper_store.save(p1)
    assert dup.value.code == "paper_already_exists"

    with pytest.raises(PaperConflictError) as owner_err:
        paper_store.save(replace(p1, owner_id=LearnerId(STUDENT_B.subject), version=2))
    assert owner_err.value.code == "paper_owner_mismatch"

    with pytest.raises(PaperConflictError) as ver_err:
        paper_store.save(replace(p1, version=3))
    assert ver_err.value.code == "paper_version_conflict"

    # Attach page v1, then re-upload page v2 -> v1 automatically enqueued in paper_object_purges.
    ref_v1 = AssetReference(AssetKey("papers/hash/ppr_pg_1/pages/page-01.png"), 1)
    ref_v2 = AssetReference(AssetKey("papers/hash/ppr_pg_1/pages/page-01.png"), 2)
    assets.put_object(ref_v1, b"v1", "image/png")
    assets.put_object(ref_v2, b"v2", "image/png")
    page_v1 = CapturedPage(
        page_number=1,
        asset=ref_v1,
        content_type="image/png",
        byte_size=2,
        sha256="a" * 64,
        width=8,
        height=8,
        origin=CaptureOrigin.CAMERA,
        captured_at=now,
        device="iPhone 15",
    )
    p2 = attach_page(p1, page_v1, now=now)
    paper_store.save(p2)

    p3 = attach_page(p2, replace(page_v1, asset=ref_v2), now=now)
    paper_store.save(p3)
    assert paper_store.count_pending_purges() == 1

    # Database trigger rejects raw SQL owner transfer and non-increasing page asset version.
    with psycopg.connect(papers_database) as db, pytest.raises(CheckViolation):
        db.execute(
            "UPDATE paper_captures SET owner_id = %s, owner_enrollment_id = %s, version = 4 "
            "WHERE paper_id = %s",
            (STUDENT_B.subject, prof_b.enrollment_id, str(p1.paper_id)),
        )
    with psycopg.connect(papers_database) as db, pytest.raises(CheckViolation):
        db.execute(
            "UPDATE paper_pages SET asset_version = 2 WHERE paper_id = %s AND page_number = 1",
            (str(p1.paper_id),),
        )

    # Simulate object storage outage during profile deletion -> DB cascades & enqueues ref_v2.
    assets.fail_deletes = True
    identity.delete_profile(STUDENT_A)
    assert paper_store.get(p1.paper_id) is None
    assert paper_store.count_pending_purges() == 2

    # In-flight stale update after deletion never resurrects the paper.
    with pytest.raises(PaperNotFoundError):
        paper_store.save(replace(p3, version=4))

    # Re-enroll same student: gets new enrollment_id, cannot create paper under old enrollment_id.
    re_enrolled = identity.save_profile(STUDENT_A, "Lin Again")
    assert re_enrolled.enrollment_id != prof_a.enrollment_id
    with pytest.raises(PaperNotFoundError):
        paper_store.save(
            create_paper(
                paper_id=PaperId("ppr_stale_enr"),
                owner_id=LearnerId(STUDENT_A.subject),
                source=PaperSource.PRACTICE,
                marking_status=PaperMarkingStatus.UNMARKED,
                device="iOS",
                captured_at=now,
                now=now,
                owner_enrollment_id=prof_a.enrollment_id,
            )
        )

    # Restart lifecycle worker after storage recovers -> drains both queued purges durably.
    assets.fail_deletes = False
    now += timedelta(seconds=31)
    restarted_store = PostgresPaperCaptureStore(papers_database)
    restarted_lifecycle = PaperLifecycleService(
        lifecycle_store=restarted_store,
        purge_queue=restarted_store,
        object_deleter=assets,
        retention_days=14,
        clock=lambda: now,
    )
    report = restarted_lifecycle.run_maintenance()
    assert report.purge.purged == 2
    assert report.purge.remaining == 0
    assert assets.get_object(ref_v1) is None
    assert assets.get_object(ref_v2) is None


def test_postgres_and_minio_full_http_lifecycle_restart_export_and_purge(
    papers_database: str, tmp_path: Path
) -> None:
    minio_endpoint = os.environ.get("DUVI_TEST_MINIO_ENDPOINT")
    if not minio_endpoint:
        pytest.skip("Set DUVI_TEST_MINIO_ENDPOINT to run the Postgres + MinIO HTTP test.")
    bucket = f"duvi-papers-{uuid4().hex}"
    access_key = os.environ.get("STORAGE_ACCESS_KEY_ID", "duvi_minio_dev")
    secret_key = os.environ.get("STORAGE_SECRET_ACCESS_KEY", "duvi_minio_dev_secret")
    admin = Minio(minio_endpoint, access_key=access_key, secret_key=secret_key, secure=False)
    admin.make_bucket(bucket)
    student = {"Authorization": f"Bearer {STUDENT_A.subject}"}
    now = datetime(2026, 6, 1, 10, 0, tzinfo=UTC)
    settings = Settings(
        database_url=SecretStr(papers_database),
        duvi_content_db=tmp_path / "console.sqlite3",
        storage_endpoint=minio_endpoint,
        storage_bucket=bucket,
        storage_access_key_id=SecretStr(access_key),
        storage_secret_access_key=SecretStr(secret_key),
        storage_secure=False,
        duvi_paper_retention_days=30,
    )
    gateway = ModelGateway(
        provider=FakeModelProvider(responses=[_payload()]),
        default_bounds=ModelCallBounds(backoff_base_seconds=0.0, backoff_max_seconds=0.0),
    )

    try:
        # First app instance: enroll, create paper, upload v1 + v2, recognize, confirm.
        app1 = create_app(
            settings,
            identity_verifier=_TestVerifier(),
            model_gateway=gateway,
            clock=lambda: now,
        )
        with _open_client(app1) as client:
            assert (
                client.put(
                    "/v1/identity/me", headers=student, json={"display_name": "Lin"}
                ).status_code
                == 200
            )
            assert (
                client.put(
                    "/v1/identity/me/consent",
                    headers=student,
                    json={"version": "1", "decision": "granted"},
                ).status_code
                == 200
            )
            created = PaperDto.model_validate(
                client.post(
                    "/v1/papers",
                    headers=student,
                    json={
                        "source": "exam",
                        "marking_status": "marked",
                        "device": "iPhone 15",
                        "captured_at": now.isoformat(),
                    },
                ).json()
            )
            p_v1 = PaperDto.model_validate(
                client.put(
                    f"/v1/papers/{created.paper_id}/pages/1",
                    headers={**student, "Content-Type": "image/png"},
                    content=_png(80),
                ).json()
            )
            v1_obj = f"v1/{p_v1.pages[0].asset.asset_key}"
            p_v2 = PaperDto.model_validate(
                client.put(
                    f"/v1/papers/{created.paper_id}/pages/1",
                    headers={**student, "Content-Type": "image/png"},
                    content=_png(150),
                ).json()
            )
            assert p_v2.pages[0].asset.version == 2
            # Superseded v1 object is already purged from MinIO.
            remaining_names = {
                obj.object_name for obj in admin.list_objects(bucket, recursive=True)
            }
            assert v1_obj not in remaining_names
            assert f"v2/{p_v2.pages[0].asset.asset_key}" in remaining_names

            recognized = PaperDto.model_validate(
                client.post(f"/v1/papers/{created.paper_id}/recognize", headers=student).json()
            )
            confirmed = PaperDto.model_validate(
                client.post(
                    f"/v1/papers/{created.paper_id}/confirm", headers=student, json={}
                ).json()
            )
            assert confirmed.status == "confirmed"
            fig_asset = recognized.candidates[0].figure_asset_keys[0]

        # Restart app: verify paper, figure signed URL, export, delete profile, and MinIO purge.
        app2 = create_app(
            settings,
            identity_verifier=_TestVerifier(),
            model_gateway=gateway,
            clock=lambda: now,
        )
        with _open_client(app2) as client:
            fetched = PaperDto.model_validate(
                client.get(f"/v1/papers/{created.paper_id}", headers=student).json()
            )
            assert fetched.status == "confirmed"
            assert fetched.version == confirmed.version

            signed = SignedAssetDto.model_validate(
                client.get(
                    f"/v1/papers/{created.paper_id}/assets/sign",
                    headers=student,
                    params={"asset_key": fig_asset.asset_key, "version": fig_asset.version},
                ).json()
            )
            assert httpx.get(signed.read_url).status_code == 200
            assert httpx.get(signed.read_url.split("?")[0]).status_code == 403

            exported = IdentityExportDto.model_validate(
                client.get("/v1/identity/me/export", headers=student).json()
            )
            assert [p.paper_id for p in exported.papers] == [created.paper_id]

            assert client.delete("/v1/identity/me", headers=student).status_code == 200
            assert list(admin.list_objects(bucket, recursive=True)) == []

            # Re-enroll same student: zero old papers visible.
            assert (
                client.put(
                    "/v1/identity/me", headers=student, json={"display_name": "Lin"}
                ).status_code
                == 200
            )
            assert (
                client.put(
                    "/v1/identity/me/consent",
                    headers=student,
                    json={"version": "1", "decision": "granted"},
                ).status_code
                == 200
            )
            assert (
                PaperListDto.model_validate(client.get("/v1/papers", headers=student).json()).papers
                == []
            )
            assert client.get(f"/v1/papers/{created.paper_id}", headers=student).status_code == 404
    finally:
        for obj in admin.list_objects(bucket, recursive=True):
            if obj.object_name is not None:
                admin.remove_object(bucket, obj.object_name)
        admin.remove_bucket(bucket)
