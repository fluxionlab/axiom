#!/usr/bin/env bash
# Takes one rule away at a time in a clone and runs the tests that guard it; prints each block that fails.
# usage: variants.sh <repository> <commit> <empty directory to use> <variant>...     (under the lock of the variants)
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
here="$(cd "$(dirname "$0")" && pwd)"
repo=$1 commit=$2 dir=$3; shift 3
git clone -q --shared "$repo" "$dir" && cd "$dir" && git checkout -q "$commit" || exit 9
dir=$PWD; git config user.name x; git config user.email x@localhost; ln -s "$repo/node_modules" node_modules
# The host keeps at most 10000 states of connections, each for a while after its end; past that none is made.
calm() { while [ "$(zprint pfstatepl | awk 'END{print $7}')" -gt 6000 ]; do sleep 5; done; }
for v in "$@"; do
  git checkout -q "$commit"; git checkout -q -- src; python3 -B "$here/variant.py" "$v" || continue
  case $v in
  I*) # Which of what an application writes compiles.
    git commit -qam "$v"
    for t in native js; do echo "== $v $t, compiles: $(bash "$here/outsider.sh" HEAD "$dir-ws" $t | sed -nE 's/^=== (map|graph|hook) ([0-9]).*exit=0$/\1 \2/p' | paste -sd, -)"; done
    rm -rf "$dir-ws"; continue ;;
  D*) files="src/kernel_map_changed_by_the_application_test.mbt" ;;
  T1*) files="src/kernel_graph_changed_by_the_application_test.mbt" ;;
  *) files="src/write_takes_effect_whole_test.mbt src/runtime/computation_write_whole_wbtest.mbt" ;;
  esac
  for t in native js; do
    for f in $files; do
      calm
      # A variant may leave a task waiting for ever.
      out=$(perl -e 'alarm 240; exec @ARGV' moon test --target $t $f 2>&1); code=$?
      # The alarm ends moon only; what it had started runs on. Those are the processes that run a file built in this clone.
      for p in $(pgrep -f "$dir/_build/"); do ps -o command= -p "$p" | grep -q '/_build/.*test' && kill -9 "$p"; done 2> /dev/null
      total=$(grep -aE '^Total' <<<"$out" || { [ $code -ge 128 ] && echo 'does not end' || echo 'does not compile'; })
      echo "== $v $t $(basename $f _test.mbt): $total"
      grep -aoE '\("[^"]*"\) failed|Error: \[[0-9]+\]' <<<"$out" | sort -u | sed 's/^/     /'
    done
  done
done
