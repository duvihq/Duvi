from collections.abc import Callable
from dataclasses import dataclass
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Response
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from duvi_api.application.identity_ports import IdentityTokenVerifier
from duvi_api.application.paper_lifecycle import PaperLifecycleService
from duvi_api.application.student_identity import (
    IdentityError,
    IdentityFailure,
    StudentIdentityService,
)
from duvi_api.domain.models import LearnerId
from duvi_api.domain.paper_capture import PaperStorageUnavailableError
from duvi_api.domain.student_identity import Principal, StudentIdentity
from duvi_api.interfaces.http.identity_schemas import (
    ConsentInput,
    GuardianInviteDto,
    GuardianInviteInput,
    IdentityDeletionDto,
    IdentityExportDto,
    IdentityPolicyDto,
    LinkedStudentDto,
    StudentProfileDto,
    StudentProfileInput,
)
from duvi_api.interfaces.http.papers_schemas import PaperDto


@dataclass(frozen=True, slots=True)
class PaperOwner:
    learner_id: LearnerId
    enrollment_id: str | None = None


def _perform[T](operation: Callable[[], T]) -> T:
    try:
        return operation()
    except PaperStorageUnavailableError as exc:
        raise HTTPException(
            status_code=503,
            detail={"code": "paper_storage_unavailable", "message": str(exc)},
        ) from exc
    except IdentityError as exc:
        match exc.failure:
            case IdentityFailure.FORBIDDEN | IdentityFailure.BIRTHDATE_REQUIRED:
                status_code = 403
            case (
                IdentityFailure.PROFILE_NOT_FOUND
                | IdentityFailure.INVITATION_NOT_FOUND
                | IdentityFailure.BINDING_NOT_FOUND
            ):
                status_code = 404
            case IdentityFailure.BINDING_EXISTS | IdentityFailure.CONSENT_VERSION_MISMATCH:
                status_code = 409
        raise HTTPException(status_code=status_code, detail=exc.failure.value) from exc


def build_authenticator(verifier: IdentityTokenVerifier | None) -> Callable[..., Principal]:
    bearer = HTTPBearer(auto_error=False, bearerFormat="JWT")

    def authenticate(
        response: Response,
        credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)],
    ) -> Principal:
        principal = verifier.verify(credentials.credentials) if verifier and credentials else None
        if principal is None:
            raise HTTPException(
                status_code=401,
                detail="authentication_required",
                headers={"WWW-Authenticate": "Bearer"},
            )
        response.headers["Cache-Control"] = "no-store"
        return principal

    return authenticate


def build_paper_owner(
    service: StudentIdentityService, verifier: IdentityTokenVerifier | None
) -> Callable[..., PaperOwner]:
    authenticate = build_authenticator(verifier)

    def require_consent(principal: Annotated[Principal, Depends(authenticate)]) -> PaperOwner:
        student = _perform(lambda: service.profile(principal))
        if not student.has_current_consent(service.policy, service.now().date()):
            raise HTTPException(status_code=403, detail="paper_consent_required")
        return PaperOwner(
            learner_id=LearnerId(student.subject),
            enrollment_id=student.enrollment_id or None,
        )

    return require_consent


def build_paper_access(
    service: StudentIdentityService, verifier: IdentityTokenVerifier | None
) -> Callable[..., LearnerId]:
    require_owner = build_paper_owner(service, verifier)

    def require_consent(owner: Annotated[PaperOwner, Depends(require_owner)]) -> LearnerId:
        return owner.learner_id

    return require_consent


