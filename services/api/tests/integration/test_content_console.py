from datetime import UTC, datetime, timedelta
from pathlib import Path
from sqlite3 import IntegrityError

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from httpx import Client, Response

from duvi_api.domain.content_reuse import LearnerCopy, LearnerTextCache
from duvi_api.domain.content_review import Actor, Role
from duvi_api.infrastructure.config import Settings
from duvi_api.infrastructure.content_store import ContentStore
from duvi_api.interfaces.http.app import create_app
from duvi_api.interfaces.http.content_app import (
    create_console_app,
    create_content_router,
    install_content_errors,
)
from duvi_api.interfaces.http.content_overview import OversightReport, record, triage, weekly
from duvi_api.interfaces.http.content_policies import BudgetEditors
from duvi_api.interfaces.http.content_sample import SAMPLE


def bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def _client(app: FastAPI) -> Client:
    return TestClient(app)


DETAIL = "/content/packages/arithmetic-sequences/1"
DECISIONS = DETAIL + "/decisions"


def test_content_requires_trusted_identity_and_serves_chinese_catalog(
    tmp_path: Path, content_credentials: tuple[Path, dict[str, str]]
) -> None:
    credentials, tokens = content_credentials
    settings = Settings(
        duvi_content_db=tmp_path / "trusted.sqlite", duvi_content_credentials_file=credentials
    )
    with _client(create_app(settings)) as client:
        assert (
            client.get("/content/packages", headers={"X-Demo-Actor": "operator"}).status_code == 401
        )
        denied = client.get("/content/identity", headers=bearer("invalid"))
        assert denied.status_code == 401
        assert denied.headers["www-authenticate"] == "Bearer"
        student = {**bearer(tokens["student"]), "X-Demo-Actor": "curriculum"}
        assert client.get("/content/identity", headers=student).json() == {
            "id": "student",
            "role": "student",
        }
        assert client.get("/content/packages", headers=student).status_code == 403
        response = client.get("/content/identity", headers=bearer(tokens["operator"]))
        assert response.headers["cache-control"] == "no-store"
        assert response.json()["role"] == "operator"
        shell = client.get("/curriculum/")
        assert 'lang="zh-CN"' in shell.text
        assert "form-action 'none'" in shell.headers["content-security-policy"]
        assert "img-src 'self'" in shell.headers["content-security-policy"]
        assert 'id="actor"' not in shell.text
        for asset in ("app.png", "word.png", "scan-text.png", "duvi.css"):
            url = f"/curriculum/assets/{asset}"
            assert url in shell.text
            static = client.get(url)
            assert static.status_code == 200
            if asset.endswith(".png"):
                assert static.content.startswith(b"\x89PNG\r\n\x1a\n")
            else:
                assert "--duvi-title:" in static.text
        assert client.get("/curriculum/assets/Kubai-LICENSE.txt").status_code == 200
        assert client.get("/curriculum/assets/unknown.png").status_code == 404
        catalog = client.get("/curriculum/zh-CN.json").json()
        assert catalog["signInTitle"] == "登录课程工作台"
        assert catalog["importTitle"] == "导入内容包"
        assert catalog["queue"] == "审核队列"
        assert catalog["chooseFile"] == "选择 JSON 或 DOCX 文件"
        assert catalog["noFileChosen"] == "尚未选择文件"
        sample = client.get("/content/sample", headers=bearer(tokens["operator"])).json()
        assert sample["title"] == "高中数学：等差数列的公差与通项"  # noqa: RUF001
        assert "Duvi 原创高中数学练习" in sample["provenance"]
        question = sample["artifacts"][1]
        assert "求公差及通项公式" in question["prompt_latex"]
        assert "所以" in question["worked_solution_latex"]
        assert "公差" in question["rubric"][0]["description"]
        assert "求得" in question["rubric"][0]["evidence"]
    with _client(create_console_app(tmp_path / "closed.sqlite")) as standalone:
        assert (
            standalone.get("/content/identity", headers=bearer(tokens["operator"])).status_code
            == 401
        )
    credentials.write_text("{", encoding="utf-8")
    with _client(create_console_app(tmp_path / "invalid.sqlite", credentials)) as standalone:
        assert (
            standalone.get("/content/identity", headers=bearer(tokens["operator"])).status_code
            == 401
        )


