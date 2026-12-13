from dataclasses import dataclass
from datetime import datetime
from enum import StrEnum


class Role(StrEnum):
    STUDENT = "student"
    GUARDIAN = "guardian"
    CURRICULUM = "curriculum"
    OPERATOR = "operator"
    SUPPORT = "support"


@dataclass(frozen=True)
class Actor:
    id: str
    role: Role


class Status(StrEnum):
    DRAFT = "draft"
    IN_REVIEW = "in_review"
    APPROVED = "approved"
    PUBLISHED = "published"
    DEPRECATED = "deprecated"


class Decision(StrEnum):
    SUBMIT = "submit"
    APPROVE = "approve"
    REJECT = "reject"
    PUBLISH = "publish"
    DEPRECATE = "deprecate"


class ContentError(ValueError):
    pass


class Forbidden(ContentError):
    pass


class Conflict(ContentError):
    pass


class Missing(ContentError):
    pass


@dataclass(frozen=True)
class Edition:
    package: str
    version: int


@dataclass(frozen=True)
class Review:
    edition: Edition
    digest: str
    status: Status
    reviewer_id: str | None = None
    published_at: datetime | None = None


_TRANSITIONS = {
    Decision.SUBMIT: (Status.DRAFT, Status.IN_REVIEW, {Role.CURRICULUM, Role.OPERATOR}),
    Decision.APPROVE: (Status.IN_REVIEW, Status.APPROVED, {Role.CURRICULUM}),
    Decision.REJECT: (Status.IN_REVIEW, Status.DRAFT, {Role.CURRICULUM}),
    Decision.PUBLISH: (Status.APPROVED, Status.PUBLISHED, {Role.CURRICULUM, Role.OPERATOR}),
    Decision.DEPRECATE: (Status.PUBLISHED, Status.DEPRECATED, {Role.CURRICULUM, Role.OPERATOR}),
}


def require_role(actor: Actor, roles: set[Role]) -> None:
    if actor.role not in roles:
        raise Forbidden("This role cannot perform that action.")


def transition(review: Review, decision: Decision, actor: Actor, reason: str) -> Status:
    before, after, roles = _TRANSITIONS[decision]
    require_role(actor, roles)
    if review.status != before:
        raise Conflict(f"Cannot {decision} content in {review.status}.")
    if decision == Decision.REJECT and not reason.strip():
        raise ContentError("Rejection requires a reason.")
    return after
