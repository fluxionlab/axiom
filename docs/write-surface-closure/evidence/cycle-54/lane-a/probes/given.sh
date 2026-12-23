#!/usr/bin/env bash
# What an application hands over and changes before each statement in turn, on <rev>; and the acceptor's probes of the write methods.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-54/lane-a/probes/given.sh <rev> <scratch dir>
set -euo pipefail
E=$PWD/docs/write-surface-closure/evidence/cycle-54; W=$2/given-$1
rm -rf "$W"; git clone -q . "$W"; git -C "$W" checkout -q "$1"
cp "$E/lane-a/probes/given_test.mbt.txt" "$W/src/zz_given_test.mbt"
cp "$E/lane-a/probes/given_wbtest.mbt.txt" "$W/src/migration/zz_given_wbtest.mbt"
cp "$E/lane-a-fix-acceptor/probes/zz_acc_test.mbt.txt" "$W/src/zz_acc_test.mbt"
N=$PWD/node_modules; cd "$W"
for t in native js; do
  for f in src/zz_given_test.mbt src/migration/zz_given_wbtest.mbt src/zz_acc_test.mbt; do
    echo "## $t $f"; NODE_PATH=$N moon test --target $t "$f" 2>&1 | grep '^Z\|Total tests\|rror' || true
  done
done
