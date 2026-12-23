#!/usr/bin/env bash
# Runs the P2 probe files of b3/p2-probes.tsv, and the other files of the write authorization, on src/ of <commit> in a copy; native and js, SQLite and PostgreSQL.
# The whole output of each run stays in <scratch dir>/p2-<commit>/<target>-<file>.log.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-54/lane-a/b3/p2-run.sh <commit> <scratch dir>
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH" NODE_PATH="$PWD/node_modules"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
O=$PWD/docs/write-surface-closure/evidence/cycle-54/lane-a/b3; T=$2/p2-$1
rm -rf "$T"; mkdir -p "$T"; git archive "$1" | tar -x -C "$T"; cd "$T" || exit 2
{ echo "# src/ of $1"
  for t in native js; do for f in $(grep -v '^#' "$O/p2-probes.tsv" | cut -f3 | sort -u) src/output_attribution_test.mbt src/settled_sequence_value_test.mbt src/migration/hard_delete_output_wbtest.mbt; do
    echo "$t $f $(moon test --target $t "$f" 2>&1 | tee "$T/$t-$(basename "$f").log" | grep -E '^Total tests' || echo 'NO COUNT')"; done; done; } > "$O/p2-run.txt"
cat "$O/p2-run.txt"
