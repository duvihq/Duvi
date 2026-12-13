from enum import StrEnum
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator

from duvi_api.domain.content_review import Actor, Role, require_role


class StrictBody(BaseModel):
    model_config = ConfigDict(strict=True, extra="forbid", str_strip_whitespace=True)


class Budget(StrictBody):
    key: Literal["daily_study_time_budget"]
    minutes: Annotated[int, Field(ge=1, le=1440)] = 45


class SubjectWeights(StrictBody):
    key: Literal["subject_score_weight"]
    chinese: Annotated[int, Field(ge=0, le=750)] = 150
    math: Annotated[int, Field(ge=0, le=750)] = 150
    foreign_language: Annotated[int, Field(ge=0, le=750)] = 150
    electives: Annotated[int, Field(ge=0, le=750)] = 300

    @model_validator(mode="after")
    def total(self) -> "SubjectWeights":
        if self.chinese + self.math + self.foreign_language + self.electives == 0:
            raise ValueError("At least one subject must carry positive weight.")
        return self


Task = Literal["homework", "remediation", "preview"]


class TaskPriority(StrictBody):
    key: Literal["task_conflict_priority"]
    order: Annotated[list[Task], Field(min_length=3, max_length=3)] = Field(
        default_factory=lambda: ["homework", "remediation", "preview"]
    )

    @model_validator(mode="after")
    def unique(self) -> "TaskPriority":
        if len(set(self.order)) != 3:
            raise ValueError("List all three tasks once.")
        return self


class IncompleteTask(StrictBody):
    key: Literal["incomplete_task_policy"]
    action: Literal["rollover_once_then_drop", "compress", "drop"] = "rollover_once_then_drop"


Cutoff = Annotated[float, Field(ge=0, le=100)]


class GradingBands(StrictBody):
    key: Literal["grading_band_table"]
    sss: Cutoff = 97
    ss: Cutoff = 92.5
    s: Cutoff = 87.5
    a: Cutoff = 80
    b: Cutoff = 60

    @model_validator(mode="after")
    def descending(self) -> "GradingBands":
        if not (self.sss > self.ss > self.s > self.a > self.b > 0):
            raise ValueError("Band cutoffs must be strictly descending above zero.")
        return self


class PraiseCopy(StrictBody):
    key: Literal["praise_copy_spec"]
    max_per_day: Annotated[int, Field(ge=0, le=20)] = 1
    requires_evidence: Literal[True] = True
    celebrate_score_drop: Literal[False] = False


Policy = Annotated[
    Budget | SubjectWeights | TaskPriority | IncompleteTask | GradingBands | PraiseCopy,
    Field(discriminator="key"),
]
DEFAULTS: tuple[Policy, ...] = (
    Budget(key="daily_study_time_budget"),
    SubjectWeights(key="subject_score_weight"),
    TaskPriority(key="task_conflict_priority"),
    IncompleteTask(key="incomplete_task_policy"),
    GradingBands(key="grading_band_table"),
    PraiseCopy(key="praise_copy_spec"),
)


class BudgetEditors(StrEnum):
    GUARDIAN = "guardian"
    SHARED = "guardian_and_student"
    STUDENT = "student"


def policy_roles(key: str, budget_editors: BudgetEditors) -> set[Role]:
    match key:
        case "daily_study_time_budget":
            match budget_editors:
                case BudgetEditors.GUARDIAN:
                    return {Role.GUARDIAN}
                case BudgetEditors.SHARED:
                    return {Role.GUARDIAN, Role.STUDENT}
                case BudgetEditors.STUDENT:
                    return {Role.STUDENT}
        case "task_conflict_priority":
            return {Role.CURRICULUM, Role.STUDENT}
        case _:
            return {Role.CURRICULUM}


def authorize_edit(actor: Actor, policy: Policy, budget_editors: BudgetEditors) -> None:
    require_role(actor, policy_roles(policy.key, budget_editors))
