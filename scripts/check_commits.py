"""Validate Conventional Commits for a git revision range or a single subject."""

import argparse
import re
import subprocess
import sys

CONVENTIONAL_RE = re.compile(
    r"^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)"
    r"(\([a-z0-9][a-z0-9._/-]*\))?"
    r"!?:\s([a-z0-9][^\n]*)$"
)
MAX_SUBJECT_LEN = 72


def validate_subject(subject: str) -> str | None:
    if subject.startswith(("Merge ", "Revert ")):
        return None
    if len(subject) > MAX_SUBJECT_LEN:
        return f"subject exceeds {MAX_SUBJECT_LEN} chars ({len(subject)}): {subject!r}"
    if subject.endswith("."):
        return f"subject must not end with a period: {subject!r}"
    if not CONVENTIONAL_RE.match(subject):
        return (
            "subject must match '<type>(<scope>): <lowercase imperative summary>' "
            f"(got {subject!r})"
        )
    return None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="base", help="Base commit SHA or ref")
    parser.add_argument("--to", dest="head", default="HEAD", help="Head commit SHA or ref")
    parser.add_argument("--title", help="Optional pull request title to validate")
    args = parser.parse_args()

    errors: list[str] = []
    if args.title is not None:
        err = validate_subject(args.title.strip())
        if err:
            errors.append(f"PR title: {err}")

    if args.base:
        rev_range = f"{args.base}..{args.head}"
        output = subprocess.check_output(
            ["git", "log", "--format=%H %s", rev_range],
            text=True,
        )
        for line in output.splitlines():
            if not line.strip():
                continue
            sha, subject = line.split(" ", 1)
            err = validate_subject(subject)
            if err:
                errors.append(f"commit {sha[:8]}: {err}")

    if errors:
        for error in errors:
            print(f"ERROR: {error}", file=sys.stderr)
        return 1

    print("Conventional Commits check passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
