from datetime import date, datetime, timedelta
from typing import Literal, Self

from pydantic import BaseModel, ConfigDict, Field

from duvi_api.application.student_identity import GuardianStudent
from duvi_api.domain.student_identity import (
    ConsentDecision,
    ConsentRecord,
    IdentityPolicy,
    IdentityRole,
    StudentIdentity,
)
from duvi_api.interfaces.http.papers_schemas import PaperDto


class IdentityInput(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class StudentProfileInput(IdentityInput):
    display_name: str = Field(min_length=1, max_length=80, pattern=r"^[^\x00]+$")


class GuardianInviteInput(IdentityInput):
    code: str = Field(min_length=43, max_length=43, pattern=r"^[A-Za-z0-9_-]+$")


class ConsentInput(IdentityInput):
    version: str = Field(min_length=1, max_length=32)
    decision: ConsentDecision


class GuardianInviteDto(BaseModel):
    code: str
    expires_at: datetime


class GuardianLinkDto(BaseModel):
    binding_id: str
    bound_at: datetime


class ConsentRecordDto(BaseModel):
    version: str
    decision: ConsentDecision
    role: IdentityRole
    binding_id: str | None
    recorded_at: datetime

    @classmethod
    def from_domain(cls, entry: ConsentRecord) -> Self:
        return cls(
            version=entry.version,
            decision=entry.decision,
            role=entry.role,
            binding_id=entry.binding_id,
            recorded_at=entry.recorded_at,
        )


class StudentProfileDto(BaseModel):
    display_name: str
    birthdate: date
    guardians: list[GuardianLinkDto]
    invitation_expires_at: datetime | None
    consent_required_from: IdentityRole
    consent_current: bool
    consent: list[ConsentRecordDto]
    expires_at: datetime

    @classmethod
    def from_domain(cls, student: StudentIdentity, policy: IdentityPolicy, today: date) -> Self:
        return cls(
            display_name=student.display_name,
            birthdate=student.birthdate,
            guardians=[
                GuardianLinkDto(binding_id=binding.id, bound_at=binding.bound_at)
                for binding in student.bindings
            ],
            invitation_expires_at=student.invitation.expires_at if student.invitation else None,
            consent_required_from=policy.consent_role(student.birthdate, today),
            consent_current=student.has_current_consent(policy, today),
            consent=[ConsentRecordDto.from_domain(entry) for entry in student.consent],
            expires_at=student.updated_at + timedelta(days=policy.inactive_identity_days),
        )


class LinkedStudentDto(BaseModel):
    link: GuardianLinkDto
    display_name: str
    consent_required: bool
    consent: list[ConsentRecordDto]

    @classmethod
    def from_use_case(cls, student: GuardianStudent) -> Self:
        return cls(
            link=GuardianLinkDto(binding_id=student.binding.id, bound_at=student.binding.bound_at),
            display_name=student.display_name,
            consent_required=student.consent_required,
            consent=[ConsentRecordDto.from_domain(entry) for entry in student.consent],
        )


class IdentityPolicyDto(BaseModel):
    roles: list[IdentityRole]
    guardian_consent_age: int
    consent_version: str
    consent_purpose: Literal["paper_processing"] = "paper_processing"
    guardian_invite_minutes: int
    identity_retention_days: int
    paper_retention_days: int = 365
    data_scope: Literal["duvi_student_identity"] = "duvi_student_identity"


class IdentityExportDto(BaseModel):
    exported_at: datetime
    student: StudentProfileDto
    papers: list[PaperDto]


class IdentityDeletionDto(BaseModel):
    status: Literal["deleted"] = "deleted"
    deleted_at: datetime
