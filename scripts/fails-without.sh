#!/usr/bin/env bash
# Usage: scripts/fails-without.sh <pytest target> <source file>...
# Proves a regression test fails against the base revision before the fix
# (AGENTS.md: every bug fix ships with a regression test that fails without it).
# Temporarily restores each listed source file to BASE (default: merge-base with
# origin/main), runs pytest, and always restores working-tree files on exit.
set -euo pipefail

test_target="${1:?usage: scripts/fails-without.sh <pytest target> <source file>...}"
shift
[ "$#" -gt 0 ] || {
  echo "error: provide at least one source file to revert temporarily" >&2
  exit 2
}

root="$(git rev-parse --show-toplevel)"
cd "$root"

base="${BASE:-$(git merge-base HEAD origin/main 2>/dev/null || git rev-parse HEAD~1)}"
saved="$(mktemp -d)"

restore() {
  for file in "$@"; do
    if [ -e "$saved/$file" ]; then
      /bin/cp -f "$saved/$file" "$file"
    fi
  done
  /bin/rm -rf "$saved"
}
trap 'restore "$@"' EXIT

for file in "$@"; do
  mkdir -p "$saved/$(dirname "$file")"
  /bin/cp -f "$file" "$saved/$file"
  if git cat-file -e "$base:$file" 2>/dev/null; then
    git show "$base:$file" >"$file"
  else
    /bin/rm -f "$file"
  fi
done

status=0
(
  cd "$root/services/api"
  uv run pytest "$test_target"
) >"$saved/pytest.log" 2>&1 || status=$?

if [ "$status" -eq 0 ]; then
  echo "FAIL: test passed without the fix (regression test is not proving the fix)." >&2
  cat "$saved/pytest.log" >&2
  exit 1
fi

if [ "$status" -ne 1 ]; then
  echo "FAIL: pytest exited with code $status (collection/usage error, not a test failure)." >&2
  cat "$saved/pytest.log" >&2
  exit 1
fi

echo "PASS: test failed against base revision as expected."
