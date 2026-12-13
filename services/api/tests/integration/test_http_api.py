import httpx
from fastapi.testclient import TestClient

from duvi_api.interfaces.http.app import create_app
from duvi_api.interfaces.http.schemas import (
    HealthResponse,
    NextQuestionResponse,
    SubmitAttemptResponse,
)


def _client() -> httpx.Client:
    return TestClient(create_app())


def test_health_and_adaptive_learning_loop() -> None:
    client = _client()

    health_resp = client.get("/health")
    assert health_resp.status_code == 200
    health = HealthResponse.model_validate(health_resp.json())
    assert health == HealthResponse(status="ok", service="duvi-api")

    next_resp = client.get("/v1/assessment/next-question", params={"learner_id": "student-1"})
    assert next_resp.status_code == 200
    raw_next: dict[str, object] = next_resp.json()
    raw_question = raw_next["question"]
    assert isinstance(raw_question, dict)
    assert "correct_choice_index" not in raw_question

    next_body = NextQuestionResponse.model_validate(raw_next)
    assert next_body.question is not None
    assert next_body.question.id == "q-lin-02"

    wrong_resp = client.post(
        "/v1/assessment/attempts",
        json={
            "attempt_id": "att-001",
            "learner_id": "student-1",
            "question_id": next_body.question.id,
            "selected_choice_index": 0,
        },
    )
    assert wrong_resp.status_code == 200
    body = SubmitAttemptResponse.model_validate(wrong_resp.json())
    assert body.status == "graded"
    assert body.is_correct is False
    assert body.mastery_scores["math.algebra.linear_equations"] == 0.35
    assert len(body.recommendations) == 2
    assert body.recommendations[0].knowledge_node_id == "math.arithmetic.signed_numbers"
    assert body.recommendations[0].media_url.startswith("https://cdn.duvi.local/courses/")

    follow_up = client.get("/v1/assessment/next-question", params={"learner_id": "student-1"})
    assert follow_up.status_code == 200
    easier = NextQuestionResponse.model_validate(follow_up.json())
    assert easier.question is not None
    assert easier.question.id == "q-lin-01"


def test_unknown_question_returns_404() -> None:
    client = _client()
    resp = client.post(
        "/v1/assessment/attempts",
        json={
            "attempt_id": "att-404",
            "learner_id": "student-1",
            "question_id": "nonexistent",
            "selected_choice_index": 0,
        },
    )
    assert resp.status_code == 404
