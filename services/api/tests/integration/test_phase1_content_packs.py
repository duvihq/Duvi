import json
import xml.etree.ElementTree as ET
from collections import defaultdict
from hashlib import sha256
from pathlib import Path
from typing import Any

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from httpx import Client
from pydantic import ValidationError

from duvi_api.infrastructure.content_store import ContentStore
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
from duvi_api.interfaces.http.content_sample import SAMPLE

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
        assert model_body["common_features"]
        assert len(model_body["general_procedure"]) >= 3
        assert model_body["applicability_conditions"]
        assert "中点" in model_body["boundary_cases"]
        assert "外角平分线" in model_body["boundary_cases"]
        assert model_body["linked_question_ids"] == [
            "bisector-q1-ratio-and-length",
            "bisector-q3-distance-symmetry",
        ]
        linked_questions: list[dict[str, Any]] = model_body["linked_questions"]
        assert [item["id"] for item in linked_questions] == model_body["linked_question_ids"]
        assert (
            client.get(
                f"/content/questions/{linked_questions[0]['id']}", headers=student
            ).status_code
            == 404
        )
        for linked in linked_questions:
            question_resp = client.get(
                f"/content/questions/{linked['question_key']}", headers=student
            )
            assert question_resp.status_code == 200
            question_body: dict[str, Any] = question_resp.json()
            assert question_body["id"] == linked["id"]
            assert question_body["prompt_latex"]
            assert "worked_solution_latex" not in question_body
            assert "rubric" not in question_body


def test_legacy_lesson_replay_and_tier1_reuse_remain_compatible(
    tmp_path: Path, content_credentials: tuple[Path, dict[str, str]]
) -> None:
    credentials, tokens = content_credentials
    operator = _bearer(tokens["operator"])
    db_path = tmp_path / "legacy.sqlite"
    store = ContentStore(db_path)

    sample_lesson = SAMPLE.artifacts[0]
    assert isinstance(sample_lesson, NodeLesson)
    legacy_lesson: dict[str, Any] = {
        "kind": "node_lesson",
        "node": sample_lesson.node,
        "title": sample_lesson.title,
        "text": sample_lesson.text,
        "assets": [],
    }
    legacy_payload = json.dumps(
        {
            "schema_version": 1,
            "package": SAMPLE.package,
            "version": SAMPLE.version,
            "title": SAMPLE.title,
            "provenance": SAMPLE.provenance,
            "artifacts": [legacy_lesson, SAMPLE.artifacts[1].model_dump(mode="json")],
        },
        ensure_ascii=False,
        separators=(",", ":"),
    )
    legacy_lesson_json = json.dumps(legacy_lesson, ensure_ascii=False, separators=(",", ":"))
    legacy_digest = sha256(legacy_payload.encode()).hexdigest()
    with store.connection() as db:
        db.execute(
            "INSERT INTO editions(package, version, digest, payload) VALUES (?, ?, ?, ?)",
            (SAMPLE.package, SAMPLE.version, legacy_digest, legacy_payload),
        )
        db.execute(
            "INSERT INTO reuse_entries VALUES (?, ?, 1, ?, ?)",
            (SAMPLE.package, SAMPLE.version, "arithmetic-sequences:1", legacy_lesson_json),
        )

    assert "prerequisites" not in SAMPLE.model_dump_json()
    assert "error_causes" not in SAMPLE.model_dump_json()

    with _client(create_console_app(db_path, credentials)) as client:
        replay_omitted = client.post(
            "/content/packages", json=json.loads(legacy_payload), headers=operator
        )
        assert replay_omitted.status_code == 200, replay_omitted.text
        assert replay_omitted.json()["digest"] == legacy_digest

        with_empty_lists = json.loads(legacy_payload)
        with_empty_lists["artifacts"][0]["prerequisites"] = []
        with_empty_lists["artifacts"][0]["error_causes"] = []
        replay_empty = client.post("/content/packages", json=with_empty_lists, headers=operator)
        assert replay_empty.status_code == 200, replay_empty.text
        assert replay_empty.json()["digest"] == legacy_digest

        reusing_package = json.loads(legacy_payload)
        reusing_package["package"] = "arithmetic-sequences-companion"
        reusing_resp = client.post("/content/packages", json=reusing_package, headers=operator)
        assert reusing_resp.status_code == 200, reusing_resp.text


