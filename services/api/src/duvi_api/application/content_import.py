from dataclasses import dataclass
from datetime import datetime
from hashlib import sha256
from typing import Protocol

from duvi_api.domain.content_review import (
    Actor,
    Decision,
    Edition,
    Review,
    Role,
    require_role,
)


@dataclass(frozen=True)
class ReuseEntry:
    tier: int
    key: str
    payload: str


class ReviewStore(Protocol):
    def register(
        self, edition: Edition, digest: str, payload: str, entries: tuple[ReuseEntry, ...]
    ) -> Review: ...
    def decide(
        self, edition: Edition, decision: Decision, actor: Actor, reason: str, now: datetime
    ) -> Review: ...


class ContentImporter:
    def __init__(self, store: ReviewStore) -> None:
        self._store = store

    def import_package(
        self, actor: Actor, edition: Edition, payload: str, entries: tuple[ReuseEntry, ...]
    ) -> Review:
        require_role(actor, {Role.CURRICULUM, Role.OPERATOR})
        digest = sha256(payload.encode()).hexdigest()
        return self._store.register(edition, digest, payload, entries)
