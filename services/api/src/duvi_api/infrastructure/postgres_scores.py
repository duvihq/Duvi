from collections import defaultdict
from typing import Any

import psycopg
from psycopg import Connection

from duvi_api.domain.models import KnowledgeNodeId, LearnerId, QuestionId
from duvi_api.domain.persistence import QuestionVersion, RubricVersion, ScoreRecord, StepScore

_READ_SCORE = """
SELECT s.id, s.scored_at, s.raw_score, s.max_score, s.difficulty_profile,
       ARRAY(SELECT n.node_id FROM score_scope n WHERE n.score_id = s.id ORDER BY n.position)
FROM score_records s WHERE s.learner_id = %s
"""


def _read_steps(
    db: Connection[tuple[Any, ...]], score_ids: list[str]
) -> dict[str, list[StepScore]]:
    rows = db.execute(
        "SELECT score_id, item_id, question_id, question_version, rubric_version, "
        "criterion_id, awarded, justification FROM item_step_scores "
        "WHERE score_id = ANY(%s) ORDER BY score_id, position",
        (score_ids,),
    ).fetchall()
    steps: dict[str, list[StepScore]] = defaultdict(list)
    for score_id, item, question, version, rubric, criterion, points, reason in rows:
        ref = RubricVersion(QuestionVersion(QuestionId(question), version), rubric)
        steps[score_id].append(StepScore(item, ref, criterion, points, reason))
    return steps


class PostgresScores:
    def __init__(self, database_url: str) -> None:
        self._database_url = database_url

    def append_score(self, score: ScoreRecord) -> None:
        with psycopg.connect(self._database_url) as db, db.cursor() as cursor:
            if cursor.execute("SELECT 1 FROM score_records WHERE id = %s", (score.id,)).fetchone():
                raise ValueError("This score ID has already been recorded.")
            cursor.executemany(
                "INSERT INTO score_scope VALUES (%s, %s, %s)",
                [(score.id, pos, node) for pos, node in enumerate(score.node_ids)],
            )
            for pos, step in enumerate(score.steps):
                refs = (
                    step.rubric.question.question_id,
                    step.rubric.question.version,
                    step.rubric.version,
                    step.criterion_id,
                )
                cursor.execute(
                    "INSERT INTO item_step_scores "
                    "SELECT %s, %s, %s, c.question_id, c.question_version, c.rubric_version, "
                    "c.criterion_id, %s, %s FROM rubric_criteria c JOIN question_versions q "
                    "ON (q.question_id, q.version) = (c.question_id, c.question_version) "
                    "JOIN content_versions e ON (e.package, e.version) = "
                    "(q.package, q.package_version) "
                    "WHERE (c.question_id, c.question_version, c.rubric_version, c.criterion_id) "
                    "= (%s, %s, %s, %s) AND c.max_score >= %s "
                    "AND e.status IN ('published', 'deprecated')",
                    (
                        score.id,
                        pos,
                        step.item_id,
                        step.awarded,
                        step.justification,
                        *refs,
                        step.awarded,
                    ),
                )
                if cursor.rowcount != 1:
                    raise ValueError("Step needs a reviewed rubric and points within its maximum.")
            cursor.execute(
                "INSERT INTO score_records VALUES (%s, %s, %s, %s, %s, %s)",
                (
                    score.id,
                    score.learner_id,
                    score.scored_at,
                    score.raw_score,
                    score.max_score,
                    score.difficulty_profile,
                ),
            )

    def _read(
        self, learner_id: LearnerId, *, score_id: str | None, limit: int
    ) -> list[ScoreRecord]:
        with psycopg.connect(self._database_url) as db:
            if score_id is None:
                rows = db.execute(
                    _READ_SCORE + "ORDER BY s.scored_at DESC, s.id LIMIT %s", (learner_id, limit)
                ).fetchall()
            else:
                rows = db.execute(_READ_SCORE + "AND s.id = %s", (learner_id, score_id)).fetchall()
            if not rows:
                return []
            steps = _read_steps(db, [row[0] for row in rows])
            return [
                ScoreRecord(
                    record_id,
                    learner_id,
                    at,
                    raw,
                    maximum,
                    difficulty,
                    tuple(KnowledgeNodeId(node) for node in nodes),
                    tuple(steps[record_id]),
                )
                for record_id, at, raw, maximum, difficulty, nodes in rows
            ]

    def get_score(self, learner_id: LearnerId, score_id: str) -> ScoreRecord | None:
        rows = self._read(learner_id, score_id=score_id, limit=1)
        return rows[0] if rows else None

    def list_scores(self, learner_id: LearnerId, *, limit: int) -> list[ScoreRecord]:
        return self._read(learner_id, score_id=None, limit=limit)
