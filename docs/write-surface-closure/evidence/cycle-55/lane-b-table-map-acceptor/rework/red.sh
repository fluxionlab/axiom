#!/bin/bash
# red2.sh <repository> <empty directory>: the tests of the mapping on the red commit of the rework, and on the fix
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
git clone -q --shared "$1" "$2" && cd "$2" && ln -s "$1/node_modules" node_modules
echo "files of src changed by d389abb9 since 87702f60: $(git diff --name-only 87702f60 d389abb9 -- src | paste -sd' ' -)"
for c in d389abb9 22584916; do git checkout -q $c; for t in native js; do
  out=$(perl -e 'alarm 300; exec @ARGV' moon test --target $t src/kernel_map_changed_by_the_application_test.mbt 2>&1); echo "== $c $t: $(grep -a '^Total' <<<"$out")"
  grep -aoE '\("[^"]*"\) failed: [^ ]*|Error: \[[0-9]+\]|ConnectionFailed' <<<"$out" | sort -u | cut -c1-260 | sed 's/^/     /'
done; done
