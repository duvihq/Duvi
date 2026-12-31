from dataclasses import dataclass
from typing import NewType

KnowledgeNodeId = NewType("KnowledgeNodeId", str)
QuestionId = NewType("QuestionId", str)
LearnerId = NewType("LearnerId", str)
AttemptId = NewType("AttemptId", str)
CourseId = NewType("CourseId", str)
LessonId = NewType("LessonId", str)
AssetKey = NewType("AssetKey", str)


@dataclass(frozen=True, slots=True)
class KnowledgeNode:
    id: KnowledgeNodeId
    title: str
    prerequisite_ids: tuple[KnowledgeNodeId, ...] = ()


@dataclass(frozen=True, slots=True)
class Question:
    id: QuestionId
    knowledge_node_id: KnowledgeNodeId
    prompt: str
    choices: tuple[str, ...]
    correct_choice_index: int
    difficulty: float  # Normalized scale in [0.0, 1.0].
    wiki_card_slug: str


@dataclass(frozen=True, slots=True)
class MasterySnapshot:
    learner_id: LearnerId
    node_scores: dict[KnowledgeNodeId, float]  # Per-node proficiency in [0.0, 1.0].
    recent_question_ids: tuple[QuestionId, ...] = ()

    def score_for(self, node_id: KnowledgeNodeId, default: float = 0.5) -> float:
        return self.node_scores.get(node_id, default)

    def after_attempt(
        self, node_id: KnowledgeNodeId, score: float, question_id: QuestionId
    ) -> "MasterySnapshot":
        return MasterySnapshot(
            self.learner_id,
            {**self.node_scores, node_id: score},
            (*self.recent_question_ids[-9:], question_id),
        )


@dataclass(frozen=True, slots=True)
class GradingOutcome:
    score: float  # Normalized score in [0.0, 1.0].
    is_correct: bool
    weak_node_ids: tuple[KnowledgeNodeId, ...]
    feedback: str


@dataclass(frozen=True, slots=True)
class CourseLesson:
    id: LessonId
    course_id: CourseId
    title: str
    knowledge_node_id: KnowledgeNodeId
    difficulty: float
    media_asset_key: AssetKey
    asset_version: int


@dataclass(frozen=True, slots=True)
class CourseRecommendation:
    lesson: CourseLesson
    media_url: str
    reason: str
    priority: float
