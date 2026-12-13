import os
from collections.abc import Iterator, Sequence
from dataclasses import asdict, replace
from hashlib import blake2s
from pathlib import Path
from uuid import uuid4

import psycopg
import pytest
from psycopg import sql
from psycopg.conninfo import make_conninfo

from duvi_api.application.wiki import ingest_wiki, rank_wiki
from duvi_api.application.wiki_eval import evaluate_wiki
from duvi_api.domain.models import KnowledgeNodeId
from duvi_api.domain.wiki import Embedding, WikiCard, normalize_keyword
from duvi_api.infrastructure.wiki_corpus import load_wiki_cards, load_wiki_recall_cases
from duvi_api.infrastructure.wiki_store import PostgresWikiStore

_ROOT = Path(__file__).resolve().parents[4]


class _FakeEmbedder:
    model_id = "test-character-features:v1"

    def embed(self, texts: Sequence[str]) -> Sequence[Embedding]:
        vectors: list[Embedding] = []
        for text in texts:
            normalized = normalize_keyword(text)
            vector = [0.0] * 1024
            for width in (1, 2):
                for i in range(len(normalized) - width + 1):
                    ngram = normalized[i : i + width].encode()
                    index = int.from_bytes(blake2s(ngram, digest_size=2).digest()) % 1024
                    vector[index] += width
            vectors.append(tuple(vector))
        return vectors


@pytest.fixture
def database() -> Iterator[str]:
    if not (dsn := os.environ.get("DUVI_WIKI_TEST_DATABASE_URL")):
        pytest.skip("requires a disposable pgvector database (DUVI_WIKI_TEST_DATABASE_URL)")
    schema = f"wiki_test_{uuid4().hex}"
    with psycopg.connect(dsn, autocommit=True) as conn:
        conn.execute("CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA public")
        conn.execute("CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA public")
        conn.execute(sql.SQL("CREATE SCHEMA {}").format(sql.Identifier(schema)))
        try:
            yield make_conninfo(dsn, options=f"-c search_path={schema},public")
        finally:
            conn.execute(sql.SQL("DROP SCHEMA {} CASCADE").format(sql.Identifier(schema)))


@pytest.fixture
def store(database: str) -> PostgresWikiStore:
    index = PostgresWikiStore(database)
    index.migrate()
    return index


def _card(
    slug: str, *, title: str = "通用标题", aliases: tuple[str, ...] = (), body: str = "数学"
) -> WikiCard:
    return WikiCard(slug, 1, KnowledgeNodeId(f"math.{slug}"), (), (0.1, 0.7), title, aliases, body)


def test_keyword_matches_each_channel_and_tolerates_typos(store: PostgresWikiStore) -> None:
    cards = [
        _card("title", title="角平分线"),
        _card("alias", aliases=("纵截距", "解方程")),
        _card("body", body="直角三角形的两条直角边满足平方和关系"),
    ]
    embedder = _FakeEmbedder()
    ingest_wiki(cards, store, embedder)
    for query, expected in [
        ("角平分直", cards[0]),
        ("纵截距", cards[1]),
        ("平方和", cards[2]),
        ("方程", cards[1]),
    ]:
        assert rank_wiki(query, store, embedder).keyword[0] == expected
    assert not rank_wiki("%_", store, embedder).keyword


def test_reingest_preserves_versions_and_indexes_only_current_version(
    store: PostgresWikiStore, database: str
) -> None:
    old = _card("algebra", title="旧版方程")
    new = replace(old, version=2, title="新版解法")
    embedder = _FakeEmbedder()
    ingest_wiki([old, new], store, embedder)
    store.migrate()
    ingest_wiki([old, new], store, embedder)
    assert rank_wiki(old.title, store, embedder).vector == (new,)
    ranking = rank_wiki(new.title, store, embedder)
    assert ranking.keyword == ranking.hybrid == (new,)

    with pytest.raises(ValueError, match="version 2 cannot be changed"):
        ingest_wiki([_card("extra"), replace(new, body="不能覆盖")], store, embedder)
    with psycopg.connect(database) as conn:
        assert conn.execute(
            "SELECT slug, version FROM duvi_wiki_card_versions ORDER BY version"
        ).fetchall() == [("algebra", 1), ("algebra", 2)]
        assert conn.execute("SELECT count(*) FROM duvi_wiki_embeddings").fetchone() == (2,)
        assert conn.execute("SELECT count(*) FROM duvi_wiki_schema_migrations").fetchone() == (1,)


def test_vector_recall_filters_embedding_models_and_finds_non_keyword_hits(
    store: PostgresWikiStore,
) -> None:
    a, b = _card("a"), _card("b")
    one = (1.0, *([0.0] * 1023))
    two = (0.0, 1.0, *([0.0] * 1022))
    store.save([a, b], [one, two], "one")
    store.save([a, b], [two, one], "two")
    assert store.candidates("未找到", one, "one", 1).vector == (a,)
    assert store.candidates("未找到", one, "two", 1).vector == (b,)
    assert not store.candidates("未找到", one, "absent", 1).vector
    assert not store.candidates("未找到", one, "one", 1).keyword


def test_chinese_golden_recall_with_fake_embeddings(store: PostgresWikiStore) -> None:
    cards = load_wiki_cards(_ROOT / "knowledge/wiki/zh-cn.seed.json")
    cases = load_wiki_recall_cases(_ROOT / "evals/wiki-recall.zh-cn.v1.json")
    assert len(cases) == 21
    slugs = {card.slug for card in cards}
    assert all(case.relevant <= slugs for case in cases)
    embedder = _FakeEmbedder()
    ingest_wiki(cards, store, embedder)
    report = evaluate_wiki(cases, lambda query: rank_wiki(query, store, embedder))
    print(asdict(report))
    assert report.keyword.recall_at_1 >= 0.45
    assert report.vector.recall_at_5 >= 0.80
    assert report.hybrid.recall_at_5 >= 0.85