def test_review_lifecycle_and_published_reuse(
    tmp_path: Path, content_credentials: tuple[Path, dict[str, str]]
) -> None:
    credentials, tokens = content_credentials

    def actor(role: str) -> dict[str, str]:
        return bearer(tokens[role])

    database = tmp_path / "content.sqlite"
    original = SAMPLE.model_dump(mode="json")
    with _client(create_console_app(database, credentials)) as client:
        assert client.get("/").status_code == 200
        assert client.get("/curriculum/console.js").status_code == 200
        assert client.get("/content/packages").status_code == 401
        assert (
            client.post("/content/packages", json=original, headers=actor("student")).status_code
            == 403
        )
        first = client.post("/content/packages", json=original, headers=actor("operator"))
        replay = client.post("/content/packages", json=original, headers=actor("operator"))
        assert first.status_code == 200
        assert replay.json() == first.json()
        assert first.json()["status"] == "draft"
        queue = client.get("/content/packages", headers=actor("operator"))
        assert queue.status_code == 200
        assert queue.json() == [{**first.json(), "title": original["title"]}]
        assert (
            client.post(
                "/content/packages",
                json={**original, "title": "Changed"},
                headers=actor("operator"),
            ).status_code
            == 409
        )
        assert (
            client.post(
                "/content/packages", json={**original, "version": "2"}, headers=actor("operator")
            ).status_code
            == 422
        )
        assert client.get(DETAIL, headers=actor("student")).status_code == 403

        def decide(action: str, role: str = "operator", reason: str = "") -> Response:
            return client.post(
                DECISIONS, json={"decision": action, "reason": reason}, headers=actor(role)
            )

        lesson = "/content/lessons/arithmetic-sequences/1"
        assert client.get(lesson, headers=actor("student")).status_code == 404
        assert decide("publish").status_code == 409
        assert decide("submit").json()["status"] == "in_review"
        assert decide("approve").status_code == 403
        assert decide("reject", "curriculum", "   ").status_code == 422
        assert decide("reject", "curriculum", "Check the rubric.").json()["status"] == "draft"
        assert decide("submit").status_code == 200
        assert decide("approve", "curriculum").json()["status"] == "approved"
        assert client.get(lesson, headers=actor("student")).status_code == 404
        published = decide("publish").json()
        assert published["status"] == "published"
        assert published["reviewer_id"] == "curriculum"
        assert datetime.fromisoformat(published["published_at"]).tzinfo is not None
        assert client.get(lesson, headers=actor("student")).json()["title"] == (
            "用已知项求等差数列的通项"
        )
        detail = client.get(DETAIL, headers=actor("curriculum")).json()
        assert [event["decision"] for event in detail["history"]] == [
            "submit",
            "reject",
            "submit",
            "approve",
            "publish",
        ]
        question_key = str(next(item["key"] for item in detail["reuse_keys"] if item["tier"] == 2))
        probe = {
            "node": "arithmetic-sequences",
            "version": 1,
            "question_key": question_key,
            "wrong_answer": "x = 12",
        }
        results = [
            client.post("/content/reuse/check", json=probe, headers=actor(role)).json()
            for role in ("student", "student-b", "student")
        ]
        assert {result["shared_lesson_key"] for result in results} == {"arithmetic-sequences:1"}
        assert {result["shared_question_key"] for result in results} == {probe["question_key"]}
        assert [result["personal_text_cache_hit"] for result in results] == [False, False, True]
        assert "worked_solution_latex" not in results[0]
        prompt = client.get("/content/questions/" + question_key, headers=actor("student"))
        assert set(prompt.json()) == {"id", "nodes", "prompt_latex", "figures"}
        assert decide("deprecate").json()["status"] == "deprecated"
        assert client.get(lesson, headers=actor("student")).status_code == 404
        assert (
            client.post("/content/reuse/check", json=probe, headers=actor("student")).status_code
            == 404
        )
    with _client(create_console_app(database, credentials)) as reopened:
        assert (
            reopened.get(DETAIL, headers=actor("operator")).json()["review"]["status"]
            == "deprecated"
        )


