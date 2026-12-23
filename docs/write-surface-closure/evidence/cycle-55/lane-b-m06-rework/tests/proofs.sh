#!/usr/bin/env bash
# The red and green runs of the four fixes, and the nearest test there was, as the entries under docs/escaped-defects give them.
# usage: proofs.sh <directory for the outputs>     (from the root of the repository, under the lock of the variants)
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
prove() { # name, package, commit, filter
  for t in native js; do
    echo "\$ bash scripts/escape-proof.sh --target $t $2 $3 '$4'"
    bash scripts/escape-proof.sh --target $t "$2" "$3" "$4" 2>&1 | grep -E '^\[fluxionlab|^Total|^ESCAPE|[Ee]rror' | cut -c1-430
  done > "$out/$1.txt"
}
out=$1
prove scope-nearest src/runtime 552a16fc 'business transaction scope: *'
prove scope-red src/runtime 552a16fc 'kept scope: *'
prove scope-green src/runtime 51ca2b1e 'kept scope: *'
prove cancelled-nearest src/runtime 51ca2b1e 'business transaction scope: *'
prove cancelled-red src/runtime 51ca2b1e 'cancelled in a business transaction: *'
prove cancelled-green src/runtime 2795fdfa 'cancelled in a business transaction: *'
prove action-nearest src 2795fdfa 'an action that writes to what belongs to a computation is refused'
prove action-red src 2795fdfa 'kept action context: *'
prove action-green src 1ac06b14 'kept action context: *'
prove sequence-nearest src/computations d88b944b '*reserve*'
prove sequence-red src/computations d88b944b 'sequence reservation: *'
prove sequence-green src/computations 235cec79 'sequence reservation: *'
