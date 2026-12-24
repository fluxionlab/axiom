#!/usr/bin/env bash
# Runs probe.mbt.txt on src/ of 3292a25a in a copy, native and SQLite, for sentences this step changed. The copy is removed at the end.
# usage (repository root): probe.sh <scratch dir>
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
T=$1/clone; rm -rf "$T"; mkdir -p "$T"; trap 'rm -rf "$T"' EXIT
git archive 3292a25a | tar -x -C "$T"; cp "$here/probe.mbt.txt" "$T/src/t2_probe_test.mbt"; cd "$T" || exit 2
echo '## probe.mbt.txt'; moon test --target native src/t2_probe_test.mbt 2>&1 | grep -E '^(boxes|deletes|event rows|Total)|failed|[Ee]rror' -A6
