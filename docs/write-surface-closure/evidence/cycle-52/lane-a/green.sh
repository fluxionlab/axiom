#!/usr/bin/env bash
# The new test files and the existing files this step changed, on the step commit; src/core on wasm-gc as well.
# usage (repository root, a checkout of the step commit): bash green.sh <red-commit> <step-commit> <out-dir>
set -uo pipefail
RED=$1; STEP=$2; OUT=$3; mkdir -p "$OUT"; export NODE_PATH="$PWD/node_modules"
git diff --quiet "$STEP" -- src || { echo "src/ is not $STEP"; exit 2; }
for t in native js wasm-gc; do
  o="$OUT/$STEP-$t.txt"; echo "$STEP, target $t" > "$o"
  for f in $(git diff --name-only "$RED~1" "$STEP" -- '*_test.mbt' '*_wbtest.mbt'); do
    case "$t:$f" in wasm-gc:src/core/*) ;; wasm-gc:*) continue ;; esac
    r=$(moon test --target "$t" "$f" 2>&1 | grep -E 'failed:|^Error|Total tests' | cut -c1-300)
    echo "$f: $r" >> "$o"
  done
done
for f in src/internal_state_key_test.mbt src/core/scoped_sequence_name_owner_test.mbt; do
  git diff --quiet "$RED" "$STEP" -- "$f" && echo "unchanged since $RED: $f"
done > "$OUT/red-tests-unchanged.txt"
