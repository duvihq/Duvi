from datetime import UTC, datetime, timedelta
from typing import Annotated, Literal

from pydantic import Field

from duvi_api.domain.content_review import Actor, Missing
from duvi_api.infrastructure.content_store import ContentStore
from duvi_api.interfaces.http.content_package import Line
from duvi_api.interfaces.http.content_policies import StrictBody


class OversightReport(StrictBody):
    kind: Literal["disagreement", "override"]
    trace: Annotated[str, Field(min_length=1, max_length=96)]
    detail: Line


def _deadline(occurred_at: datetime) -> datetime:
    due = occurred_at + timedelta(days=1)
    while due.weekday() >= 5:
        due += timedelta(days=1)
    return due


def record(
    store: ContentStore, actor: Actor, report: OversightReport, now: datetime
) -> dict[str, int | str]:
    with store.connection() as db:
        cursor = db.execute(
            "INSERT INTO oversight(kind, actor, trace, detail, occurred_at) VALUES(?, ?, ?, ?, ?)",
            (report.kind, actor.id, report.trace, report.detail, now.isoformat()),
        )
        assert cursor.lastrowid is not None
        return {
            "id": cursor.lastrowid,
            "status": "acknowledged",
            "triage_due": _deadline(now).isoformat(),
        }


def triage(store: ContentStore, report_id: int, now: datetime) -> dict[str, str]:
    with store.connection() as db:
        row = db.execute(
            "UPDATE oversight SET triaged_at = COALESCE(triaged_at, ?) WHERE id = ? RETURNING "
            "triaged_at",
            (now.isoformat(), report_id),
        ).fetchone()
        if row is None:
            raise Missing("Report not found.")
        return {"triaged_at": row["triaged_at"]}


def weekly(store: ContentStore, now: datetime) -> dict[str, object]:
    monday = (now - timedelta(days=now.weekday())).date().isoformat()
    start = datetime.fromisoformat(monday).replace(tzinfo=UTC)
    with store.connection() as db:
        reports: list[dict[str, object]] = []
        for kind in ("disagreement", "override"):
            query = (
                "SELECT * FROM oversight WHERE kind = ? AND occurred_at >= ? "
                "ORDER BY occurred_at DESC, id DESC"
            )
            if kind == "disagreement":
                query += " LIMIT 20"
            for row in db.execute(
                "SELECT * FROM oversight WHERE kind = ? AND triaged_at IS NULL "
                "UNION SELECT * FROM (" + query + ") "
                "ORDER BY occurred_at DESC, id DESC",
                (kind, kind, start.isoformat()),
            ):
                due = _deadline(datetime.fromisoformat(row["occurred_at"]))
                handled = row["triaged_at"]
                reports.append(
                    {
                        **dict(row),
                        "triage_due": due.isoformat(),
                        "sla": ("late" if datetime.fromisoformat(handled) > due else "met")
                        if handled
                        else ("overdue" if now > due else "pending"),
                    }
                )
        rejections = [
            dict(row)
            for row in db.execute(
                "SELECT * FROM review_events WHERE decision = 'reject' AND occurred_at >= ? "
                "ORDER BY occurred_at DESC, rowid DESC LIMIT 20",
                (start.isoformat(),),
            )
        ]
        return {"week_start": monday, "reports": reports, "rejections": rejections}
