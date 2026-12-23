#!/usr/bin/env bash
# Runs, on src/ of 3292a25a in a copy, native and SQLite: probe.mbt.txt (tx1, tx2), and vu6 and vu7 of lane D as committed in 8dddaca0
# (evidence/cycle-55/lane-d-u2/probe.mbt.txt; its other tests run too and are not printed). The copy is removed at the end.
# usage (repository root): probe.sh <scratch dir>
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
T=$1/clone; rm -rf "$T"; mkdir -p "$T"; trap 'rm -rf "$T"' EXIT
git archive 3292a25a | tar -x -C "$T" || exit 2
cp "$here/../lane-b-t3/probe.mbt.txt" "$T/src/t3_probe_test.mbt"; cp "$here/probe.mbt.txt" "$T/src/t4_probe_test.mbt"
git show 8dddaca0:docs/write-surface-closure/evidence/cycle-55/lane-d-u2/probe.mbt.txt > "$T/src/u2_probe_test.mbt" || exit 2
cd "$T" || exit 2
for f in t4 u2; do
  echo "## $f"; moon test --target native src/${f}_probe_test.mbt 2>&1 | grep -E '^(tx[0-9]|vu[67]|Total)|failed|[Ee]rror(:| \[)' -A1 | grep -vE '^(--|vu[1-5])'
done
