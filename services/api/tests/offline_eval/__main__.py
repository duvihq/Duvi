import argparse
import sys
from pathlib import Path

from .reference import reference_adapters
from .runner import Adapters, compare, evaluate
from .suite import load_suite


def run(directory: Path, adapters: Adapters) -> int:
    try:
        gold, baseline = load_suite(directory)
        results = compare(evaluate(gold, adapters), baseline)
    except (OSError, ValueError) as error:
        print(f"Offline evaluation error: {error}", file=sys.stderr)
        return 2

    print(f"Offline evaluation: {directory.name}")
    for result in results:
        status = "PASS" if result.passed else "FAIL"
        delta = result.value - result.baseline
        print(
            f"{status} {result.metric}: {result.value:.6g} "
            f"(baseline {result.baseline:.6g}, delta {delta:+.6g}, "
            f"{result.direction} {result.limit:.6g})"
        )
    return 0 if all(result.passed for result in results) else 1


def main() -> int:
    parser = argparse.ArgumentParser(description="Evaluate Duvi against a frozen offline suite")
    parser.add_argument("suite", type=Path, help="Path to a versioned directory under evals/")
    return run(parser.parse_args().suite, reference_adapters())


if __name__ == "__main__":
    raise SystemExit(main())
