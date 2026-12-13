from collections import defaultdict
from pathlib import Path
from typing import Any

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from httpx import Client
from pydantic import ValidationError

from duvi_api.interfaces.http.content_app import create_console_app
from duvi_api.interfaces.http.content_math import render_math
from duvi_api.interfaces.http.content_package import (
    Artifact,
    Criterion,
    NodeLesson,
    Package,
    Question,
    SolutionModel,
)

REPO_ROOT = Path(__file__).resolve().parents[4]
PACKS_DIR = REPO_ROOT / "knowledge" / "packs" / "phase1"
ASSETS_DIR = PACKS_DIR / "assets"


def _bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def _client(app: FastAPI) -> Client:
    return TestClient(app)


def _load_packs() -> list[Package]:
    paths = sorted(PACKS_DIR.glob("phase1-*.json"))
    assert len(paths) >= 6, f"Expected phase-one packs under {PACKS_DIR}"
    return [Package.model_validate_json(path.read_text(encoding="utf-8")) for path in paths]


def _assert_no_math_fallback(label: str, text: str) -> None:
    fallbacks = [part.value for part in render_math(text) if part.kind == "fallback"]
    assert not fallbacks, f"MathML fallback in {label}: {fallbacks}"


def _assert_acyclic(graph: dict[str, list[str]]) -> None:
    visiting: set[str] = set()
    visited: set[str] = set()

    def dfs(node: str) -> None:
        if node in visited:
            return
        assert node not in visiting, f"Prerequisite cycle detected at {node}"
        visiting.add(node)
        for prereq in graph[node]:
            assert prereq in graph, f"Node '{node}' references missing prerequisite '{prereq}'"
            dfs(prereq)
        visiting.remove(node)
        visited.add(node)

    for node in graph:
        dfs(node)


def test_phase1_packs_form_closed_dag_with_models_diagrams_and_clean_math() -> None:
    packs = _load_packs()
    lessons: dict[str, NodeLesson] = {}
    models_by_node: dict[str, list[SolutionModel]] = defaultdict(list)
    questions_by_id: dict[str, Question] = {}

    for pack in packs:
        assert "原创" in pack.provenance
        assert "仅供教学示例" in pack.provenance
        assert "并非官方评分标准" in pack.provenance
        for artifact in pack.artifacts:
            if isinstance(artifact, NodeLesson):
                assert artifact.node not in lessons, f"Duplicate node lesson: {artifact.node}"
                assert artifact.error_causes, f"Node '{artifact.node}' must define error causes"
                assert artifact.assets, f"Node '{artifact.node}' must reference a diagram asset"
                lessons[artifact.node] = artifact
                _assert_no_math_fallback(f"{artifact.node}:text", artifact.text)
                for cause in artifact.error_causes:
                    _assert_no_math_fallback(f"{artifact.node}:cause:{cause.tag}", cause.cause)
                for asset in artifact.assets:
                    svg_path = ASSETS_DIR / asset.key
                    assert svg_path.exists(), f"Missing diagram asset: {asset.key}"
                    assert "<svg" in svg_path.read_text(encoding="utf-8")
            elif isinstance(artifact, SolutionModel):
                models_by_node[artifact.node].append(artifact)
                _assert_no_math_fallback(f"{artifact.id}:features", artifact.common_features)
                for step in artifact.general_procedure:
                    _assert_no_math_fallback(f"{artifact.id}:step", step)
                _assert_no_math_fallback(
                    f"{artifact.id}:conditions", artifact.applicability_conditions
                )
                _assert_no_math_fallback(f"{artifact.id}:boundaries", artifact.boundary_cases)
            else:
                assert artifact.id not in questions_by_id, f"Duplicate question ID: {artifact.id}"
                questions_by_id[artifact.id] = artifact
                assert artifact.figures, f"Question '{artifact.id}' must reference a diagram"
                _assert_no_math_fallback(f"{artifact.id}:prompt", artifact.prompt_latex)
                _assert_no_math_fallback(f"{artifact.id}:solution", artifact.worked_solution_latex)
                for criterion in artifact.rubric:
                    _assert_no_math_fallback(
                        f"{artifact.id}:rubric:{criterion.id}:desc", criterion.description
                    )
                    _assert_no_math_fallback(
                        f"{artifact.id}:rubric:{criterion.id}:ev", criterion.evidence
                    )
                for figure in artifact.figures:
                    assert (ASSETS_DIR / figure.key).exists(), f"Missing figure: {figure.key}"

    _assert_acyclic({node: lesson.prerequisites for node, lesson in lessons.items()})

    for node, lesson in lessons.items():
        node_models = models_by_node[node]
        assert 2 <= len(node_models) <= 3, (
            f"Node '{node}' has {len(node_models)} solution models (expected 2-3)"
        )
        known_tags = {cause.tag for cause in lesson.error_causes}
        node_questions = [q for q in questions_by_id.values() if q.nodes[0] == node]
        assert len(node_questions) >= 3, f"Node '{node}' needs at least 3 questions"
        for question in node_questions:
            for referenced in question.nodes:
                assert referenced in lessons, f"Question '{question.id}' unknown node {referenced}"
            for tag in question.error_tags:
                assert tag in known_tags, (
                    f"Question '{question.id}' error tag '{tag}' not in {node} error_causes"
                )


