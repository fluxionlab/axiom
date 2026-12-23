#!/bin/bash
# red.sh <repository> <empty directory>: the red commits as they are, and the head
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
git clone -q --shared "$1" "$2" && cd "$2" && ln -s "$1/node_modules" node_modules
echo "product code of d1d86c78 against ee694b70: $(git diff --name-only ee694b70 d1d86c78 -- src | grep -v '_test.mbt\|_wbtest.mbt' | wc -l | tr -d ' ') files; of 6e7fb49e against 7991870b: $(git diff --name-only 7991870b 6e7fb49e -- src | grep -v '_test.mbt\|_wbtest.mbt' | wc -l | tr -d ' ') files"
for c in d1d86c78 6e7fb49e 87702f60; do git checkout -q $c
 for t in native js; do for f in src/kernel_map_changed_by_the_application_test.mbt src/kernel_graph_changed_by_the_application_test.mbt src/write_takes_effect_whole_test.mbt; do
  [ -f $f ] || continue
  out=$(perl -e 'alarm 300; exec @ARGV' moon test --target $t $f 2>&1); echo "== $c $t $(basename $f .mbt): $(grep -a '^Total' <<<"$out" || echo "no total, $?")"
  grep -aoE '\("[^"]*"\) failed: [^ ]*|Error: \[[0-9]+\]|ConnectionFailed' <<<"$out" | sort -u | sed 's/^/     /'
 done; done; done
