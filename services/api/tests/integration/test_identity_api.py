import json
from collections.abc import Iterator
from datetime import UTC, datetime, timedelta
from pathlib import Path
from uuid import uuid4

import httpx
import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric.rsa import RSAPrivateKey, generate_private_key
from fastapi.testclient import TestClient
from jwt import PyJWKClient
from jwt.algorithms import RSAAlgorithm

from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.identity_memory import InMemoryIdentityStore
from duvi_api.infrastructure.keycloak import KeycloakTokenVerifier
from duvi_api.infrastructure.paper_storage import (
    InMemoryPaperCaptureStore,
    InMemoryPrivateAssetStore,
)
from duvi_api.interfaces.http.app import create_app

ISSUER = "https://auth.example.org/realms/duvi"
AUDIENCE = "duvi-api"
PREFIX = "/v1/identity"


class Tokens:
    def __init__(self, signing_key: RSAPrivateKey) -> None:
        self.key = signing_key

    def auth(
        self,
        subject: str = "student",
        role: str = "student",
        *,
        key: RSAPrivateKey | None = None,
        **overrides: object,
    ) -> dict[str, str]:
        now = datetime.now(UTC)
        claims: dict[str, object] = {
            "iss": ISSUER,
            "aud": AUDIENCE,
            "sub": subject,
            "iat": now,
            "exp": now + timedelta(minutes=1),
            "typ": "Bearer",
            "birthdate": (now.date() - timedelta(days=365 * 12)).isoformat(),
            "realm_access": {"roles": [role]},
            **overrides,
        }
        encoded = jwt.encode(
            claims, key or self.key, algorithm="RS256", headers={"kid": "test-key"}
        )
        return {"Authorization": f"Bearer {encoded}"}


