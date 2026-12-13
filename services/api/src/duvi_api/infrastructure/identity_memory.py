from collections.abc import Generator, Iterator
from contextlib import contextmanager
from dataclasses import replace
from datetime import datetime
from threading import Lock

from duvi_api.application.identity_ports import IdentityRecords, RemovedStudent
from duvi_api.domain.student_identity import StudentIdentity


class InMemoryIdentityStore:
    def __init__(self) -> None:
        self._lock = Lock()
        self._records: dict[str, StudentIdentity] = {}

    @contextmanager
    def transaction(self) -> Generator[IdentityRecords]:
        with self._lock:
            yield self

    def get(self, subject: str) -> StudentIdentity | None:
        return self._records.get(subject)

    def by_invitation(self, digest: str) -> StudentIdentity | None:
        return next(
            (r for r in self._records.values() if r.invitation and r.invitation.digest == digest),
            None,
        )

    def by_guardian(self, subject: str) -> Iterator[StudentIdentity]:
        return (
            record
            for record in self._records.values()
            if any(binding.guardian_subject == subject for binding in record.bindings)
        )

    def save(self, record: StudentIdentity) -> None:
        self._records[record.subject] = record

    def delete(self, subject: str) -> None:
        del self._records[subject]

    def expire(self, inactive_since: datetime, now: datetime) -> tuple[RemovedStudent, ...]:
        removed: list[RemovedStudent] = []
        for subject, record in tuple(self._records.items()):
            if record.updated_at <= inactive_since:
                self.delete(subject)
                removed.append(RemovedStudent(subject, record.enrollment_id))
            elif record.invitation and record.invitation.expires_at <= now:
                self.save(replace(record, invitation=None))
        return tuple(removed)
