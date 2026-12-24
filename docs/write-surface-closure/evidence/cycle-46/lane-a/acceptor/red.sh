#!/usr/bin/env bash
# acceptor c46a: red on 04e0447 (escape-proof) and green on da4a842 for the step's test groups, native and js.
# Run from a clean clone at da4a842 with `bash scripts/ensure-deps.sh $PWD` done (js needs node_modules/pg).
# (The first version of this script ran the green half as `moon test -p src`, which matched no package and ran
#  0 tests; the green outputs in green/ come from the file-path form below.)
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
OUT=${1:?usage: red.sh <out-dir>}
mkdir -p "$OUT"
for t in native js; do
  for g in "src|async task table name key*" "src|async task table pin*" "src|async task table declared late registration*" "src|async task table late registration*" "src/migration|async task table between*"; do
    pkg=${g%%|*}; f=${g#*|}
    tag=$(echo "$f" | tr ' *' '__')
    { echo "### escape-proof --target $t $pkg 04e0447 '$f'"; bash scripts/escape-proof.sh --target $t $pkg 04e0447 "$f" 2>&1 | grep -E "^\[|passed|failed|ESCAPE|Total|test .* failed" | tail -40; } > "$OUT/red-$t-$tag.txt" 2>&1
  done
  for f in src/async_task_table_name_key_test.mbt src/async_task_table_pin_test.mbt src/async_task_table_declared_late_registration_test.mbt src/async_task_table_late_registration_test.mbt src/migration/async_task_table_between_migration_wbtest.mbt; do
    b=$(basename $f .mbt)
    { echo "### moon test --target $t $f on da4a842"; moon test --target $t $f 2>&1 | grep -E "Total tests|failed|rror" | tail -5; } > "$OUT/green-$t-$b.txt"
  done
done