def build_identity_router(
    service: StudentIdentityService,
    verifier: IdentityTokenVerifier | None,
    *,
    paper_lifecycle: PaperLifecycleService | None = None,
) -> APIRouter:
    router = APIRouter(
        prefix="/v1/identity",
        tags=["identity"],
        responses={
            401: {"description": "Valid Keycloak access token required"},
            403: {"description": "The account is not authorized for this action"},
        },
    )
    authenticate = build_authenticator(verifier)

    def profile_dto(student: StudentIdentity) -> StudentProfileDto:
        return StudentProfileDto.from_domain(student, service.policy, service.now().date())

    @router.get("/policy")
    def get_policy(principal: Annotated[Principal, Depends(authenticate)]) -> IdentityPolicyDto:
        if not principal.roles:
            raise HTTPException(status_code=403, detail=IdentityFailure.FORBIDDEN.value)
        return IdentityPolicyDto(
            roles=sorted(principal.roles),
            guardian_consent_age=service.policy.guardian_consent_age,
            consent_version=service.policy.consent_version,
            guardian_invite_minutes=service.policy.invite_valid_minutes,
            identity_retention_days=service.policy.inactive_identity_days,
            paper_retention_days=(
                paper_lifecycle.retention_days
                if paper_lifecycle is not None
                else service.policy.inactive_identity_days
            ),
        )

    @router.get("/me")
    def get_profile(principal: Annotated[Principal, Depends(authenticate)]) -> StudentProfileDto:
        return profile_dto(_perform(lambda: service.profile(principal)))

    @router.put("/me")
    def put_profile(
        payload: StudentProfileInput, principal: Annotated[Principal, Depends(authenticate)]
    ) -> StudentProfileDto:
        return profile_dto(_perform(lambda: service.save_profile(principal, payload.display_name)))

    @router.post("/me/guardian-invite", status_code=201)
    def create_invitation(
        principal: Annotated[Principal, Depends(authenticate)],
    ) -> GuardianInviteDto:
        invitation = _perform(lambda: service.create_invitation(principal))
        return GuardianInviteDto(code=invitation.code, expires_at=invitation.expires_at)

    @router.delete("/me/guardian-invite", status_code=204)
    def cancel_invitation(principal: Annotated[Principal, Depends(authenticate)]) -> None:
        _perform(lambda: service.cancel_invitation(principal))

    @router.delete("/me/guardians/{binding_id}", status_code=204)
    def revoke_guardian(
        binding_id: UUID, principal: Annotated[Principal, Depends(authenticate)]
    ) -> None:
        _perform(lambda: service.revoke_student_binding(principal, str(binding_id)))

    @router.post("/guardian/students", status_code=201)
    def accept_invitation(
        payload: GuardianInviteInput, principal: Annotated[Principal, Depends(authenticate)]
    ) -> LinkedStudentDto:
        return LinkedStudentDto.from_use_case(
            _perform(lambda: service.accept_invitation(principal, payload.code))
        )

    @router.get("/guardian/students")
    def get_linked_students(
        principal: Annotated[Principal, Depends(authenticate)],
    ) -> list[LinkedStudentDto]:
        return [
            LinkedStudentDto.from_use_case(student)
            for student in _perform(lambda: service.guardian_students(principal))
        ]

    @router.delete("/guardian/students/{binding_id}", status_code=204)
    def revoke_student(
        binding_id: UUID, principal: Annotated[Principal, Depends(authenticate)]
    ) -> None:
        _perform(lambda: service.revoke_guardian_binding(principal, str(binding_id)))

    @router.put("/guardian/students/{binding_id}/consent")
    def set_guardian_consent(
        binding_id: UUID,
        payload: ConsentInput,
        principal: Annotated[Principal, Depends(authenticate)],
    ) -> LinkedStudentDto:
        return LinkedStudentDto.from_use_case(
            _perform(
                lambda: service.record_guardian_consent(
                    principal, str(binding_id), payload.version, payload.decision
                )
            )
        )

    @router.put("/me/consent")
    def set_student_consent(
        payload: ConsentInput, principal: Annotated[Principal, Depends(authenticate)]
    ) -> StudentProfileDto:
        return profile_dto(
            _perform(
                lambda: service.record_student_consent(principal, payload.version, payload.decision)
            )
        )

    @router.get("/me/export")
    def export_identity(
        principal: Annotated[Principal, Depends(authenticate)], response: Response
    ) -> IdentityExportDto:
        student = _perform(lambda: service.profile(principal))
        lifecycle = paper_lifecycle
        if lifecycle is not None:
            papers = _perform(
                lambda: lifecycle.export_owner_papers(
                    LearnerId(student.subject),
                    owner_enrollment_id=student.enrollment_id or None,
                )
            )
        else:
            papers = []
        response.headers["Content-Disposition"] = (
            'attachment; filename="duvi-student-identity.json"'
        )
        return IdentityExportDto(
            exported_at=service.now(),
            student=profile_dto(student),
            papers=[PaperDto.from_domain(paper) for paper in papers],
        )

    @router.delete("/me")
    def delete_identity(
        principal: Annotated[Principal, Depends(authenticate)],
    ) -> IdentityDeletionDto:
        return IdentityDeletionDto(deleted_at=_perform(lambda: service.delete_profile(principal)))

    return router
