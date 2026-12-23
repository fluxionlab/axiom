#!/usr/bin/env bash
# The new tests, and those nearest to them that there were, on the product code before this step (ee694b70).
# usage (repository root): bash proofs.sh <empty directory to use>
# They run on d1d86c78, the last commit whose other tests compile against that code, with the new test files as they ended (901105fd).
# The last part: what a hook that never gives way does to the others, on the code before 901105fd (7991870b).
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$PWD; git clone -q --shared "$repo" "$1" && cd "$1" && ln -s "$repo/node_modules" node_modules || exit 9
prove() { # package, test [, the code it runs on]
  for t in native js; do
    echo "== $(git log -1 --format=%h) $t $1 '$2' on ${3:-ee694b70}"
    bash scripts/escape-proof.sh --target $t "$1" "${3:-ee694b70}" "$2" 2>&1 | grep -aE '^Total|ESCAPE-PROOF|\("[^"]*"\) failed' | sed -E 's/^.*(\("[^"]*"\)) failed.*/  failed: \1/'
  done
}
# The tests of the mapping as they were: there the application changes the mapping it is handed. As they ended it can only change
# one of its own, and they pass on the code before too.
git checkout -q d1d86c78
prove src 'the mapping *'
git config user.name x; git config user.email x@localhost
git checkout -q 901105fd -- src/kernel_map_changed_by_the_application_test.mbt src/kernel_graph_changed_by_the_application_test.mbt src/write_takes_effect_whole_test.mbt
git commit -qm 'the new tests as they ended'
prove src 'the mapping *'
prove src 'the graph a controller*'
prove src 'timers set at once*'
prove src 'a timer: the context*'
prove src 'a write inside a write: those that wait*'
echo; echo "# nearest"
prove src/async_computations 'property-scope async lifecycle*'
prove src/runtime 'ComputationSourceMap Kahn sort*'
prove src 'a write inside a write: the context around it is refused while the hook runs'

echo; echo "# a hook that never gives way"; git checkout -q 901105fd
prove src 'a write inside a write: those that wait*' 7991870b
prove src 'timers set at once: also*' 7991870b

echo; echo "# a mapping of the application's own (N-248)"; git checkout -q fc38b513
prove src 'a mapping of the application*' 87702f60
prove src 'the mapping of the kernel*' 87702f60   # on js only: on native there is no such test
