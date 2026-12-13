from dataclasses import dataclass
from datetime import date, datetime
from enum import StrEnum


class IdentityRole(StrEnum):
    STUDENT = "student"
    GUARDIAN = "guardian"


@dataclass(frozen=True)
class Principal:
    subject: str
    roles: frozenset[IdentityRole]
    birthdate: date | None


@dataclass(frozen=True)
class IdentityPolicy:
    guardian_consent_age: int
    consent_version: str
    invite_valid_minutes: int
    inactive_identity_days: int

    def consent_role(self, birthdate: date, today: date) -> IdentityRole:
        age = (
            today.year
            - birthdate.year
            - ((today.month, today.day) < (birthdate.month, birthdate.day))
        )
        return IdentityRole.GUARDIAN if age < self.guardian_consent_age else IdentityRole.STUDENT


@dataclass(frozen=True)
class GuardianInvite:
    digest: str
    expires_at: datetime


@dataclass(frozen=True)
class GuardianBinding:
    id: str
    guardian_subject: str
    bound_at: datetime


class ConsentDecision(StrEnum):
    GRANTED = "granted"
    WITHDRAWN = "withdrawn"


@dataclass(frozen=True)
class ConsentRecord:
    version: str
    decision: ConsentDecision
    role: IdentityRole
    recorded_at: datetime
    binding_id: str | None = None


@dataclass(frozen=True)
class StudentIdentity:
    subject: str
    display_name: str
    birthdate: date
    updated_at: datetime
    invitation: GuardianInvite | None = None
    bindings: tuple[GuardianBinding, ...] = ()
    consent: tuple[ConsentRecord, ...] = ()
    enrollment_id: str = ""

    def has_current_consent(self, policy: IdentityPolicy, today: date) -> bool:
        role = policy.consent_role(self.birthdate, today)
        binding_ids = (
            {binding.id for binding in self.bindings} if role == IdentityRole.GUARDIAN else {None}
        )
        seen: set[str | None] = set()
        for entry in reversed(self.consent):
            if (
                entry.role != role
                or entry.binding_id not in binding_ids
                or entry.binding_id in seen
                or entry.version != policy.consent_version
            ):
                continue
            seen.add(entry.binding_id)
            if entry.decision == ConsentDecision.GRANTED:
                return True
        return False
