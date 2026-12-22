#!/usr/bin/env bash
# Cycle 50 lane A worker: red-first proof of M-04 step (5b).
# The red tests were committed alone (RED) on top of the pre-fix commit (PRE),
# before the signatures changed, because the step commit's other test files no
# longer compile against PRE. This script checks that the two red test files of
# the working tree are byte for byte those of RED, checks RED out in a
# temporary worktree and runs scripts/escape-proof.sh there against PRE,
# native and js. Usage (lane worktree root):
#   TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-50/lane-a/red.sh
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
OUT="$PWD/docs/write-surface-closure/evidence/cycle-50/lane-a/red"
PRE=b3fda4d
RED=${RED:-d90a8c0}
mkdir -p "$OUT"
for f in src/computation_write_events_test.mbt src/migration/computation_write_events_migration_wbtest.mbt; do
  git show "$RED:$f" | cmp - "$f" && echo "same as $RED: $f"
done
echo "non-test files changed by $RED: $(git diff --name-only "$PRE" "$RED" | grep -vcE '_(wb)?test\.mbt$')"
WT="${TMPDIR:?}/red-wt"
git worktree add -q --detach "$WT" "$RED"
trap 'git worktree remove --force "$WT"' EXIT
run() { # <name> <pkg> <filter>
  for target in native js; do
    (cd "$WT" && bash scripts/escape-proof.sh --target "$target" "$2" "$PRE" "$3") >"$OUT/$1.$target.txt" 2>&1
    echo "$1 $target: exit $? : $(grep -h 'Total tests' "$OUT/$1.$target.txt" | tail -n 1) $(grep -h '^ESCAPE-PROOF' "$OUT/$1.$target.txt")"
  done
}
run 1-propagation src 'computation write events:*'
run 2-migration src/migration 'computation write events migration:*'
# Written after the step commit. The first two: variants W11 and W20 (mutations.py) were not caught, no test covered a
# handle built by the application, nor the order of a write through the context and the returned one. The third: W14 undid
# all 19 places at once and told nothing about a single one; no test looked at what the next callback of the same
# computation reads. They use only
# signatures PRE has, so they run against PRE in the same checkout.
cp "$(git rev-parse --show-toplevel)"/src/computation_{input_event_handle,write_order,callback_event_copy}_test.mbt "$WT/src/"
run 3-handle-input src 'computation input event:*'
run 4-write-order src 'computation write order:*'
run 5-callback-copy src 'computation callback event:*'
