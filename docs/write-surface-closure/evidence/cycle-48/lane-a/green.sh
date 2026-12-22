#!/usr/bin/env bash
# Cycle 48 lane A worker: green proof of M-04 step (5a), fourth submission.
# Runs the working tree's tests against the step commit given as the first
# argument with scripts/escape-proof.sh, native and js, and stores each run's
# output under green/. Usage (lane worktree root):
#   TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-48/lane-a/green.sh <step commit>
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
OUT=docs/write-surface-closure/evidence/cycle-48/lane-a/green
STEP=${1:?step commit}
mkdir -p "$OUT"
run() { # <name> <pkg> <filter>
  for target in native js; do
    bash scripts/escape-proof.sh --target "$target" "$2" "$STEP" "$3" >"$OUT/$1.$target.txt" 2>&1
    echo "$1 $target: exit $? : $(tail -n 2 "$OUT/$1.$target.txt" | tr '\n' ' ')"
  done
}
P='async task table target identity'
# The tests of this submission.
run 1-engine src "$P*"
run 2-migration src/migration "$P*"
# Every test of step (5a) (the 23 blocks of the third submission and the
# late-registration blocks among them) and the asynchronous package.
run 3-all-async-task-table-root src 'async task table*'
run 4-all-async-task-table-migration src/migration 'async task table*'
run 5-async-package src/async_computations '*'
