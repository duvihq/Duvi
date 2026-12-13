from math import isfinite

import psycopg

from duvi_api.domain.content_review import Edition
from duvi_api.domain.models import KnowledgeNode, KnowledgeNodeId
from duvi_api.domain.persistence import ConceptCard, Embedding
from duvi_api.infrastructure.postgres_content import require_draft


def _vector(embedding: Embedding) -> str:
    values = embedding.values
    if (
        not embedding.model.strip()
        or not 1 <= len(values) <= 16_000
        or not all(isfinite(value) for value in values)
        or not any(values)
    ):
        raise ValueError("Expected a named embedding model and a finite, nonzero vector.")
    return "[" + ",".join(str(value) for value in values) + "]"


_PUBLISHED_CARDS = (
    "SELECT c.node_id, c.package, c.version, c.body FROM concept_cards c "
    "JOIN content_versions e USING (package, version) WHERE e.status = 'published' "
)


class PostgresKnowledgeRepository:
    def __init__(self, database_url: str) -> None:
        self._database_url = database_url

    def add_node(self, node: KnowledgeNode) -> None:
        with psycopg.connect(self._database_url) as db:
            db.execute("INSERT INTO knowledge_nodes VALUES (%s, %s)", (node.id, node.title))
            with db.cursor() as cursor:
                cursor.executemany(
                    "INSERT INTO knowledge_prerequisites VALUES (%s, %s)",
                    [(node.id, prerequisite) for prerequisite in node.prerequisite_ids],
                )

    def get_node(self, node_id: KnowledgeNodeId) -> KnowledgeNode | None:
        with psycopg.connect(self._database_url) as db:
            row = db.execute(
                "SELECT k.title, ARRAY(SELECT p.prerequisite_id FROM knowledge_prerequisites p "
                "WHERE p.node_id = k.id ORDER BY p.prerequisite_id) "
                "FROM knowledge_nodes k WHERE k.id = %s",
                (node_id,),
            ).fetchone()
            return KnowledgeNode(node_id, row[0], tuple(row[1])) if row else None

    def add_card(self, card: ConceptCard, embedding: Embedding | None = None) -> None:
        value = _vector(embedding) if embedding else None
        with psycopg.connect(self._database_url) as db:
            require_draft(db, card.edition)
            db.execute(
                "INSERT INTO concept_cards VALUES (%s, %s, %s, %s, %s, %s::vector)",
                (
                    card.node_id,
                    card.edition.package,
                    card.edition.version,
                    card.body,
                    embedding.model if embedding else None,
                    value,
                ),
            )

    def similar_cards(self, embedding: Embedding, *, limit: int) -> list[ConceptCard]:
        with psycopg.connect(self._database_url) as db:
            rows = db.execute(
                _PUBLISHED_CARDS + "AND embedding_model = %s AND vector_dims(embedding) = %s "
                "ORDER BY CASE WHEN vector_dims(embedding) = %s THEN embedding <=> %s::vector END, "
                "c.node_id, c.package, c.version DESC LIMIT %s",
                (
                    embedding.model,
                    len(embedding.values),
                    len(embedding.values),
                    _vector(embedding),
                    limit,
                ),
            ).fetchall()
        return [
            ConceptCard(KnowledgeNodeId(node), Edition(pkg, ver), body)
            for node, pkg, ver, body in rows
        ]

    def matching_cards(self, query: str, *, limit: int) -> list[ConceptCard]:
        with psycopg.connect(self._database_url) as db:
            rows = db.execute(
                _PUBLISHED_CARDS + "AND %s <%% body ORDER BY word_similarity(%s, body) DESC, "
                "c.node_id, c.package, c.version DESC LIMIT %s",
                (query, query, limit),
            ).fetchall()
        return [
            ConceptCard(KnowledgeNodeId(node), Edition(pkg, ver), body)
            for node, pkg, ver, body in rows
        ]