def test_storage_rejects_bypassing_approval(tmp_path: Path) -> None:
    store = ContentStore(tmp_path / "content.sqlite")
    with store.connection() as db:
        with pytest.raises(IntegrityError, match="must start as draft"):
            db.execute(
                "INSERT INTO editions VALUES ('fake', 1, 'hash', '{}', 'published', 'x', 'now')"
            )
        db.execute(
            "INSERT INTO editions(package, version, digest, payload) "
            "VALUES ('fake', 1, 'hash', '{}')"
        )
        with pytest.raises(IntegrityError, match="invalid content transition"):
            db.execute(
                "UPDATE editions SET status = 'published', reviewer = 'x', published = 'now'"
            )


def test_packages_cannot_redefine_a_node_lesson_version(
    tmp_path: Path, content_credentials: tuple[Path, dict[str, str]]
) -> None:
    credentials, tokens = content_credentials
    original = SAMPLE.model_dump(mode="json")
    operator = bearer(tokens["operator"])
    with _client(create_console_app(tmp_path / "lessons.sqlite", credentials)) as client:
        assert client.post("/content/packages", json=original, headers=operator).status_code == 200
        assert (
            client.post(DECISIONS, json={"decision": "submit"}, headers=operator).status_code == 200
        )
        assert (
            client.post(
                DECISIONS, json={"decision": "approve"}, headers=bearer(tokens["curriculum"])
            ).status_code
            == 200
        )
        assert (
            client.post(DECISIONS, json={"decision": "publish"}, headers=operator).status_code
            == 200
        )
        original["package"] = "other"
        original["artifacts"][0]["title"] = "Different lesson"
        assert client.post("/content/packages", json=original, headers=operator).status_code == 409
        assert client.get("/content/packages/other/1", headers=operator).status_code == 404
        lesson = client.get("/content/lessons/arithmetic-sequences/1", headers=operator)
        assert lesson.json()["title"] == "用已知项求等差数列的通项"


def test_policy_schema_requires_each_variant_discriminator(tmp_path: Path) -> None:
    schema = create_console_app(tmp_path / "content.sqlite").openapi()
    update = schema["paths"]["/content/policies"]["put"]
    body = update["requestBody"]["content"]["application/json"]["schema"]
    discriminator = body["discriminator"]
    assert discriminator["propertyName"] == "key"
    assert len(discriminator["mapping"]) == 6
    for reference in discriminator["mapping"].values():
        variant = schema["components"]["schemas"][reference.rsplit("/", 1)[1]]
        assert "key" in variant["required"]


def test_policy_matrix_and_strict_values(
    tmp_path: Path, content_credentials: tuple[Path, dict[str, str]]
) -> None:
    credentials, tokens = content_credentials

    def actor(role: str) -> dict[str, str]:
        return bearer(tokens[role])

    with _client(create_console_app(tmp_path / "content.sqlite", credentials)) as client:
        settings = "/content/policies"
        expected: dict[str, set[str]] = {
            "guardian": {"daily_study_time_budget"},
            "student": {"daily_study_time_budget", "task_conflict_priority"},
            "curriculum": {
                "subject_score_weight",
                "task_conflict_priority",
                "incomplete_task_policy",
                "grading_band_table",
                "praise_copy_spec",
            },
            "operator": set(),
            "support": set(),
        }
        for role, allowed in expected.items():
            rows = client.get(settings, headers=actor(role)).json()
            assert len(rows) == 6
            assert {row["setting"]["key"] for row in rows if row["editable"]} == allowed
            for row in rows:
                setting = row["setting"]
                result = client.put(settings, json=setting, headers=actor(role))
                assert result.status_code == (200 if setting["key"] in allowed else 403)
        budget = {"key": "daily_study_time_budget", "minutes": 35}
        assert (
            client.put(settings, json={"minutes": 35}, headers=actor("guardian")).status_code == 422
        )
        assert client.put(settings, json=budget, headers=actor("guardian")).json() == budget
        assert client.get(settings, headers=actor("student")).json()[0]["setting"] == budget
        assert (
            client.put(
                settings, json={**budget, "minutes": "35"}, headers=actor("guardian")
            ).status_code
            == 422
        )
        invalid = {"key": "task_conflict_priority", "order": ["homework"] * 3}
        assert client.put(settings, json=invalid, headers=actor("student")).status_code == 422


