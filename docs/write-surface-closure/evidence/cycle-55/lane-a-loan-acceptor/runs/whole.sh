#!/usr/bin/env bash
# usage: whole.sh <repo> <times>   (the root package, whole, as ci.sh runs it, under the lock of full runs)
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
cd "$1" || exit 2
for i in $(seq 1 "$2"); do for t in native js; do
  out=$(NODE_PATH="$PWD/node_modules" lockf -k /private/tmp/claude-501/s/189661908435/scratchpad/full-run.lock moon test --target $t 2>&1)
  echo "== run $i $t: $(grep -a '^Total tests' <<<"$out")   load $(uptime | sed 's/.*averages: //')"
  grep -a '^\[fluxionlab.*failed:' <<<"$out" | sed 's/^/     /'
done; done
