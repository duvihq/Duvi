from collections.abc import Callable, Sequence
from dataclasses import dataclass
from statistics import mean, median
from time import perf_counter

from duvi_api.application.wiki import WikiRankings
from duvi_api.domain.wiki import WikiCard


@dataclass(frozen=True)
class WikiRecallCase:
    query: str
    relevant: frozenset[str]


@dataclass(frozen=True)
class WikiRecallMetrics:
    recall_at_1: float
    recall_at_3: float
    recall_at_5: float
    mrr_at_5: float


@dataclass(frozen=True)
class WikiRecallReport:
    cases: int
    keyword: WikiRecallMetrics
    vector: WikiRecallMetrics
    hybrid: WikiRecallMetrics
    median_query_ms: float


def _score(ranking: tuple[WikiCard, ...], relevant: frozenset[str]) -> WikiRecallMetrics:
    slugs = [card.slug for card in ranking[:5]]
    denominator = len(relevant)
    return WikiRecallMetrics(
        len(relevant.intersection(slugs[:1])) / denominator,
        len(relevant.intersection(slugs[:3])) / denominator,
        len(relevant.intersection(slugs)) / denominator,
        next((1 / rank for rank, slug in enumerate(slugs, 1) if slug in relevant), 0.0),
    )


def _average(scores: list[WikiRecallMetrics]) -> WikiRecallMetrics:
    return WikiRecallMetrics(
        mean(score.recall_at_1 for score in scores),
        mean(score.recall_at_3 for score in scores),
        mean(score.recall_at_5 for score in scores),
        mean(score.mrr_at_5 for score in scores),
    )


def evaluate_wiki(
    cases: Sequence[WikiRecallCase], lookup: Callable[[str], WikiRankings]
) -> WikiRecallReport:
    if not cases or any(not case.relevant for case in cases):
        raise ValueError("Wiki evaluation needs at least one case and one relevant slug per case")
    keyword: list[WikiRecallMetrics] = []
    vector: list[WikiRecallMetrics] = []
    hybrid: list[WikiRecallMetrics] = []
    elapsed: list[float] = []
    for case in cases:
        start = perf_counter()
        rankings = lookup(case.query)
        elapsed.append((perf_counter() - start) * 1000)
        keyword.append(_score(rankings.keyword, case.relevant))
        vector.append(_score(rankings.vector, case.relevant))
        hybrid.append(_score(rankings.hybrid, case.relevant))
    return WikiRecallReport(
        len(cases), _average(keyword), _average(vector), _average(hybrid), median(elapsed)
    )