def test_phase1_packs_import_review_publish_and_serve_reusable_tiers(
    tmp_path: Path, content_credentials: tuple[Path, dict[str, str]]
) -> None:
    credentials, tokens = content_credentials
    operator = _bearer(tokens["operator"])
    curriculum = _bearer(tokens["curriculum"])
    student = _bearer(tokens["student"])
    packs = _load_packs()

    with _client(create_console_app(tmp_path / "phase1.sqlite", credentials)) as client:
        for pack in packs:
            payload = pack.model_dump(mode="json")
            created = client.post("/content/packages", json=payload, headers=operator)
            assert created.status_code == 200, created.text
            assert created.json()["status"] == "draft"

            replay = client.post("/content/packages", json=payload, headers=operator)
            assert replay.status_code == 200
            assert replay.json() == created.json()

            decisions = f"/content/packages/{pack.package}/{pack.version}/decisions"
            assert (
                client.post(decisions, json={"decision": "submit"}, headers=operator).status_code
                == 200
            )
            assert (
                client.post(decisions, json={"decision": "approve"}, headers=curriculum).status_code
                == 200
            )
            published = client.post(decisions, json={"decision": "publish"}, headers=operator)
            assert published.status_code == 200
            assert published.json()["status"] == "published"

            detail: dict[str, Any] = client.get(
                f"/content/packages/{pack.package}/{pack.version}", headers=curriculum
            ).json()
            reuse_keys: list[dict[str, Any]] = detail["reuse_keys"]
            assert any(item["tier"] == 1 for item in reuse_keys)
            assert any(item["tier"] == 2 for item in reuse_keys)
            for item in reuse_keys:
                assert "student" not in str(item["key"])

        lesson_resp = client.get("/content/lessons/angle-bisector-theorem/1", headers=student)
        assert lesson_resp.status_code == 200
        lesson_body: dict[str, Any] = lesson_resp.json()
        assert lesson_body["prerequisites"] == ["triangle-similarity-and-area-ratio"]
        assert len(lesson_body["error_causes"]) >= 2

        model_resp = client.get(
            "/content/models/angle-bisector-theorem/angle-bisector-segment-ratio/1",
            headers=student,
        )
        assert model_resp.status_code == 200
        model_body: dict[str, Any] = model_resp.json()
        assert model_body["kind"] == "solution_model"
        assert len(model_body["linked_question_ids"]) >= 2

        trig_detail: dict[str, Any] = client.get(
            "/content/packages/phase1-triangle-geometry-trigonometry/1", headers=curriculum
        ).json()
        trig_keys: list[dict[str, Any]] = trig_detail["reuse_keys"]
        question_key = str(next(item["key"] for item in trig_keys if item["tier"] == 2))
        question_resp = client.get(f"/content/questions/{question_key}", headers=student)
        assert question_resp.status_code == 200
        assert "worked_solution_latex" not in question_resp.json()


def test_package_schema_rejects_invalid_solution_models_and_lessons() -> None:
    with pytest.raises(ValidationError, match="itself as a prerequisite"):
        NodeLesson(
            kind="node_lesson",
            node="angle-bisector-theorem",
            title="Self prereq",
            text="Invalid self edge.",
            prerequisites=["angle-bisector-theorem"],
        )

    bad_artifacts: list[Artifact] = [
        SolutionModel(
            kind="solution_model",
            id="bad-model",
            node="angle-bisector-theorem",
            title="Broken link",
            common_features="Features",
            general_procedure=["Step 1"],
            applicability_conditions="Conditions",
            boundary_cases="Boundary",
            linked_question_ids=["q-exists", "q-missing"],
        ),
        Question(
            kind="question",
            id="q-exists",
            nodes=["angle-bisector-theorem"],
            prompt_latex="Prompt",
            worked_solution_latex="Solution",
            validation_record="test-v1",
            error_tags=["tag-a"],
            rubric=[
                Criterion(
                    id="step-1",
                    description="Step 1",
                    evidence="Evidence",
                    points=1,
                )
            ],
        ),
    ]
    with pytest.raises(ValidationError, match="unknown question ID"):
        Package(
            schema_version=1,
            package="invalid-model-link",
            version=1,
            title="Invalid model link",
            provenance="Illustrative test fixture.",
            artifacts=bad_artifacts,
        )
