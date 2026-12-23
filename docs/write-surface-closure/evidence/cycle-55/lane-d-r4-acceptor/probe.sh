#!/usr/bin/env bash
# Acceptor's probes, native, SQLite only, in copies of the commits. usage (repository root): probe.sh <scratch dir> <dir of this file>
set -uo pipefail
export PATH="$HOME/.moon/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
R=$PWD; W=$1; D=$2
for c in d9076f6 87702f60; do
  T=$W/probe-$c; rm -rf "$T"; mkdir -p "$T"; cd "$R" || exit 2; git archive $c | tar -x -C "$T"
  cp "$D/probe_phase1_hooks_test.mbt.txt" "$T/src/probe_phase1_hooks_test.mbt"
  cp "$R/docs/write-surface-closure/evidence/cycle-55/lane-d-r4/probe_writer_hooks_test.mbt.txt" "$T/src/probe_writer_hooks_test.mbt"
  cd "$T" || exit 2; echo "# $c"
  for p in 'phase1:probe: the second hook in the first phase' 'writer:probe: the second hook'; do
    echo "## ${p%%:*}"; moon test --target native "src/probe_${p%%:*}_hooks_test.mbt" --filter "${p#*:}" 2>&1 | grep -E '^PROBE|^Total tests|failed|rror'
  done
done
