from collections.abc import Iterable
from contextlib import AbstractContextManager
from datetime import datetime
from typing import Protocol

from duvi_api.domain.student_identity import Principal, StudentIdentity


class IdentityTokenVerifier(Protocol):
    def verify(self, token: str) -> Principal | None: ...


class IdentityRecords(Protocol):
    def get(self, subject: str) -> StudentIdentity | None: ...

    def by_invitation(self, digest: str) -> StudentIdentity | None: ...

    def by_guardian(self, subject: str) -> Iterable[StudentIdentity]: ...

    def save(self, record: StudentIdentity) -> None: ...

    def delete(self, subject: str) -> None: ...

    def expire(self, inactive_since: datetime, now: datetime) -> None: ...


class IdentityStore(Protocol):
    def transaction(self) -> AbstractContextManager[IdentityRecords]: ...
