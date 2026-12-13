import re

from duvi_api.application.content_intake import TextRecognition
from duvi_api.domain.adaptive import MultipleChoiceGrader
from duvi_api.domain.models import KnowledgeNodeId, Question, QuestionId
from duvi_api.domain.ports import ObjectiveGrader
from duvi_api.infrastructure.content_fallbacks import PastedTextRecognition

from .runner import Adapters, Grade, Ranking, Recognition
from .suite import Card, FreeResponseInput, ObjectiveInput


def _grade_free_response(request: FreeResponseInput) -> Grade:
    lines = {line.strip() for line in request.answer.splitlines()}
    return Grade(
        sum(criterion.points for criterion in request.rubric if criterion.evidence in lines)
    )


def _tokens(text: str) -> set[str]:
    return set(re.findall(r"\w+", text.casefold()))


def _retrieve(query: str, cards: tuple[Card, ...], limit: int) -> Ranking:
    terms = _tokens(query)
    scored = [(len(terms & _tokens(card.text)), card.id) for card in cards]
    ranked = sorted(scored, key=lambda match: (-match[0], match[1]))
    return Ranking(tuple(card_id for score, card_id in ranked if score > 0)[:limit])


def reference_adapters() -> Adapters:
    objective: ObjectiveGrader = MultipleChoiceGrader()
    recognition: TextRecognition = PastedTextRecognition()

    def grade_objective(request: ObjectiveInput) -> Grade:
        question = Question(
            id=QuestionId(request.id),
            knowledge_node_id=KnowledgeNodeId("eval-only"),
            prompt=request.prompt,
            choices=request.choices,
            correct_choice_index=request.correct_choice_index,
            difficulty=0.5,
            wiki_card_slug="eval-only",
        )
        return Grade(
            objective.grade(question, request.selected_choice_index).score * request.max_points
        )

    def recognize(source: str) -> Recognition:
        return Recognition(recognition.transcribe(source))

    return Adapters(grade_objective, _grade_free_response, recognize, _retrieve)
