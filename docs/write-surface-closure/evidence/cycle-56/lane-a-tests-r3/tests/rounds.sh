#!/usr/bin/env bash
# The files as committed, on both databases: five rounds of running_read, native and js.
# usage: rounds.sh <repository> <commit> <directory to make>     (under the lock of the variants)
set -euo pipefail
export PATH="$HOME/.moon/bin:$HOME/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
git clone -q --shared "$1" "$3"; cd "$3"; git checkout -q "$2"; ln -s "$1/node_modules" node_modules
for i in 1 2 3 4 5; do for t in native js; do
  while [ "$(zprint pfstatepl | awk '$1 == "pfstatepl" { print $(NF-2) }')" -gt 5000 ]; do sleep 2; done
  out=$(perl -e 'alarm 200; exec @ARGV' moon test --target $t src/runtime/business_transaction_running_read_test.mbt 2>&1) || true
  echo "round $i $t: $(grep '^Total' <<<"$out" || echo 'no total')"; grep '^\[fluxionlab.* failed: ' <<<"$out" || true
done; done
cd /; rm -rf "$3"
