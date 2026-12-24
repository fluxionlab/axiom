#!/usr/bin/env bash
# The acceptor's probes (probe.mbt.txt) and then the worker's, each on src/ of 3292a25a in a copy, native, SQLite; the copy is removed at the end.
# usage (repository root): probe.sh <scratch dir>
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
T=$1/clone; rm -rf "$T"; mkdir -p "$T"; trap 'rm -rf "$T"' EXIT
git archive 3292a25a | tar -x -C "$T"
cp "$here/probe.mbt.txt" "$T/src/a2_probe_test.mbt"; cp "$here/../lane-b-t2/probe.mbt.txt" "$T/src/t2_probe_test.mbt"; cd "$T" || exit 2
echo '## probe.mbt.txt'; moon test --target native src/a2_probe_test.mbt 2>&1 | grep -E '^(drain|undeclared|Total)|failed|[Ee]rror' -A6
echo '## lane-b-t2/probe.mbt.txt'; moon test --target native src/t2_probe_test.mbt 2>&1 | grep -E '^(boxes|deletes|event rows|Total)|failed|[Ee]rror' -A6
