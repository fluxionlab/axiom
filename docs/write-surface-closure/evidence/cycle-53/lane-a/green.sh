#!/usr/bin/env bash
# The test files this step added or changed, on the step commit, in one `moon test` per target. The PostgreSQL half of each
# block runs inside it.
# src/core/reserved_dictionary_name_test.mbt also on wasm-gc.
# usage (repository root, a checkout whose src/ is the step commit's): bash green.sh <before> <step-commit> <out-dir>
set -uo pipefail
BEFORE=$1; STEP=$2; OUT=$3; mkdir -p "$OUT"; export NODE_PATH="$PWD/node_modules"
git diff --quiet "$STEP" -- src || { echo "src/ is not $STEP"; exit 2; }
F=$(git diff --name-only "$BEFORE" "$STEP" -- '*_test.mbt' '*_wbtest.mbt')
for t in native js; do
  { echo "$STEP, target $t, $(echo "$F" | wc -l | tr -d ' ') files:"; echo "$F"
    moon test --target "$t" $F 2>&1 | grep -E 'failed:|^Error|Total tests' | cut -c1-300; } > "$OUT/$STEP-$t.txt"
done
moon test --target wasm-gc src/core/reserved_dictionary_name_test.mbt 2>&1 | grep -E 'failed:|^Error|Total tests' > "$OUT/$STEP-wasm-gc.txt"
