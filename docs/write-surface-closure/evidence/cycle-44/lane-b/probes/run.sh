#!/usr/bin/env bash
# Runs, on the src/ of <rev> (a copy of the tree in <scratch-dir>, --target native):
#  1. probes.mbt.txt (this directory) as src/wsc_c44b_probes_test.mbt, SQLite and PostgreSQL (127.0.0.1:55439);
#     output: probes-output-native.txt next to this script;
#  2. the cycle-40 lane-B probes, unchanged (evidence/cycle-40/lane-b/probes/probes.mbt.txt, which holds N3), as
#     src/wsc_c40b_probes_test.mbt, SQLite; output: c40-rerun-output-native.txt next to this script. The cycle-40
#     backtest part of that run is not repeated;
#  3. the cycle-41 lane-B probes, unchanged (evidence/cycle-41/lane-b/probes/probes.mbt.txt, which holds N6, the
#     schedule_timer -> on_schedule_timer probe), SQLite; output: c41-rerun-output-native.txt next to this script;
#  4. the cycle-42 lane-B probes, unchanged (evidence/cycle-42/lane-b/probes/probes.mbt.txt, F, N8, N9), SQLite and
#     PostgreSQL; output: c42-rerun-output-native.txt next to this script.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-44/lane-b/probes/run.sh <rev> <scratch-dir>
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
REV=$(git rev-parse --short "$1")
P=docs/write-surface-closure/evidence/cycle-44/lane-b/probes
C40=docs/write-surface-closure/evidence/cycle-40/lane-b/probes
mkdir -p "$2"; SC=$(cd "$2" && pwd)
rm -rf "$SC/tree"; mkdir -p "$SC/tree"
git archive "$REV" | tar -x -C "$SC/tree"
cp "$P/probes.mbt.txt" "$SC/tree/src/wsc_c44b_probes_test.mbt"
cp "$C40/probes.mbt.txt" "$SC/tree/src/wsc_c40b_probes_test.mbt"
FILT='^Warning|^ *[0-9]* *│|─|╭|╰|^ +│'
{
  echo "# src/ of $REV (git diff --quiet d7035e6 $REV -- src: $(git diff --quiet d7035e6 "$REV" -- src && echo exit=0 || echo exit=1))"
  echo "\$ moon test --target native src/wsc_c44b_probes_test.mbt"
  (cd "$SC/tree" && moon test --target native src/wsc_c44b_probes_test.mbt 2>&1 | grep -vE "$FILT") || echo "exit=$?"
} > "$P/probes-output-native.txt"
{
  echo "# src/ of $REV (git diff --quiet d7035e6 $REV -- src: $(git diff --quiet d7035e6 "$REV" -- src && echo exit=0 || echo exit=1))"
  echo "# probe source: $C40/probes.mbt.txt, unchanged (cmp: $(cmp -s "$C40/probes.mbt.txt" "$SC/tree/src/wsc_c40b_probes_test.mbt" && echo same || echo differs))"
  echo "\$ moon test --target native src/wsc_c40b_probes_test.mbt"
  (cd "$SC/tree" && moon test --target native src/wsc_c40b_probes_test.mbt 2>&1 | grep -vE "$FILT") || echo "exit=$?"
} > "$P/c40-rerun-output-native.txt"
C41=docs/write-surface-closure/evidence/cycle-41/lane-b/probes
cp "$C41/probes.mbt.txt" "$SC/tree/src/wsc_c41b_probes_test.mbt"
{
  echo "# src/ of $REV (git diff --quiet d7035e6 $REV -- src: $(git diff --quiet d7035e6 "$REV" -- src && echo exit=0 || echo exit=1))"
  echo "# probe source: $C41/probes.mbt.txt, unchanged (cmp: $(cmp -s "$C41/probes.mbt.txt" "$SC/tree/src/wsc_c41b_probes_test.mbt" && echo same || echo differs)); N6 is the TR-036 probe"
  echo "\$ moon test --target native src/wsc_c41b_probes_test.mbt"
  (cd "$SC/tree" && moon test --target native src/wsc_c41b_probes_test.mbt 2>&1 | grep -vE "$FILT") || echo "exit=$?"
} > "$P/c41-rerun-output-native.txt"
C42=docs/write-surface-closure/evidence/cycle-42/lane-b/probes
cp "$C42/probes.mbt.txt" "$SC/tree/src/wsc_c42b_probes_test.mbt"
{
  echo "# src/ of $REV (git diff --quiet d7035e6 $REV -- src: $(git diff --quiet d7035e6 "$REV" -- src && echo exit=0 || echo exit=1))"
  echo "# probe source: $C42/probes.mbt.txt, unchanged (cmp: $(cmp -s "$C42/probes.mbt.txt" "$SC/tree/src/wsc_c42b_probes_test.mbt" && echo same || echo differs)); F is the event-channel probe"
  echo "\$ moon test --target native src/wsc_c42b_probes_test.mbt"
  (cd "$SC/tree" && moon test --target native src/wsc_c42b_probes_test.mbt 2>&1 | grep -vE "$FILT") || echo "exit=$?"
} > "$P/c42-rerun-output-native.txt"
cat "$P/probes-output-native.txt" "$P/c40-rerun-output-native.txt" "$P/c41-rerun-output-native.txt" "$P/c42-rerun-output-native.txt"
