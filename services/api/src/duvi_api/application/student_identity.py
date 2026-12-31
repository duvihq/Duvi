from collections.abc import Callable, Generator
from contextlib import contextmanager
from dataclasses import dataclass, replace
from datetime import UTC, datetime, timedelta
from enum import StrEnum
from hashlib import sha256
from secrets import token_urlsafe
from uuid import uuid4

from duvi_api.application.identity_ports import (
    IdentityRecords,
    IdentityStore,
    RemovedStudent,
    StudentRemovalListener,
)
from duvi_api.domain.student_identity import (
    ConsentDecision,
    ConsentRecord,
    GuardianBinding,
    GuardianInvite,
    IdentityPolicy,
    IdentityRole,
    Principal,
    StudentIdentity,
)


class IdentityFailure(StrEnum):
    FORBIDDEN = "forbidden"
    BIRTHDATE_REQUIRED = "verified_birthdate_required"
    PROFILE_NOT_FOUND = "profile_not_found"
    INVITATION_NOT_FOUND = "invitation_not_found"
    BINDING_NOT_FOUND = "binding_not_found"
    BINDING_EXISTS = "binding_exists"
    CONSENT_VERSION_MISMATCH = "consent_version_mismatch"


class IdentityError(Exception):
    def __init__(self, failure: IdentityFailure) -> None:
        super().__init__(failure)
        self.failure = failure


@dataclass(frozen=True)
class InvitationCode:
    code: str
    expires_at: datetime


@dataclass(frozen=True)
class GuardianStudent:
    binding: GuardianBinding
    display_name: str
    consent_required: bool
    consent: tuple[ConsentRecord, ...]


def require_role(principal: Principal, role: IdentityRole) -> None:
    if role not in principal.roles:
        raise IdentityError(IdentityFailure.FORBIDDEN)


def _utc_now() -> datetime:
    return datetime.now(UTC)


def _find_student(records: IdentityRecords, subject: str) -> StudentIdentity:
    student = records.get(subject)
    if student is None:
        raise IdentityError(IdentityFailure.PROFILE_NOT_FOUND)
    return student


def _matching_binding(
    student: StudentIdentity, binding_id: str, guardian_subject: str
) -> GuardianBinding | None:
    return next(
        (
            binding
            for binding in student.bindings
            if binding.id == binding_id and binding.guardian_subject == guardian_subject
        ),
        None,
    )


