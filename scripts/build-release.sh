#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
case "${OSTYPE:-}" in
  msys* | cygwin*) exec python "$SCRIPT_DIR/build_release.py" "$@" ;;
  *) exec python3 "$SCRIPT_DIR/build_release.py" "$@" ;;
esac
