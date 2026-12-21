#!/usr/bin/env bash
# usage: run-probes.sh <tree-dir> <work-dir>
# <tree-dir>: a source tree (the baseline 6fc6214, or the same with instrumentation/c1.diff applied).
# Copies <tree-dir> to <work-dir> (without build output), adds three probe files to src/ and runs each with
# `moon test --target native src/<file>`. Each probe runs on SQLite and on the isolated PostgreSQL (127.0.0.1:55439,
# with_isolated_pg_db). Probe sources: cycle-42 lane-B probe F/N8/N9, the cycle-42 lane-B acceptor probes A1/A2, and
# probes/probes-c43b.mbt.txt (P/T, R, Q, B, M). Compiler warning blocks are dropped from the output.
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
HERE="$(cd "$(dirname "$0")" && pwd)"
EV42="$HERE/../../../cycle-42/lane-b"
D="$2"
rm -rf "$D"; mkdir -p "$D"
rsync -a --exclude _build --exclude target --exclude node_modules --exclude .git "$1"/ "$D"/
cp "$EV42/probes/probes.mbt.txt" "$D/src/wsc_c42b_probes_test.mbt"
cp "$EV42/acceptor/probes-acc.mbt.txt" "$D/src/wsc_c42b_acc_probes_test.mbt"
cp "$HERE/probes-c43b.mbt.txt" "$D/src/wsc_c43b_probes_test.mbt"
cd "$D"
for f in wsc_c42b_probes_test.mbt wsc_c42b_acc_probes_test.mbt wsc_c43b_probes_test.mbt; do
  echo "\$ moon test --target native src/$f"
  moon test --target native "src/$f" 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│'
  echo "exit=${PIPESTATUS[0]}"
done
