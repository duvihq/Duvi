import logging
import re
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta

from duvi_api.application.identity_ports import RemovedStudent
from duvi_api.domain.models import LearnerId
from duvi_api.domain.paper_capture import (
    ObjectPurgeQueue,
    PaperCapture,
    PaperId,
    PaperLifecycleStore,
    PaperNotFoundError,
    PrivateObjectDeleter,
    next_purge_retry_at,
)
from duvi_api.domain.persistence import AssetReference

_LOGGER = logging.getLogger(__name__)
_CONTROL_RE = re.compile(r"[\x00-\x1f\x7f]")
_MAX_ERROR_CHARS = 240


def _utc_now() -> datetime:
    return datetime.now(UTC)


def _sanitize_error(exc: Exception) -> str:
    message = _CONTROL_RE.sub(" ", str(exc)).strip()
    summary = f"{type(exc).__name__}: {message}" if message else type(exc).__name__
    return summary[:_MAX_ERROR_CHARS]


@dataclass(frozen=True, slots=True)
class PurgeReport:
    purged: int
    retried: int
    remaining: int


@dataclass(frozen=True, slots=True)
class MaintenanceReport:
    expired_papers: int
    purge: PurgeReport


class PaperLifecycleService:
    """Manages paper retention, export, deletion, and durable private object purges."""

    def __init__(
        self,
        *,
        lifecycle_store: PaperLifecycleStore,
        purge_queue: ObjectPurgeQueue,
        object_deleter: PrivateObjectDeleter,
        retention_days: int = 365,
        clock: Callable[[], datetime] = _utc_now,
        retry_base_seconds: int = 30,
        retry_max_seconds: int = 3600,
        lease_seconds: int = 60,
    ) -> None:
        if retention_days < 1:
            raise ValueError("retention_days must be at least 1")
        self._store = lifecycle_store
        self._purge_queue = purge_queue
        self._object_deleter = object_deleter
        self._retention_days = retention_days
        self._clock = clock
        self._retry_base_seconds = retry_base_seconds
        self._retry_max_seconds = retry_max_seconds
        self._lease_seconds = lease_seconds

    @property
    def retention_days(self) -> int:
        return self._retention_days

    def export_owner_papers(
        self, owner_id: LearnerId, *, owner_enrollment_id: str | None = None
    ) -> list[PaperCapture]:
        self.expire_overdue_papers()
        return self._store.list_all_by_owner(owner_id, owner_enrollment_id=owner_enrollment_id)

    def delete_paper(
        self,
        owner_id: LearnerId,
        paper_id: PaperId,
        *,
        owner_enrollment_id: str | None = None,
    ) -> None:
        self.expire_overdue_papers()
        deleted = self._store.delete_paper(
            owner_id,
            paper_id,
            now=self._clock(),
            owner_enrollment_id=owner_enrollment_id,
        )
        if not deleted:
            raise PaperNotFoundError(f"Paper '{paper_id}' not found")
        self.purge_pending_objects()

    def delete_owner_papers(
        self, owner_id: LearnerId, *, owner_enrollment_id: str | None = None
    ) -> int:
        deleted = self._store.delete_by_owner(
            owner_id,
            now=self._clock(),
            owner_enrollment_id=owner_enrollment_id,
        )
        self.purge_pending_objects()
        return deleted

    def on_students_removed(self, students: tuple[RemovedStudent, ...]) -> None:
        now = self._clock()
        for student in students:
            self._store.delete_by_owner(
                LearnerId(student.subject),
                now=now,
                owner_enrollment_id=student.enrollment_id or None,
            )
        self.purge_pending_objects()

    def expire_overdue_papers(self) -> int:
        now = self._clock()
        cutoff = now - timedelta(days=self._retention_days)
        return self._store.expire_papers(cutoff, now=now)

    def enqueue_and_purge(self, refs: Sequence[AssetReference]) -> PurgeReport:
        if refs:
            self._purge_queue.enqueue_purges(refs, now=self._clock())
        return self.purge_pending_objects()

    def cleanup_orphans(self, refs: Sequence[AssetReference]) -> None:
        if not refs:
            return
        try:
            self.enqueue_and_purge(refs)
            return
        except Exception:
            _LOGGER.warning("Failed to durably enqueue orphan paper objects; trying direct delete")
        for ref in refs:
            try:
                self._object_deleter.delete_object(ref)
            except Exception:
                _LOGGER.warning("Direct delete failed for orphan paper asset %s", ref.asset_key)

    def purge_pending_objects(self, *, limit: int = 100) -> PurgeReport:
        now = self._clock()
        lease_until = now + timedelta(seconds=self._lease_seconds)
        due = self._purge_queue.claim_due_purges(now=now, lease_until=lease_until, limit=limit)
        purged = 0
        retried = 0
        for item in due:
            try:
                self._object_deleter.delete_object(item.asset)
            except Exception as exc:
                attempts = item.attempts + 1
                next_at = next_purge_retry_at(
                    now=now,
                    attempts=attempts,
                    base_seconds=self._retry_base_seconds,
                    max_seconds=self._retry_max_seconds,
                )
                self._purge_queue.record_purge_failure(
                    item.asset,
                    attempts=attempts,
                    next_attempt_at=next_at,
                    last_error=_sanitize_error(exc),
                )
                retried += 1
            else:
                self._purge_queue.complete_purge(item.asset)
                purged += 1
        remaining = self._purge_queue.count_pending_purges()
        return PurgeReport(purged=purged, retried=retried, remaining=remaining)

    def run_maintenance(self, *, purge_limit: int = 100) -> MaintenanceReport:
        expired = self.expire_overdue_papers()
        purge = self.purge_pending_objects(limit=purge_limit)
        return MaintenanceReport(expired_papers=expired, purge=purge)
