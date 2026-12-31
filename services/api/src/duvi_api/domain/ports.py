from collections.abc import Callable
from datetime import timedelta
from typing import Protocol

from duvi_api.domain.attempt_state import AttemptGraded, AttemptSubmitted
from duvi_api.domain.models import (
    AssetKey,
    CourseLesson,
    GradingOutcome,
    KnowledgeNode,
    KnowledgeNodeId,
    LearnerId,
    MasterySnapshot,
    Question,
    QuestionId,
)


class QuestionReader(Protocol):
    def get_by_id(self, question_id: QuestionId) -> Question | None: ...

    def list_by_nodes(
        self, node_ids: tuple[KnowledgeNodeId, ...] | None = None
    ) -> list[Question]: ...


class KnowledgeGraphReader(Protocol):
    def get_node(self, node_id: KnowledgeNodeId) -> KnowledgeNode | None: ...


class MasteryReader(Protocol):
    def get_snapshot(self, learner_id: LearnerId) -> MasterySnapshot: ...


class AttemptStore(Protocol):
    def record_once(
        self,
        submission: AttemptSubmitted,
        node_id: KnowledgeNodeId,
        evaluate: Callable[[float], tuple[AttemptGraded, float]],
    ) -> tuple[AttemptGraded, MasterySnapshot]:
        """Atomically apply a pure evaluator or replay this learner's original result."""
        ...


class AdaptiveSelector(Protocol):
    def select_next(
        self,
        candidates: list[Question],
        mastery: MasterySnapshot,
    ) -> Question | None: ...


class ObjectiveGrader(Protocol):
    def grade(self, question: Question, selected_choice_index: int) -> GradingOutcome: ...


class CourseLessonReader(Protocol):
    def list_by_nodes(self, node_ids: tuple[KnowledgeNodeId, ...]) -> list[CourseLesson]: ...


class AssetUrlSigner(Protocol):
    def sign_read_url(self, asset_key: AssetKey, version: int, ttl: timedelta) -> str: ...
