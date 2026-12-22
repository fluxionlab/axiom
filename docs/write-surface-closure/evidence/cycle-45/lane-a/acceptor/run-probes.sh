#!/usr/bin/env bash
# usage (from the root of a clean clone of the repository):
#   bash <this-dir>/run-probes.sh <rev> <out-file> <scratch-dir> [probe]
# <probe> is one of acc45_probes_test.mbt (default), acc45_compile_probe_test.mbt, acc45_longname_probe_test.mbt;
# its source is <this-dir>/<probe>.txt. Copies <rev>'s tree to <scratch-dir>/tree-<rev>, puts the probe into src/
# and runs it with --target native on SQLite and on the isolated PostgreSQL (127.0.0.1:55439).
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
HERE=$(cd "$(dirname "$0")" && pwd)
REV=$(git rev-parse --short "$1")
OUT=$2
S=$3
F=${4:-acc45_probes_test.mbt}
T=$S/tree-$REV
rm -rf "$T"; mkdir -p "$T"; git archive "$REV" | tar -x -C "$T"
cp "$HERE/$F.txt" "$T/src/$F"
{
  echo "# $F on src/ of $REV"
  (cd "$T" && moon test --target native "src/$F" 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│|^ *$') ; echo "exit=$?"
} > "$OUT"
