import sqlite3
from contextlib import nullcontext
from pathlib import Path
from unittest.mock import patch

import pytest
from fastapi.testclient import TestClient
from httpx import Client

from duvi_api.domain.content_review import Edition
from duvi_api.infrastructure.content_store import ContentStore
from duvi_api.interfaces.http.content_app import create_console_app
from duvi_api.interfaces.http.content_sample import SAMPLE


def test_existing_queue_reopens_in_order_and_tracks_decisions(
    tmp_path: Path, content_credentials: tuple[Path, dict[str, str]]
) -> None:
    database = tmp_path / "content.sqlite"
    credentials, tokens = content_credentials
    headers = {"Authorization": f"Bearer {tokens['curriculum']}"}
    queue = "/content/packages"

    def console() -> Client:
        return TestClient(create_console_app(database, credentials))

    with console() as client:
        sample = SAMPLE.model_dump(mode="json")
        drafts: list[dict[str, object]] = []
        for name, version in [("sequences", 2), ("algebra", 1), ("sequences", 10)]:
            title = f"{SAMPLE.title} {version}"
            body = {**sample, "package": name, "version": version, "title": title}
            created = client.post(queue, headers=headers, json=body)
            assert created.status_code == 200
            drafts.append({**created.json(), "title": title})

    with ContentStore(database).connection() as db:
        db.execute("DROP INDEX IF EXISTS editions_review_queue")

    with console() as client:
        assert client.get(queue).status_code == 401
        student = {"Authorization": f"Bearer {tokens['student']}"}
        assert client.get(queue, headers=student).status_code == 403
        expected = [drafts[1], drafts[2], drafts[0]]
        assert client.get(queue, headers=headers).json() == expected
        decisions = f"{queue}/sequences/10/decisions"
        for decision in ["submit", "reject", "submit", "approve", "publish", "deprecate"]:
            response = client.post(
                decisions, headers=headers, json={"decision": decision, "reason": "Review"}
            )
            assert response.status_code == 200
            expected[1] = {**response.json(), "title": drafts[2]["title"]}
            assert client.get(queue, headers=headers).json() == expected
    with console() as client:
        assert client.get(queue, headers=headers).json() == expected


def test_queue_reads_precomputed_titles_without_sorting(tmp_path: Path) -> None:
    database = tmp_path / "content.sqlite"
    store = ContentStore(database)
    store.register(Edition(SAMPLE.package, 1), "digest", SAMPLE.model_dump_json(), ())
    with store.connection() as db:
        db.execute("DROP INDEX IF EXISTS editions_review_queue")
        statements: list[str] = []
        db.set_trace_callback(statements.append)
        with patch.object(store, "connection", return_value=nullcontext(db)):
            original = store.list_reviews()
        (query,) = statements
        assert any(row[1] == "Function" for row in db.execute("EXPLAIN " + query))

    reopened = ContentStore(database)
    assert reopened.list_reviews() == original
    with reopened.connection() as db:
        operations = {row[1] for row in db.execute("EXPLAIN " + query)}
        assert operations.isdisjoint({"Function", "SorterOpen"})


def test_damaged_legacy_payload_does_not_block_unrelated_detail(tmp_path: Path) -> None:
    database = tmp_path / "content.sqlite"
    store = ContentStore(database)
    edition = Edition(SAMPLE.package, 1)
    store.register(edition, "digest", SAMPLE.model_dump_json(), ())
    original = store.detail(edition)
    with store.connection() as db:
        db.execute("DROP INDEX IF EXISTS editions_review_queue")
        db.execute(
            "INSERT INTO editions(package, version, digest, payload) "
            "VALUES ('damaged', 1, 'hash', '{')"
        )
    reopened = ContentStore(database)
    assert reopened.detail(edition) == original
    with pytest.raises(sqlite3.DatabaseError):
        reopened.list_reviews()