def test_canonical_dotted_nodes_work_for_prerequisites_models_and_lookup(
    tmp_path: Path, content_credentials: tuple[Path, dict[str, str]]
) -> None:
    credentials, tokens = content_credentials
    operator = _bearer(tokens["operator"])
    curriculum = _bearer(tokens["curriculum"])
    student = _bearer(tokens["student"])
    payload: dict[str, Any] = {
        "schema_version": 1,
        "package": "canonical-dotted-geometry",
        "version": 1,
        "title": "Canonical dotted node test",
        "provenance": "Illustrative original fixture (not official marking).",
        "artifacts": [
            {
                "kind": "node_lesson",
                "node": "math.geometry.triangles",
                "title": "Triangles",
                "text": "Triangle fundamentals.",
            },
            {
                "kind": "node_lesson",
                "node": "math.geometry.angle_bisector",
                "title": "Angle Bisector",
                "text": "Internal angle bisector theorem.",
                "prerequisites": ["math.geometry.triangles"],
            },
            {
                "kind": "solution_model",
                "id": "canonical-bisector-ratio",
                "node": "math.geometry.angle_bisector",
                "title": "Bisector ratio",
                "common_features": "Two adjacent sides and internal bisector point D on BC.",
                "general_procedure": ["Write BD:DC = AB:AC."],
                "applicability_conditions": "Internal bisector AD with D on segment BC.",
                "boundary_cases": "Excludes midpoint median when AB != AC.",
                "linked_question_ids": ["canon-q1", "canon-q2"],
            },
            {
                "kind": "question",
                "id": "canon-q1",
                "nodes": ["math.geometry.angle_bisector"],
                "prompt_latex": "Find $BD:DC$ when $AB=3, AC=5$.",
                "worked_solution_latex": "$BD:DC=3:5$.",
                "validation_record": "test-v1",
                "error_tags": ["bisector-ratio"],
                "rubric": [{"id": "r1", "description": "Ratio", "evidence": "3:5", "points": 2}],
            },
            {
                "kind": "question",
                "id": "canon-q2",
                "nodes": ["math.geometry.angle_bisector", "math.geometry.triangles"],
                "prompt_latex": "Find $BD$ when $AB=3, AC=5, BC=8$.",
                "worked_solution_latex": "$BD=3$.",
                "validation_record": "test-v1",
                "error_tags": ["bisector-ratio"],
                "rubric": [{"id": "r1", "description": "Length", "evidence": "3", "points": 2}],
            },
        ],
    }

    with _client(create_console_app(tmp_path / "dotted.sqlite", credentials)) as client:
        model_only = {
            **payload,
            "package": "model-only-invalid",
            "artifacts": [payload["artifacts"][2]],
        }
        assert (
            client.post("/content/packages", json=model_only, headers=operator).status_code == 422
        )
        assert client.post("/content/packages", json=payload, headers=operator).status_code == 200
        decisions = "/content/packages/canonical-dotted-geometry/1/decisions"
        assert (
            client.post(decisions, json={"decision": "submit"}, headers=operator).status_code == 200
        )
        assert (
            client.post(decisions, json={"decision": "approve"}, headers=curriculum).status_code
            == 200
        )
        assert (
            client.post(decisions, json={"decision": "publish"}, headers=operator).status_code
            == 200
        )

        lesson_resp = client.get("/content/lessons/math.geometry.angle_bisector/1", headers=student)
        assert lesson_resp.status_code == 200
        assert lesson_resp.json()["prerequisites"] == ["math.geometry.triangles"]

        model_resp = client.get(
            "/content/models/math.geometry.angle_bisector/canonical-bisector-ratio/1",
            headers=student,
        )
        assert model_resp.status_code == 200
        model_body = model_resp.json()
        assert model_body["node"] == "math.geometry.angle_bisector"
        first_link = model_body["linked_questions"][0]
        prompt_resp = client.get(
            f"/content/questions/{first_link['question_key']}", headers=student
        )
        assert prompt_resp.status_code == 200
        assert prompt_resp.json()["id"] == "canon-q1"


def test_sinusoidal_model_and_histogram_diagram_mathematical_invariants() -> None:
    trig_pack = Package.model_validate_json(
        (PACKS_DIR / "phase1-exponential-logarithmic-trig.json").read_text(encoding="utf-8")
    )
    trig_model = next(
        item
        for item in trig_pack.artifacts
        if isinstance(item, SolutionModel) and item.id == "sinusoidal-phase-shift-analysis"
    )
    procedure_text = "\n".join(trig_model.general_procedure)
    assert r"\cos u = \sin" in procedure_text
    assert r"[-\pi + 2k\pi, 2k\pi]" in procedure_text
    assert r"A \ne 0" in trig_model.applicability_conditions
    assert r"\omega \ne 0" in trig_model.applicability_conditions
    assert r"A < 0" in trig_model.boundary_cases
    assert r"[-\pi, 0]" in trig_model.boundary_cases

    svg_root = ET.fromstring(
        (ASSETS_DIR / "phase1" / "figures" / "statistics-histogram.svg").read_text(encoding="utf-8")
    )
    ns = {"svg": "http://www.w3.org/2000/svg"}
    bars = [
        rect
        for rect in svg_root.findall(".//svg:rect", ns)
        if rect.attrib.get("class") in {"bar", "bar-hi"}
    ]
    assert len(bars) == 4
    expected_frequencies = [0.10, 0.25, 0.40, 0.25]
    baselines = {float(bar.attrib["y"]) + float(bar.attrib["height"]) for bar in bars}
    widths = {float(bar.attrib["width"]) for bar in bars}
    scales = [
        round(float(bar.attrib["height"]) / freq, 6)
        for bar, freq in zip(bars, expected_frequencies, strict=True)
    ]
    assert len(baselines) == 1
    assert len(widths) == 1
    assert len(set(scales)) == 1 and scales[0] > 0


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

    with pytest.raises(ValidationError, match="unknown question ID"):
        Package(
            schema_version=1,
            package="model-only-broken-link",
            version=1,
            title="Model only broken link",
            provenance="Illustrative test fixture.",
            artifacts=[bad_artifacts[0]],
        )
