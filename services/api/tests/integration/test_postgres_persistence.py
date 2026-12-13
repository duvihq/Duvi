import os
from collections.abc import Iterator
from dataclasses import replace
from datetime import UTC, date, datetime
from decimal import Decimal
from uuid import uuid4

import psycopg
import pytest
from psycopg import sql
from psycopg.conninfo import make_conninfo
from psycopg.errors import CheckViolation, ForeignKeyViolation, UniqueViolation

from duvi_api.application.content_import import ContentImporter, ReuseEntry
from duvi_api.domain.content_review import Actor, Conflict, Decision, Edition, Missing, Role, Status
from duvi_api.domain.models import AssetKey, KnowledgeNode, KnowledgeNodeId, LearnerId, QuestionId
from duvi_api.domain.persistence import (
    AssetReference,
    BankQuestion,
    ConceptCard,
    Embedding,
    QuestionVersion,
    Rubric,
    RubricCriterion,
    RubricVersion,
    ScoreRecord,
    StepScore,
    StudyPlan,
    StudyTask,
    StudyTaskKind,
)
from duvi_api.infrastructure.asset_repository import PostgresAssetRepository
from duvi_api.infrastructure.migrations import migrate
from duvi_api.infrastructure.postgres_content import PostgresContentStore
from duvi_api.infrastructure.postgres_knowledge import PostgresKnowledgeRepository
from duvi_api.infrastructure.postgres_plans import PostgresStudyPlans
from duvi_api.infrastructure.postgres_questions import PostgresQuestionBank
from duvi_api.infrastructure.postgres_scores import PostgresScores
from duvi_api.interfaces.http.content_package import Package

ACTOR = Actor("curriculum", Role.CURRICULUM)
NOW = datetime(2026, 2, 1, tzinfo=UTC)
EDITION = Edition("self-authored", 1)
ROOT = KnowledgeNodeId("math.geometry")
NODE = KnowledgeNodeId("math.geometry.triangles")
LEARNER = LearnerId("learner-1")


@pytest.fixture(scope="module")
def database_url() -> Iterator[str]:
    url = os.environ.get("DUVI_TEST_DATABASE_URL")
    if not url:
        pytest.skip("Set DUVI_TEST_DATABASE_URL to run the pgvector integration tests.")
    name = f"duvi_test_{uuid4().hex}"
    with psycopg.connect(url, autocommit=True) as db:
        db.execute(sql.SQL("CREATE SCHEMA {}").format(sql.Identifier(name)))
        try:
            isolated = make_conninfo(url, options=f"-c search_path={name},public")
            assert migrate(isolated)[0] == "0001_learning.sql"
            assert migrate(isolated) == ()
            yield isolated
        finally:
            db.execute(sql.SQL("DROP SCHEMA {} CASCADE").format(sql.Identifier(name)))


@pytest.fixture(scope="module")
def staged(
    database_url: str,
) -> tuple[PostgresContentStore, PostgresQuestionBank, BankQuestion, Rubric]:
    content = PostgresContentStore(database_url)
    importer = ContentImporter(content)
    reuse = (
        ReuseEntry(1, f"{NODE}:1", "Triangle lesson"),
        ReuseEntry(2, "hash:checked", "Example"),
    )
    review = importer.import_package(ACTOR, EDITION, '{"title":"Geometry"}', reuse)
    assert importer.import_package(ACTOR, EDITION, '{"title":"Geometry"}', reuse) == review
    assert review.status == Status.DRAFT
    with pytest.raises(Conflict, match="different content"):
        importer.import_package(ACTOR, EDITION, '{"title":"Different"}', reuse)
    with pytest.raises(Conflict, match="owns this node"):
        importer.import_package(
            ACTOR,
            Edition("conflict", 1),
            "different",
            (ReuseEntry(1, f"{NODE}:1", "Different lesson"),),
        )
    assert content.get_version(Edition("conflict", 1)) is None

    graph = PostgresKnowledgeRepository(database_url)
    graph.add_node(KnowledgeNode(ROOT, "Geometry"))
    graph.add_node(KnowledgeNode(NODE, "Triangles", (ROOT,)))
    assert graph.get_node(NODE) == KnowledgeNode(NODE, "Triangles", (ROOT,))
    graph.add_card(ConceptCard(NODE, EDITION, "Triangle angle sum"), Embedding("math", (1.0, 0.0)))
    graph.add_card(ConceptCard(ROOT, EDITION, "Geometry"), Embedding("math", (0.0, 0.5, 0.5)))

    assets = PostgresAssetRepository(database_url)
    figure = AssetReference(AssetKey("figures/triangle.png"), 2)
    question = BankQuestion(
        QuestionVersion(QuestionId("triangle-example"), 1),
        EDITION,
        r"Find \angle A.",
        0.4,
        (NODE, ROOT),
        (figure,),
    )
    bank = PostgresQuestionBank(database_url)
    with pytest.raises(ForeignKeyViolation):
        bank.add_question(question)
    assets.register_asset(figure)
    assert assets.get_asset(figure) == figure
    bank.add_question(question)
    rubric = Rubric(
        RubricVersion(question.ref, 1),
        (RubricCriterion("method", "Uses the angle sum", "Sets up an equation", Decimal("3.5")),),
    )
    bank.add_rubric(rubric)
    assert bank.get_question(question.ref) is None
    assert bank.get_rubric(rubric.ref) is None
    assert not graph.similar_cards(Embedding("math", (1.0, 0.0)), limit=5)
    with pytest.raises(Missing):
        content.published_payload(2, "hash:checked")
    with psycopg.connect(database_url) as db, pytest.raises(CheckViolation):
        db.execute(
            "UPDATE content_versions SET status = 'published', reviewer_id = 'r', "
            "published_at = now() WHERE package = %s",
            (EDITION.package,),
        )
    for decision in (Decision.SUBMIT, Decision.APPROVE, Decision.PUBLISH):
        published = content.decide(EDITION, decision, ACTOR, "", NOW)
    assert content.get_version(EDITION) == published
    assert published.reviewer_id == ACTOR.id and published.published_at == NOW
    return content, bank, question, rubric


