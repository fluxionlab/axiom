#!/usr/bin/env bash
# What the application is given and changes, and what it hands to a dispatch and changes, on <rev> without the fix.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-54/lane-a/probes/handed-over.sh <rev> <scratch dir>
set -euo pipefail
O=$PWD/docs/write-surface-closure/evidence/cycle-54/lane-a/probes; W=$2/handed-over-$1
rm -rf "$W"; git clone -q . "$W"; git -C "$W" checkout -q "$1"
# the helpers rcl_* are those of the test file of the fix
cp src/returned_output_changed_later_test.mbt "$W/src/"
cp "$O/handed_over_test.mbt.txt" "$W/src/zz_handed_over_test.mbt"
cp "$O/dispatch_test.mbt.txt" "$W/src/zz_dispatch_test.mbt"
cp "$O/handed_over_wbtest.mbt.txt" "$W/src/migration/zz_handed_over_wbtest.mbt"
N=$PWD/node_modules; cd "$W"
for t in native js; do
  for f in src/zz_handed_over_test.mbt src/zz_dispatch_test.mbt src/migration/zz_handed_over_wbtest.mbt; do
    echo "## $t $f"; NODE_PATH=$N moon test --target $t "$f" 2>&1 | grep '^ZZ\|Total tests\|rror' || true
  done
done
