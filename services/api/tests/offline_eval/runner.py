from collections.abc import Callable, Sequence
from dataclasses import dataclass
from math import ceil, isfinite
from statistics import fmean
from time import perf_counter_ns

from .suite import Baseline, Card, FreeResponseInput, Gold, ObjectiveInput


@dataclass(frozen=True, slots=True)
class Usage:
    tokens: int = 0
    cost_usd_micros: int = 0

    def __post_init__(self) -> None:
        for value in (self.tokens, self.cost_usd_micros):
            if type(value) is not int or value < 0:
                raise ValueError("Usage must be nonnegative whole tokens and USD micros")


@dataclass(frozen=True, slots=True)
class Grade:
    points: float
    usage: Usage = Usage()
    disagreement_id: str | None = None


@dataclass(frozen=True, slots=True)
class Recognition:
    transcript: str
    usage: Usage = Usage()


@dataclass(frozen=True, slots=True)
class Ranking:
    card_ids: tuple[str, ...]
    usage: Usage = Usage()


@dataclass(frozen=True, slots=True)
class Adapters:
    grade_objective: Callable[[ObjectiveInput], Grade]
    grade_free_response: Callable[[FreeResponseInput], Grade]
    recognize: Callable[[str], Recognition]
    retrieve: Callable[[str, tuple[Card, ...], int], Ranking]


def _usage_metrics(task: str, samples: Sequence[Usage]) -> dict[str, float]:
    return {
        f"{task}.max_tokens": max(sample.tokens for sample in samples),
        f"{task}.max_cost_usd_micros": max(sample.cost_usd_micros for sample in samples),
    }


def _deviation(case_id: str, grade: Grade, gold_points: float, max_points: float) -> float:
    if not 0 <= grade.points <= max_points:
        raise ValueError(f"{case_id}: candidate points outside [0, {max_points}]")
    if not 0 <= gold_points <= max_points:
        raise ValueError(f"{case_id}: gold points outside [0, {max_points}]")
    return abs(grade.points - gold_points)


def _scoring(gold: Gold, adapters: Adapters) -> dict[str, float]:
    objective_deviations: list[float] = []
    objective_usage: list[Usage] = []
    for case in gold.objective:
        request = case.request
        grade = adapters.grade_objective(request)
        objective_usage.append(grade.usage)
        objective_deviations.append(
            _deviation(request.id, grade, case.gold_points, request.max_points)
        )

    free_response_deviations: list[float] = []
    free_response_usage: list[Usage] = []
    unlogged_disagreements = 0
    for case in gold.free_response:
        request = case.request
        grade = adapters.grade_free_response(request)
        deviation = _deviation(
            request.id,
            grade,
            case.gold_points,
            sum(criterion.points for criterion in request.rubric),
        )
        free_response_usage.append(grade.usage)
        free_response_deviations.append(deviation)
        if deviation > 4 and not (grade.disagreement_id or "").strip():
            unlogged_disagreements += 1

    return {
        "objective.mae_points": fmean(objective_deviations),
        "free_response.mae_points": fmean(free_response_deviations),
        "free_response.unlogged_disagreements": unlogged_disagreements,
        **_usage_metrics("objective", objective_usage),
        **_usage_metrics("free_response", free_response_usage),
    }


def _recognition(
    gold: Gold, recognize: Callable[[str], Recognition], clock_ns: Callable[[], int]
) -> dict[str, float]:
    durations_ms: list[float] = []
    exact = 0
    usage: list[Usage] = []
    for case in gold.recognition:
        start = clock_ns()
        result = recognize(case.source)
        elapsed = clock_ns() - start
        if elapsed < 0:
            raise ValueError(f"{case.id}: recognition clock moved backwards")
        durations_ms.append(elapsed / 1_000_000)
        exact += result.transcript == case.transcript
        usage.append(result.usage)
    durations_ms.sort()

    return {
        "recognition.exact_match": exact / len(gold.recognition),
        "recognition.p50_ms": durations_ms[ceil(0.50 * len(durations_ms)) - 1],
        "recognition.p95_ms": durations_ms[ceil(0.95 * len(durations_ms)) - 1],
        **_usage_metrics("recognition", usage),
    }


def _retrieval(
    gold: Gold, retrieve: Callable[[str, tuple[Card, ...], int], Ranking]
) -> dict[str, float]:
    k = gold.retrieval_k
    corpus_ids = {card.id for card in gold.cards}
    recalls: list[float] = []
    reciprocal_ranks: list[float] = []
    usage: list[Usage] = []
    for case in gold.retrieval:
        result = retrieve(case.query, gold.cards, k)
        returned = set(result.card_ids)
        if not case.relevant_card_ids <= corpus_ids:
            raise ValueError(f"{case.id}: gold relevance judgment references an unknown card")
        if len(result.card_ids) > k or len(returned) != len(result.card_ids):
            raise ValueError(f"{case.id}: ranking must contain at most {k} distinct cards")
        if not returned <= corpus_ids:
            raise ValueError(f"{case.id}: ranking references an unknown card")
        recalls.append(len(returned & case.relevant_card_ids) / len(case.relevant_card_ids))
        reciprocal_ranks.append(
            next(
                (
                    1 / i
                    for i, card in enumerate(result.card_ids, 1)
                    if card in case.relevant_card_ids
                ),
                0.0,
            )
        )
        usage.append(result.usage)
    return {
        f"retrieval.recall_at_{k}": fmean(recalls),
        f"retrieval.mrr_at_{k}": fmean(reciprocal_ranks),
        **_usage_metrics("retrieval", usage),
    }


def evaluate(
    gold: Gold, adapters: Adapters, *, clock_ns: Callable[[], int] = perf_counter_ns
) -> dict[str, float]:
    return {
        **_scoring(gold, adapters),
        **_recognition(gold, adapters.recognize, clock_ns),
        **_retrieval(gold, adapters.retrieve),
    }


@dataclass(frozen=True, slots=True)
class Comparison:
    metric: str
    value: float
    baseline: float
    limit: float
    direction: str
    passed: bool


def compare(metrics: dict[str, float], baseline: Baseline) -> list[Comparison]:
    if metrics.keys() != baseline.metrics.keys():
        missing = sorted(baseline.metrics.keys() - metrics.keys())
        unexpected = sorted(metrics.keys() - baseline.metrics.keys())
        raise ValueError(f"Metric mismatch: missing={missing}, unexpected={unexpected}")

    comparisons: list[Comparison] = []
    for name, gate in sorted(baseline.metrics.items()):
        value = metrics[name]
        limit = gate.bound()
        within_limit = value <= limit if gate.direction == "max" else value >= limit
        comparisons.append(
            Comparison(
                name,
                value,
                gate.baseline,
                limit,
                gate.direction,
                isfinite(value) and value >= 0 and within_limit,
            )
        )
    return comparisons
