from datetime import timedelta

from duvi_api.domain.models import (
    CourseLesson,
    CourseRecommendation,
    GradingOutcome,
    KnowledgeNodeId,
    MasterySnapshot,
    Question,
)
from duvi_api.domain.ports import AssetUrlSigner, KnowledgeGraphReader

# Target difficulty slightly above current proficiency to stay in the productive zone.
_CHALLENGE_OFFSET = 0.08
_MASTERY_STEP = 0.15


class EloLikeAdaptiveSelector:
    def select_next(
        self,
        candidates: list[Question],
        mastery: MasterySnapshot,
    ) -> Question | None:
        if not candidates:
            return None

        recent = set(mastery.recent_question_ids)
        fresh = [q for q in candidates if q.id not in recent]
        pool = fresh if fresh else candidates

        def distance_key(question: Question) -> tuple[float, str]:
            target = min(1.0, mastery.score_for(question.knowledge_node_id) + _CHALLENGE_OFFSET)
            return (abs(question.difficulty - target), str(question.id))

        return min(pool, key=distance_key)


class MultipleChoiceGrader:
    def grade(self, question: Question, selected_choice_index: int) -> GradingOutcome:
        if selected_choice_index < 0 or selected_choice_index >= len(question.choices):
            raise ValueError(f"Choice index {selected_choice_index} out of range")

        is_correct = selected_choice_index == question.correct_choice_index
        if is_correct:
            return GradingOutcome(
                score=1.0,
                is_correct=True,
                weak_node_ids=(),
                feedback="Correct answer.",
            )
        return GradingOutcome(
            score=0.0,
            is_correct=False,
            weak_node_ids=(question.knowledge_node_id,),
            feedback=f"Review concept card '{question.wiki_card_slug}'.",
        )


def update_mastery_score(current: float, outcome: GradingOutcome) -> float:
    delta = _MASTERY_STEP if outcome.is_correct else -_MASTERY_STEP
    return round(max(0.0, min(1.0, current + delta)), 4)


def rank_course_recommendations(
    *,
    mastery: MasterySnapshot,
    lessons: list[CourseLesson],
    graph: KnowledgeGraphReader,
    url_signer: AssetUrlSigner,
    url_ttl: timedelta,
    weak_threshold: float = 0.65,
    limit: int = 3,
) -> list[CourseRecommendation]:
    weak_nodes = {
        node_id for node_id, score in mastery.node_scores.items() if score < weak_threshold
    }
    prerequisite_nodes: set[KnowledgeNodeId] = set()
    for node_id in weak_nodes:
        node = graph.get_node(node_id)
        if node is not None:
            for prereq_id in node.prerequisite_ids:
                if mastery.score_for(prereq_id) < weak_threshold:
                    prerequisite_nodes.add(prereq_id)

    ranked: list[CourseRecommendation] = []
    for lesson in lessons:
        node_score = mastery.score_for(lesson.knowledge_node_id)
        if lesson.knowledge_node_id in prerequisite_nodes:
            priority = 2.0 - node_score
            reason = f"Foundational prerequisite gap on {lesson.knowledge_node_id}"
        elif lesson.knowledge_node_id in weak_nodes:
            priority = 1.0 - node_score
            reason = f"Targeted remediation for {lesson.knowledge_node_id}"
        else:
            continue

        media_url = url_signer.sign_read_url(
            lesson.media_asset_key,
            lesson.asset_version,
            url_ttl,
        )
        ranked.append(
            CourseRecommendation(
                lesson=lesson,
                media_url=media_url,
                reason=reason,
                priority=round(priority, 4),
            )
        )

    ranked.sort(key=lambda item: (-item.priority, item.lesson.difficulty, str(item.lesson.id)))
    return ranked[:limit]
