#!/usr/bin/env bash
# Runs the P2 probe files of b3/p2-probes.tsv, and the other files of the write authorization, on src/ of <commit> in a copy; native and js, SQLite and PostgreSQL.
# The whole output of each run stays in <scratch dir>/p2-<commit>/<target>-<file>.log.
# P2_KEEP=<rev>: nothing is run. The output committed in <rev> is kept when it is proved to be of the same source and the same probes; otherwise exit 1.
# usage (repository root): [P2_KEEP=<rev>] bash docs/write-surface-closure/evidence/cycle-54/lane-a/b3/p2-run.sh <commit> <scratch dir>
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH" NODE_PATH="$PWD/node_modules"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
O=$PWD/docs/write-surface-closure/evidence/cycle-54/lane-a/b3; T=$2/p2-$1
files() { grep -v '^#' "$O/p2-probes.tsv" | cut -f3 | sort -u; echo src/output_attribution_test.mbt src/settled_sequence_value_test.mbt src/migration/hard_delete_output_wbtest.mbt | tr ' ' '\n'; }
if [ -n "${P2_KEEP:-}" ]; then
  was=$(git show "$P2_KEEP:./${O#"$PWD"/}/p2-run.txt" | sed -n 's/^# src\/ of //p') && [ -n "$was" ] || { echo "no output of P2 in $P2_KEEP"; exit 1; }
  git diff --quiet "$was" "$1" -- . ':!docs' || { echo "$was and $1 differ outside docs"; exit 1; }
  git diff --quiet "$P2_KEEP" -- "$O/p2-run.txt" "$O/p2-probes.tsv" || { echo "p2-run.txt or p2-probes.tsv is not that of $P2_KEEP"; exit 1; }
  want=$(for t in native js; do for f in $(files); do echo "$t $f"; done; done)
  [ "$(sed 1d "$O/p2-run.txt" | cut -d' ' -f1,2)" = "$want" ] || { echo "the files that ran are not the files of p2-probes.tsv"; exit 1; }
  echo "kept: the output of P2 committed in $(git rev-parse --short=8 "$P2_KEEP"), of $was; outside docs $1 is the same tree; probes and files the same"
  exit 0
fi
rm -rf "$T"; mkdir -p "$T"; git archive "$1" | tar -x -C "$T"; cd "$T" || exit 2
{ echo "# src/ of $1"
  for t in native js; do for f in $(files); do
    echo "$t $f $(moon test --target $t "$f" 2>&1 | tee "$T/$t-$(basename "$f").log" | grep -E '^Total tests' || echo 'NO COUNT')"; done; done; } > "$O/p2-run.txt"
cat "$O/p2-run.txt"
