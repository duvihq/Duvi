from datetime import timedelta

import pytest

from duvi_api.domain.adaptive import (
    EloLikeAdaptiveSelector,
    MultipleChoiceGrader,
    rank_course_recommendations,
    update_mastery_score,
)
from duvi_api.domain.models import (
    AssetKey,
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


class _FakeGraph:
    def __init__(self, nodes: list[KnowledgeNode]) -> None:
        self._nodes = {n.id: n for n in nodes}

    def get_node(self, node_id: KnowledgeNodeId) -> KnowledgeNode | None:
        return self._nodes.get(node_id)


class _FakeSigner:
    def sign_read_url(self, asset_key: AssetKey, version: int, ttl: timedelta) -> str:
        return f"https://edge.test/{asset_key}?v={version}&ttl={int(ttl.total_seconds())}"


def _sample_questions() -> list[Question]:
    node = KnowledgeNodeId("math.linear")
    return [
        Question(QuestionId("q1"), node, "Easy", ("a", "b"), 0, 0.25, "linear"),
        Question(QuestionId("q2"), node, "Medium", ("a", "b"), 1, 0.58, "linear"),
        Question(QuestionId("q3"), node, "Hard", ("a", "b"), 0, 0.85, "linear"),
    ]


def test_selector_picks_question_near_target_challenge_and_skips_recent() -> None:
    selector = EloLikeAdaptiveSelector()
    questions = _sample_questions()
    mastery = MasterySnapshot(
        learner_id=LearnerId("u1"),
        node_scores={KnowledgeNodeId("math.linear"): 0.5},
    )

    first = selector.select_next(questions, mastery)
    assert first is not None
    assert first.id == QuestionId("q2")

    after_recent = MasterySnapshot(
        learner_id=LearnerId("u1"),
        node_scores={KnowledgeNodeId("math.linear"): 0.5},
        recent_question_ids=(QuestionId("q2"),),
    )
    second = selector.select_next(questions, after_recent)
    assert second is not None
    assert second.id != QuestionId("q2")


def test_objective_grader_and_mastery_update() -> None:
    question = _sample_questions()[0]
    grader = MultipleChoiceGrader()

    correct = grader.grade(question, 0)
    assert correct.is_correct is True
    assert correct.weak_node_ids == ()
    assert update_mastery_score(0.5, correct) == 0.65

    wrong = grader.grade(question, 1)
    assert wrong.is_correct is False
    assert wrong.weak_node_ids == (question.knowledge_node_id,)
    assert update_mastery_score(0.5, wrong) == 0.35

    with pytest.raises(ValueError, match="out of range"):
        grader.grade(question, 9)


def test_course_recommendations_prioritize_missing_prerequisites() -> None:
    prereq_id = KnowledgeNodeId("math.arithmetic")
    target_id = KnowledgeNodeId("math.linear")
    graph = _FakeGraph(
        [
            KnowledgeNode(id=prereq_id, title="Arithmetic"),
            KnowledgeNode(id=target_id, title="Linear", prerequisite_ids=(prereq_id,)),
        ]
    )
    lessons = [
        CourseLesson(
            id=LessonId("l-linear"),
            course_id=CourseId("c1"),
            title="Linear Remediation",
            knowledge_node_id=target_id,
            difficulty=0.5,
            media_asset_key=AssetKey("courses/c1/linear.mp4"),
            asset_version=2,
        ),
        CourseLesson(
            id=LessonId("l-arith"),
            course_id=CourseId("c1"),
            title="Arithmetic Foundations",
            knowledge_node_id=prereq_id,
            difficulty=0.2,
            media_asset_key=AssetKey("courses/c1/arith.mp4"),
            asset_version=1,
        ),
    ]
    mastery = MasterySnapshot(
        learner_id=LearnerId("u1"),
        node_scores={target_id: 0.35, prereq_id: 0.4},
    )

    recs = rank_course_recommendations(
        mastery=mastery,
        lessons=lessons,
        graph=graph,
        url_signer=_FakeSigner(),
        url_ttl=timedelta(minutes=10),
    )

    assert [r.lesson.id for r in recs] == [LessonId("l-arith"), LessonId("l-linear")]
    assert recs[0].media_url == "https://edge.test/courses/c1/arith.mp4?v=1&ttl=600"
