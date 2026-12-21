#!/usr/bin/env bash
# Runs probes.mbt.txt on the src/ of <rev>: copies the tree to <scratch-dir>, puts the probes at
# src/wsc_c42b_probes_test.mbt and runs the root package's tests filtered to that file (SQLite and PostgreSQL, --target native).
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-42/lane-b/probes/run.sh <rev> <scratch-dir>
# Output: probes-output-native.txt next to this script.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
REV=$(git rev-parse --short "$1")
P=docs/write-surface-closure/evidence/cycle-42/lane-b/probes
mkdir -p "$2"; SC=$(cd "$2" && pwd)
rm -rf "$SC/tree"; mkdir -p "$SC/tree"
git archive "$REV" | tar -x -C "$SC/tree"
cp "$P/probes.mbt.txt" "$SC/tree/src/wsc_c42b_probes_test.mbt"
OUT=$P/probes-output-native.txt
{
  echo "# src/ of $REV (git diff --quiet 2ffeee0 $REV -- src: $(git diff --quiet 2ffeee0 "$REV" -- src && echo exit=0 || echo exit=1))"
  echo "\$ moon test --target native src/wsc_c42b_probes_test.mbt"
  (cd "$SC/tree" && moon test --target native src/wsc_c42b_probes_test.mbt 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│') || echo "exit=$?"
} > "$OUT"
cat "$OUT"
