from datetime import datetime
from typing import Any

import psycopg
from psycopg import Connection

from duvi_api.application.content_import import ReuseEntry
from duvi_api.domain.content_review import (
    Actor,
    Conflict,
    Decision,
    Edition,
    Missing,
    Review,
    Status,
    transition,
)


def _review(edition: Edition, row: tuple[Any, ...]) -> Review:
    digest, status, reviewer_id, published_at = row
    return Review(edition, digest, Status(status), reviewer_id, published_at)


def require_draft(db: Connection[tuple[Any, ...]], edition: Edition) -> None:
    row = db.execute(
        "SELECT status FROM content_versions WHERE package = %s AND version = %s FOR SHARE",
        (edition.package, edition.version),
    ).fetchone()
    if row is None:
        raise Missing("Content package version not found.")
    if row[0] != Status.DRAFT:
        raise Conflict("Only a draft content version can accept catalog entries.")


class PostgresContentStore:
    def __init__(self, database_url: str) -> None:
        self._database_url = database_url

    def register(
        self, edition: Edition, digest: str, payload: str, entries: tuple[ReuseEntry, ...]
    ) -> Review:
        key = (edition.package, edition.version)
        with psycopg.connect(self._database_url) as db:
            inserted = db.execute(
                "INSERT INTO content_versions (package, version, digest, payload) "
                "VALUES (%s, %s, %s, %s) ON CONFLICT DO NOTHING",
                (*key, digest, payload),
            ).rowcount
            row = db.execute(
                "SELECT digest, status, reviewer_id, published_at FROM content_versions "
                "WHERE package = %s AND version = %s",
                key,
            ).fetchone()
            if row is None or row[0] != digest:
                raise Conflict("This version already exists with different content.")
            if inserted:
                for entry in sorted(entries, key=lambda item: (item.tier, item.key)):
                    if entry.tier == 1:
                        db.execute(
                            "INSERT INTO node_lesson_reuse_keys VALUES (%s, %s) "
                            "ON CONFLICT DO NOTHING",
                            (entry.key, entry.payload),
                        )
                        owner = db.execute(
                            "SELECT payload FROM node_lesson_reuse_keys WHERE reuse_key = %s",
                            (entry.key,),
                        ).fetchone()
                        if owner != (entry.payload,):
                            raise Conflict("A different lesson already owns this node and version.")
                    db.execute(
                        "INSERT INTO content_reuse_entries VALUES (%s, %s, %s, %s, %s)",
                        (*key, entry.tier, entry.key, entry.payload),
                    )
            return _review(edition, row)

    def get_version(self, edition: Edition) -> Review | None:
        with psycopg.connect(self._database_url) as db:
            row = db.execute(
                "SELECT digest, status, reviewer_id, published_at FROM content_versions "
                "WHERE package = %s AND version = %s",
                (edition.package, edition.version),
            ).fetchone()
            return _review(edition, row) if row else None

    def decide(
        self, edition: Edition, decision: Decision, actor: Actor, reason: str, now: datetime
    ) -> Review:
        key = (edition.package, edition.version)
        with psycopg.connect(self._database_url) as db:
            row = db.execute(
                "SELECT digest, status, reviewer_id, published_at FROM content_versions "
                "WHERE package = %s AND version = %s FOR UPDATE",
                key,
            ).fetchone()
            if row is None:
                raise Missing("Content package version not found.")
            review = _review(edition, row)
            status = transition(review, decision, actor, reason)
            reviewer = actor.id if decision == Decision.APPROVE else review.reviewer_id
            published_at = now if decision == Decision.PUBLISH else review.published_at
            db.execute(
                "UPDATE content_versions SET status = %s, reviewer_id = %s, published_at = %s "
                "WHERE package = %s AND version = %s",
                (status, reviewer, published_at, *key),
            )
            db.execute(
                "INSERT INTO content_review_events "
                "(package, version, decision, actor_id, reason, occurred_at) "
                "VALUES (%s, %s, %s, %s, %s, %s)",
                (*key, decision, actor.id, reason, now),
            )
            return Review(edition, review.digest, status, reviewer, published_at)

    def published_payload(self, tier: int, key: str) -> str:
        with psycopg.connect(self._database_url) as db:
            row = db.execute(
                "SELECT r.payload FROM content_reuse_entries r "
                "JOIN content_versions e USING (package, version) "
                "WHERE r.tier = %s AND r.reuse_key = %s AND e.status = 'published' "
                "ORDER BY e.published_at DESC, e.package, e.version DESC LIMIT 1",
                (tier, key),
            ).fetchone()
            if row is None:
                raise Missing("No published content matches this reuse key.")
            return str(row[0])
