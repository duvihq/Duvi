from collections.abc import Sequence
from importlib.resources import files
from math import isfinite
from typing import LiteralString, NamedTuple, cast

import psycopg
from psycopg import IsolationLevel
from psycopg.rows import class_row

from duvi_api.application.wiki import WikiCandidates
from duvi_api.domain.models import KnowledgeNodeId
from duvi_api.domain.wiki import Embedding, WikiCard, normalize_keyword

_CARD_COLUMNS = (
    "c.slug, c.version, c.knowledge_node_id, c.prerequisites, c.difficulty_band, "
    "c.title, c.aliases, c.body"
)

_KEYWORD_SEARCH = f"""
    SELECT {_CARD_COLUMNS}
    FROM duvi_wiki_current_cards AS c
    WHERE c.title_search %%> %(query)s OR c.title_search LIKE %(literal)s
       OR c.aliases_search %%> %(query)s OR c.aliases_search LIKE %(literal)s
       OR c.body_search %%> %(query)s OR c.body_search LIKE %(literal)s
    ORDER BY GREATEST(
        1.0 * word_similarity(%(query)s, c.title_search)
            + CASE WHEN c.title_search LIKE %(literal)s THEN 1.0 ELSE 0.0 END,
        0.9 * word_similarity(%(query)s, c.aliases_search)
            + CASE WHEN c.aliases_search LIKE %(literal)s THEN 0.9 ELSE 0.0 END,
        0.6 * word_similarity(%(query)s, c.body_search)
            + CASE WHEN c.body_search LIKE %(literal)s THEN 0.6 ELSE 0.0 END
    ) DESC, c.slug
    LIMIT %(limit)s
"""

_VECTOR_SEARCH = f"""
    SELECT {_CARD_COLUMNS}
    FROM duvi_wiki_current_cards AS c
    JOIN duvi_wiki_embeddings AS e USING (slug, version)
    WHERE e.model = %(model)s
    ORDER BY e.embedding <=> %(embedding)s::vector, c.slug
    LIMIT %(limit)s
"""


class _CardRow(NamedTuple):
    slug: str
    version: int
    knowledge_node_id: str
    prerequisites: list[str]
    difficulty_band: list[float]
    title: str
    aliases: list[str]
    body: str

    def to_card(self) -> WikiCard:
        lower, upper = self.difficulty_band
        return WikiCard(
            slug=self.slug,
            version=self.version,
            knowledge_node_id=KnowledgeNodeId(self.knowledge_node_id),
            prerequisites=tuple(map(KnowledgeNodeId, self.prerequisites)),
            difficulty_band=(lower, upper),
            title=self.title,
            aliases=tuple(self.aliases),
            body=self.body,
        )


class PostgresWikiStore:
    def __init__(self, dsn: str) -> None:
        self._dsn = dsn

    def migrate(self) -> None:
        migrations = files("duvi_api.infrastructure").joinpath("wiki_migrations")
        with psycopg.connect(self._dsn) as conn, conn.cursor() as cursor:
            cursor.execute("SELECT pg_advisory_xact_lock(hashtext('duvi_wiki_migrations'))")
            cursor.execute("""
                CREATE TABLE IF NOT EXISTS duvi_wiki_schema_migrations (
                    name text PRIMARY KEY
                )
            """)
            cursor.execute("SELECT name FROM duvi_wiki_schema_migrations")
            applied = {row[0] for row in cursor.fetchall()}
            for migration in sorted(migrations.iterdir(), key=lambda file: file.name):
                if migration.name.endswith(".sql") and migration.name not in applied:
                    cursor.execute(cast(LiteralString, migration.read_text(encoding="utf-8")))
                    cursor.execute(
                        "INSERT INTO duvi_wiki_schema_migrations (name) VALUES (%s)",
                        (migration.name,),
                    )

    def save(self, cards: Sequence[WikiCard], embeddings: Sequence[Embedding], model: str) -> None:
        vectors = [_vector_literal(embedding) for embedding in embeddings]
        with (
            psycopg.connect(self._dsn) as conn,
            conn.cursor(row_factory=class_row(_CardRow)) as cursor,
        ):
            for card, vector in zip(cards, vectors, strict=True):
                cursor.execute(
                    """
                    INSERT INTO duvi_wiki_card_versions (
                        slug, version, knowledge_node_id, prerequisites, difficulty_band,
                        title, aliases, body, title_search, aliases_search, body_search
                    ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
                    ON CONFLICT (slug, version) DO NOTHING
                    """,
                    (
                        card.slug,
                        card.version,
                        card.knowledge_node_id,
                        list(card.prerequisites),
                        list(card.difficulty_band),
                        card.title,
                        list(card.aliases),
                        card.body,
                        normalize_keyword(card.title),
                        "\n".join(map(normalize_keyword, card.aliases)),
                        normalize_keyword(card.body),
                    ),
                )
                if cursor.rowcount == 0:
                    cursor.execute(
                        f"SELECT {_CARD_COLUMNS} FROM duvi_wiki_card_versions AS c "
                        "WHERE c.slug = %s AND c.version = %s",
                        (card.slug, card.version),
                    )
                    existing = cursor.fetchone()
                    if existing is None or existing.to_card() != card:
                        raise ValueError(
                            f"Wiki card {card.slug} version {card.version} cannot be changed"
                        )
                cursor.execute(
                    """
                    INSERT INTO duvi_wiki_embeddings (slug, version, model, embedding)
                    VALUES (%s, %s, %s, %s::vector)
                    ON CONFLICT (slug, version, model) DO NOTHING
                    """,
                    (card.slug, card.version, model, vector),
                )

    def candidates(
        self, query: str, embedding: Embedding, model: str, limit: int
    ) -> WikiCandidates:
        with (
            psycopg.connect(self._dsn) as conn,
            conn.cursor(row_factory=class_row(_CardRow)) as cursor,
        ):
            conn.isolation_level = IsolationLevel.REPEATABLE_READ
            cursor.execute("SET LOCAL pg_trgm.word_similarity_threshold = 0.3")
            cursor.execute(
                _KEYWORD_SEARCH,
                {"query": query, "literal": _substring_pattern(query), "limit": limit},
            )
            keyword = tuple(row.to_card() for row in cursor.fetchall())
            cursor.execute(
                _VECTOR_SEARCH,
                {"model": model, "embedding": _vector_literal(embedding), "limit": limit},
            )
            return WikiCandidates(keyword, tuple(row.to_card() for row in cursor.fetchall()))


def _substring_pattern(query: str) -> str:
    return "%" + query.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"


def _vector_literal(embedding: Embedding) -> str:
    if len(embedding) != 1024 or not all(isfinite(value) for value in embedding):
        raise ValueError("Wiki embeddings must contain 1024 finite values")
    if not any(embedding):
        raise ValueError("Wiki embeddings must not be zero vectors")
    return "[" + ",".join(map(str, embedding)) + "]"
