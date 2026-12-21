#!/usr/bin/env bash
# usage: run-acc43.sh <tree-dir> <work-dir>
# Copies <tree-dir> (baseline 6fc6214, or the same with ../instrumentation/c1.diff) to <work-dir>, adds
# probes-acc43.mbt.txt as src/wsc_c43b_acc_probes_test.mbt and runs it with --target native.
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
HERE="$(cd "$(dirname "$0")" && pwd)"
D="$2"
rm -rf "$D"; mkdir -p "$D"
rsync -a --exclude _build --exclude target --exclude node_modules --exclude .git "$1"/ "$D"/
cp "$HERE/probes-acc43.mbt.txt" "$D/src/wsc_c43b_acc_probes_test.mbt"
cd "$D"
echo "\$ moon test --target native src/wsc_c43b_acc_probes_test.mbt"
moon test --target native src/wsc_c43b_acc_probes_test.mbt 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│'
echo "exit=${PIPESTATUS[0]}"
