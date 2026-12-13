#!/usr/bin/env bash
# Configure this checkout to use the repository-tracked hooks in .githooks/.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
chmod +x "$repo_root/.githooks/"* "$repo_root/scripts/"*.sh
git -C "$repo_root" config core.hooksPath .githooks
echo "Configured core.hooksPath=.githooks"
