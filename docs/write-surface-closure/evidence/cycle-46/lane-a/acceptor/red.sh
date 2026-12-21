#!/usr/bin/env bash
# acceptor c46a: red on 04e0447 / green on da4a842 for the step's test groups, native and js
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
S=/private/tmp/claude-501/s/189661908435/scratchpad/c46a-acceptor
cd $S/w-da4a842
for t in native js; do
  for g in "src|async task table name key*" "src|async task table pin*" "src|async task table declared late registration*" "src|async task table late registration*" "src/migration|async task table between*"; do
    pkg=${g%%|*}; f=${g#*|}
    tag=$(echo "$f" | tr ' *' '__')
    { echo "### escape-proof --target $t $pkg 04e0447 '$f'"; bash scripts/escape-proof.sh --target $t $pkg 04e0447 "$f" 2>&1 | grep -E "^\[|passed|failed|ESCAPE|Total|test .* failed" | tail -40; } > $S/out/red-$t-$tag.txt 2>&1
    { echo "### moon test --target $t $pkg -f '$f' on da4a842"; moon test --target $t -p ${pkg#src/} -f "$f" 2>&1 | tail -3; } > $S/out/green-$t-$tag.txt 2>&1
  done
done
echo done
