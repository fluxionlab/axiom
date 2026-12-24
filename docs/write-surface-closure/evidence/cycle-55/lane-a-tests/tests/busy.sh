#!/usr/bin/env bash
# Runs the eight files on a machine made slow: the tests at background priority, next to busy loops of the same priority.
# Whoever else tests on this machine goes first.
# usage: busy.sh <repository> <commit> <empty directory to use> <rounds>     (under the lock of the variants)
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 commit=$2 dir=$3 rounds=$4
git clone -q --shared "$repo" "$dir" && cd "$dir" && git checkout -q "$commit" || exit 9
ln -s "$repo/node_modules" node_modules
R=src/runtime/business_transaction
sets=("src/computation_context_kept_test.mbt src/action_context_kept_test.mbt" src/computations/sequence_reserve_transaction_test.mbt
  "${R}_cancelled_test.mbt ${R}_running_dispatch_test.mbt ${R}_running_read_test.mbt ${R}_savepoint_scope_test.mbt ${R}_scope_kept_test.mbt")
for t in native js; do for s in "${sets[@]}"; do moon test --target $t --build-only $s > .git/out 2>&1 || { cat .git/out; exit 8; }; done; done
hogs=()
trap 'kill "${hogs[@]}" 2>/dev/null' EXIT
for _ in $(seq $((3 * $(sysctl -n hw.perflevel1.logicalcpu)))); do taskpolicy -b yes > /dev/null & hogs+=($!); done
sleep 5
for i in $(seq "$rounds"); do for t in native js; do for s in "${sets[@]}"; do
  from=$(date +%s)
  taskpolicy -b moon test --target $t $s > .git/out 2>&1
  echo "== $i $t: $(grep -a '^Total' .git/out)  $(($(date +%s) - from)) s, load $(sysctl -n vm.loadavg | cut -d' ' -f2)"
  grep -a '^\[fluxionlab.* failed' .git/out | cut -c1-330
done; done; done
