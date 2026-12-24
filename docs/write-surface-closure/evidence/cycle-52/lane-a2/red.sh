#!/usr/bin/env bash
# The tests of this step against the product code before it. Both targets, SQLite and PostgreSQL.
#   part 1: the files of the red commit, as that commit has them
#   part 2: tests written with the fix that also compile on the code before it, each file alone
# Usage: TMPDIR=<dir outside the repository> bash red.sh <red-commit> <step-commit> <product-ref> <out-dir>
set -uo pipefail
RED=$1; STEP=$2; REF=$3; OUT=$4
ROOT=$(git rev-parse --show-toplevel)
cd "$ROOT"; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
git clone -q --no-hardlinks "$ROOT" "$W/t" && cd "$W/t" && git checkout -q "$REF" || exit 2
bash "$ROOT/scripts/ensure-deps.sh" "$PWD" >/dev/null 2>&1 || exit 2
export NODE_PATH="$PWD/node_modules"
P1="src/computation_state_scope_test.mbt src/runtime/computation_handle_id_pinning_test.mbt src/computations/v2_sequence_range_and_realtime_timer_test.mbt"
P2="src/runtime/computation_taken_id_test.mbt src/async_definition_name_test.mbt src/async_task_table_pin_test.mbt src/async_task_table_target_identity_test.mbt src/runtime/computation_target_key_test.mbt"
run() { # commit file target
  git show "$1:$2" > "$2" || return
  echo "== $2 (as of $1)"
  moon test --target "$3" "$2" 2>&1 | grep -E 'failed:|^Error|Total tests' | sed "s|$W/t/||g" | cut -c1-420
  git checkout -q "$REF" -- "$2" 2>/dev/null || rm -f "$2"
}
for t in native js; do
  o="$OUT/$(git rev-parse --short "$REF")-$t.txt"
  # Helpers of part 2 are in the red commit's file; `run` leaves it out again after its own turn.
  { echo "product $(git rev-parse --short "$REF"), target $t"
    echo "# part 1"; for f in $P1; do run "$RED" "$f" "$t"; done
    echo "# part 2"
    for f in $P2; do
      git show "$RED:src/computation_state_scope_test.mbt" > src/computation_state_scope_test.mbt
      run "$STEP" "$f" "$t"; done; } > "$o"
  rm -f src/computation_state_scope_test.mbt
done