def test_published_reuse_catalog_and_retrieval(
    database_url: str,
    staged: tuple[PostgresContentStore, PostgresQuestionBank, BankQuestion, Rubric],
) -> None:
    content, bank, question, rubric = staged
    assert content.published_payload(1, f"{NODE}:1") == "Triangle lesson"
    assert content.published_payload(2, "hash:checked") == "Example"
    assert bank.get_question(question.ref) == question
    assert bank.list_questions(NODE, limit=5) == [question]
    assert bank.get_rubric(rubric.ref) == rubric
    with pytest.raises(Conflict, match="draft"):
        bank.add_question(replace(question, ref=QuestionVersion(question.ref.question_id, 2)))

    graph = PostgresKnowledgeRepository(database_url)
    card = ConceptCard(NODE, EDITION, "Triangle angle sum")
    assert graph.similar_cards(Embedding("math", (1.0, 0.0)), limit=2) == [card]
    assert graph.similar_cards(Embedding("other-model", (1.0, 0.0)), limit=2) == []
    assert graph.matching_cards("Triangle", limit=2) == [card]


def test_phase_one_seed_requires_review(database_url: str) -> None:
    graph = PostgresKnowledgeRepository(database_url)
    edition = Edition("math-linear-equations", 1)
    content = PostgresContentStore(database_url)
    review = content.get_version(edition)
    assert review is not None and review.status == Status.DRAFT
    assert graph.matching_cards("Misconceptions", limit=5) == []
    for decision in (Decision.SUBMIT, Decision.APPROVE, Decision.PUBLISH):
        content.decide(edition, decision, ACTOR, "", NOW)
    (card,) = graph.matching_cards("Misconceptions", limit=5)
    assert card.edition == edition
    assert card.node_id == KnowledgeNodeId("math.algebra.linear_equations")


def test_package_uses_canonical_node_key(database_url: str) -> None:
    package = Package.model_validate(
        {
            "schema_version": 1,
            "package": "canonical-node",
            "version": 2,
            "title": "Triangles",
            "provenance": "Self-authored",
            "artifacts": [
                {"kind": "node_lesson", "node": NODE, "title": "Angles", "text": "A lesson"}
            ],
        }
    )
    content = PostgresContentStore(database_url)
    edition = Edition(package.package, package.version)
    ContentImporter(content).import_package(
        ACTOR, edition, package.model_dump_json(), package.entries()
    )
    for decision in (Decision.SUBMIT, Decision.APPROVE, Decision.PUBLISH):
        content.decide(edition, decision, ACTOR, "", NOW)
    assert content.published_payload(1, f"{NODE}:2") == package.artifacts[0].model_dump_json()


def test_plan_revisions_and_exact_immutable_scores(
    database_url: str,
    staged: tuple[PostgresContentStore, PostgresQuestionBank, BankQuestion, Rubric],
) -> None:
    _, _, _, rubric = staged
    plans = PostgresStudyPlans(database_url)
    task = StudyTask(
        "triangle-practice", StudyTaskKind.REMEDIATION, 10, "Practice the angle sum", (ROOT, NODE)
    )
    first = StudyPlan(LEARNER, date(2026, 2, 1), 1, 20, (task,))
    second = replace(first, revision=2, tasks=(replace(task, estimated_minutes=12),))
    plans.append_plan(first)
    plans.append_plan(second)
    assert plans.get_plan(LEARNER, first.study_date, 1) == first
    assert plans.latest_plan(LEARNER, first.study_date) == second
    with pytest.raises(UniqueViolation):
        plans.append_plan(second)

    scores = PostgresScores(database_url)
    step = StepScore("item-1", rubric.ref, "method", Decimal("2.125"), "Correct method")
    record = ScoreRecord(
        "score-1", LEARNER, NOW, step.awarded, Decimal("3.5"), "geometry", (NODE, ROOT), (step,)
    )
    scores.append_score(record)
    assert scores.get_score(LEARNER, record.id) == record
    assert scores.get_score(LearnerId("other"), record.id) is None
    assert scores.list_scores(LEARNER, limit=2) == [record]
    with pytest.raises(ValueError, match="already been recorded"):
        scores.append_score(record)
    with psycopg.connect(database_url) as db, pytest.raises(CheckViolation, match="immutable"):
        db.execute("UPDATE score_records SET raw_score = 0 WHERE id = %s", (record.id,))
    with psycopg.connect(database_url) as db, pytest.raises(CheckViolation, match="immutable"):
        db.execute("INSERT INTO score_scope VALUES (%s, 2, %s)", (record.id, NODE))
    invalid = replace(
        record,
        id="invalid",
        raw_score=Decimal("4"),
        max_score=Decimal("5"),
        steps=(replace(step, awarded=Decimal("4")),),
    )
    with pytest.raises(ValueError, match="maximum"):
        scores.append_score(invalid)
    assert scores.get_score(LEARNER, invalid.id) is None
