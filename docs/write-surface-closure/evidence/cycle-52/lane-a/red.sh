#!/usr/bin/env bash
# Runs the test files the red commit added, as that commit has them, against
# another commit of the product code. Both targets, SQLite and PostgreSQL.
# Usage: TMPDIR=<dir outside the repository> bash red.sh <red-commit> <product-ref> <out-dir>
set -uo pipefail
RED=$1; REF=$2; OUT=$3
ROOT=$(git rev-parse --show-toplevel)
cd "$ROOT"; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
git clone -q --no-hardlinks "$ROOT" "$W/t" && cd "$W/t" && git checkout -q "$REF" || exit 2
bash "$ROOT/scripts/ensure-deps.sh" "$PWD" >/dev/null 2>&1 || exit 2
export NODE_PATH="$PWD/node_modules"
FILES="src/internal_state_key_test.mbt src/migration/internal_state_key_wbtest.mbt src/core/scoped_sequence_name_owner_test.mbt"
for f in $FILES; do git show "$RED:$f" > "$f" || exit 2; done
for t in native js; do
  o="$OUT/$(git rev-parse --short "$REF")-$t.txt"
  echo "product $(git rev-parse --short "$REF"), tests $(git rev-parse --short "$RED"), target $t" > "$o"
  for f in $FILES; do
    echo "== $f" >> "$o"
    moon test --target "$t" "$f" 2>&1 | grep -E 'failed:|^Error|Total tests' |
      sed "s|$W/t/||g" | cut -c1-420 >> "$o"
  done
done
