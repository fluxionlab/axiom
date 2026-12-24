#!/usr/bin/env bash
# The acceptor's probes on src/ of 3292a25a in a copy, native, SQLite.   usage (repository root): probe.sh <scratch dir>
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
T=$1/clone; rm -rf "$T"; mkdir -p "$T"; git archive 3292a25a | tar -x -C "$T"; cp "$here/probe.mbt.txt" "$T/src/bk_probe_test.mbt"; cd "$T" || exit 2
moon test --target native src/bk_probe_test.mbt 2>&1 | grep -E '^(setup|Open|Inner|Streamed|Kept|Total)|rror|failed|bk_probe' 
