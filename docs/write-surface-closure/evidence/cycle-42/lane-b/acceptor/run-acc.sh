#!/usr/bin/env bash
# Runs probes-acc.mbt.txt on the src/ of <rev>: copies the tree to <scratch-dir>, puts the probes at
# src/wsc_c42b_acc_probes_test.mbt and runs that file's tests (--target native; SQLite and PostgreSQL).
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-42/lane-b/acceptor/run-acc.sh <rev> <scratch-dir>
# Output: 02-acc-probes-output.txt next to this script.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
REV=$(git rev-parse --short "$1")
A=docs/write-surface-closure/evidence/cycle-42/lane-b/acceptor
mkdir -p "$2"; SC=$(cd "$2" && pwd)
rm -rf "$SC/tree"; mkdir -p "$SC/tree"
git archive "$REV" | tar -x -C "$SC/tree"
cp "$A/probes-acc.mbt.txt" "$SC/tree/src/wsc_c42b_acc_probes_test.mbt"
OUT=$A/02-acc-probes-output.txt
{
  echo "# src/ of $REV (git diff --quiet 2ffeee0 $REV -- src: $(git diff --quiet 2ffeee0 "$REV" -- src && echo exit=0 || echo exit=1))"
  echo "\$ moon test --target native src/wsc_c42b_acc_probes_test.mbt"
  (cd "$SC/tree" && moon test --target native src/wsc_c42b_acc_probes_test.mbt 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│') || echo "exit=$?"
} > "$OUT"
cat "$OUT"
