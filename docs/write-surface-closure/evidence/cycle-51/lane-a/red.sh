#!/usr/bin/env bash
# Cycle 51 lane A worker: red-first proof of card 4 (M-04 step (6a)): the key of a computation target.
# The five new test files of commit RED (tests only) run with scripts/escape-proof.sh, native and js, against
#   - 648c0d3, the commit before the fix, from a worktree of RED;
#   - 7b1c270, where card 4 was found. The other test files of the packages do not compile there (step (5b) changed
#     signatures), so a worktree of 7b1c270 gets the five files alone and escape-proof.sh runs inside it.
# Nothing is taken from the working tree, so later changes to test files do not change the result. The nearest existing
# tests run against 648c0d3 as well: they do not see the defect.
# Output: red/<ref>-<name>.<target>.txt, red/summary.txt.
# usage (lane worktree root): TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-51/lane-a/red.sh
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
E=docs/write-surface-closure/evidence/cycle-51/lane-a
OUT="$PWD/$E/red"; RED=${RED:-2dee63d}; PRE=648c0d3; FOUND=7b1c270
FILES="src/async_computations/async_target_key_identity_wbtest.mbt src/async_task_table_target_key_test.mbt src/core/binding_target_key_test.mbt src/migration/async_task_table_target_key_migration_wbtest.mbt src/runtime/computation_target_key_test.mbt"
mkdir -p "$OUT"
REDWT="${TMPDIR:?}/red-wt"; FOUNDWT="$TMPDIR/found-wt"
git worktree add -q --detach "$REDWT" "$RED"; git worktree add -q --detach "$FOUNDWT" "$FOUND"
trap 'git worktree remove --force "$REDWT"; git worktree remove --force "$FOUNDWT"' EXIT
for f in $FILES; do cp "$REDWT/$f" "$FOUNDWT/$f"; done
run() { # <dir> <ref> <name> <pkg> <filter>
  for t in native js; do
    o="$OUT/$2-$3.$t.txt"
    (cd "$1" && bash scripts/escape-proof.sh --target "$t" "$4" "$2" "$5") >"$o" 2>&1; c=$?
    sed -i '' -E "s#/private/tmp/[^ :]*/wt/##g; /^Warning/d; /^ *[0-9]* *│/d; /─|╭|╰/d" "$o"
    echo "$2 $3 $t: exit $c : $(grep -h 'Total tests' "$o" | tail -n 1) $(grep -h '^ESCAPE-PROOF' "$o")"
  done
}
{ echo "files changed by $RED that are not tests: $(git diff --name-only "$RED^" "$RED" | grep -vcE '_(wb)?test\.mbt$')"
  for ref in $PRE $FOUND; do
    d=$REDWT; [ $ref = $FOUND ] && d=$FOUNDWT
    run "$d" $ref 1-every-target src/async_computations 'async target key:*'
    run "$d" $ref 2-end-to-end src 'async task table target key:*'
    run "$d" $ref 3-migration src/migration 'async task table target key:*'
    run "$d" $ref 4-reported-target src/runtime 'computation target key:*'
    run "$d" $ref 5-key src/core 'binding target key:*'
    run "$d" $ref 6-controls src 'async task table target key control:*'
    run "$d" $ref 7-migration-control src/migration 'async task table target key control:*'
  done
  run "$REDWT" $PRE 8-nearest-target-identity src 'async task table target identity*'
  run "$REDWT" $PRE 9-nearest-owner-pinning src/runtime 'computation owner pinning*'; } | tee "$OUT/summary.txt"
