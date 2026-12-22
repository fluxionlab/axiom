#!/usr/bin/env bash
# The tests of each fix on the commit just before it, native and js, then the nearest test that existed, there too.
# usage (repository root): TMPDIR=<dir outside the repository> bash red.sh <out-dir>
set -uo pipefail
OUT=$1; mkdir -p "$OUT"
one() { # name target package ref filter
  o="$OUT/$1-$2.txt"
  { echo "escape-proof.sh --target $2 $3 $(git rev-parse --short "$4") '$5'"
    bash scripts/escape-proof.sh --target "$2" "$3" "$4" "$5" 2>&1 | grep -E 'failed:|^Error|Total tests|ESCAPE-PROOF' | cut -c1-900; } > "$o"
  echo "$1 $2: $(tail -1 "$o")"
}
for t in native js; do
  one foreign-key-owner $t src e4c7f07 'foreign key column owner*'
  one host-rows $t src 24fd530 'foreign key host rows*'
  one takeover-rows $t src/migration 001696e 'a computation that takes over an input*'
done
one nearest-foreign-key-owner native src e4c7f07 'declared column owner*'
one nearest-host-rows native src/storage 24fd530 'regressions (abstract JoinTable*'
one nearest-takeover-rows native src/migration 001696e 'specialized diff and approval contracts*'
