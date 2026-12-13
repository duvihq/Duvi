from datetime import date
from typing import Any

import psycopg
from psycopg import Connection

from duvi_api.domain.models import KnowledgeNodeId, LearnerId
from duvi_api.domain.persistence import StudyPlan, StudyTask, StudyTaskKind

_READ_PLAN = (
    "SELECT revision, budget_minutes FROM study_plans WHERE learner_id = %s AND study_date = %s "
)


def _read_tasks(
    db: Connection[tuple[Any, ...]], learner: LearnerId, day: date, revision: int
) -> tuple[StudyTask, ...]:
    rows = db.execute(
        "SELECT t.task_id, t.kind, t.estimated_minutes, t.reason, "
        "ARRAY(SELECT n.node_id FROM study_task_nodes n WHERE "
        "(n.learner_id, n.study_date, n.revision, n.position) = "
        "(t.learner_id, t.study_date, t.revision, t.position) ORDER BY n.node_position) "
        "FROM study_tasks t WHERE (t.learner_id, t.study_date, t.revision) = (%s, %s, %s) "
        "ORDER BY t.position",
        (learner, day, revision),
    ).fetchall()
    return tuple(
        StudyTask(
            task_id,
            StudyTaskKind(kind),
            minutes,
            reason,
            tuple(KnowledgeNodeId(node) for node in nodes),
        )
        for task_id, kind, minutes, reason, nodes in rows
    )


class PostgresStudyPlans:
    def __init__(self, database_url: str) -> None:
        self._database_url = database_url

    def append_plan(self, plan: StudyPlan) -> None:
        key = (plan.learner_id, plan.study_date, plan.revision)
        with psycopg.connect(self._database_url) as db, db.cursor() as cursor:
            cursor.execute(
                "INSERT INTO study_plans VALUES (%s, %s, %s, %s)", (*key, plan.budget_minutes)
            )
            cursor.executemany(
                "INSERT INTO study_tasks VALUES (%s, %s, %s, %s, %s, %s, %s, %s)",
                [
                    (*key, pos, task.id, task.kind, task.estimated_minutes, task.reason)
                    for pos, task in enumerate(plan.tasks)
                ],
            )
            cursor.executemany(
                "INSERT INTO study_task_nodes VALUES (%s, %s, %s, %s, %s, %s)",
                [
                    (*key, pos, node_pos, node)
                    for pos, task in enumerate(plan.tasks)
                    for node_pos, node in enumerate(task.node_ids)
                ],
            )

    def _get(self, learner_id: LearnerId, day: date, revision: int | None) -> StudyPlan | None:
        with psycopg.connect(self._database_url) as db:
            if revision is None:
                row = db.execute(
                    _READ_PLAN + "ORDER BY revision DESC LIMIT 1", (learner_id, day)
                ).fetchone()
            else:
                row = db.execute(
                    _READ_PLAN + "AND revision = %s", (learner_id, day, revision)
                ).fetchone()
            if row is None:
                return None
            found_revision, budget = row
            return StudyPlan(
                learner_id,
                day,
                found_revision,
                budget,
                _read_tasks(db, learner_id, day, found_revision),
            )

    def get_plan(self, learner_id: LearnerId, day: date, revision: int) -> StudyPlan | None:
        return self._get(learner_id, day, revision)

    def latest_plan(self, learner_id: LearnerId, day: date) -> StudyPlan | None:
        return self._get(learner_id, day, None)
