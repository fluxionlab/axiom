#!/usr/bin/env bash
# Cycle 48 lane A worker: red-first proof of M-04 step (5a), fourth submission.
# Runs the working tree's tests of this step against the pre-fix commit da4a842
# with scripts/escape-proof.sh, native and js, one run per group and one run
# per test, and stores each run's output under red/. Usage (lane worktree root):
#   TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-48/lane-a/red.sh
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
OUT=docs/write-surface-closure/evidence/cycle-48/lane-a/red
PRE=da4a842
mkdir -p "$OUT"
run() { # <name> <pkg> <filter>
  for target in native js; do
    bash scripts/escape-proof.sh --target "$target" "$2" "$PRE" "$3" >"$OUT/$1.$target.txt" 2>&1
    echo "$1 $target: exit $? : $(tail -n 2 "$OUT/$1.$target.txt" | tr '\n' ' ')"
  done
}
P='async task table target identity'
# Groups (the control of each file is among them and passes).
run 1-engine src "$P*"
run 2-migration src/migration "$P*"
# Card 3: the forms of the definition.
run 1a-another-order src "$P: a definition listing the declared properties in another order*"
run 1b-listed-twice src "$P: a definition listing a declared property twice*"
run 1c-both-orders src "$P: definitions in both orders*"
run 1d-freshness-key src "$P: the ByComputationGlobal freshness key*"
run 1e-freshness-key-explicit-name src "$P: with an explicit task table name*"
run 2a-migration-keeps-tasks src/migration "$P: a migration adding the computation on Acct_note.name*"
# One name in the engine, the migration's tables and the manifest.
run 1f-declaration-not-in-lexical-order src "$P: a binding whose properties are not in lexical order*"
run 2b-one-name-in-three-places src/migration "$P: a binding whose properties are not in lexical order*"
run 2e-one-name-columns-of-different-length src/migration "$P: a binding whose properties differ in length*"
# Two declarations that name one task table once the columns are normalized.
run 1g-two-declarations-one-table src "$P: two declarations whose default task tables are one table*"
run 2c-install-baseline-migrate src/migration "$P: installing, baselining or migrating*"
run 2d-migrate-to-second-declaration src/migration "$P: migrating to a declaration whose default task table*"
# Controls: green before the fix.
run 1z-control src "$P control*"
run 2z-control src/migration "$P control*"
