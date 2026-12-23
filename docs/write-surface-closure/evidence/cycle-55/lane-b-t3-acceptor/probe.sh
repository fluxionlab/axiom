#!/usr/bin/env bash
# Runs the worker's probes and probe.mbt.txt on src/ of 3292a25a in one copy, native and SQLite. The copy is removed at the end.
# usage (repository root): probe.sh <scratch dir>
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
T=$1/clone; rm -rf "$T"; mkdir -p "$T"; trap 'rm -rf "$T"' EXIT
git archive 3292a25a | tar -x -C "$T"
cp "$here/../lane-b-t3/probe.mbt.txt" "$T/src/t3_probe_test.mbt"; cp "$here/probe.mbt.txt" "$T/src/t3_acceptor_probe_test.mbt"; cd "$T" || exit 2
for f in t3_probe t3_acceptor_probe; do
  echo "## $f"; moon test --target native src/${f}_test.mbt 2>&1 | grep -E '^(t[vw][0-9]|Total)|failed|[Ee]rror' -A6
done
