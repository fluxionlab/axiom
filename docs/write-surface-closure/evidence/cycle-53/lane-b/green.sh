#!/usr/bin/env bash
# The test files of this lane in one call, on native and js. One-off evidence tool.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-53/lane-b/green.sh <commit whose src/ the checkout must have>
set -uo pipefail
git diff --quiet "$1" -- src || { echo "src/ of the checkout is not $1"; exit 2; }
F=(recompute_write_authorization hard_delete_output computation_replaced internal_state_key computation_output_window_migration)
F=("${F[@]/%/_wbtest.mbt}")
echo "# src/ of $(git rev-parse --short "$1"); src/migration/{$(IFS=,; echo "${F[*]}")}"
for t in native js; do
  printf '%s\t%s\n' "$t" "$(moon test --target "$t" "${F[@]/#/src/migration/}" 2>&1 | grep 'failed:\|^Total')"
done
