#!/usr/bin/env bash
# The tests red.sh shows failing before the step, and the step's other new tests, on the step commit, native and js.
#   TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-50/lane-a/green.sh
# 374a350 is the step commit 8e161af plus three test files. The red tests are the files of commit d90a8c0 unchanged (cmp below). Output: green/summary.txt and green/<file>.<target>.txt.
set -uo pipefail
root="$(git rev-parse --show-toplevel)"; cd "$root"
RED=d90a8c0; STEP="${STEP:-374a350}"
OUT="$root/docs/write-surface-closure/evidence/cycle-50/lane-a/green"; mkdir -p "$OUT"
wt="$(mktemp -d "${TMPDIR:?}/green.XXXXXX")"
git worktree add -q --detach "$wt/wt" "$STEP"
trap 'git worktree remove --force "$wt/wt"; rmdir "$wt"' EXIT
{ echo "# step $(git rev-parse --short "$STEP"), red tests of $RED"
  for f in src/computation_write_events_test.mbt src/migration/computation_write_events_migration_wbtest.mbt; do
    if git diff --quiet "$RED" "$STEP" -- "$f"; then echo "same as in $RED: $f"; else echo "changed since $RED: $f"; fi
  done
  cd "$wt/wt"; bash scripts/ensure-deps.sh >/dev/null 2>&1
  for f in src/computation_write_events_test.mbt src/migration/computation_write_events_migration_wbtest.mbt \
           src/computation_write_events_batch_test.mbt src/computation_batch_notification_test.mbt src/computation_input_event_handle_test.mbt src/computation_write_order_test.mbt src/computation_callback_event_copy_test.mbt src/runtime/computation_recorded_events_wbtest.mbt; do
    for t in native js; do
      o="$OUT/$(basename "$f" .mbt).$t.txt"
      moon test --target "$t" "$f" --verbose > "$o" 2>&1; c=$?
      sed -i '' -E "s#$wt/wt/##g; /^Warning/d; /^ *[0-9]* *│/d; /─|╭|╰/d" "$o"
      echo "$f $t: exit $c, $(grep '^Total tests' "$o")"
    done
  done; } > "$OUT/summary.txt"
