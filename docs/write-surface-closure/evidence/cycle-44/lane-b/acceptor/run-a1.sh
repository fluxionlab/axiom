#!/usr/bin/env bash
# Runs probes-a1.mbt.txt (this directory) on the src/ of <rev>: copies the tree to <scratch-dir>, puts the probe at
# src/wsc_c44b_acc_a1_test.mbt and runs it (--target native; SQLite and PostgreSQL 127.0.0.1:55439).
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-44/lane-b/acceptor/run-a1.sh <rev> <scratch-dir>
# Output: 08-a1-declared-output.txt next to this script.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
REV=$(git rev-parse --short "$1")
A=docs/write-surface-closure/evidence/cycle-44/lane-b/acceptor
mkdir -p "$2"; SC=$(cd "$2" && pwd)
rm -rf "$SC/tree"; mkdir -p "$SC/tree"
git archive "$REV" | tar -x -C "$SC/tree"
cp "$A/probes-a1.mbt.txt" "$SC/tree/src/wsc_c44b_acc_a1_test.mbt"
OUT=$A/08-a1-declared-output.txt
{
  echo "# src/ of $REV (git diff --quiet d7035e6 $REV -- src: $(git diff --quiet d7035e6 "$REV" -- src && echo exit=0 || echo exit=1))"
  echo "\$ moon test --target native src/wsc_c44b_acc_a1_test.mbt"
  (cd "$SC/tree" && moon test --target native src/wsc_c44b_acc_a1_test.mbt 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│') || echo "exit=$?"
} > "$OUT"
cat "$OUT"
