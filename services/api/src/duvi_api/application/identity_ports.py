from collections.abc import Iterable
from contextlib import AbstractContextManager
from dataclasses import dataclass
from datetime import datetime
from typing import Protocol

from duvi_api.domain.student_identity import Principal, StudentIdentity


@dataclass(frozen=True, slots=True)
class RemovedStudent:
    subject: str
    enrollment_id: str


class IdentityTokenVerifier(Protocol):
    def verify(self, token: str) -> Principal | None: ...


class IdentityRecords(Protocol):
    def get(self, subject: str) -> StudentIdentity | None: ...

    def by_invitation(self, digest: str) -> StudentIdentity | None: ...

    def by_guardian(self, subject: str) -> Iterable[StudentIdentity]: ...

    def save(self, record: StudentIdentity) -> None: ...

    def delete(self, subject: str) -> None: ...

    def expire(self, inactive_since: datetime, now: datetime) -> tuple[RemovedStudent, ...]: ...


class IdentityStore(Protocol):
    def transaction(self) -> AbstractContextManager[IdentityRecords]: ...


class StudentRemovalListener(Protocol):
    def on_students_removed(self, students: tuple[RemovedStudent, ...]) -> None: ...
