#!/usr/bin/env bash
# Agent PostToolUse hook: when a bash tool call merges a PR or pulls main,
# prune merged local/remote branches and clean worktrees automatically.
set -euo pipefail

payload="$(cat)"
if ! grep -Eq 'gh pr merge|git (merge|pull)' <<<"$payload"; then
  exit 0
fi

repo_root="$(git rev-parse --show-toplevel 2>/dev/null || true)"
if [ -n "$repo_root" ] && [ -x "$repo_root/scripts/cleanup-merged.sh" ]; then
  "$repo_root/scripts/cleanup-merged.sh" --remote --quiet || true
fi
