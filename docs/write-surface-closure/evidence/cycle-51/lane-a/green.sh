#!/usr/bin/env bash
# The five new test files on the step commit, native and js (src/core also wasm-gc), and that they are the files red.sh ran.
# usage (lane worktree root): TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-51/lane-a/green.sh
set -uo pipefail
root="$(git rev-parse --show-toplevel)"; cd "$root"
RED=2dee63d; STEP="${STEP:-36d36f6}"
OUT="$root/docs/write-surface-closure/evidence/cycle-51/lane-a/green"; mkdir -p "$OUT"
wt="$(mktemp -d "${TMPDIR:?}/green.XXXXXX")"
git worktree add -q --detach "$wt/wt" "$STEP"
trap 'cd "$root"; git worktree remove --force "$wt/wt"; rmdir "$wt"' EXIT
FILES="src/async_computations/async_target_key_identity_wbtest.mbt src/async_task_table_target_key_test.mbt src/core/binding_target_key_test.mbt src/migration/async_task_table_target_key_migration_wbtest.mbt src/runtime/computation_target_key_test.mbt"
{ echo "# step $(git rev-parse --short "$STEP"), red tests of $RED"
  for f in $FILES; do git diff --quiet "$RED" "$STEP" -- "$f" && echo "same as in $RED: $f" || echo "changed since $RED: $f"; done
  cd "$wt/wt"; bash scripts/ensure-deps.sh >/dev/null 2>&1
  for f in $FILES; do
    ts="native js"; [[ $f = src/core/* ]] && ts="native js wasm-gc"
    for t in $ts; do
      o="$OUT/$(basename "$f" .mbt).$t.txt"
      moon test --target "$t" "$f" --verbose > "$o" 2>&1; c=$?
      sed -i '' -E "s#$wt/wt/##g; /^Warning/d; /^ *[0-9]* *│/d; /─|╭|╰/d" "$o"
      echo "$f $t: exit $c, $(grep '^Total tests' "$o")"
    done
  done; } | tee "$OUT/summary.txt"
