from collections.abc import Callable
from dataclasses import replace
from threading import Lock

from duvi_api.domain.attempt_state import AttemptConflictError, AttemptGraded, AttemptSubmitted
from duvi_api.domain.models import (
    AssetKey,
    AttemptId,
    CourseId,
    CourseLesson,
    KnowledgeNode,
    KnowledgeNodeId,
    LearnerId,
    LessonId,
    MasterySnapshot,
    Question,
    QuestionId,
)


class InMemoryLearningStore:
    """In-memory adapter backing local exploration and hermetic tests."""

    def __init__(
        self,
        *,
        nodes: list[KnowledgeNode],
        questions: list[Question],
        lessons: list[CourseLesson],
    ) -> None:
        self._nodes = {node.id: node for node in nodes}
        self._questions = {q.id: q for q in questions}
        self._lessons = list(lessons)
        self._lock = Lock()
        self._mastery: dict[LearnerId, MasterySnapshot] = {}
        self._attempts: dict[
            tuple[LearnerId, AttemptId], tuple[AttemptSubmitted, AttemptGraded, MasterySnapshot]
        ] = {}

    def get_node(self, node_id: KnowledgeNodeId) -> KnowledgeNode | None:
        return self._nodes.get(node_id)

    def get_by_id(self, question_id: QuestionId) -> Question | None:
        return self._questions.get(question_id)

    def list_by_nodes(
        self,
        node_ids: tuple[KnowledgeNodeId, ...] | None = None,
    ) -> list[Question]:
        if node_ids is None:
            return list(self._questions.values())
        allowed = set(node_ids)
        return [q for q in self._questions.values() if q.knowledge_node_id in allowed]

    def get_snapshot(self, learner_id: LearnerId) -> MasterySnapshot:
        with self._lock:
            snapshot = self._mastery.get(learner_id, MasterySnapshot(learner_id, {}))
            return replace(snapshot, node_scores=snapshot.node_scores.copy())

    def record_once(
        self,
        submission: AttemptSubmitted,
        node_id: KnowledgeNodeId,
        evaluate: Callable[[float], tuple[AttemptGraded, float]],
    ) -> tuple[AttemptGraded, MasterySnapshot]:
        learner = submission.learner_id
        key = (learner, submission.attempt_id)
        with self._lock:
            previous = self._attempts.get(key)
            if previous is not None:
                original, graded, snapshot = previous
                if original != submission:
                    raise AttemptConflictError("Attempt ID already used for another answer.")
            else:
                current = self._mastery.get(learner, MasterySnapshot(learner, {}))
                graded, score = evaluate(current.score_for(node_id))
                snapshot = MasterySnapshot(
                    learner,
                    {**current.node_scores, node_id: score},
                    (*current.recent_question_ids[-9:], submission.question_id),
                )
                self._mastery[learner] = snapshot
                self._attempts[key] = submission, graded, snapshot
            return graded, replace(snapshot, node_scores=snapshot.node_scores.copy())


class InMemoryCourseLessonStore:
    def __init__(self, lessons: list[CourseLesson]) -> None:
        self._lessons = list(lessons)

    def list_by_nodes(self, node_ids: tuple[KnowledgeNodeId, ...]) -> list[CourseLesson]:
        allowed = set(node_ids)
        return [lesson for lesson in self._lessons if lesson.knowledge_node_id in allowed]


def build_seed_stores() -> tuple[InMemoryLearningStore, InMemoryCourseLessonStore]:
    node_arithmetic = KnowledgeNode(
        id=KnowledgeNodeId("math.arithmetic.signed_numbers"),
        title="Signed Numbers & Arithmetic Operations",
    )
    node_linear = KnowledgeNode(
        id=KnowledgeNodeId("math.algebra.linear_equations"),
        title="Single-Variable Linear Equations",
        prerequisite_ids=(node_arithmetic.id,),
    )
    questions = [
        Question(
            id=QuestionId("q-lin-01"),
            knowledge_node_id=node_linear.id,
            prompt="Solve for x: 2x + 4 = 10",
            choices=("2", "3", "4", "7"),
            correct_choice_index=1,
            difficulty=0.35,
            wiki_card_slug="math-linear-equations",
        ),
        Question(
            id=QuestionId("q-lin-02"),
            knowledge_node_id=node_linear.id,
            prompt="Solve for x: 3(x - 2) = 12",
            choices=("2", "4", "6", "8"),
            correct_choice_index=2,
            difficulty=0.55,
            wiki_card_slug="math-linear-equations",
        ),
        Question(
            id=QuestionId("q-lin-03"),
            knowledge_node_id=node_linear.id,
            prompt="Solve for x: 5x - 7 = 2x + 8",
            choices=("3", "4", "5", "6"),
            correct_choice_index=2,
            difficulty=0.72,
            wiki_card_slug="math-linear-equations",
        ),
    ]
    lessons = [
        CourseLesson(
            id=LessonId("les-arith-01"),
            course_id=CourseId("course-algebra-foundations"),
            title="Mastering Signed Operations",
            knowledge_node_id=node_arithmetic.id,
            difficulty=0.25,
            media_asset_key=AssetKey("courses/algebra-foundations/v1/signed-ops.mp4"),
            asset_version=1,
        ),
        CourseLesson(
            id=LessonId("les-lin-01"),
            course_id=CourseId("course-algebra-foundations"),
            title="Balancing Single-Variable Linear Equations",
            knowledge_node_id=node_linear.id,
            difficulty=0.45,
            media_asset_key=AssetKey("courses/algebra-foundations/v1/linear-equations.mp4"),
            asset_version=1,
        ),
    ]
    learning_store = InMemoryLearningStore(
        nodes=[node_arithmetic, node_linear],
        questions=questions,
        lessons=lessons,
    )
    return learning_store, InMemoryCourseLessonStore(lessons)
