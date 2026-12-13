from collections.abc import Generator, Iterable
from contextlib import contextmanager
from datetime import datetime
from typing import Any
from uuid import UUID, uuid4

import psycopg
from psycopg import Connection

from duvi_api.application.identity_ports import IdentityRecords, RemovedStudent
from duvi_api.domain.student_identity import (
    ConsentDecision,
    ConsentRecord,
    GuardianBinding,
    GuardianInvite,
    IdentityRole,
    StudentIdentity,
)

_STUDENT_COLUMNS = (
    "SELECT s.student_subject, s.display_name, s.birthdate, s.updated_at, s.enrollment_id "
)


class PostgresIdentityStore:
    def __init__(self, database_url: str | None) -> None:
        self._database_url = database_url

    @contextmanager
    def transaction(self) -> Generator[IdentityRecords]:
        if self._database_url is None:
            raise RuntimeError("DATABASE_URL is required for student identity")
        with psycopg.connect(self._database_url) as db:
            db.execute("SELECT pg_advisory_xact_lock(44753621013026002)")
            yield _PostgresIdentityRecords(db)


class _PostgresIdentityRecords:
    def __init__(self, db: Connection[tuple[Any, ...]]) -> None:
        self._db = db

    def _materialize(self, row: tuple[Any, ...]) -> StudentIdentity:
        subject, name, birthdate, updated_at, enrollment_id = row
        invite = self._db.execute(
            "SELECT digest, expires_at FROM student_guardian_invites WHERE student_subject = %s",
            (subject,),
        ).fetchone()
        bindings = self._db.execute(
            "SELECT binding_id, guardian_subject, bound_at FROM student_guardian_bindings "
            "WHERE student_subject = %s ORDER BY bound_at, binding_id",
            (subject,),
        ).fetchall()
        consent = self._db.execute(
            "SELECT version, decision, actor_role, recorded_at, binding_id FROM student_consents "
            "WHERE student_subject = %s ORDER BY position",
            (subject,),
        ).fetchall()
        return StudentIdentity(
            subject,
            name,
            birthdate,
            updated_at,
            GuardianInvite(*invite) if invite is not None else None,
            tuple(
                GuardianBinding(str(key), guardian, bound_at)
                for key, guardian, bound_at in bindings
            ),
            tuple(
                ConsentRecord(
                    version,
                    ConsentDecision(decision),
                    IdentityRole(role),
                    recorded_at,
                    str(binding) if binding is not None else None,
                )
                for version, decision, role, recorded_at, binding in consent
            ),
            str(enrollment_id),
        )

    def get(self, subject: str) -> StudentIdentity | None:
        row = self._db.execute(
            _STUDENT_COLUMNS + "FROM student_identities s WHERE s.student_subject = %s", (subject,)
        ).fetchone()
        return self._materialize(row) if row is not None else None

    def by_invitation(self, digest: str) -> StudentIdentity | None:
        row = self._db.execute(
            _STUDENT_COLUMNS
            + "FROM student_identities s JOIN student_guardian_invites i USING (student_subject) "
            "WHERE i.digest = %s",
            (digest,),
        ).fetchone()
        return self._materialize(row) if row is not None else None

    def by_guardian(self, subject: str) -> Iterable[StudentIdentity]:
        rows = self._db.execute(
            _STUDENT_COLUMNS
            + "FROM student_identities s JOIN student_guardian_bindings b USING (student_subject) "
            "WHERE b.guardian_subject = %s ORDER BY b.bound_at, b.binding_id",
            (subject,),
        ).fetchall()
        return (self._materialize(row) for row in rows)

    def save(self, record: StudentIdentity) -> None:
        enrollment_uuid = UUID(record.enrollment_id) if record.enrollment_id else uuid4()
        self._db.execute(
            "INSERT INTO student_identities "
            "(student_subject, display_name, birthdate, updated_at, enrollment_id) "
            "VALUES (%s, %s, %s, %s, %s) ON CONFLICT (student_subject) DO UPDATE "
            "SET display_name = EXCLUDED.display_name, birthdate = EXCLUDED.birthdate, "
            "updated_at = EXCLUDED.updated_at",
            (
                record.subject,
                record.display_name,
                record.birthdate,
                record.updated_at,
                enrollment_uuid,
            ),
        )
        invitation = record.invitation
        if invitation is None:
            self._db.execute(
                "DELETE FROM student_guardian_invites WHERE student_subject = %s", (record.subject,)
            )
        else:
            self._db.execute(
                "INSERT INTO student_guardian_invites (student_subject, digest, expires_at) "
                "VALUES (%s, %s, %s) ON CONFLICT (student_subject) DO UPDATE "
                "SET digest = EXCLUDED.digest, expires_at = EXCLUDED.expires_at",
                (record.subject, invitation.digest, invitation.expires_at),
            )
        self._save_bindings(record)
        self._save_consent(record)

    def _save_bindings(self, record: StudentIdentity) -> None:
        self._db.execute(
            "DELETE FROM student_guardian_bindings "
            "WHERE student_subject = %s AND NOT (binding_id = ANY(%s))",
            (record.subject, [UUID(binding.id) for binding in record.bindings]),
        )
        with self._db.cursor() as cursor:
            cursor.executemany(
                "INSERT INTO student_guardian_bindings "
                "(student_subject, binding_id, guardian_subject, bound_at) VALUES (%s, %s, %s, %s) "
                "ON CONFLICT (binding_id) DO NOTHING",
                [
                    (record.subject, UUID(binding.id), binding.guardian_subject, binding.bound_at)
                    for binding in record.bindings
                ],
            )

    def _save_consent(self, record: StudentIdentity) -> None:
        if not record.consent:
            return
        row = self._db.execute(
            "SELECT max(position) FROM student_consents WHERE student_subject = %s",
            (record.subject,),
        ).fetchone()
        start: int = row[0] + 1 if row is not None and row[0] is not None else 0
        with self._db.cursor() as cursor:
            cursor.executemany(
                "INSERT INTO student_consents "
                "(student_subject, position, version, decision, actor_role, recorded_at, "
                "binding_id) "
                "VALUES (%s, %s, %s, %s, %s, %s, %s)",
                [
                    (
                        record.subject,
                        index,
                        entry.version,
                        entry.decision,
                        entry.role,
                        entry.recorded_at,
                        UUID(entry.binding_id) if entry.binding_id is not None else None,
                    )
                    for index, entry in enumerate(record.consent[start:], start)
                ],
            )

    def delete(self, subject: str) -> None:
        self._db.execute("DELETE FROM student_identities WHERE student_subject = %s", (subject,))

    def expire(self, inactive_since: datetime, now: datetime) -> tuple[RemovedStudent, ...]:
        self._db.execute("SELECT set_config('duvi.purge_now', %s, true)", (now.isoformat(),))
        expired = self._db.execute(
            "DELETE FROM student_identities WHERE updated_at <= %s "
            "RETURNING student_subject, enrollment_id",
            (inactive_since,),
        ).fetchall()
        self._db.execute("DELETE FROM student_guardian_invites WHERE expires_at <= %s", (now,))
        return tuple(RemovedStudent(subject, str(enrollment)) for subject, enrollment in expired)
