from collections import defaultdict
from collections.abc import Sequence
from dataclasses import dataclass
from typing import Protocol

from duvi_api.domain.wiki import Embedding, WikiCard, normalize_keyword


class WikiEmbedder(Protocol):
    @property
    def model_id(self) -> str: ...

    def embed(self, texts: Sequence[str]) -> Sequence[Embedding]: ...


class WikiIndexWriter(Protocol):
    def save(
        self, cards: Sequence[WikiCard], embeddings: Sequence[Embedding], model: str
    ) -> None: ...


@dataclass(frozen=True)
class WikiCandidates:
    keyword: tuple[WikiCard, ...]
    vector: tuple[WikiCard, ...]


class WikiCandidateReader(Protocol):
    def candidates(
        self, query: str, embedding: Embedding, model: str, limit: int
    ) -> WikiCandidates: ...


@dataclass(frozen=True)
class WikiRankings:
    keyword: tuple[WikiCard, ...]
    vector: tuple[WikiCard, ...]
    hybrid: tuple[WikiCard, ...]


def ingest_wiki(cards: Sequence[WikiCard], writer: WikiIndexWriter, embedder: WikiEmbedder) -> None:
    if not cards:
        return
    embeddings = embedder.embed([card.embedding_text() for card in cards])
    writer.save(cards, embeddings, embedder.model_id)


def rank_wiki(
    query: str, reader: WikiCandidateReader, embedder: WikiEmbedder, *, limit: int = 5
) -> WikiRankings:
    if not 1 <= limit <= 50:
        raise ValueError("Wiki limit must be between 1 and 50")
    keyword = normalize_keyword(query)
    if not keyword:
        return WikiRankings((), (), ())
    (embedding,) = embedder.embed([query.strip()])
    candidates = reader.candidates(keyword, embedding, embedder.model_id, limit * 3)
    return WikiRankings(
        candidates.keyword[:limit],
        candidates.vector[:limit],
        _fuse(candidates)[:limit],
    )


def _fuse(candidates: WikiCandidates) -> tuple[WikiCard, ...]:
    scores: defaultdict[str, float] = defaultdict(float)
    cards: dict[str, WikiCard] = {}
    for ranking in (candidates.keyword, candidates.vector):
        for position, card in enumerate(ranking, start=1):
            scores[card.slug] += 1 / (60 + position)
            cards[card.slug] = card
    slugs = sorted(cards, key=lambda slug: (-scores[slug], slug))
    return tuple(cards[slug] for slug in slugs)
