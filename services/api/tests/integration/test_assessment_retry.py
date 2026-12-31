from concurrent.futures import ThreadPoolExecutor

import httpx
from fastapi.testclient import TestClient

from duvi_api.interfaces.http.app import create_app

PATH = "/v1/assessment/attempts"
NODE = "math.algebra.linear_equations"
WRONG = {
    "attempt_id": "answer-1",
    "learner_id": "student-1",
    "question_id": "q-lin-02",
    "selected_choice_index": 0,
}


def _client() -> httpx.Client:
    return TestClient(create_app())


def test_retry_after_retest_returns_original_feedback_without_reversing_progress() -> None:
    with _client() as client:
        first = client.post(PATH, json=WRONG).json()
        assert first["mastery_scores"] == {NODE: 0.35}
        assert first["weak_node_ids"] == [NODE]
        assert [item["lesson_id"] for item in first["recommendations"]] == [
            "les-arith-01",
            "les-lin-01",
        ]
        assert client.post(PATH, json=WRONG).json() == first
        next_question = client.get(
            "/v1/assessment/next-question", params={"learner_id": "student-1"}
        ).json()["question"]
        assert next_question["id"] == "q-lin-01"
        retest = {
            **WRONG,
            "attempt_id": "answer-2",
            "question_id": next_question["id"],
            "selected_choice_index": 1,
        }
        assert client.post(PATH, json=retest).json()["mastery_scores"] == {NODE: 0.5}
        assert client.post(PATH, json=WRONG).json() == first
        fresh = client.post(PATH, json={**retest, "attempt_id": "answer-3"}).json()
        assert fresh["mastery_scores"] == {NODE: 0.65}
        assert fresh["recommendations"] == []


def test_conflict_is_scoped_to_one_learner_and_invalid_answers_do_not_claim_ids() -> None:
    with _client() as client:
        invalid = {**WRONG, "selected_choice_index": 8}
        assert client.post(PATH, json=invalid).status_code == 422
        first = client.post(PATH, json=WRONG)
        assert first.status_code == 200
        for change in [{"selected_choice_index": 1}, {"question_id": "q-lin-01"}]:
            conflict = client.post(PATH, json={**WRONG, **change})
            assert conflict.status_code == 409
            assert set(conflict.json()) == {"detail"}
        other = {**WRONG, "learner_id": "student-2", "selected_choice_index": 2}
        assert client.post(PATH, json=other).json()["mastery_scores"] == {NODE: 0.65}
        assert client.post(PATH, json=WRONG).json() == first.json()
        fresh = client.post(PATH, json={**WRONG, "attempt_id": "answer-2"}).json()
        assert fresh["mastery_scores"] == {NODE: 0.2}


def test_concurrent_retries_apply_one_mastery_step() -> None:
    with _client() as client, ThreadPoolExecutor(max_workers=8) as workers:
        pending = [workers.submit(client.post, PATH, json=WRONG) for _ in range(8)]
        for future in pending:
            response = future.result()
            assert response.status_code == 200
            assert response.json()["mastery_scores"] == {NODE: 0.35}
        fresh = client.post(PATH, json={**WRONG, "attempt_id": "answer-2"}).json()
        assert fresh["mastery_scores"] == {NODE: 0.2}
