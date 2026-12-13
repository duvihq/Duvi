import json
from hashlib import sha256
from hmac import compare_digest
from pathlib import Path
from typing import Annotated

from fastapi import HTTPException, Security
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel, ConfigDict, Field, TypeAdapter

from duvi_api.domain.content_review import Actor, Role

_bearer = HTTPBearer(auto_error=False, scheme_name="ContentBearer")


class Credential(BaseModel):
    model_config = ConfigDict(extra="forbid")

    actor_id: Annotated[str, Field(pattern=r"^[a-zA-Z0-9][a-zA-Z0-9._-]{0,95}$")]
    role: Role
    token_sha256: Annotated[str, Field(pattern=r"^[0-9a-f]{64}$")]


class ContentIdentity:
    def __init__(self, credentials_file: Path | None) -> None:
        self._file = credentials_file

    def __call__(
        self, credential: Annotated[HTTPAuthorizationCredentials | None, Security(_bearer)]
    ) -> Actor:
        if self._file is not None and credential is not None:
            token = credential.credentials
            if 32 <= len(token) <= 256 and token.isascii():
                actor = self._resolve(sha256(token.encode("ascii")).hexdigest())
                if actor is not None:
                    return actor
        raise HTTPException(
            401,
            "Trusted identity required.",
            headers={"WWW-Authenticate": "Bearer", "Cache-Control": "no-store"},
        )

    def _resolve(self, digest: str) -> Actor | None:
        assert self._file is not None
        try:
            with self._file.open("rb") as stream:
                data = stream.read(65_537)
            if len(data) > 65_536:
                return None
            entries = TypeAdapter(list[Credential]).validate_python(json.loads(data))
        except (OSError, ValueError):
            return None
        if len({entry.token_sha256 for entry in entries}) != len(entries):
            return None
        return next(
            (
                Actor(entry.actor_id, entry.role)
                for entry in entries
                if compare_digest(entry.token_sha256, digest)
            ),
            None,
        )
