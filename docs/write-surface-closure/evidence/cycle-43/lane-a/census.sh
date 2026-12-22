#!/usr/bin/env bash
# Runs census-entity-framework-names.mbt.txt on the src/ of <rev>.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-43/lane-a/census.sh <rev> <scratch-dir>
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
REV=$(git rev-parse --short "$1"); D=docs/write-surface-closure/evidence/cycle-43/lane-a
mkdir -p "$2"; SC=$(cd "$2" && pwd); rm -rf "$SC/tree"; mkdir -p "$SC/tree"
git archive "$REV" | tar -x -C "$SC/tree"
cp "$D/census-entity-framework-names.mbt.txt" "$SC/tree/src/wsc_c43a_census_test.mbt"
{
  echo "# src/ of $REV"
  echo "\$ moon test --target native src/wsc_c43a_census_test.mbt"
  (cd "$SC/tree" && moon test --target native src/wsc_c43a_census_test.mbt 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│') || echo "exit=$?"
} > "$D/03-census-entity-framework-names.txt"
cat "$D/03-census-entity-framework-names.txt"
