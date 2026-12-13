from pydantic import BaseModel, Field

from duvi_api.domain.models import CourseRecommendation, Question


class HealthResponse(BaseModel):
    status: str
    service: str


class QuestionDto(BaseModel):
    id: str
    knowledge_node_id: str
    prompt: str
    choices: list[str]
    difficulty: float
    wiki_card_slug: str

    @classmethod
    def from_domain(cls, question: Question) -> "QuestionDto":
        return cls(
            id=str(question.id),
            knowledge_node_id=str(question.knowledge_node_id),
            prompt=question.prompt,
            choices=list(question.choices),
            difficulty=question.difficulty,
            wiki_card_slug=question.wiki_card_slug,
        )


class NextQuestionResponse(BaseModel):
    question: QuestionDto | None


class SubmitAttemptRequest(BaseModel):
    attempt_id: str = Field(min_length=1, max_length=128)
    learner_id: str = Field(min_length=1, max_length=128)
    question_id: str = Field(min_length=1, max_length=128)
    selected_choice_index: int = Field(ge=0)


class CourseRecommendationDto(BaseModel):
    lesson_id: str
    course_id: str
    title: str
    knowledge_node_id: str
    media_url: str
    reason: str
    priority: float

    @classmethod
    def from_domain(cls, rec: CourseRecommendation) -> "CourseRecommendationDto":
        return cls(
            lesson_id=str(rec.lesson.id),
            course_id=str(rec.lesson.course_id),
            title=rec.lesson.title,
            knowledge_node_id=str(rec.lesson.knowledge_node_id),
            media_url=rec.media_url,
            reason=rec.reason,
            priority=rec.priority,
        )


class SubmitAttemptResponse(BaseModel):
    attempt_id: str
    status: str
    score: float
    is_correct: bool
    feedback: str
    weak_node_ids: list[str]
    mastery_scores: dict[str, float]
    recommendations: list[CourseRecommendationDto]
