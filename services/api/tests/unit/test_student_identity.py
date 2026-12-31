from datetime import UTC, date, datetime, timedelta

import pytest

from duvi_api.application.student_identity import (
    IdentityError,
    IdentityFailure,
    StudentIdentityService,
)
from duvi_api.domain.student_identity import (
    ConsentDecision,
    IdentityPolicy,
    IdentityRole,
    Principal,
)
from duvi_api.infrastructure.identity_memory import InMemoryIdentityStore

STUDENT = Principal("student", frozenset({IdentityRole.STUDENT}), date(2012, 6, 2))
GUARDIAN = Principal("guardian", frozenset({IdentityRole.GUARDIAN}), None)


def test_invite_and_record_expiry_follow_clock_not_reads() -> None:
    now = datetime(2026, 6, 1, tzinfo=UTC)
    store = InMemoryIdentityStore()
    service = StudentIdentityService(store, IdentityPolicy(14, "1", 30, 10), lambda: now)
    service.save_profile(STUDENT, "Mina")
    invitation = service.create_invitation(STUDENT)
    now += timedelta(minutes=30)
    with pytest.raises(IdentityError, match=IdentityFailure.INVITATION_NOT_FOUND):
        service.accept_invitation(GUARDIAN, invitation.code)
    assert service.profile(STUDENT).invitation is None
    now += timedelta(days=9)
    assert service.profile(STUDENT).display_name == "Mina"
    now += timedelta(days=1) - timedelta(minutes=30)
    service.expire()
    with store.transaction() as records:
        assert records.get(STUDENT.subject) is None


def test_consent_recomputed_on_age_boundary_and_policy_version() -> None:
    today = date(2026, 6, 1)
    now = datetime(2026, 6, 1, tzinfo=UTC)
    policy = IdentityPolicy(14, "1", 30, 10)
    service = StudentIdentityService(InMemoryIdentityStore(), policy, lambda: now)
    service.save_profile(STUDENT, "Mina")
    invitation = service.create_invitation(STUDENT)
    bound = service.accept_invitation(GUARDIAN, invitation.code)
    service.record_guardian_consent(GUARDIAN, bound.binding.id, "1", ConsentDecision.GRANTED)
    student = service.profile(STUDENT)
    assert student.has_current_consent(policy, today)
    assert not student.has_current_consent(IdentityPolicy(14, "2", 30, 10), today)
    assert not student.has_current_consent(policy, today + timedelta(days=1))
