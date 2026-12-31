"""Time the authenticated curriculum review queue with only local phase-one packs."""

import argparse
import json
import math
import platform
import resource
import secrets
import sqlite3
from contextlib import nullcontext
from datetime import UTC, datetime
from hashlib import sha256
from pathlib import Path
from statistics import median
from tempfile import TemporaryDirectory
from time import perf_counter_ns
from unittest.mock import patch

from fastapi.testclient import TestClient
from httpx import Client

from duvi_api.application.content_import import ContentImporter
from duvi_api.domain.content_review import Actor, Decision, Edition, Role
from duvi_api.infrastructure.content_store import ContentStore
from duvi_api.interfaces.http.content_app import create_console_app
from duvi_api.interfaces.http.content_package import Package

ROOT = Path(__file__).resolve().parents[3]
NOW = datetime(2026, 1, 1, tzinfo=UTC)


def elapsed(start: int) -> float:
    return (perf_counter_ns() - start) / 1_000_000


def summary(ms: list[float]) -> dict[str, float]:
    return {
        "samples": len(ms),
        "p50_ms": round(median(ms), 3),
        "p95_ms": round(sorted(ms)[math.ceil(0.95 * len(ms)) - 1], 3),
        "ops_s": round(1000 * len(ms) / sum(ms), 2),
    }


def seed(store: ContentStore, count: int) -> dict[str, object]:
    paths = sorted((ROOT / "knowledge/packs/phase1").glob("phase1-*.json"))
    packs = [Package.model_validate_json(path.read_bytes()) for path in paths]
    operator = Actor("operator", Role.OPERATOR)
    reviewer = Actor("reviewer", Role.CURRICULUM)
    importer = ContentImporter(store)
    writes: list[float] = []
    decisions: list[float] = []
    for i in range(count):
        version, slot = divmod(i, len(packs))
        pack = packs[slot].model_copy(update={"version": version + 1})
        edition = Edition(pack.package, pack.version)
        payload, entries = pack.model_dump_json(), pack.entries()
        start = perf_counter_ns()
        importer.import_package(operator, edition, payload, entries)
        writes.append(elapsed(start))
        steps = (
            Decision.SUBMIT,
            Decision.APPROVE,
            Decision.PUBLISH,
            Decision.DEPRECATE,
        )
        for decision in steps[: i % 5]:
            start = perf_counter_ns()
            store.decide(edition, decision, reviewer, "", NOW)
            decisions.append(elapsed(start))
    return {"register": summary(writes), "decision": summary(decisions)}


def inspect_read(store: ContentStore) -> dict[str, object]:
    statements: list[str] = []
    with (
        store.connection() as db,
        patch.object(store, "connection", return_value=nullcontext(db)),
    ):
        db.set_trace_callback(statements.append)
        store.list_reviews()
    reads = [s for s in statements if s.lstrip().upper().startswith("SELECT")]
    with store.connection() as db:
        plan = [r[3] for r in db.execute("EXPLAIN QUERY PLAN " + reads[0])]
        functions = [r[5] for r in db.execute("EXPLAIN " + reads[0]) if r[1] == "Function"]
        volume = db.execute("SELECT sum(length(CAST(payload AS BLOB))) FROM editions").fetchone()
    return {
        "selects": len(reads),
        "plan": plan,
        "functions": functions,
        "payload_bytes": volume[0],
    }


def console(path: Path, identity: Path) -> Client:
    return TestClient(create_console_app(path, identity))


def timed_request(client: Client, token: str, expected: bytes) -> float:
    start = perf_counter_ns()
    response = client.get("/content/packages", headers={"Authorization": "Bearer " + token})
    duration = elapsed(start)
    assert response.status_code == 200 and response.content == expected
    return duration


def run(folder: Path, count: int, repeats: int) -> dict[str, object]:
    path = folder / "content.sqlite"
    store = ContentStore(path)
    writes = seed(store, count)
    token = secrets.token_urlsafe(32)
    identity = folder / "credentials.json"
    identity.write_text(
        json.dumps(
            [
                {
                    "actor_id": "reviewer",
                    "role": "curriculum",
                    "token_sha256": sha256(token.encode()).hexdigest(),
                }
            ]
        )
    )
    with console(path, identity) as client:
        assert client.get("/content/packages").status_code == 401
        first = client.get("/content/packages", headers={"Authorization": "Bearer " + token})
        assert first.status_code == 200 and len(first.json()) == count
        warm = [timed_request(client, token, first.content) for _ in range(repeats)]
    cold: list[float] = []
    raw: list[float] = []
    rows = store.list_reviews()
    for _ in range(repeats):
        with console(path, identity) as client:
            cold.append(timed_request(client, token, first.content))
        start = perf_counter_ns()
        result = store.list_reviews()
        raw.append(elapsed(start))
        assert len(result) == count and result == rows
    size = path.stat().st_size
    upgrades: list[float] = []
    for _ in range(repeats):
        with store.connection() as db:
            db.execute("DROP INDEX IF EXISTS editions_review_queue")
        start = perf_counter_ns()
        reopened = ContentStore(path)
        upgrades.append(elapsed(start))
        assert reopened.list_reviews() == rows
    return {
        "editions": count,
        "repeats": repeats,
        "python": platform.python_version(),
        "sqlite": sqlite3.sqlite_version,
        "sha256": sha256(first.content).hexdigest(),
        "database_bytes": size,
        "peak_rss_kib_linux": resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,
        "warm_http": summary(warm),
        "first_http": summary(cold),
        "store": summary(raw),
        "open_unindexed": summary(upgrades),
        **writes,
        **inspect_read(store),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("editions", type=int, choices=(12, 600))
    parser.add_argument("--repeats", type=int, default=40)
    args = parser.parse_args()
    if args.repeats < 1:
        parser.error("--repeats must be positive")
    with TemporaryDirectory() as temp:
        print(json.dumps(run(Path(temp), args.editions, args.repeats), indent=2))
