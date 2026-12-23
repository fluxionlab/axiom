#!/usr/bin/env bash
# Runs three tests of the repository that show what the changed sentences say, on src/ of 21e7066f in a copy, native.
# usage (repository root): AXIOM_PG_URL=<isolated container> probe.sh <scratch dir>
set -uo pipefail
T=$1/clone; rm -rf "$T"; mkdir -p "$T"; git archive 21e7066f | tar -x -C "$T"; cd "$T" || exit 2
run() { echo "## $1 :: $2"; moon test --target native "$1" --filter "$2" 2>&1 | grep -E '^Total tests|failed|error' ; }
run src/timers_set_in_migration_test.mbt 'a migration tells the hooks of the timers its computations set*'
run src/runtime/computation_declared_target_pinning_test.mbt 'computation declared target: a state machine that reports other columns*'
run src/runtime/write_authorization_wbtest.mbt '*'
