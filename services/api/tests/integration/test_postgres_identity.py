import os
from collections.abc import Generator, Iterator
from contextlib import contextmanager
from datetime import UTC, date, datetime, timedelta
from pathlib import Path
from uuid import uuid4

import httpx
import psycopg
import pytest
from fastapi.testclient import TestClient
from psycopg import sql
from psycopg.conninfo import make_conninfo
from pydantic import SecretStr

from duvi_api.application.student_identity import StudentIdentityService
from duvi_api.domain.student_identity import IdentityPolicy, IdentityRole, Principal
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.migrations import migrate
from duvi_api.infrastructure.postgres_identity import PostgresIdentityStore
from duvi_api.interfaces.http.app import create_app
from duvi_api.interfaces.http.identity_schemas import GuardianInviteDto, LinkedStudentDto

PREFIX = "/v1/identity"
STUDENT = Principal(
    "student", frozenset({IdentityRole.STUDENT}), date.today() - timedelta(days=365 * 12)
)
GUARDIAN = Principal("guardian", frozenset({IdentityRole.GUARDIAN}), None)


class _TestVerifier:
    def verify(self, token: str) -> Principal | None:
        return {STUDENT.subject: STUDENT, GUARDIAN.subject: GUARDIAN}.get(token)


@contextmanager
def _running_app(settings: Settings) -> Generator[httpx.Client]:
    with TestClient(create_app(settings, identity_verifier=_TestVerifier())) as client:
        yield client


@pytest.fixture
def identity_database() -> Iterator[str]:
    url = os.environ.get("DUVI_TEST_DATABASE_URL")
    if not url:
        pytest.skip("Set DUVI_TEST_DATABASE_URL to run the PostgreSQL identity tests.")
    name = f"duvi_identity_test_{uuid4().hex}"
    with psycopg.connect(url, autocommit=True) as db:
        db.execute(sql.SQL("CREATE SCHEMA {}").format(sql.Identifier(name)))
        try:
            isolated = make_conninfo(url, options=f"-c search_path={name},public")
            assert "0003_student_identity.sql" in migrate(isolated)
            assert migrate(isolated) == ()
            yield isolated
        finally:
            db.execute(sql.SQL("DROP SCHEMA {} CASCADE").format(sql.Identifier(name)))


def test_records_survive_app_restart_and_cascade_on_delete(
    identity_database: str, tmp_path: Path
) -> None:
    settings = Settings(
        database_url=SecretStr(identity_database),
        duvi_content_db=tmp_path / "console.sqlite3",
        duvi_guardian_consent_age=18,
    )
    student = {"Authorization": "Bearer student"}
    guardian = {"Authorization": "Bearer guardian"}
    endpoint = f"{PREFIX}/me"
    with _running_app(settings) as client:
        assert (
            client.put(endpoint, headers=student, json={"display_name": "Mina"}).status_code == 200
        )
        invitation = client.post(f"{endpoint}/guardian-invite", headers=student)
        code = GuardianInviteDto.model_validate(invitation.json()).code

    with _running_app(settings) as client:
        assert client.get(endpoint, headers=student).json()["display_name"] == "Mina"
        accept = client.post(f"{PREFIX}/guardian/students", headers=guardian, json={"code": code})
        assert accept.status_code == 201
        binding_id = LinkedStudentDto.model_validate(accept.json()).link.binding_id
        consent = f"{PREFIX}/guardian/students/{binding_id}/consent"
        assert (
            client.put(
                consent, headers=guardian, json={"version": "1", "decision": "granted"}
            ).status_code
            == 200
        )
        assert client.post(f"{endpoint}/guardian-invite", headers=student).status_code == 201

    with _running_app(settings) as client:
        exported = client.get(f"{endpoint}/export", headers=student).json()["student"]
        assert exported["consent_current"]
        assert exported["consent"][0]["version"] == "1"
        assert exported["guardians"][0]["binding_id"] == binding_id
        assert client.delete(endpoint, headers=student).status_code == 200
        assert client.get(f"{endpoint}/export", headers=student).status_code == 404
        assert client.get(f"{PREFIX}/guardian/students", headers=guardian).json() == []

    with psycopg.connect(identity_database) as db:
        for table in (
            "student_identities",
            "student_guardian_invites",
            "student_guardian_bindings",
            "student_consents",
        ):
            assert db.execute(
                sql.SQL("SELECT count(*) FROM {}").format(sql.Identifier(table))
            ).fetchone() == (0,)


def test_expiry_purges_identity_after_restart(identity_database: str) -> None:
    now = datetime.now(UTC)
    policy = IdentityPolicy(14, "1", 30, 1)
    service = StudentIdentityService(PostgresIdentityStore(identity_database), policy, lambda: now)
    service.save_profile(STUDENT, "Mina")
    service.create_invitation(STUDENT)

    now += timedelta(minutes=30)
    store = PostgresIdentityStore(identity_database)
    restarted = StudentIdentityService(store, policy, lambda: now)
    assert restarted.profile(STUDENT).invitation is None
    now += timedelta(days=1)
    restarted.expire()
    with store.transaction() as records:
        assert records.get(STUDENT.subject) is None
