from dataclasses import dataclass
from datetime import timedelta

from duvi_api.domain.adaptive import rank_course_recommendations, update_mastery_score
from duvi_api.domain.attempt_state import (
    AttemptGraded,
    AttemptSubmitted,
    CompleteGrading,
    StartGrading,
    transition_attempt,
)
from duvi_api.domain.models import (
    AttemptId,
    CourseRecommendation,
    KnowledgeNodeId,
    LearnerId,
    MasterySnapshot,
    Question,
    QuestionId,
)
from duvi_api.domain.ports import (
    AdaptiveSelector,
    AssetUrlSigner,
    AttemptStore,
    CourseLessonReader,
    KnowledgeGraphReader,
    MasteryReader,
    MasteryWriter,
    ObjectiveGrader,
    QuestionReader,
)


class QuestionNotFoundError(LookupError):
    """Raised when a requested question does not exist."""


@dataclass(frozen=True, slots=True)
class AttemptSubmissionResult:
    attempt: AttemptGraded
    mastery: MasterySnapshot
    recommendations: list[CourseRecommendation]


class AssessmentService:
    def __init__(
        self,
        *,
        questions: QuestionReader,
        graph: KnowledgeGraphReader,
        mastery_reader: MasteryReader,
        mastery_writer: MasteryWriter,
        attempts: AttemptStore,
        selector: AdaptiveSelector,
        grader: ObjectiveGrader,
        lessons: CourseLessonReader,
        url_signer: AssetUrlSigner,
        media_url_ttl: timedelta = timedelta(minutes=15),
    ) -> None:
        self._questions = questions
        self._graph = graph
        self._mastery_reader = mastery_reader
        self._mastery_writer = mastery_writer
        self._attempts = attempts
        self._selector = selector
        self._grader = grader
        self._lessons = lessons
        self._url_signer = url_signer
        self._media_url_ttl = media_url_ttl

    def next_question(
        self,
        learner_id: LearnerId,
        node_ids: tuple[KnowledgeNodeId, ...] | None = None,
    ) -> Question | None:
        mastery = self._mastery_reader.get_snapshot(learner_id)
        candidates = self._questions.list_by_nodes(node_ids)
        return self._selector.select_next(candidates, mastery)

    def submit_attempt(
        self,
        *,
        attempt_id: AttemptId,
        learner_id: LearnerId,
        question_id: QuestionId,
        selected_choice_index: int,
    ) -> AttemptSubmissionResult:
        question = self._questions.get_by_id(question_id)
        if question is None:
            raise QuestionNotFoundError(f"Question '{question_id}' not found")

        submitted = AttemptSubmitted(
            attempt_id=attempt_id,
            learner_id=learner_id,
            question_id=question_id,
            selected_choice_index=selected_choice_index,
        )
        grading = transition_attempt(submitted, StartGrading())
        self._attempts.save(grading)

        outcome = self._grader.grade(question, selected_choice_index)
        graded = transition_attempt(grading, CompleteGrading(outcome=outcome))
        assert isinstance(graded, AttemptGraded)
        self._attempts.save(graded)

        current_mastery = self._mastery_reader.get_snapshot(learner_id)
        updated_score = update_mastery_score(
            current_mastery.score_for(question.knowledge_node_id),
            outcome,
        )
        updated_mastery = self._mastery_writer.record_outcome(
            learner_id=learner_id,
            node_id=question.knowledge_node_id,
            question_id=question.id,
            new_score=updated_score,
        )

        target_nodes = self._collect_remediation_nodes(updated_mastery)
        candidate_lessons = self._lessons.list_by_nodes(target_nodes) if target_nodes else []
        recommendations = rank_course_recommendations(
            mastery=updated_mastery,
            lessons=candidate_lessons,
            graph=self._graph,
            url_signer=self._url_signer,
            url_ttl=self._media_url_ttl,
        )
        return AttemptSubmissionResult(
            attempt=graded,
            mastery=updated_mastery,
            recommendations=recommendations,
        )

    def _collect_remediation_nodes(
        self,
        mastery: MasterySnapshot,
    ) -> tuple[KnowledgeNodeId, ...]:
        nodes: set[KnowledgeNodeId] = set(mastery.node_scores.keys())
        for node_id in list(nodes):
            node = self._graph.get_node(node_id)
            if node is not None:
                nodes.update(node.prerequisite_ids)
        return tuple(sorted(nodes))
