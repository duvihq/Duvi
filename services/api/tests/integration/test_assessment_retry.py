import sqlite3
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from pathlib import Path

import httpx
import pytest
from fastapi.testclient import TestClient

from duvi_api.domain.models import LearnerId
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.demo_progress import SQLiteDemoProgress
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


def _disk_client(path: Path) -> httpx.Client:
    return TestClient(create_app(demo_progress=SQLiteDemoProgress(path)))


def test_restart_preserves_selection_and_old_feedback_without_rewinding(tmp_path: Path) -> None:
    path = tmp_path / "progress.sqlite"
    with _disk_client(path) as client:
        invalid = {**WRONG, "selected_choice_index": 9}
        assert client.post(PATH, json=invalid).status_code == 422
        original = client.post(PATH, json=WRONG).json()
        assert original["mastery_scores"] == {NODE: 0.35}
    with _disk_client(path) as restarted:
        follow_up = restarted.get(
            "/v1/assessment/next-question", params={"learner_id": "student-1"}
        ).json()["question"]
        assert follow_up["id"] == "q-lin-01"
        retest = {
            **WRONG,
            "attempt_id": "answer-2",
            "question_id": follow_up["id"],
            "selected_choice_index": 1,
        }
        assert restarted.post(PATH, json=retest).json()["mastery_scores"] == {NODE: 0.5}
    with _disk_client(path) as reopened:
        assert reopened.post(PATH, json=WRONG).json() == original
        for change in [{"selected_choice_index": 2}, {"question_id": "q-lin-03"}]:
            assert reopened.post(PATH, json={**WRONG, **change}).status_code == 409
        other = {**WRONG, "learner_id": "student-2", "selected_choice_index": 2}
        assert reopened.post(PATH, json=other).json()["mastery_scores"] == {NODE: 0.65}
    snapshot = SQLiteDemoProgress(path).get_snapshot(LearnerId("student-1"))
    assert snapshot.node_scores == {NODE: 0.5}
    assert snapshot.recent_question_ids == ("q-lin-02", "q-lin-01")
    with _client() as isolated:
        assert isolated.post(PATH, json=retest).json()["mastery_scores"] == {NODE: 0.65}


def test_two_apps_serialize_duplicate_and_distinct_submissions(tmp_path: Path) -> None:
    path = tmp_path / "progress.sqlite"
    with (
        _disk_client(path) as first,
        _disk_client(path) as second,
        ThreadPoolExecutor(max_workers=8) as workers,
    ):
        pending = [workers.submit(client.post, PATH, json=WRONG) for client in [first, second] * 4]
        for future in pending:
            assert future.result().json()["mastery_scores"] == {NODE: 0.35}
        fresh = [
            workers.submit(client.post, PATH, json={**WRONG, "attempt_id": key})
            for client, key in [(first, "second"), (second, "third")]
        ]
        assert sorted(item.result().json()["mastery_scores"][NODE] for item in fresh) == [0.05, 0.2]
    snapshot = SQLiteDemoProgress(path).get_snapshot(LearnerId("student-1"))
    assert snapshot.node_scores == {NODE: 0.05}
    assert len(snapshot.recent_question_ids) == 3


def test_failed_insert_leaves_no_progress_and_retry_succeeds(tmp_path: Path) -> None:
    path = tmp_path / "progress.sqlite"
    progress = SQLiteDemoProgress(path)
    with closing(sqlite3.connect(path)) as db, db:
        db.execute(
            "CREATE TRIGGER fail_insert AFTER INSERT ON demo_attempts "
            "BEGIN SELECT RAISE(ABORT, 'simulated failure'); END"
        )
    with _disk_client(path) as client, pytest.raises(sqlite3.IntegrityError, match="simulated"):
        client.post(PATH, json=WRONG)
    assert progress.get_snapshot(LearnerId("student-1")).node_scores == {}
    with closing(sqlite3.connect(path)) as db, db:
        db.execute("DROP TRIGGER fail_insert")
    with _disk_client(path) as restarted:
        assert restarted.post(PATH, json=WRONG).json()["mastery_scores"] == {NODE: 0.35}


def test_demo_progress_cannot_be_combined_with_student_identity(tmp_path: Path) -> None:
    settings = Settings(
        duvi_keycloak_issuer="https://example.invalid/realms/demo", duvi_keycloak_audience="demo"
    )
    progress = SQLiteDemoProgress(tmp_path / "demo.sqlite")
    for forbidden in (settings, Settings(app_env="production")):
        with pytest.raises(ValueError, match="Demo progress"):
            create_app(forbidden, demo_progress=progress)
