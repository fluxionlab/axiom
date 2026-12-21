#!/usr/bin/env bash
# M-04 step (2a0): run the B (7) trace-up command (trace.py) on one tree. One-off evidence tool, not a gate.
# usage (from the repository root): bash trace.sh <src-rev> <out-dir> [<docs-rev>|WORKTREE] [control]
#   control: before the tree is committed, append control.mbt.txt (this directory) to src/storage/er_storage.mbt --
#   a public function that mints and forwards its caller's entity and values to the gated `ERStorage::create`, the same
#   through a private helper, and a function with a capability parameter (where the climb must stop) -- and check that
#   the copy compiles (moon check, native). The command must report the first two and not the third.
# Set TMPDIR to a scratch directory first.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export PYTHONDONTWRITEBYTECODE=1
LANE=$(git rev-parse --show-toplevel)
mkdir -p "$2"; OUT=$(cd "$2" && pwd)
DOCS_REV=${3:-HEAD}
W=$(mktemp -d "${TMPDIR:-/tmp}/b7.XXXXXX")
trap 'rm -rf "$W"' EXIT
git -C "$LANE" archive "$1" | tar -x -C "$W"
rm -rf "$W/docs/write-surface-closure"
if [ "$DOCS_REV" = WORKTREE ]; then
  mkdir -p "$W/docs" && cp -R "$LANE/docs/write-surface-closure" "$W/docs/"
else
  git -C "$LANE" archive "$DOCS_REV" docs/write-surface-closure | tar -x -C "$W"
fi
B=docs/write-surface-closure/evidence/cycle-38/lane-b/b7
cd "$W"
if [ "${4:-}" = control ]; then
  cat "$B/control.mbt.txt" >> src/storage/er_storage.mbt
  moon check --target native > "$OUT/control-moon-check.txt" 2>&1 && echo "moon check exit=0" >> "$OUT/control-moon-check.txt" \
    || { echo "moon check failed" >> "$OUT/control-moon-check.txt"; exit 1; }
fi
git init -q . && git add -A && git -c user.name=b7 -c user.email=b7@localhost commit -qm "b7 $1"
echo "# src $(git -C "$LANE" rev-parse --short "$1"), docs $DOCS_REV${4:+, $4}" > "$OUT/run.txt"
ARCH_DERIVE=docs/write-surface-closure/evidence/cycle-6/derive python3 -B "$B/trace.py" "$OUT" >> "$OUT/run.txt"
