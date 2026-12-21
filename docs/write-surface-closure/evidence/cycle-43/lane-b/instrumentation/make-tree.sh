#!/usr/bin/env bash
# usage: make-tree.sh <repo> <commit> <out-dir> [c1]
# Exports <commit> of <repo> to <out-dir> (git archive). With the fourth argument `c1`, applies instrumentation/c1.diff
# (candidate C1; written against 6fc6214) and checks that both targets type-check.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
HERE="$(cd "$(dirname "$0")" && pwd)"
rm -rf "$3"; mkdir -p "$3"
git -C "$1" archive "$2" | tar -x -C "$3"
if [ "${4:-}" = "c1" ]; then
  (cd "$3" && git apply "$HERE/c1.diff")
  (cd "$3" && moon check --target native >/dev/null 2>&1 && echo "moon check native: exit=0" || echo "moon check native: FAILED")
  (cd "$3" && moon check --target js >/dev/null 2>&1 && echo "moon check js: exit=0" || echo "moon check js: FAILED")
fi
