#!/bin/bash
# variants.sh <repository> <commit> <variant.py> <empty directory> <variant>...   A time limit per run; what is left running of this clone is ended by its id.
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 commit=$2 py=$3 dir=$4; shift 4
git clone -q --shared "$repo" "$dir" && cd "$dir" && git checkout -q "$commit" || exit 9
dir=$PWD; ln -s "$repo/node_modules" node_modules
for v in "$@"; do
  git checkout -q -- src; [ "$v" = none ] || python3 -B "$py" "$v" || continue
  for t in native js; do for f in src/kernel_graph_changed_by_the_application_test.mbt src/write_takes_effect_whole_test.mbt src/runtime/computation_write_whole_wbtest.mbt; do
    case $v:$f in A[12]-*:*whole*) continue;; A[12]-*:*) ;; none:*) ;; *:*graph*) continue;; esac
    out=$(perl -e 'alarm 200; exec @ARGV' moon test --target $t $f 2>&1); code=$?
    for p in $(pgrep -f "$dir/_build/"); do kill -9 $p 2>/dev/null && echo "   ended what was left: $p"; done
    total=$(grep -aE '^Total' <<<"$out" || { [ $code -ge 128 ] && echo 'does not end' || echo "does not compile $code"; })
    echo "== $v $t $(basename $f .mbt): $total"
    grep -aoE '\("[^"]*"\) failed|Error: \[[0-9]+\]' <<<"$out" | sort -u | sed 's/^/     /'
  done; done
done
