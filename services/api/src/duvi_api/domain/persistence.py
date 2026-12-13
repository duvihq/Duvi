import re
from dataclasses import dataclass
from datetime import date, datetime
from decimal import Decimal
from enum import StrEnum
from typing import Protocol

from duvi_api.domain.content_review import Edition, Review
from duvi_api.domain.models import AssetKey, KnowledgeNode, KnowledgeNodeId, LearnerId, QuestionId


@dataclass(frozen=True, slots=True)
class AssetReference:
    asset_key: AssetKey
    version: int

    def __post_init__(self) -> None:
        if not re.fullmatch(r"[a-z0-9_-]+(?:/[a-z0-9_.-]+)*", self.asset_key) or (
            set(self.asset_key.split("/")) & {".", ".."}
        ):
            raise ValueError("Expected a logical asset key.")
        if len(self.asset_key) > 256 or not 1 <= self.version <= 2_147_483_647:
            raise ValueError("Invalid asset key length or version.")


@dataclass(frozen=True, slots=True)
class QuestionVersion:
    question_id: QuestionId
    version: int


@dataclass(frozen=True, slots=True)
class BankQuestion:
    ref: QuestionVersion
    edition: Edition
    prompt_latex: str
    difficulty: float
    node_ids: tuple[KnowledgeNodeId, ...]
    figures: tuple[AssetReference, ...] = ()

    def __post_init__(self) -> None:
        _require_nodes(self.node_ids)


@dataclass(frozen=True, slots=True)
class RubricVersion:
    question: QuestionVersion
    version: int


@dataclass(frozen=True, slots=True)
class RubricCriterion:
    id: str
    description: str
    evidence: str
    max_score: Decimal


@dataclass(frozen=True, slots=True)
class Rubric:
    ref: RubricVersion
    criteria: tuple[RubricCriterion, ...]

    def __post_init__(self) -> None:
        if not self.criteria or len({item.id for item in self.criteria}) != len(self.criteria):
            raise ValueError("A rubric needs unique criteria.")


@dataclass(frozen=True, slots=True)
class Embedding:
    model: str
    values: tuple[float, ...]


@dataclass(frozen=True, slots=True)
class ConceptCard:
    node_id: KnowledgeNodeId
    edition: Edition
    body: str


class StudyTaskKind(StrEnum):
    REMEDIATION = "remediation"
    HOMEWORK_FOLLOW_UP = "homework_follow_up"
    PREVIEW = "preview"
    ASSESSMENT = "assessment"


def _require_nodes(node_ids: tuple[KnowledgeNodeId, ...]) -> None:
    if not node_ids or len(set(node_ids)) != len(node_ids):
        raise ValueError("Expected at least one node ID and no duplicates.")


@dataclass(frozen=True, slots=True)
class StudyTask:
    id: str
    kind: StudyTaskKind
    estimated_minutes: int
    reason: str
    node_ids: tuple[KnowledgeNodeId, ...]

    def __post_init__(self) -> None:
        _require_nodes(self.node_ids)
        if self.estimated_minutes < 1:
            raise ValueError("Study tasks need positive minutes.")


@dataclass(frozen=True, slots=True)
class StudyPlan:
    learner_id: LearnerId
    study_date: date
    revision: int
    budget_minutes: int
    tasks: tuple[StudyTask, ...]

    def __post_init__(self) -> None:
        if self.budget_minutes < 1 or sum(task.estimated_minutes for task in self.tasks) > (
            self.budget_minutes
        ):
            raise ValueError("Study tasks exceed the available budget.")
        if len({task.id for task in self.tasks}) != len(self.tasks):
            raise ValueError("Study task IDs must be unique within a plan.")


@dataclass(frozen=True, slots=True)
class StepScore:
    item_id: str
    rubric: RubricVersion
    criterion_id: str
    awarded: Decimal
    justification: str

    def __post_init__(self) -> None:
        if not self.awarded.is_finite() or self.awarded < 0:
            raise ValueError("Awarded points must be finite and nonnegative.")


@dataclass(frozen=True, slots=True)
class ScoreRecord:
    id: str
    learner_id: LearnerId
    scored_at: datetime
    raw_score: Decimal
    max_score: Decimal
    difficulty_profile: str
    node_ids: tuple[KnowledgeNodeId, ...]
    steps: tuple[StepScore, ...]

    def __post_init__(self) -> None:
        _require_nodes(self.node_ids)
        if self.scored_at.utcoffset() is None:
            raise ValueError("A score needs a timezone-aware timestamp.")
        if (
            not self.raw_score.is_finite()
            or not self.max_score.is_finite()
            or not 0 <= self.raw_score <= self.max_score
            or self.max_score == 0
        ):
            raise ValueError("Expected finite scores between zero and a positive maximum.")
        if not self.steps or self.raw_score != sum(step.awarded for step in self.steps):
            raise ValueError("Raw points must equal the sum of awarded step points.")
        item_rubrics: dict[str, RubricVersion] = {}
        seen: set[tuple[str, str]] = set()
        for step in self.steps:
            key = (step.item_id, step.criterion_id)
            if key in seen or item_rubrics.setdefault(step.item_id, step.rubric) != step.rubric:
                raise ValueError("Each item uses one rubric and each criterion is scored once.")
            seen.add(key)


class QuestionBankReader(Protocol):
    def get_question(self, ref: QuestionVersion) -> BankQuestion | None: ...
    def list_questions(self, node_id: KnowledgeNodeId, *, limit: int) -> list[BankQuestion]: ...


class QuestionBankWriter(Protocol):
    def add_question(self, question: BankQuestion) -> None: ...


class RubricReader(Protocol):
    def get_rubric(self, ref: RubricVersion) -> Rubric | None: ...


class RubricWriter(Protocol):
    def add_rubric(self, rubric: Rubric) -> None: ...


class KnowledgeNodeWriter(Protocol):
    def add_node(self, node: KnowledgeNode) -> None: ...


class ConceptCardWriter(Protocol):
    def add_card(self, card: ConceptCard, embedding: Embedding | None = None) -> None: ...


class ConceptCardSearch(Protocol):
    def similar_cards(self, embedding: Embedding, *, limit: int) -> list[ConceptCard]: ...
    def matching_cards(self, query: str, *, limit: int) -> list[ConceptCard]: ...


class StudyPlanReader(Protocol):
    def get_plan(self, learner_id: LearnerId, day: date, revision: int) -> StudyPlan | None: ...
    def latest_plan(self, learner_id: LearnerId, day: date) -> StudyPlan | None: ...


class StudyPlanWriter(Protocol):
    def append_plan(self, plan: StudyPlan) -> None: ...


class ScoreReader(Protocol):
    def get_score(self, learner_id: LearnerId, score_id: str) -> ScoreRecord | None: ...
    def list_scores(self, learner_id: LearnerId, *, limit: int) -> list[ScoreRecord]: ...


class ScoreWriter(Protocol):
    def append_score(self, score: ScoreRecord) -> None: ...


class ContentVersionReader(Protocol):
    def get_version(self, edition: Edition) -> Review | None: ...
    def published_payload(self, tier: int, key: str) -> str: ...


class AssetReferenceReader(Protocol):
    def get_asset(self, ref: AssetReference) -> AssetReference | None: ...


class AssetReferenceWriter(Protocol):
    def register_asset(self, ref: AssetReference) -> None: ...


class AssetUploader(Protocol):
    def upload(self, ref: AssetReference, body: bytes, content_type: str) -> None: ...