class StudentIdentityService:
    def __init__(
        self,
        store: IdentityStore,
        policy: IdentityPolicy,
        now: Callable[[], datetime] = _utc_now,
        *,
        removal_listener: StudentRemovalListener | None = None,
    ) -> None:
        self._store = store
        self.policy = policy
        self.now = now
        self._removal_listener = removal_listener

    @contextmanager
    def _transaction(self) -> Generator[tuple[IdentityRecords, datetime]]:
        expired: tuple[RemovedStudent, ...] = ()
        with self._store.transaction() as records:
            now = self.now()
            expired = records.expire(now - timedelta(days=self.policy.inactive_identity_days), now)
            yield records, now
        if expired and self._removal_listener is not None:
            self._removal_listener.on_students_removed(expired)

    def expire(self) -> None:
        with self._transaction():
            return

    def profile(self, principal: Principal) -> StudentIdentity:
        require_role(principal, IdentityRole.STUDENT)
        with self._transaction() as (records, _):
            return _find_student(records, principal.subject)

    def save_profile(self, principal: Principal, display_name: str) -> StudentIdentity:
        require_role(principal, IdentityRole.STUDENT)
        with self._transaction() as (records, now):
            if principal.birthdate is None or principal.birthdate > now.date():
                raise IdentityError(IdentityFailure.BIRTHDATE_REQUIRED)
            existing = records.get(principal.subject)
            if existing is None:
                student = StudentIdentity(
                    principal.subject,
                    display_name,
                    principal.birthdate,
                    now,
                    enrollment_id=str(uuid4()),
                )
            else:
                student = replace(
                    existing,
                    display_name=display_name,
                    birthdate=principal.birthdate,
                    updated_at=now,
                )
            records.save(student)
            return student

    def create_invitation(self, principal: Principal) -> InvitationCode:
        require_role(principal, IdentityRole.STUDENT)
        with self._transaction() as (records, now):
            student = _find_student(records, principal.subject)
            code = token_urlsafe(32)
            expires_at = now + timedelta(minutes=self.policy.invite_valid_minutes)
            invitation = GuardianInvite(sha256(code.encode()).hexdigest(), expires_at)
            records.save(replace(student, invitation=invitation, updated_at=now))
            return InvitationCode(code, expires_at)

    def cancel_invitation(self, principal: Principal) -> None:
        require_role(principal, IdentityRole.STUDENT)
        with self._transaction() as (records, now):
            student = _find_student(records, principal.subject)
            records.save(replace(student, invitation=None, updated_at=now))

    def accept_invitation(self, principal: Principal, code: str) -> GuardianStudent:
        require_role(principal, IdentityRole.GUARDIAN)
        with self._transaction() as (records, now):
            student = records.by_invitation(sha256(code.encode()).hexdigest())
            if student is None or student.subject == principal.subject:
                raise IdentityError(IdentityFailure.INVITATION_NOT_FOUND)
            if any(binding.guardian_subject == principal.subject for binding in student.bindings):
                raise IdentityError(IdentityFailure.BINDING_EXISTS)
            binding = GuardianBinding(str(uuid4()), principal.subject, now)
            records.save(
                replace(
                    student, invitation=None, bindings=(*student.bindings, binding), updated_at=now
                )
            )
            return self._guardian_student(student, binding, now)

    def revoke_student_binding(self, principal: Principal, binding_id: str) -> None:
        require_role(principal, IdentityRole.STUDENT)
        with self._transaction() as (records, now):
            student = _find_student(records, principal.subject)
            if not any(binding.id == binding_id for binding in student.bindings):
                raise IdentityError(IdentityFailure.BINDING_NOT_FOUND)
            self._remove_binding(records, student, binding_id, now)

    def _guardian_binding(
        self, records: IdentityRecords, guardian: str, binding_id: str
    ) -> tuple[StudentIdentity, GuardianBinding]:
        for student in records.by_guardian(guardian):
            if (binding := _matching_binding(student, binding_id, guardian)) is not None:
                return student, binding
        raise IdentityError(IdentityFailure.BINDING_NOT_FOUND)

    @staticmethod
    def _remove_binding(
        records: IdentityRecords, student: StudentIdentity, binding_id: str, now: datetime
    ) -> None:
        remaining = tuple(binding for binding in student.bindings if binding.id != binding_id)
        records.save(replace(student, bindings=remaining, updated_at=now))

    def revoke_guardian_binding(self, principal: Principal, binding_id: str) -> None:
        require_role(principal, IdentityRole.GUARDIAN)
        with self._transaction() as (records, now):
            student, _ = self._guardian_binding(records, principal.subject, binding_id)
            self._remove_binding(records, student, binding_id, now)

    def _guardian_student(
        self, student: StudentIdentity, binding: GuardianBinding, now: datetime
    ) -> GuardianStudent:
        return GuardianStudent(
            binding,
            student.display_name,
            self.policy.consent_role(student.birthdate, now.date()) == IdentityRole.GUARDIAN,
            tuple(entry for entry in student.consent if entry.binding_id == binding.id),
        )

    def guardian_students(self, principal: Principal) -> tuple[GuardianStudent, ...]:
        require_role(principal, IdentityRole.GUARDIAN)
        with self._transaction() as (records, now):
            return tuple(
                self._guardian_student(student, binding, now)
                for student in records.by_guardian(principal.subject)
                for binding in student.bindings
                if binding.guardian_subject == principal.subject
            )

    def record_student_consent(
        self, principal: Principal, version: str, decision: ConsentDecision
    ) -> StudentIdentity:
        require_role(principal, IdentityRole.STUDENT)
        with self._transaction() as (records, now):
            student = _find_student(records, principal.subject)
            return self._save_consent(
                records, student, ConsentRecord(version, decision, IdentityRole.STUDENT, now)
            )

    def record_guardian_consent(
        self, principal: Principal, binding_id: str, version: str, decision: ConsentDecision
    ) -> GuardianStudent:
        require_role(principal, IdentityRole.GUARDIAN)
        with self._transaction() as (records, now):
            student, binding = self._guardian_binding(records, principal.subject, binding_id)
            updated = self._save_consent(
                records,
                student,
                ConsentRecord(version, decision, IdentityRole.GUARDIAN, now, binding.id),
            )
            return self._guardian_student(updated, binding, now)

    def _save_consent(
        self, records: IdentityRecords, student: StudentIdentity, entry: ConsentRecord
    ) -> StudentIdentity:
        required_role = self.policy.consent_role(student.birthdate, entry.recorded_at.date())
        if entry.decision == ConsentDecision.GRANTED and entry.role != required_role:
            raise IdentityError(IdentityFailure.FORBIDDEN)
        if entry.version != self.policy.consent_version:
            raise IdentityError(IdentityFailure.CONSENT_VERSION_MISMATCH)
        updated = replace(student, consent=(*student.consent, entry), updated_at=entry.recorded_at)
        records.save(updated)
        return updated

    def delete_profile(self, principal: Principal) -> datetime:
        require_role(principal, IdentityRole.STUDENT)
        removed: tuple[RemovedStudent, ...] = ()
        with self._transaction() as (records, now):
            existing = records.get(principal.subject)
            if existing is not None:
                records.delete(principal.subject)
                removed = (RemovedStudent(principal.subject, existing.enrollment_id),)
        if removed and self._removal_listener is not None:
            self._removal_listener.on_students_removed(removed)
        return now