def test_configurable_budget_and_weekly_triage(tmp_path: Path) -> None:
    store = ContentStore(tmp_path / "content.sqlite")
    now = datetime(2026, 8, 7, 9, tzinfo=UTC)

    def get_actor() -> Actor:
        return current_actor

    current_actor = Actor("student-1", Role.STUDENT)
    app = FastAPI()
    install_content_errors(app)
    app.include_router(
        create_content_router(
            lambda: store, get_actor, budget_editors=BudgetEditors.GUARDIAN, clock=lambda: now
        )
    )
    with _client(app) as client:
        budget = {"key": "daily_study_time_budget", "minutes": 35}
        assert client.put("/content/policies", json=budget).status_code == 403
        reports = "/content/oversight"
        for kind in ("disagreement", "override"):
            item = client.post(
                reports, json={"kind": kind, "trace": "trace-1", "detail": "Recheck sign"}
            )
            assert item.status_code == 200
            assert item.json()["status"] == "acknowledged"
            assert item.json()["triage_due"] == "2026-08-10T09:00:00+00:00"
        assert client.get(reports).status_code == 403
        current_actor = Actor("guardian-1", Role.GUARDIAN)
        assert client.put("/content/policies", json=budget).status_code == 200
        current_actor = Actor("support-1", Role.SUPPORT)
        assert client.get(reports).json()["reports"][0]["sla"] == "pending"
        assert client.post(reports + "/1/triage").status_code == 200
        assert [row["sla"] for row in client.get(reports).json()["reports"]] == ["met", "pending"]


def test_text_cache_expiry_and_preview(
    tmp_path: Path, content_credentials: tuple[Path, dict[str, str]]
) -> None:
    credentials, tokens = content_credentials
    now = datetime(2026, 8, 7, tzinfo=UTC)
    cache = LearnerTextCache()
    copy = LearnerCopy("Check the operation.", "x = 12", "trace-1")
    cache.put("a", "question", copy, now)
    assert cache.get("b", "question", now) is None
    assert cache.get("a", "question", now + timedelta(minutes=14)) == copy
    assert cache.get("a", "question", now + timedelta(minutes=15)) is None
    with _client(create_console_app(tmp_path / "content.sqlite", credentials)) as client:
        preview = client.post(
            "/content/preview",
            json={"source": "  Solve 3x + 5 = 17.  "},
            headers=bearer(tokens["operator"]),
        )
        assert preview.json() == {
            "transcript": "Solve 3x + 5 = 17.",
            "suggested_tags": ["inverse-operation"],
        }


def test_friday_disagreement_remains_triageable_on_monday(tmp_path: Path) -> None:
    store = ContentStore(tmp_path / "oversight.sqlite")
    friday = datetime(2026, 8, 7, 9, tzinfo=UTC)
    monday = friday + timedelta(days=3)
    report = record(
        store,
        Actor("student-1", Role.STUDENT),
        OversightReport(kind="disagreement", trace="trace-1", detail="Recheck sign"),
        friday,
    )
    report_id = report["id"]
    assert isinstance(report_id, int)
    assert weekly(store, monday)["reports"] == [
        {
            "id": report_id,
            "kind": "disagreement",
            "actor": "student-1",
            "trace": "trace-1",
            "detail": "Recheck sign",
            "occurred_at": friday.isoformat(),
            "triaged_at": None,
            "triage_due": monday.isoformat(),
            "sla": "pending",
        }
    ]
    triage(store, report_id, monday)
    assert weekly(store, monday)["reports"] == []
