#!/usr/bin/env bash
# Remove clean secondary worktrees and local (and optionally remote) branches
# that are already merged into main or whose remote PR branch is gone.
set -euo pipefail

include_remote=false
quiet=false

for arg in "$@"; do
  case "$arg" in
    --remote) include_remote=true ;;
    --quiet) quiet=true ;;
    *)
      echo "usage: scripts/cleanup-merged.sh [--remote] [--quiet]" >&2
      exit 2
      ;;
  esac
done

log() {
  if [ "$quiet" = false ]; then
    echo "$1"
  fi
}

repo_root="$(git rev-parse --show-toplevel)"
primary_root="$(git worktree list --porcelain | awk '/^worktree /{print substr($0, 10); exit}')"
current_branch="$(git symbolic-ref --quiet --short HEAD 2>/dev/null || true)"

# Refresh remote tracking refs when origin is reachable; tolerate offline runs.
if git remote get-url origin >/dev/null 2>&1; then
  git fetch --prune origin >/dev/null 2>&1 || true
fi

base_ref="main"
if git show-ref --verify --quiet refs/remotes/origin/main; then
  base_ref="origin/main"
fi

is_merged_or_gone() {
  local branch="$1"
  if [ "$branch" = "main" ]; then
    return 1
  fi
  if git merge-base --is-ancestor "refs/heads/$branch" "$base_ref" 2>/dev/null; then
    return 0
  fi
  local track
  track="$(git for-each-ref --format='%(upstream:track)' "refs/heads/$branch")"
  if [ "$track" = "[gone]" ]; then
    return 0
  fi
  return 1
}

# 1. Remove clean secondary worktrees pointing at merged or gone branches.
wt_path=""
wt_branch=""
process_worktree() {
  if [ -z "$wt_path" ] || [ -z "$wt_branch" ]; then
    return 0
  fi
  if [ "$wt_path" = "$primary_root" ] || [ "$wt_path" = "$repo_root" ]; then
    return 0
  fi
  if ! is_merged_or_gone "$wt_branch"; then
    return 0
  fi
  if [ -n "$(git -C "$wt_path" status --porcelain 2>/dev/null || true)" ]; then
    log "Skipping dirty worktree: $wt_path ($wt_branch)"
    return 0
  fi
  git worktree remove "$wt_path"
  log "Removed merged worktree: $wt_path ($wt_branch)"
}

while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in
    worktree\ *)
      process_worktree
      wt_path="${line#worktree }"
      wt_branch=""
      ;;
    branch\ refs/heads/*)
      wt_branch="${line#branch refs/heads/}"
      ;;
    "")
      process_worktree
      wt_path=""
      wt_branch=""
      ;;
  esac
done < <(git worktree list --porcelain)
process_worktree

git worktree prune

# 2. Delete merged or gone local branches (never main or the active branch).
while IFS= read -r branch; do
  [ -z "$branch" ] && continue
  if [ "$branch" = "main" ] || [ "$branch" = "$current_branch" ]; then
    continue
  fi
  if git merge-base --is-ancestor "refs/heads/$branch" "$base_ref" 2>/dev/null; then
    git branch -d "$branch" >/dev/null
    log "Deleted merged local branch: $branch"
  elif [ "$(git for-each-ref --format='%(upstream:track)' "refs/heads/$branch")" = "[gone]" ]; then
    git branch -D "$branch" >/dev/null
    log "Deleted gone local branch: $branch"
  fi
done < <(git for-each-ref --format='%(refname:short)' refs/heads)

# 3. Optionally delete remote branches already merged into origin/main.
if [ "$include_remote" = true ] && git show-ref --verify --quiet refs/remotes/origin/main; then
  while IFS= read -r remote_ref; do
    [ -z "$remote_ref" ] && continue
    remote_branch="${remote_ref#origin/}"
    if [ "$remote_branch" = "main" ] || [ "$remote_branch" = "HEAD" ]; then
      continue
    fi
    if git merge-base --is-ancestor "refs/remotes/$remote_ref" origin/main 2>/dev/null; then
      git push origin --delete "$remote_branch" >/dev/null 2>&1 || true
      log "Deleted merged remote branch: origin/$remote_branch"
    fi
  done < <(git for-each-ref --format='%(refname:short)' refs/remotes/origin)
fi
