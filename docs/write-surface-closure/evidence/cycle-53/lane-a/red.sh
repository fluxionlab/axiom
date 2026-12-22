#!/usr/bin/env bash
# For each behaviour change of this step: its tests on the commit just before the fix, native and js, then the nearest
# test that existed, there too. The tests are those of the checkout this runs in.
# usage (repository root): TMPDIR=<dir outside the repository> bash red.sh <out-dir> [start of the names to run]
set -uo pipefail
OUT=$1; ONLY=${2:-}; mkdir -p "$OUT"
one() { # name target package ref filter
  [[ $1 == "$ONLY"* ]] || return 0
  o="$OUT/$1-$2.txt"
  { echo "escape-proof.sh --target $2 $3 $(git rev-parse --short "$4") '$5'"
    bash scripts/escape-proof.sh --target "$2" "$3" "$4" "$5" 2>&1 | grep -E 'failed:|^Error|Total tests|ESCAPE-PROOF' | cut -c1-600; } > "$o"
  echo "$1 $2: $(tail -1 "$o")"
}
for t in native js; do
  one column-owner $t src bccb5bb 'declared column owner*'
  one settled-number $t src 707f145 'settled sequence value*'
  one global-value $t src c093e66 'global value events*'
  one dictionary-name $t src/core 02816a1 'reserved dictionary name*'
  one attribution $t src ac33ea2 'output attribution*'
  one invalidation $t src 609b339 'async invalidation scope*'
done
one dictionary-name wasm-gc src/core 02816a1 'reserved dictionary name*'
one nearest-column-owner native src/core bccb5bb 'Open Schema Theorem 1*'
one nearest-settled-number native src/computations 707f145 'ScopedSequence full contract*SQLite'
one nearest-global-value native src c093e66 'computation write events: a property written through the context before Skip*'
one nearest-dictionary-name native src/core 02816a1 'additional edge-case guard matrix*'
one nearest-attribution native src ac33ea2 'computation write authorization: a record patch with a column outside*'
one nearest-invalidation native src/async_computations 609b339 'freshness-key vs data-context*'
