import sqlite3
from collections.abc import Generator
from contextlib import closing, contextmanager
from datetime import datetime
from pathlib import Path
from threading import RLock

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

# Use exactly the same expression in the index and query. A damaged legacy row
# must not prevent opening the whole store before a reviewer requests the queue.
_REVIEW_TITLE = "CASE WHEN json_valid(payload) THEN json_extract(payload, '$.title') END"

_SCHEMA = f"""
PRAGMA foreign_keys = ON;
CREATE TABLE IF NOT EXISTS editions (
    package TEXT NOT NULL, version INTEGER NOT NULL, digest TEXT NOT NULL,
    payload TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'draft',
    reviewer TEXT, published TEXT,
    PRIMARY KEY (package, version),
    CHECK (status NOT IN ('approved', 'published', 'deprecated') OR reviewer IS NOT NULL),
    CHECK (status NOT IN ('published', 'deprecated') OR published IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS editions_review_queue ON editions(
    package, version DESC, digest, status, reviewer, published, {_REVIEW_TITLE}
);
CREATE TRIGGER IF NOT EXISTS editions_start_draft BEFORE INSERT ON editions
WHEN NEW.status != 'draft' OR NEW.reviewer IS NOT NULL OR NEW.published IS NOT NULL
BEGIN SELECT RAISE(ABORT, 'content must start as draft'); END;
CREATE TRIGGER IF NOT EXISTS editions_guard BEFORE UPDATE ON editions
WHEN NEW.package != OLD.package OR NEW.version != OLD.version OR
     NEW.digest != OLD.digest OR NEW.payload != OLD.payload OR
     (NEW.status != 'approved' AND NEW.reviewer IS NOT OLD.reviewer) OR
     (NEW.status != 'published' AND NEW.published IS NOT OLD.published) OR NOT (
     (OLD.status = 'draft' AND NEW.status = 'in_review') OR
     (OLD.status = 'in_review' AND NEW.status IN ('draft', 'approved')) OR
     (OLD.status = 'approved' AND NEW.status = 'published') OR
     (OLD.status = 'published' AND NEW.status = 'deprecated'))
BEGIN SELECT RAISE(ABORT, 'invalid content transition'); END;
CREATE TABLE IF NOT EXISTS review_events (
    package TEXT NOT NULL, version INTEGER NOT NULL, decision TEXT NOT NULL,
    actor TEXT NOT NULL, reason TEXT NOT NULL, occurred_at TEXT NOT NULL,
    FOREIGN KEY(package, version) REFERENCES editions(package, version)
);
CREATE TABLE IF NOT EXISTS reuse_entries (
    package TEXT NOT NULL, version INTEGER NOT NULL, tier INTEGER NOT NULL,
    key TEXT NOT NULL, payload TEXT NOT NULL,
    PRIMARY KEY(package, version, tier, key),
    FOREIGN KEY(package, version) REFERENCES editions(package, version)
);
CREATE INDEX IF NOT EXISTS reuse_lookup ON reuse_entries(tier, key);
CREATE TABLE IF NOT EXISTS policy_values (key TEXT PRIMARY KEY, payload TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS oversight (
    id INTEGER PRIMARY KEY, kind TEXT NOT NULL, actor TEXT NOT NULL, trace TEXT NOT NULL,
    detail TEXT NOT NULL, occurred_at TEXT NOT NULL, triaged_at TEXT
);
"""


def _review(row: sqlite3.Row) -> Review:
    published: str | None = row["published"]
    return Review(
        Edition(row["package"], row["version"]),
        row["digest"],
        Status(row["status"]),
        row["reviewer"],
        datetime.fromisoformat(published) if published else None,
    )


