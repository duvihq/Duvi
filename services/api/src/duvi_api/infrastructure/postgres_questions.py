from typing import Any

import psycopg

from duvi_api.domain.content_review import Edition, Missing
from duvi_api.domain.models import AssetKey, KnowledgeNodeId, QuestionId
from duvi_api.domain.persistence import (
    AssetReference,
    BankQuestion,
    QuestionVersion,
    Rubric,
    RubricCriterion,
    RubricVersion,
)
from duvi_api.infrastructure.postgres_content import require_draft

_PUBLISHED_QUESTIONS = """
SELECT q.question_id, q.version, q.package, q.package_version, q.prompt_latex, q.difficulty,
       ARRAY(SELECT n.node_id FROM question_nodes n
             WHERE (n.question_id, n.version) = (q.question_id, q.version)
             ORDER BY n.position),
       ARRAY(SELECT f.asset_key FROM question_figures f
             WHERE (f.question_id, f.version) = (q.question_id, q.version)
             ORDER BY f.position),
       ARRAY(SELECT f.asset_version FROM question_figures f
             WHERE (f.question_id, f.version) = (q.question_id, q.version)
             ORDER BY f.position)
FROM question_versions q JOIN content_versions e ON (e.package, e.version) =
                                                     (q.package, q.package_version)
WHERE e.status = 'published'
"""


def _question(row: tuple[Any, ...]) -> BankQuestion:
    question_id, version, package, package_version, prompt, difficulty, nodes, keys, versions = row
    return BankQuestion(
        QuestionVersion(QuestionId(question_id), version),
        Edition(package, package_version),
        prompt,
        difficulty,
        tuple(KnowledgeNodeId(node) for node in nodes),
        tuple(AssetReference(AssetKey(key), ver) for key, ver in zip(keys, versions, strict=True)),
    )


class PostgresQuestionBank:
    def __init__(self, database_url: str) -> None:
        self._database_url = database_url

    def add_question(self, question: BankQuestion) -> None:
        key = (question.ref.question_id, question.ref.version)
        with psycopg.connect(self._database_url) as db, db.cursor() as cursor:
            require_draft(db, question.edition)
            cursor.execute(
                "INSERT INTO question_versions VALUES (%s, %s, %s, %s, %s, %s)",
                (
                    *key,
                    question.edition.package,
                    question.edition.version,
                    question.prompt_latex,
                    question.difficulty,
                ),
            )
            cursor.executemany(
                "INSERT INTO question_nodes VALUES (%s, %s, %s, %s)",
                [(*key, pos, node) for pos, node in enumerate(question.node_ids)],
            )
            cursor.executemany(
                "INSERT INTO question_figures VALUES (%s, %s, %s, %s, %s)",
                [
                    (*key, pos, ref.asset_key, ref.version)
                    for pos, ref in enumerate(question.figures)
                ],
            )

    def get_question(self, ref: QuestionVersion) -> BankQuestion | None:
        with psycopg.connect(self._database_url) as db:
            row = db.execute(
                _PUBLISHED_QUESTIONS + "AND q.question_id = %s AND q.version = %s",
                (ref.question_id, ref.version),
            ).fetchone()
            return _question(row) if row else None

    def list_questions(self, node_id: KnowledgeNodeId, *, limit: int) -> list[BankQuestion]:
        with psycopg.connect(self._database_url) as db:
            rows = db.execute(
                _PUBLISHED_QUESTIONS
                + "AND q.version = (SELECT max(latest.version) FROM question_versions latest "
                "JOIN content_versions ce ON (ce.package, ce.version) = "
                "(latest.package, latest.package_version) "
                "WHERE latest.question_id = q.question_id AND ce.status = 'published') "
                "AND EXISTS (SELECT 1 FROM question_nodes n WHERE "
                "(n.question_id, n.version, n.node_id) = (q.question_id, q.version, %s)) "
                "ORDER BY q.question_id LIMIT %s",
                (node_id, limit),
            ).fetchall()
            return [_question(row) for row in rows]

    def add_rubric(self, rubric: Rubric) -> None:
        key = (rubric.ref.question.question_id, rubric.ref.question.version, rubric.ref.version)
        with psycopg.connect(self._database_url) as db, db.cursor() as cursor:
            row = cursor.execute(
                "SELECT package, package_version FROM question_versions "
                "WHERE (question_id, version) = (%s, %s)",
                key[:2],
            ).fetchone()
            if row is None:
                raise Missing("Question version not found.")
            require_draft(db, Edition(row[0], row[1]))
            cursor.execute("INSERT INTO rubric_versions VALUES (%s, %s, %s)", key)
            cursor.executemany(
                "INSERT INTO rubric_criteria VALUES (%s, %s, %s, %s, %s, %s, %s, %s)",
                [
                    (*key, item.id, pos, item.description, item.evidence, item.max_score)
                    for pos, item in enumerate(rubric.criteria)
                ],
            )

    def get_rubric(self, ref: RubricVersion) -> Rubric | None:
        with psycopg.connect(self._database_url) as db:
            rows = db.execute(
                "SELECT c.criterion_id, c.description, c.evidence, c.max_score "
                "FROM rubric_criteria c JOIN question_versions q "
                "ON (q.question_id, q.version) = (c.question_id, c.question_version) "
                "JOIN content_versions e ON (e.package, e.version) = "
                "(q.package, q.package_version) "
                "WHERE (c.question_id, c.question_version, c.rubric_version) = (%s, %s, %s) "
                "AND e.status IN ('published', 'deprecated') ORDER BY c.position",
                (ref.question.question_id, ref.question.version, ref.version),
            ).fetchall()
            return Rubric(ref, tuple(RubricCriterion(*row) for row in rows)) if rows else None
