from collections.abc import Sequence

import pytest

from duvi_api.application.wiki import WikiCandidates, WikiRankings, rank_wiki
from duvi_api.application.wiki_eval import WikiRecallCase, WikiRecallMetrics, evaluate_wiki
from duvi_api.domain.models import KnowledgeNodeId
from duvi_api.domain.wiki import Embedding, WikiCard

_FULLWIDTH_QUERY = "\uff26\uff2f\uff2f\u3000数学"


def _card(slug: str) -> WikiCard:
    return WikiCard(slug, 1, KnowledgeNodeId("math.sample"), (), (0.2, 0.8), slug, (), "example")


class _Embedder:
    model_id = "fake"

    def embed(self, texts: Sequence[str]) -> Sequence[Embedding]:
        assert list(texts) == [_FULLWIDTH_QUERY]
        return [(1.0,)]


class _Reader:
    def __init__(self, candidates: WikiCandidates) -> None:
        self._candidates = candidates

    def candidates(
        self, query: str, embedding: Embedding, model: str, limit: int
    ) -> WikiCandidates:
        assert (query, embedding, model, limit) == ("foo 数学", (1.0,), "fake", 9)
        return self._candidates


def test_hybrid_fuses_shared_hit_then_breaks_ties_by_slug() -> None:
    a, b, c = (_card(slug) for slug in ("a", "b", "c"))
    reader = _Reader(WikiCandidates((b, c), (a, c)))
    rankings = rank_wiki(f"  {_FULLWIDTH_QUERY}  ", reader, _Embedder(), limit=3)
    assert rankings == WikiRankings((b, c), (a, c), (c, a, b))


def test_blank_query_short_circuits_and_limit_is_bounded() -> None:
    reader = _Reader(WikiCandidates((), ()))
    assert rank_wiki("　 ", reader, _Embedder()) == WikiRankings((), (), ())
    with pytest.raises(ValueError, match="between 1 and 50"):
        rank_wiki("数学", reader, _Embedder(), limit=51)


def test_recall_is_macro_averaged_and_mrr_ignores_misses() -> None:
    a, b, c = (_card(slug) for slug in ("a", "b", "c"))
    cases = [
        WikiRecallCase("partial", frozenset({"b", "c"})),
        WikiRecallCase("miss", frozenset({"b"})),
    ]

    def lookup(query: str) -> WikiRankings:
        return WikiRankings(
            (a, b) if query == "partial" else (),
            (b, c) if query == "partial" else (b,),
            (),
        )

    report = evaluate_wiki(cases, lookup)
    assert report.keyword == WikiRecallMetrics(0, 0.25, 0.25, 0.25)
    assert report.vector == WikiRecallMetrics(0.75, 1, 1, 1)
    assert report.hybrid == WikiRecallMetrics(0, 0, 0, 0)
