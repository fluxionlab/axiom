#!/usr/bin/env bash
# Runs five tests of the repository that show what the changed sentences say, on src/ of 62b9c9bf in a copy, native.
# usage (repository root): AXIOM_PG_URL=<isolated container> probe.sh <scratch dir>
set -uo pipefail
T=$1/clone; rm -rf "$T"; mkdir -p "$T"; git archive 62b9c9bf | tar -x -C "$T"; cd "$T" || exit 2
run() { echo "## $1 :: $2"; moon test --target native "$1" --filter "$2" 2>&1 | grep -E '^Total tests|failed|error' ; }
run src/async_computations/external_process_test.mbt 'Multi-process host isolation, standalone*'
run src/computation_context_kept_test.mbt 'kept computation context: closed after every callback that is given one'
run src/runtime/computation_declared_target_pinning_test.mbt 'computation declared target: a state machine that reports other columns*'
run src/given_values_changed_later_test.mbt 'a sequence changed after it was compared with the declared one*'
run src/computations/sequence_reserve_transaction_test.mbt 'sequence reservation: what is retried*'
