from collections.abc import Sequence
from datetime import datetime, timedelta
from threading import Lock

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
from duvi_api.domain.ports import AssetUrlSigner
from duvi_api.infrastructure.storage import EdgeCdnUrlSigner

_UNCONFIGURED_STORAGE_MESSAGE = (
    "Private paper object storage is not configured; set STORAGE_ENDPOINT, "
    "STORAGE_BUCKET, STORAGE_ACCESS_KEY_ID, and STORAGE_SECRET_ACCESS_KEY"
)


class InMemoryPaperCaptureStore:
    """Thread-safe in-memory store for hermetic tests matching Postgres lifecycle semantics."""

    def __init__(self) -> None:
        self._lock = Lock()
        self._papers: dict[PaperId, PaperCapture] = {}
        self._purges: dict[AssetReference, PendingObjectPurge] = {}

    def save(self, paper: PaperCapture) -> None:
        with self._lock:
            existing = self._papers.get(paper.paper_id)
            if paper.version == 1:
                if existing is not None:
                    raise PaperConflictError(
                        f"Paper '{paper.paper_id}' already exists",
                        code="paper_already_exists",
                    )
                self._papers[paper.paper_id] = paper
                return
            if existing is None:
                raise PaperNotFoundError(f"Paper '{paper.paper_id}' not found")
            if existing.owner_id != paper.owner_id:
                raise PaperConflictError(
                    "Paper ownership cannot be modified",
                    code="paper_owner_mismatch",
                )
            if (
                paper.owner_enrollment_id is not None
                and existing.owner_enrollment_id is not None
                and existing.owner_enrollment_id != paper.owner_enrollment_id
            ):
                raise PaperNotFoundError(f"Paper '{paper.paper_id}' not found")
            if existing.status is PaperStatus.CONFIRMED:
                raise PaperConflictError(
                    "Confirmed paper cannot be modified",
                    code="paper_already_confirmed",
                )
            if existing.version != paper.version - 1:
                raise PaperConflictError(
                    "Paper was modified concurrently; retry with the latest state",
                    code="paper_version_conflict",
                )
            superseded = set(existing.active_assets()) - set(paper.active_assets())
            self._papers[paper.paper_id] = paper
            for ref in superseded:
                self._enqueue_locked(ref, paper.updated_at)

    def get(self, paper_id: PaperId) -> PaperCapture | None:
        with self._lock:
            return self._papers.get(paper_id)

    def list_by_owner(self, owner_id: LearnerId, *, limit: int) -> list[PaperCapture]:
        with self._lock:
            owned = [paper for paper in self._papers.values() if paper.owner_id == owner_id]
        owned.sort(key=lambda paper: (paper.updated_at, paper.paper_id), reverse=True)
        return owned[:limit]

    def list_all_by_owner(
        self, owner_id: LearnerId, *, owner_enrollment_id: str | None = None
    ) -> list[PaperCapture]:
        with self._lock:
            owned = [
                paper
                for paper in self._papers.values()
                if paper.owner_id == owner_id
                and (
                    owner_enrollment_id is None
                    or paper.owner_enrollment_id in {None, owner_enrollment_id}
                )
            ]
        owned.sort(key=lambda paper: (paper.updated_at, paper.paper_id), reverse=True)
        return owned

    def delete_paper(
        self,
        owner_id: LearnerId,
        paper_id: PaperId,
        *,
        now: datetime,
        owner_enrollment_id: str | None = None,
    ) -> bool:
        with self._lock:
            paper = self._papers.get(paper_id)
            if paper is None or paper.owner_id != owner_id:
                return False
            if owner_enrollment_id is not None and paper.owner_enrollment_id not in {
                None,
                owner_enrollment_id,
            }:
                return False
            del self._papers[paper_id]
            for ref in paper.active_assets():
                self._enqueue_locked(ref, now)
            return True

    def delete_by_owner(
        self,
        owner_id: LearnerId,
        *,
        now: datetime,
        owner_enrollment_id: str | None = None,
    ) -> int:
        with self._lock:
            to_delete = [
                paper
                for paper in self._papers.values()
                if paper.owner_id == owner_id
                and (
                    owner_enrollment_id is None
                    or paper.owner_enrollment_id in {None, owner_enrollment_id}
                )
            ]
            for paper in to_delete:
                del self._papers[paper.paper_id]
                for ref in paper.active_assets():
                    self._enqueue_locked(ref, now)
            return len(to_delete)

    def expire_papers(self, older_than: datetime, *, now: datetime) -> int:
        with self._lock:
            expired = [paper for paper in self._papers.values() if paper.updated_at <= older_than]
            for paper in expired:
                del self._papers[paper.paper_id]
                for ref in paper.active_assets():
                    self._enqueue_locked(ref, now)
            return len(expired)

    def enqueue_purges(self, refs: Sequence[AssetReference], *, now: datetime) -> None:
        with self._lock:
            for ref in refs:
                self._enqueue_locked(ref, now)

    def claim_due_purges(
        self, *, now: datetime, lease_until: datetime, limit: int
    ) -> list[PendingObjectPurge]:
        with self._lock:
            due = [item for item in self._purges.values() if item.next_attempt_at <= now]
            due.sort(
                key=lambda item: (
                    item.next_attempt_at,
                    str(item.asset.asset_key),
                    item.asset.version,
                )
            )
            claimed: list[PendingObjectPurge] = []
            for item in due[:limit]:
                leased = PendingObjectPurge(
                    asset=item.asset,
                    enqueued_at=item.enqueued_at,
                    next_attempt_at=lease_until,
                    attempts=item.attempts,
                    last_error=item.last_error,
                )
                self._purges[item.asset] = leased
                claimed.append(leased)
            return claimed

    def complete_purge(self, ref: AssetReference) -> None:
        with self._lock:
            self._purges.pop(ref, None)

    def record_purge_failure(
        self,
        ref: AssetReference,
        *,
        attempts: int,
        next_attempt_at: datetime,
        last_error: str,
    ) -> None:
        with self._lock:
            existing = self._purges.get(ref)
            if existing is None:
                return
            self._purges[ref] = PendingObjectPurge(
                asset=ref,
                enqueued_at=existing.enqueued_at,
                next_attempt_at=next_attempt_at,
                attempts=attempts,
                last_error=last_error,
            )

    def count_pending_purges(self) -> int:
        with self._lock:
            return len(self._purges)

    def _enqueue_locked(self, ref: AssetReference, now: datetime) -> None:
        existing = self._purges.get(ref)
        if existing is None:
            self._purges[ref] = PendingObjectPurge(
                asset=ref,
                enqueued_at=now,
                next_attempt_at=now,
            )
        elif now < existing.next_attempt_at:
            self._purges[ref] = PendingObjectPurge(
                asset=ref,
                enqueued_at=existing.enqueued_at,
                next_attempt_at=now,
                attempts=existing.attempts,
                last_error=existing.last_error,
            )


