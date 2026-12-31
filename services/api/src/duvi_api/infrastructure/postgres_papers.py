from collections.abc import Sequence
from datetime import datetime
from typing import Any
from uuid import UUID

import psycopg
from psycopg import Connection
from psycopg.errors import ForeignKeyViolation, UniqueViolation

from duvi_api.domain.models import AssetKey, LearnerId
from duvi_api.domain.paper_capture import (
    PaperCapture,
    PaperConflictError,
    PaperId,
    PaperNotFoundError,
    PaperStatus,
    PaperStorageUnavailableError,
    PendingObjectPurge,
)
from duvi_api.domain.persistence import AssetReference
from duvi_api.infrastructure.postgres_paper_codec import (
    materialize_paper,
    sync_assets,
    sync_candidates,
    sync_pages,
    sync_recognition,
)

_PAPER_COLUMNS = (
    "SELECT paper_id, owner_id, owner_enrollment_id, version, source, marking_status, "
    "device, captured_at, status, confirmed_at, updated_at FROM paper_captures "
)


class PostgresPaperCaptureStore:
    """Durable PostgreSQL adapter for paper captures, lifecycle, and object purge outbox."""

    def __init__(self, database_url: str | None) -> None:
        self._database_url = database_url

    def _require_url(self) -> str:
        if self._database_url is None:
            raise PaperStorageUnavailableError(
                "DATABASE_URL is required for durable paper capture storage"
            )
        return self._database_url

    def save(self, paper: PaperCapture) -> None:
        with psycopg.connect(self._require_url()) as db:
            db.execute(
                "SELECT set_config('duvi.purge_now', %s, true)",
                (paper.updated_at.isoformat(),),
            )
            if paper.version == 1:
                self._insert_header(db, paper)
            else:
                self._update_header(db, paper)
            sync_pages(db, paper)
            sync_recognition(db, paper)
            sync_candidates(db, paper)
            sync_assets(db, paper)

    def get(self, paper_id: PaperId) -> PaperCapture | None:
        with psycopg.connect(self._require_url()) as db:
            row = db.execute(
                _PAPER_COLUMNS + "WHERE paper_id = %s",
                (str(paper_id),),
            ).fetchone()
            return materialize_paper(db, row) if row is not None else None

    def list_by_owner(self, owner_id: LearnerId, *, limit: int) -> list[PaperCapture]:
        with psycopg.connect(self._require_url()) as db:
            rows = db.execute(
                _PAPER_COLUMNS
                + "WHERE owner_id = %s ORDER BY updated_at DESC, paper_id DESC LIMIT %s",
                (str(owner_id), limit),
            ).fetchall()
            return [materialize_paper(db, row) for row in rows]

    def list_all_by_owner(
        self, owner_id: LearnerId, *, owner_enrollment_id: str | None = None
    ) -> list[PaperCapture]:
        with psycopg.connect(self._require_url()) as db:
            if owner_enrollment_id is not None:
                rows = db.execute(
                    _PAPER_COLUMNS + "WHERE owner_id = %s AND owner_enrollment_id = %s "
                    "ORDER BY updated_at DESC, paper_id DESC",
                    (str(owner_id), UUID(owner_enrollment_id)),
                ).fetchall()
            else:
                rows = db.execute(
                    _PAPER_COLUMNS + "WHERE owner_id = %s ORDER BY updated_at DESC, paper_id DESC",
                    (str(owner_id),),
                ).fetchall()
            return [materialize_paper(db, row) for row in rows]

    def delete_paper(
        self,
        owner_id: LearnerId,
        paper_id: PaperId,
        *,
        now: datetime,
        owner_enrollment_id: str | None = None,
    ) -> bool:
        with psycopg.connect(self._require_url()) as db:
            db.execute("SELECT set_config('duvi.purge_now', %s, true)", (now.isoformat(),))
            if owner_enrollment_id is not None:
                result = db.execute(
                    "DELETE FROM paper_captures "
                    "WHERE paper_id = %s AND owner_id = %s AND owner_enrollment_id = %s",
                    (str(paper_id), str(owner_id), UUID(owner_enrollment_id)),
                )
            else:
                result = db.execute(
                    "DELETE FROM paper_captures WHERE paper_id = %s AND owner_id = %s",
                    (str(paper_id), str(owner_id)),
                )
            return result.rowcount > 0

    def delete_by_owner(
        self,
        owner_id: LearnerId,
        *,
        now: datetime,
        owner_enrollment_id: str | None = None,
    ) -> int:
        with psycopg.connect(self._require_url()) as db:
            db.execute("SELECT set_config('duvi.purge_now', %s, true)", (now.isoformat(),))
            if owner_enrollment_id is not None:
                result = db.execute(
                    "DELETE FROM paper_captures WHERE owner_id = %s AND owner_enrollment_id = %s",
                    (str(owner_id), UUID(owner_enrollment_id)),
                )
            else:
                result = db.execute(
                    "DELETE FROM paper_captures WHERE owner_id = %s",
                    (str(owner_id),),
                )
            return result.rowcount

    def expire_papers(self, older_than: datetime, *, now: datetime) -> int:
        with psycopg.connect(self._require_url()) as db:
            db.execute("SELECT set_config('duvi.purge_now', %s, true)", (now.isoformat(),))
            result = db.execute(
                "DELETE FROM paper_captures WHERE updated_at <= %s",
                (older_than,),
            )
            return result.rowcount

    def enqueue_purges(self, refs: Sequence[AssetReference], *, now: datetime) -> None:
        if not refs:
            return
        with psycopg.connect(self._require_url()) as db, db.cursor() as cursor:
            cursor.executemany(
                "INSERT INTO paper_object_purges "
                "(asset_key, asset_version, enqueued_at, next_attempt_at) "
                "VALUES (%s, %s, %s, %s) "
                "ON CONFLICT (asset_key, asset_version) DO UPDATE "
                "SET next_attempt_at = LEAST("
                "paper_object_purges.next_attempt_at, EXCLUDED.next_attempt_at)",
                [(str(ref.asset_key), ref.version, now, now) for ref in refs],
            )

    def claim_due_purges(
        self, *, now: datetime, lease_until: datetime, limit: int
    ) -> list[PendingObjectPurge]:
        with psycopg.connect(self._require_url()) as db:
            rows = db.execute(
                "UPDATE paper_object_purges "
                "SET next_attempt_at = %s "
                "WHERE (asset_key, asset_version) IN ("
                "  SELECT asset_key, asset_version FROM paper_object_purges "
                "  WHERE next_attempt_at <= %s "
                "  ORDER BY next_attempt_at, asset_key, asset_version "
                "  LIMIT %s FOR UPDATE SKIP LOCKED"
                ") "
                "RETURNING asset_key, asset_version, enqueued_at, next_attempt_at, "
                "attempts, last_error",
                (lease_until, now, limit),
            ).fetchall()
            return [
                PendingObjectPurge(
                    asset=AssetReference(AssetKey(key), version),
                    enqueued_at=enqueued_at,
                    next_attempt_at=next_attempt_at,
                    attempts=attempts,
                    last_error=last_error,
                )
                for key, version, enqueued_at, next_attempt_at, attempts, last_error in rows
            ]

    def complete_purge(self, ref: AssetReference) -> None:
        with psycopg.connect(self._require_url()) as db:
            db.execute(
                "DELETE FROM paper_object_purges WHERE asset_key = %s AND asset_version = %s",
                (str(ref.asset_key), ref.version),
            )

    def record_purge_failure(
        self,
        ref: AssetReference,
        *,
        attempts: int,
        next_attempt_at: datetime,
        last_error: str,
    ) -> None:
        with psycopg.connect(self._require_url()) as db:
            db.execute(
                "UPDATE paper_object_purges "
                "SET attempts = %s, next_attempt_at = %s, last_error = %s "
                "WHERE asset_key = %s AND asset_version = %s",
                (attempts, next_attempt_at, last_error, str(ref.asset_key), ref.version),
            )

    def count_pending_purges(self) -> int:
        with psycopg.connect(self._require_url()) as db:
            row = db.execute("SELECT count(*) FROM paper_object_purges").fetchone()
            return int(row[0]) if row is not None else 0

    def _insert_header(self, db: Connection[tuple[Any, ...]], paper: PaperCapture) -> None:
        enrollment_id = self._resolve_enrollment_id(db, paper)
        try:
            db.execute(
                "INSERT INTO paper_captures ("
                "paper_id, owner_id, owner_enrollment_id, version, source, marking_status, "
                "device, captured_at, status, confirmed_at, updated_at"
                ") VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
                (
                    str(paper.paper_id),
                    str(paper.owner_id),
                    enrollment_id,
                    paper.version,
                    paper.source.value,
                    paper.marking_status.value,
                    paper.device,
                    paper.captured_at,
                    paper.status.value,
                    paper.confirmed_at,
                    paper.updated_at,
                ),
            )
        except UniqueViolation as exc:
            raise PaperConflictError(
                f"Paper '{paper.paper_id}' already exists",
                code="paper_already_exists",
            ) from exc
        except ForeignKeyViolation as exc:
            raise PaperNotFoundError(f"Student profile '{paper.owner_id}' not found") from exc

    def _resolve_enrollment_id(self, db: Connection[tuple[Any, ...]], paper: PaperCapture) -> UUID:
        if paper.owner_enrollment_id is not None:
            return UUID(paper.owner_enrollment_id)
        row = db.execute(
            "SELECT enrollment_id FROM student_identities WHERE student_subject = %s",
            (str(paper.owner_id),),
        ).fetchone()
        if row is None:
            raise PaperNotFoundError(f"Student profile '{paper.owner_id}' not found")
        return row[0] if isinstance(row[0], UUID) else UUID(str(row[0]))

    def _update_header(self, db: Connection[tuple[Any, ...]], paper: PaperCapture) -> None:
        expected_version = paper.version - 1
        params: list[object] = [
            paper.version,
            paper.source.value,
            paper.marking_status.value,
            paper.device,
            paper.captured_at,
            paper.status.value,
            paper.confirmed_at,
            paper.updated_at,
            str(paper.paper_id),
            str(paper.owner_id),
            expected_version,
        ]
        enrollment_clause = ""
        if paper.owner_enrollment_id is not None:
            enrollment_clause = " AND owner_enrollment_id = %s"
            params.append(UUID(paper.owner_enrollment_id))
        result = db.execute(
            "UPDATE paper_captures "
            "SET version = %s, source = %s, marking_status = %s, device = %s, "
            "captured_at = %s, status = %s, confirmed_at = %s, updated_at = %s "
            "WHERE paper_id = %s AND owner_id = %s AND version = %s AND status <> 'confirmed'"
            + enrollment_clause,
            params,
        )
        if result.rowcount == 1:
            return
        existing = db.execute(
            "SELECT owner_id, owner_enrollment_id, status FROM paper_captures WHERE paper_id = %s",
            (str(paper.paper_id),),
        ).fetchone()
        if existing is None:
            raise PaperNotFoundError(f"Paper '{paper.paper_id}' not found")
        existing_owner, existing_enrollment, existing_status = existing
        if existing_owner != str(paper.owner_id):
            raise PaperConflictError(
                "Paper ownership cannot be modified",
                code="paper_owner_mismatch",
            )
        if paper.owner_enrollment_id is not None and str(existing_enrollment) != (
            paper.owner_enrollment_id
        ):
            raise PaperNotFoundError(f"Paper '{paper.paper_id}' not found")
        if existing_status == PaperStatus.CONFIRMED.value:
            raise PaperConflictError(
                "Confirmed paper cannot be modified",
                code="paper_already_confirmed",
            )
        raise PaperConflictError(
            "Paper was modified concurrently; retry with the latest state",
            code="paper_version_conflict",
        )
