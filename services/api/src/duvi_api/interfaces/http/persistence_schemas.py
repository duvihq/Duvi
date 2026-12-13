from datetime import date, datetime
from decimal import Decimal
from typing import Annotated, Any

from pydantic import BaseModel, ConfigDict, Field
from pydantic.json_schema import models_json_schema

from duvi_api.domain.content_review import Status
from duvi_api.domain.persistence import StudyTaskKind

RecordId = Annotated[str, Field(min_length=1)]
NodeId = Annotated[str, Field(pattern=r"^[a-z0-9_]+(\.[a-z0-9_]+)+$")]
Version = Annotated[int, Field(ge=1, le=2_147_483_647)]
Points = Annotated[Decimal, Field(ge=0, allow_inf_nan=False)]
Maximum = Annotated[Decimal, Field(gt=0, allow_inf_nan=False)]


class PersistenceDto(BaseModel):
    model_config = ConfigDict(extra="forbid")


class AssetReferenceDto(PersistenceDto):
    asset_key: Annotated[
        str,
        Field(pattern=r"^[a-z0-9_-]+(?:/[a-z0-9_.-]+)*$", max_length=256),
    ]
    version: Version


class KnowledgeNodeDto(PersistenceDto):
    id: NodeId
    title: RecordId
    prerequisite_ids: list[NodeId]


class ContentEditionDto(PersistenceDto):
    package: RecordId
    version: Version


class ContentVersionDto(PersistenceDto):
    edition: ContentEditionDto
    status: Status
    reviewer_id: RecordId | None
    published_at: datetime | None


class ConceptCardDto(PersistenceDto):
    node_id: NodeId
    edition: ContentEditionDto
    body: RecordId


class QuestionVersionDto(PersistenceDto):
    question_id: RecordId
    version: Version


class BankQuestionDto(PersistenceDto):
    ref: QuestionVersionDto
    edition: ContentEditionDto
    prompt_latex: RecordId
    difficulty: Annotated[float, Field(ge=0, le=1)]
    node_ids: Annotated[list[NodeId], Field(min_length=1)]
    figures: list[AssetReferenceDto]


class RubricVersionDto(PersistenceDto):
    question: QuestionVersionDto
    version: Version


class RubricCriterionDto(PersistenceDto):
    id: RecordId
    description: RecordId
    evidence: RecordId
    max_score: Maximum


class RubricDto(PersistenceDto):
    ref: RubricVersionDto
    criteria: Annotated[list[RubricCriterionDto], Field(min_length=1)]


class StudyTaskDto(PersistenceDto):
    id: RecordId
    kind: StudyTaskKind
    estimated_minutes: Annotated[int, Field(gt=0)]
    reason: RecordId
    node_ids: Annotated[list[NodeId], Field(min_length=1)]


class StudyPlanDto(PersistenceDto):
    learner_id: RecordId
    study_date: date
    revision: Version
    budget_minutes: Annotated[int, Field(gt=0)]
    tasks: list[StudyTaskDto]


class StepScoreDto(PersistenceDto):
    item_id: RecordId
    rubric: RubricVersionDto
    criterion_id: RecordId
    awarded: Points
    justification: RecordId


class ScoreRecordDto(PersistenceDto):
    id: RecordId
    learner_id: RecordId
    scored_at: datetime
    raw_score: Points
    max_score: Maximum
    difficulty_profile: RecordId
    node_ids: Annotated[list[NodeId], Field(min_length=1)]
    steps: Annotated[list[StepScoreDto], Field(min_length=1)]


def persistence_json_schema() -> dict[str, Any]:
    _, schema = models_json_schema(
        [
            (KnowledgeNodeDto, "serialization"),
            (ConceptCardDto, "serialization"),
            (BankQuestionDto, "serialization"),
            (RubricDto, "serialization"),
            (StudyPlanDto, "serialization"),
            (ScoreRecordDto, "serialization"),
            (ContentVersionDto, "serialization"),
        ],
        title="Duvi Phase-one Persistence Contracts",
    )
    return {"$schema": "https://json-schema.org/draft/2020-12/schema", **schema}