@pytest.fixture
def identity_api(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> Iterator[tuple[httpx.Client, Tokens]]:
    key = generate_private_key(public_exponent=65537, key_size=2048)
    jwks = PyJWKClient(f"{ISSUER}/protocol/openid-connect/certs")
    jwk: dict[str, object] = json.loads(RSAAlgorithm.to_jwk(key.public_key()))
    jwk.update({"kid": "test-key", "use": "sig", "alg": "RS256"})
    monkeypatch.setattr(jwks, "fetch_data", lambda: {"keys": [jwk]})
    app = create_app(
        Settings(duvi_content_db=tmp_path / "console.sqlite3"),
        identity_store=InMemoryIdentityStore(),
        identity_verifier=KeycloakTokenVerifier(ISSUER, AUDIENCE, jwks=jwks),
        paper_store=InMemoryPaperCaptureStore(),
        paper_assets=InMemoryPrivateAssetStore(),
    )
    with TestClient(app) as client:
        yield client, Tokens(key)


def test_signed_access_token_and_role_required(identity_api: tuple[httpx.Client, Tokens]) -> None:
    client, tokens = identity_api
    assert client.get(f"{PREFIX}/policy").status_code == 401
    for headers in (
        tokens.auth(iss=f"{ISSUER}-other"),
        tokens.auth(aud="wrong-api"),
        tokens.auth(typ="ID"),
        tokens.auth(exp=datetime.now(UTC) - timedelta(seconds=1)),
        tokens.auth(key=generate_private_key(public_exponent=65537, key_size=2048)),
    ):
        response = client.get(f"{PREFIX}/policy", headers=headers)
        assert response.status_code == 401
        assert response.headers["WWW-Authenticate"] == "Bearer"
    assert client.get(f"{PREFIX}/policy", headers=tokens.auth(role="curriculum")).status_code == 403
    assert client.get(f"{PREFIX}/policy", headers=tokens.auth()).status_code == 200
    assert (
        client.put(
            f"{PREFIX}/me", headers=tokens.auth(birthdate=None), json={"display_name": "Mina"}
        ).json()["detail"]
        == "verified_birthdate_required"
    )
    assert (
        client.put(
            f"{PREFIX}/me",
            headers=tokens.auth(),
            json={"display_name": "Mina", "birthdate": "1990-01-01"},
        ).status_code
        == 422
    )


def test_link_consent_export_and_delete(identity_api: tuple[httpx.Client, Tokens]) -> None:
    client, tokens = identity_api
    student = tokens.auth()
    other = tokens.auth("other-student")
    guardian = tokens.auth("guardian", "guardian")
    outsider = tokens.auth("other-guardian", "guardian")
    consent = {"version": "1", "decision": "granted"}
    profile = f"{PREFIX}/me"
    invitations = f"{profile}/guardian-invite"
    linked = f"{PREFIX}/guardian/students"

    created = client.put(profile, headers=student, json={"display_name": "Mina"})
    assert created.status_code == 200
    assert created.json()["consent_required_from"] == "guardian"
    assert not created.json()["consent_current"]
    assert client.get(profile, headers=other).status_code == 404
    assert client.get(profile, headers=guardian).status_code == 403
    assert client.put(f"{profile}/consent", headers=student, json=consent).status_code == 403

    old_code = client.post(invitations, headers=student).json()["code"]
    invitation = client.post(invitations, headers=student)
    code = invitation.json()["code"]
    assert invitation.status_code == 201
    assert invitation.headers["Cache-Control"] == "no-store"
    assert client.post(linked, headers=guardian, json={"code": old_code}).status_code == 404
    assert client.post(linked, headers=student, json={"code": code}).status_code == 403
    accepted = client.post(linked, headers=guardian, json={"code": code})
    assert accepted.status_code == 201
    assert accepted.json()["consent"] == []
    binding_id = accepted.json()["link"]["binding_id"]
    assert client.post(linked, headers=outsider, json={"code": code}).status_code == 404
    assert client.get(linked, headers=outsider).json() == []
    assert client.get(linked, headers=guardian).json() == [accepted.json()]
    assert client.delete(f"{linked}/{binding_id}", headers=outsider).status_code == 404

    endpoint = f"{linked}/{binding_id}/consent"
    assert client.put(endpoint, headers=outsider, json=consent).status_code == 404
    assert (
        client.put(endpoint, headers=guardian, json={**consent, "version": "0"}).status_code == 409
    )
    assert client.put(endpoint, headers=guardian, json=consent).status_code == 200
    assert client.get(profile, headers=student).json()["consent_current"]
    assert (
        client.put(
            endpoint, headers=guardian, json={**consent, "decision": "withdrawn"}
        ).status_code
        == 200
    )
    assert not client.get(profile, headers=student).json()["consent_current"]
    assert client.put(endpoint, headers=guardian, json=consent).status_code == 200
    assert client.delete(f"{profile}/guardians/{binding_id}", headers=student).status_code == 204
    assert not client.get(profile, headers=student).json()["consent_current"]
    assert client.put(endpoint, headers=guardian, json=consent).status_code == 404

    new_code = client.post(invitations, headers=student).json()["code"]
    assert client.post(linked, headers=guardian, json={"code": new_code}).status_code == 201
    pending = client.post(invitations, headers=student).json()["code"]
    export = client.get(f"{profile}/export", headers=student)
    assert (
        export.headers["Content-Disposition"] == 'attachment; filename="duvi-student-identity.json"'
    )
    assert export.headers["Cache-Control"] == "no-store"
    assert export.json()["student"]["consent"][1]["decision"] == "withdrawn"
    assert pending not in export.text
    assert "guardian_subject" not in export.text
    assert client.get(f"{profile}/export", headers=guardian).status_code == 403
    assert client.delete(profile, headers=guardian).status_code == 403
    assert client.delete(profile, headers=student).json()["status"] == "deleted"
    assert client.get(f"{profile}/export", headers=student).status_code == 404
    assert client.get(linked, headers=guardian).json() == []
    assert client.post(linked, headers=outsider, json={"code": pending}).status_code == 404


def test_student_age_threshold_and_own_consent(identity_api: tuple[httpx.Client, Tokens]) -> None:
    client, tokens = identity_api
    today = datetime.now(UTC).date()
    student = tokens.auth(str(uuid4()), birthdate=(today - timedelta(days=365 * 16)).isoformat())
    profile = client.put(f"{PREFIX}/me", headers=student, json={"display_name": "Jun"})
    assert profile.json()["consent_required_from"] == "student"
    endpoint = f"{PREFIX}/me/consent"
    payload = {"version": "1", "decision": "granted"}
    assert client.put(endpoint, headers=student, json=payload).json()["consent_current"]
    assert not client.put(
        endpoint, headers=student, json={**payload, "decision": "withdrawn"}
    ).json()["consent_current"]


def test_diagnosis_requires_current_student_consent(
    identity_api: tuple[httpx.Client, Tokens],
) -> None:
    client, tokens = identity_api
    student = tokens.auth(birthdate="2005-01-01")
    endpoint = "/v1/diagnosis/attempts"
    body = {
        "item_id": "item",
        "question_latex": "x+1=2",
        "student_step_latex": "x=3",
        "node_ids": ["algebra"],
    }
    assert client.post(endpoint, json=body).status_code == 401
    guardian = tokens.auth("parent", "guardian")
    assert client.post(endpoint, headers=guardian, json=body).status_code == 403
    assert client.post(endpoint, headers=student, json=body).status_code == 404
    profile = f"{PREFIX}/me"
    assert client.put(profile, headers=student, json={"display_name": "Mina"}).status_code == 200
    assert client.post(endpoint, headers=student, json=body).status_code == 403
    consent = {"version": "1", "decision": "granted"}
    assert client.put(f"{profile}/consent", headers=student, json=consent).status_code == 200
    spoof = {**body, "learner_id": "another-student"}
    assert client.post(endpoint, headers=student, json=spoof).status_code == 422
    response = client.post(endpoint, headers=student, json=body)
    assert response.status_code == 200
    assert response.headers["Cache-Control"] == "no-store"
    consent["decision"] = "withdrawn"
    assert client.put(f"{profile}/consent", headers=student, json=consent).status_code == 200
    assert client.post(endpoint, headers=student, json=body).status_code == 403
