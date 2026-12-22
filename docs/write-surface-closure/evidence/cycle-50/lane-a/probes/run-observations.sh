#!/usr/bin/env bash
# Runs observations.mbt.txt before and after the step, native and js.
#   TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-50/lane-a/probes/run-observations.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BASE="${BASE:-b3fda4d}"; STEP="${STEP:-8e161af}"
sed 's/@MADE_UP_EVENT@/@runtime.ComputationOutput::Mutations([made_up])/' "$HERE/observations.mbt.txt" > "${TMPDIR:?}/obs-before_test.mbt"
sed 's/@MADE_UP_EVENT@/@runtime.ComputationOutput::Mutations/' "$HERE/observations.mbt.txt" > "$TMPDIR/obs-after_test.mbt"
for t in native js; do
  bash "$HERE/run-on.sh" "$BASE" "$TMPDIR/obs-before_test.mbt" src/observations_test.mbt "$t"
  bash "$HERE/run-on.sh" "$STEP" "$TMPDIR/obs-after_test.mbt" src/observations_test.mbt "$t"
done 2>&1 | grep -E '^==|^sqlite|^postgres|^Total|[Ee]rror' > "$HERE/observations.txt"
