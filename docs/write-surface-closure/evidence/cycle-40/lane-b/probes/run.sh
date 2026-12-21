#!/usr/bin/env bash
# Runs probes.mbt.txt on the src/ of <rev>: copies the tree to <scratch-dir>, puts the probes at
# src/wsc_c40b_probes_test.mbt and runs the root package's tests filtered to that file (SQLite, --target native).
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-40/lane-b/probes/run.sh <rev> <scratch-dir>
# Output: probes-output-native.txt next to this script.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
REV=$(git rev-parse --short "$1")
P=docs/write-surface-closure/evidence/cycle-40/lane-b/probes
mkdir -p "$2"; SC=$(cd "$2" && pwd)
rm -rf "$SC/tree"; mkdir -p "$SC/tree"
git archive "$REV" | tar -x -C "$SC/tree"
cp "$P/probes.mbt.txt" "$SC/tree/src/wsc_c40b_probes_test.mbt"
# Backtest of E1, E3, E4: the cycle-17 probes, ported mechanically (E2 dropped: lines 127-284 are the E2 test, a
# lifecycle consequence; facts are seeded through the test writer, which replaced Controller::create_fact and
# Controller::create_relation).
OLD=docs/write-surface-closure/evidence/cycle-17/review-c16/probes.mbt
sed -e '127,284d' \
    -e 's/ctrl\.create_fact(/ctrl.test_writer(@test_support.TestCap::mint()).create_fact(/g' \
    -e 's/ctrl\.create_relation(/ctrl.test_writer(@test_support.TestCap::mint()).create_relation(/g' \
    "$OLD" > "$SC/tree/src/wsc_c40b_backtest_test.mbt"
OUT=$P/probes-output-native.txt
{
  echo "# src/ of $REV (git diff --quiet 8fa5caf $REV -- src: $(git diff --quiet 8fa5caf "$REV" -- src && echo exit=0 || echo exit=1))"
  echo "\$ moon test --target native src/wsc_c40b_probes_test.mbt"
  (cd "$SC/tree" && moon test --target native src/wsc_c40b_probes_test.mbt 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│') || echo "exit=$?"
  echo
  echo "# backtest: $OLD with E2 removed and the two seeding calls replaced (sed in this script)"
  echo "\$ moon test --target native src/wsc_c40b_backtest_test.mbt"
  (cd "$SC/tree" && moon test --target native src/wsc_c40b_backtest_test.mbt 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│') || echo "exit=$?"
} > "$OUT"
cat "$OUT"
