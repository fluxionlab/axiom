#!/usr/bin/env bash
# The changed test files against the product code from before each repair, native and js; prints the counts, the verdict and what passed.
# usage (repository root, clean tree): proofs.sh
set -uo pipefail
while read -r pkg ref filter; do
  for t in native js; do
    echo "== $t $pkg $ref '$filter'"
    bash scripts/escape-proof.sh --target "$t" "$pkg" "$ref" "$filter" 2>&1 | grep -aE '^Total|^ESCAPE|^\[fluxionlab.* failed' | sed -E 's/.*\("(.*)"\) failed.*/     ("\1") failed/' | cut -c1-200
  done
done <<'L'
src c2cd5c94 kept computation context: *
src 2795fdfa kept action context: *
src/runtime 552a16fc kept scope: *
src/runtime 51ca2b1e cancelled in a business transaction: *
src/runtime 1a72a1b9 savepoint scope: *
src/runtime 1a72a1b9 running dispatch: *
src/runtime fd866899 running read: *
src/computations d88b944b sequence reservation: *
src/driver 1a72a1b9 commit: *
L
