#!/usr/bin/env bash
# The verdict of scripts/escape-proof.sh for each named test of a package on one commit, on native and js.
# One-off evidence tool. usage (repository root): bash docs/write-surface-closure/evidence/cycle-53/lane-b/proof.sh <commit> <test-filter>...
set -uo pipefail
rev=$1; shift
echo "# tests of the working tree on $(git rev-parse --short HEAD), code of $(git rev-parse --short "$rev")"
for t in native js; do for f in "$@"; do
  printf '%s\t%s\t%s\n' "$t" "$(bash scripts/escape-proof.sh --target "$t" src/migration "$rev" "$f" 2>&1 | grep '^ESCAPE-PROOF')" "$f"
done; done