class InMemoryPrivateAssetStore:
    """Private in-memory object store keyed strictly by logical AssetReference."""

    def __init__(self, url_signer: AssetUrlSigner | None = None) -> None:
        self._lock = Lock()
        self._objects: dict[AssetReference, tuple[bytes, str]] = {}
        self._url_signer = url_signer or EdgeCdnUrlSigner("https://private-assets.duvi.local")

    def put_object(self, ref: AssetReference, body: bytes, content_type: str) -> None:
        with self._lock:
            self._objects[ref] = (body, content_type)

    def get_object(self, ref: AssetReference) -> tuple[bytes, str] | None:
        with self._lock:
            return self._objects.get(ref)

    def delete_object(self, ref: AssetReference) -> None:
        with self._lock:
            self._objects.pop(ref, None)

    def sign_read_url(self, asset_key: AssetKey, version: int, ttl: timedelta) -> str:
        return self._url_signer.sign_read_url(asset_key, version, ttl)


class UnconfiguredPrivateAssetStore:
    """Fail-closed private object adapter used when object storage is not configured."""

    def put_object(self, ref: AssetReference, body: bytes, content_type: str) -> None:
        del ref, body, content_type
        raise PaperStorageUnavailableError(_UNCONFIGURED_STORAGE_MESSAGE)

    def get_object(self, ref: AssetReference) -> tuple[bytes, str] | None:
        del ref
        raise PaperStorageUnavailableError(_UNCONFIGURED_STORAGE_MESSAGE)

    def delete_object(self, ref: AssetReference) -> None:
        del ref
        raise PaperStorageUnavailableError(_UNCONFIGURED_STORAGE_MESSAGE)

    def sign_read_url(self, asset_key: AssetKey, version: int, ttl: timedelta) -> str:
        del asset_key, version, ttl
        raise PaperStorageUnavailableError(_UNCONFIGURED_STORAGE_MESSAGE)
