#!/usr/bin/env bash
# Runs tests of the repository on src/ of 36265844 in a copy, native, SQLite and the isolated PostgreSQL, for the sentences this step changed:
# TR-101 (a scope is refused when closed, when a dispatch or a savepoint has it, while a read runs), OV-002 (a state machine may report the
# columns its spec declares and no others).
# usage (repository root): AXIOM_PG_URL=<isolated container> probe.sh <scratch dir>
set -uo pipefail
T=$1/clone; rm -rf "$T"; mkdir -p "$T"; git archive 36265844 | tar -x -C "$T"; cd "$T" || exit 2
run() { echo "## $1 :: $2"; moon test --target native "$1" --filter "$2" 2>&1 | grep -E '^Total tests|failed|error' ; }
run src/runtime/business_transaction_running_read_test.mbt 'running read: no dispatch and no savepoint begins beside it*'
run src/runtime/business_transaction_running_dispatch_test.mbt 'running dispatch: its scope is refused*'
run src/runtime/business_transaction_savepoint_scope_test.mbt 'savepoint scope: every method is refused'
run src/runtime/business_transaction_savepoint_scope_test.mbt 'savepoint scope: closed once its savepoint has ended'
run src/runtime/computation_declared_target_pinning_test.mbt 'computation declared target: a state machine that reports*'
