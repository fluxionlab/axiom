#!/usr/bin/env bash
# Cycle 46 lane A worker: green proof of M-04 step (5a), third submission.
# Runs the working tree's tests of this step against the step commit given as
# the first argument with scripts/escape-proof.sh, native and js, one run per
# group, and stores each run's output under green/. Usage (lane worktree root):
#   TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-46/lane-a/green.sh <step commit>
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
OUT=docs/write-surface-closure/evidence/cycle-46/lane-a/green
STEP=${1:?step commit}
run() { # <name> <pkg> <filter>
  for target in native js; do
    bash scripts/escape-proof.sh --target "$target" "$2" "$STEP" "$3" >"$OUT/$1.$target.txt" 2>&1
    echo "$1 $target: exit $? : $(tail -n 2 "$OUT/$1.$target.txt" | tr '\n' ' ')"
  done
}
run 1-name-key src 'async task table name key*'
run 2-between-migration src/migration 'async task table*'
run 3-pin src 'async task table pin*'
run 4-late-registration src 'async task table late registration*'
run 5-declared-late-registration-control src 'async task table declared late registration*'
run 6-async-package src/async_computations '*'
