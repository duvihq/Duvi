#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "==> Backend: Ruff format & lint"
(
  cd "$ROOT_DIR/services/api"
  uv run ruff format --check src tests
  uv run ruff check src tests
)

echo "==> Backend: Pyright strict type check"
(
  cd "$ROOT_DIR/services/api"
  uv run pyright
)

echo "==> Backend & Repo Policy: Pytest"
(
  cd "$ROOT_DIR/services/api"
  uv run pytest
)

echo "==> Offline evaluation"
(
  cd "$ROOT_DIR/services/api/tests"
  uv run --locked python -m offline_eval "$ROOT_DIR/evals/v1"
)

if command -v flutter >/dev/null 2>&1; then
  echo "==> Client: Flutter pub get, analyze & test"
  (
    cd "$ROOT_DIR/apps/client"
    flutter pub get
    flutter analyze --fatal-infos --fatal-warnings
    flutter test
  )
else
  echo "==> Client: skipped locally (flutter SDK not found on PATH; CI enforces Flutter checks)"
fi

echo "==> Verification passed"
