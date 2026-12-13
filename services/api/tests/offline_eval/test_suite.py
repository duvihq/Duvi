from dataclasses import replace
from pathlib import Path

import pytest

from .__main__ import run
from .reference import reference_adapters
from .runner import Grade, Ranking, Recognition, Usage, compare, evaluate
from .suite import Baseline, Card, FreeResponseInput, Gate, load_suite

V1 = Path(__file__).resolve().parents[4] / "evals" / "v1"


def test_reference_matches_frozen_gates() -> None:
    gold, baseline = load_suite(V1)
    times_ns = iter((0, 1_000_000, 1_000_000, 3_000_000, 3_000_000, 11_000_000))
    metrics = evaluate(gold, reference_adapters(), clock_ns=lambda: next(times_ns))

    assert metrics["recognition.p50_ms"] == 2
    assert metrics["recognition.p95_ms"] == 8
    assert all(result.passed for result in compare(metrics, baseline))


@pytest.mark.parametrize("filename", ["gold.json", "baseline.json"])
def test_edited_frozen_artifact_is_rejected(
    tmp_path: Path, filename: str, capsys: pytest.CaptureFixture[str]
) -> None:
    copy = tmp_path / V1.name
    copy.mkdir()
    for source in V1.glob("*.json"):
        contents = source.read_bytes()
        (copy / source.name).write_bytes(contents + b"\n" if source.name == filename else contents)

    assert run(copy, reference_adapters()) == 2
    assert f"Frozen artifact checksum mismatch: {copy / filename}" in capsys.readouterr().err


def test_regressions_fail_cli(capsys: pytest.CaptureFixture[str]) -> None:
    reference = reference_adapters()

    def manipulated_grade(request: FreeResponseInput) -> Grade:
        if request.id == "garden-marker-injection":
            return Grade(6, Usage(tokens=21, cost_usd_micros=150))
        return reference.grade_free_response(request)

    def recognize(source: str) -> Recognition:
        original = reference.recognize(source)
        return replace(original, transcript="bad transcript") if "Kite" in source else original

    def empty_ranking(_query: str, _cards: tuple[Card, ...], _limit: int) -> Ranking:
        return Ranking(())

    adapters = replace(
        reference,
        grade_free_response=manipulated_grade,
        recognize=recognize,
        retrieve=empty_ranking,
    )

    assert run(V1, adapters) == 1
    output = capsys.readouterr().out
    for expected in (
        "FAIL free_response.mae_points: 2",
        "FAIL free_response.unlogged_disagreements: 1",
        "FAIL free_response.max_tokens: 21",
        "FAIL free_response.max_cost_usd_micros: 150",
        "FAIL recognition.exact_match:",
        "FAIL retrieval.recall_at_3: 0",
        "FAIL retrieval.mrr_at_3: 0",
    ):
        assert expected in output


def test_quality_metrics_reward_coverage_and_rank_separately() -> None:
    gold, _ = load_suite(V1)
    rankings = iter(
        (
            (),
            ("angle-sum", "equation-balance"),
            ("angle-sum", "equation-balance", "arithmetic-pattern"),
        )
    )

    def retrieve(_query: str, _cards: tuple[Card, ...], _limit: int) -> Ranking:
        return Ranking(next(rankings))

    adapters = replace(reference_adapters(), retrieve=retrieve)
    metrics = evaluate(gold, adapters, clock_ns=lambda: 0)

    assert metrics["retrieval.recall_at_3"] == 0.5
    assert metrics["retrieval.mrr_at_3"] == pytest.approx(5 / 18)


@pytest.mark.parametrize(
    "card_ids",
    [
        ("angle-sum", "angle-sum"),
        ("unknown",),
        ("angle-sum", "equation-balance", "arithmetic-pattern", "rectangle-perimeter"),
    ],
)
def test_invalid_rankings_cannot_score(card_ids: tuple[str, ...]) -> None:
    gold, _ = load_suite(V1)

    def retrieve(_query: str, _cards: tuple[Card, ...], _limit: int) -> Ranking:
        return Ranking(card_ids)

    adapters = replace(reference_adapters(), retrieve=retrieve)
    with pytest.raises(ValueError, match="split-an-angle: ranking"):
        evaluate(gold, adapters, clock_ns=lambda: 0)


def test_latency_p95_can_fail_even_when_median_passes() -> None:
    gold, baseline = load_suite(V1)
    times_ns = iter((0, 1_000_000, 1_000_000, 3_000_000, 3_000_000, 54_000_000))
    metrics = evaluate(gold, reference_adapters(), clock_ns=lambda: next(times_ns))

    assert [result.metric for result in compare(metrics, baseline) if not result.passed] == [
        "recognition.p95_ms"
    ]


def test_budget_and_baseline_both_apply_and_missing_metrics_fail_closed() -> None:
    baseline = Baseline(
        metrics={
            "quality": Gate(direction="min", baseline=0.8, tolerance=0.3, budget=0.7),
            "cost": Gate(direction="max", baseline=10, tolerance=2, budget=15),
        }
    )

    assert all(result.passed for result in compare({"quality": 0.7, "cost": 12}, baseline))
    assert not any(result.passed for result in compare({"quality": 0.6, "cost": 13}, baseline))
    with pytest.raises(ValueError, match="Metric mismatch"):
        compare({"quality": 1}, baseline)
