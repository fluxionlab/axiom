#!/usr/bin/env bash
# Cycle 51 lane A, second part (M-04 step (6a)): red-first proof of the authorization of computation writes.
# The test file of commit RED (tests only) runs with scripts/escape-proof.sh, native and js, against 9174d67, the
# commit before the fix, from a worktree of RED: nothing is taken from the working tree.
# Output: red/9174d67.<target>.txt, red/summary.txt.
# usage (lane worktree root): TMPDIR=<scratch dir> RED=<commit> bash docs/write-surface-closure/evidence/cycle-51/lane-a2/red.sh
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
OUT="$PWD/docs/write-surface-closure/evidence/cycle-51/lane-a2/red"; RED=${RED:?}; PRE=9174d67
mkdir -p "$OUT"
REDWT="${TMPDIR:?}/red-wt"
git worktree add -q --detach "$REDWT" "$RED"
trap 'git worktree remove --force "$REDWT"' EXIT
{ echo "files changed by the red commit that are not tests: $(git diff --name-only "$RED^" "$RED" | grep -vcE '_(wb)?test\.mbt$')"
  for t in native js; do
    o="$OUT/$PRE.$t.txt"
    (cd "$REDWT" && bash scripts/escape-proof.sh --target "$t" src "$PRE" 'computation write authorization:*') >"$o" 2>&1; c=$?
    sed -i '' -E "s#/private/tmp/[^ :]*/red-wt/##g; /^Warning/d; /^ *[0-9]* *│/d; /─|╭|╰/d" "$o"
    echo "$PRE $t: exit $c : $(grep -h 'Total tests' "$o" | tail -n 1) $(grep -h '^ESCAPE-PROOF' "$o")"
  done
  echo "the nearest tests there were, on the same code:"
  while IFS='|' read -r pkg name; do
    o="$OUT/$PRE.nearest-$(basename "$pkg").native.txt"
    (cd "$REDWT" && bash scripts/escape-proof.sh --target native "$pkg" "$PRE" "$name") >"$o" 2>&1; c=$?
    sed -i '' -E "s#/private/tmp/[^ :]*/red-wt/##g; /^Warning/d; /^ *[0-9]* *│/d; /─|╭|╰/d" "$o"
    echo "$pkg '$name': exit $c : $(grep -h 'Total tests' "$o" | tail -n 1) $(grep -h '^ESCAPE-PROOF' "$o")"
  done <<<"src|computation_context_encapsulation*
src/computations|v2.1 Keyed GroupBy auto_create_host*"
  # escape-proof.sh prints the end of the output only; RED has the product code of 9174d67, so the file run there gives all.
  (cd "$REDWT" && moon test --target native src/computation_write_authorization_test.mbt) 2>&1 |
    grep -E '^\[fluxionlab/axiom\] test .* failed: |^Total tests' >"$OUT/failures.native.txt"
  echo "all failures: $(grep -c '^\[.*failed: ' "$OUT/failures.native.txt"), of them assertions: $(grep -c 'FAILED: ' "$OUT/failures.native.txt")"
  echo "tests that pass before the fix (controls):"
  N='"computation write authorization: [^"]*"'
  grep -ho "$N" "$REDWT/src/computation_write_authorization_test.mbt" | sort -u >"$TMPDIR/all.txt"
  grep -ho "$N" "$OUT/failures.native.txt" | sort -u >"$TMPDIR/failed.txt"
  comm -23 "$TMPDIR/all.txt" "$TMPDIR/failed.txt"; } | tee "$OUT/summary.txt"
