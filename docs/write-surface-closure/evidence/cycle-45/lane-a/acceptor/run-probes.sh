#!/usr/bin/env bash
# usage: bash run-probes.sh <rev> <out-file> [probe-file-basename]   (run from a clean clone's root)
# Copies <rev>'s tree to $S/tree-<rev>, puts the probe file into src/ and runs it natively (SQLite and isolated PG 55439).
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
S=/private/tmp/claude-501/s/189661908435/scratchpad/c45a-acceptor
REV=$(git rev-parse --short "$1")
F=${3:-acc45_probes_test.mbt}
T=$S/tree-$REV
rm -rf "$T"; mkdir -p "$T"; git archive "$REV" | tar -x -C "$T"
cp "$S/probe-src/$F" "$T/src/$F"
{
  echo "# $F on src/ of $REV"
  (cd "$T" && moon test --target native "src/$F" 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│|^ *$') ; echo "exit=$?"
} > "$2"
