#!/usr/bin/env bash
# Tests of the repository that the changed sentences and the unchanged ones about hooks and timers rest on, native, in a copy of 3292a25a: probe.txt.
# usage (repository root): probe.sh <scratch dir>
set -uo pipefail
T=$1/clone-m4; rm -rf "$T"; mkdir -p "$T"; git archive 3292a25a | tar -x -C "$T"; cd "$T" || exit 2
run() { echo "## $1 :: $2"; moon test --target native "$1" --filter "$2" 2>&1 | grep -E '^Total tests|failed|rror' ; }
run src/async_computations/engine_schema_mismatch_test.mbt 'engine schema: engines attached to two controllers*'
run src/async_computations/engine_schema_mismatch_test.mbt 'engine schema: an engine registered on two controllers*'
run src/async_computations/engine_schema_mismatch_test.mbt 'engine schema: an engine that was never attached*'
run src/async_computations/engine_schema_mismatch_test.mbt "engine schema: a computation's timer*"
run src/write_takes_effect_whole_test.mbt 'a timer:*'
run src/computation_timer_test.mbt 'the timer engine takes a request only from the computation it is for'
run src/computation_state_scope_test.mbt 'a computation sets and cancels no timer of another, and none on a host of another'
