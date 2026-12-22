#!/usr/bin/env bash
# Cycle 46 lane A worker: red-first proof of M-04 step (5a), third submission.
# Runs the working tree's tests of this step against the pre-fix commit 04e0447
# with scripts/escape-proof.sh, native and js, one run per group, and stores
# each run's output under red/. Usage (from the lane worktree root):
#   TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-46/lane-a/red.sh
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
OUT=docs/write-surface-closure/evidence/cycle-46/lane-a/red
PRE=04e0447
run() { # <name> <pkg> <filter>
  for target in native js; do
    bash scripts/escape-proof.sh --target "$target" "$2" "$PRE" "$3" >"$OUT/$1.$target.txt" 2>&1
    echo "$1 $target: exit $? : $(tail -n 1 "$OUT/$1.$target.txt")"
  done
}
run 1-name-key src 'async task table name key*'
run 2-between-migration src/migration 'async task table between*'
run 3-pin src 'async task table pin*'
run 4-late-registration src 'async task table late registration*'
run 5-declared-late-registration-control src 'async task table declared late registration*'
# Single tests, for a readable failure output.
run 1a-long-name src 'async task table name key: a task table name longer than 63 bytes*'
run 1b-character-boundary src 'async task table name key: a task table name truncated at a character boundary*'
run 1c-two-computations-one-task-table src 'async task table name key: two asynchronous computations declared with one task table*'
run 2a-between-previous-manifest src/migration 'async task table between: migrating to a schema that gives the previous manifest*'
run 2b-between-long-name src/migration 'async task table between: migrating to a task table name longer than 63 bytes*'
run 2c-between-two-computations src/migration 'async task table between: migrating to two asynchronous computations with one task table*'
run 2d-between-install-baseline src/migration 'async task table between: installing or baselining*'
