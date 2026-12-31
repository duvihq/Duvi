"""File-backed progress for isolated, synthetic assessment runs."""

import sqlite3
from collections.abc import Callable
from contextlib import closing
from pathlib import Path

from pydantic import TypeAdapter, ValidationError

from duvi_api.domain.attempt_state import AttemptConflictError, AttemptGraded, AttemptSubmitted
from duvi_api.domain.models import (
    GradingOutcome,
    KnowledgeNodeId,
    LearnerId,
    MasterySnapshot,
)

_SCHEMA = """
CREATE TABLE IF NOT EXISTS demo_attempts (
    sequence INTEGER PRIMARY KEY,
    learner TEXT NOT NULL,
    attempt TEXT NOT NULL,
    question TEXT NOT NULL,
    choice TEXT NOT NULL,
    result BLOB NOT NULL,
    UNIQUE (learner, attempt)
);
CREATE INDEX IF NOT EXISTS demo_latest ON demo_attempts (learner, sequence DESC);
"""
_RESULT = TypeAdapter(tuple[GradingOutcome, MasterySnapshot])


def _decode(data: bytes, learner: LearnerId) -> tuple[GradingOutcome, MasterySnapshot]:
    try:
        outcome, snapshot = _RESULT.validate_json(data, strict=True)
    except ValidationError as exc:
        raise sqlite3.DatabaseError("Invalid demo assessment result.") from exc
    if snapshot.learner_id != learner:
        raise sqlite3.DatabaseError("Mismatched demo assessment result.")
    return outcome, snapshot


def _latest(db: sqlite3.Connection, learner: LearnerId) -> MasterySnapshot:
    row = db.execute(
        "SELECT result FROM demo_attempts WHERE learner = ? ORDER BY sequence DESC LIMIT 1",
        (learner,),
    ).fetchone()
    if row is None:
        return MasterySnapshot(learner, {})
    return _decode(row[0], learner)[1]


class SQLiteDemoProgress:
    def __init__(self, path: Path) -> None:
        if not path.name or str(path) == ":memory:":
            raise ValueError("A dedicated local demo database file is required.")
        self._path = path.absolute()
        with closing(sqlite3.connect(self._path)) as db:
            db.executescript(_SCHEMA)

    def get_snapshot(self, learner_id: LearnerId) -> MasterySnapshot:
        with closing(sqlite3.connect(self._path)) as db:
            return _latest(db, learner_id)

    def record_once(
        self,
        submission: AttemptSubmitted,
        node_id: KnowledgeNodeId,
        evaluate: Callable[[float], tuple[AttemptGraded, float]],
    ) -> tuple[AttemptGraded, MasterySnapshot]:
        learner = submission.learner_id
        key = (learner, submission.attempt_id)
        answer = (submission.question_id, str(submission.selected_choice_index))
        with closing(sqlite3.connect(self._path)) as db, db:
            # Serialize writers before checking the key and reading the prior snapshot.
            db.execute("BEGIN IMMEDIATE")
            previous = db.execute(
                "SELECT question, choice, result FROM demo_attempts WHERE learner=? AND attempt=?",
                key,
            ).fetchone()
            if previous is not None:
                if previous[:2] != answer:
                    raise AttemptConflictError("Attempt ID already used for another answer.")
                outcome, snapshot = _decode(previous[2], learner)
                return AttemptGraded(
                    submission.attempt_id, learner, submission.question_id, outcome
                ), snapshot

            current = _latest(db, learner)
            graded, score = evaluate(current.score_for(node_id))
            snapshot = current.after_attempt(node_id, score, submission.question_id)
            db.execute(
                "INSERT INTO demo_attempts(learner, attempt, question, choice, result) "
                "VALUES (?, ?, ?, ?, ?)",
                (*key, *answer, _RESULT.dump_json((graded.outcome, snapshot))),
            )
            return graded, snapshot
