#!/usr/bin/env bash
# Runs two tests of the repository on src/ of f921c81e in a copy, native, SQLite and the isolated PostgreSQL: a reservation, by either entry, of a
# sequence the schema does not declare exactly as given gives no number and changes no row of _RealDictionary_; a spec changed after it was
# compared numbers as declared. Each entry is one of the two added rows.
# usage (repository root): AXIOM_PG_URL=<isolated container> probe.sh <scratch dir>
set -uo pipefail
T=$1/clone; rm -rf "$T"; mkdir -p "$T"; git archive f921c81e | tar -x -C "$T"; cd "$T" || exit 2
run() { echo "## $1 :: $2"; moon test --target native "$1" --filter "$2" 2>&1 | grep -E '^Total tests|failed|error' ; }
run src/computation_state_scope_test.mbt 'numbers are reserved by the declaration*'
run src/given_values_changed_later_test.mbt 'a sequence changed after it was compared*'