class ContentStore:
    def __init__(self, path: Path) -> None:
        self._path = path
        self._lock = RLock()
        with self.connection() as db:
            db.executescript(_SCHEMA)

    @contextmanager
    def connection(self) -> Generator[sqlite3.Connection]:
        with self._lock, closing(sqlite3.connect(self._path)) as db, db:
            db.row_factory = sqlite3.Row
            db.execute("PRAGMA foreign_keys = ON")
            yield db

    @staticmethod
    def _get(db: sqlite3.Connection, edition: Edition) -> sqlite3.Row:
        row = db.execute(
            "SELECT * FROM editions WHERE package = ? AND version = ?",
            (edition.package, edition.version),
        ).fetchone()
        if row is None:
            raise Missing("Content package version not found.")
        return row

    def register(
        self, edition: Edition, digest: str, payload: str, entries: tuple[ReuseEntry, ...]
    ) -> Review:
        with self.connection() as db:
            db.execute("BEGIN IMMEDIATE")
            inserted = db.execute(
                "INSERT INTO editions(package, version, digest, payload) VALUES (?, ?, ?, ?) "
                "ON CONFLICT(package, version) DO NOTHING",
                (edition.package, edition.version, digest, payload),
            )
            row = self._get(db, edition)
            if row["digest"] != digest:
                raise Conflict("This version already exists with different content.")
            if inserted.rowcount:
                for entry in entries:
                    if (
                        entry.tier == 1
                        and db.execute(
                            "SELECT 1 FROM reuse_entries "
                            "WHERE tier = 1 AND key = ? AND payload != ?",
                            (entry.key, entry.payload),
                        ).fetchone()
                    ):
                        raise Conflict("A different lesson already owns this node and version.")
                db.executemany(
                    "INSERT INTO reuse_entries VALUES (?, ?, ?, ?, ?)",
                    [
                        (edition.package, edition.version, entry.tier, entry.key, entry.payload)
                        for entry in entries
                    ],
                )
            return _review(row)

    def list_reviews(self) -> list[tuple[Review, str]]:
        with self.connection() as db:
            rows = db.execute(
                "SELECT package, version, digest, status, reviewer, published, "
                f"{_REVIEW_TITLE} AS title "
                "FROM editions ORDER BY package, version DESC"
            )
            summaries: list[tuple[Review, str]] = []
            for row in rows:
                if not isinstance(row["title"], str):
                    raise sqlite3.DatabaseError("Invalid content package title.")
                summaries.append((_review(row), row["title"]))
            return summaries

    def detail(self, edition: Edition) -> tuple[Review, str, list[dict[str, str]]]:
        with self.connection() as db:
            row = self._get(db, edition)
            return (
                _review(row),
                row["payload"],
                [
                    dict(event)
                    for event in db.execute(
                        "SELECT decision, actor, reason, occurred_at FROM review_events "
                        "WHERE package = ? AND version = ? ORDER BY rowid",
                        (edition.package, edition.version),
                    )
                ],
            )

    def decide(
        self, edition: Edition, decision: Decision, actor: Actor, reason: str, now: datetime
    ) -> Review:
        with self.connection() as db:
            db.execute("BEGIN IMMEDIATE")
            row = self._get(db, edition)
            review = _review(row)
            status = transition(review, decision, actor, reason)
            reviewer = actor.id if decision == Decision.APPROVE else review.reviewer_id
            stamp = now.isoformat()
            published = stamp if decision == Decision.PUBLISH else row["published"]
            db.execute(
                "UPDATE editions SET status = ?, reviewer = ?, published = ? "
                "WHERE package = ? AND version = ?",
                (status, reviewer, published, edition.package, edition.version),
            )
            db.execute(
                "INSERT INTO review_events VALUES (?, ?, ?, ?, ?, ?)",
                (edition.package, edition.version, decision, actor.id, reason, stamp),
            )
            return _review(self._get(db, edition))

    def published_payload(self, tier: int, key: str) -> str:
        with self.connection() as db:
            row = db.execute(
                "SELECT r.payload FROM reuse_entries r JOIN editions e USING(package, version) "
                "WHERE r.tier = ? AND r.key = ? AND e.status = 'published' "
                "ORDER BY e.published DESC, e.package LIMIT 1",
                (tier, key),
            ).fetchone()
            if row is None:
                raise Missing("No published content matches this reuse key.")
            return row["payload"]
