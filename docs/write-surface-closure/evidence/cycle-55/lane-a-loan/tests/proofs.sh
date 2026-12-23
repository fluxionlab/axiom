#!/usr/bin/env bash
# The red and green runs of the four fixes, and the nearest test there was, as the entries under docs/escaped-defects give them.
# usage: proofs.sh <directory for the outputs>     (from the root of the repository, under the lock of the variants)
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
prove() { # name, commit, filter
  for t in native js; do
    echo "\$ bash scripts/escape-proof.sh --target $t src $2 '$3'"
    bash scripts/escape-proof.sh --target $t src "$2" "$3" 2>&1 | grep -E '^\[fluxionlab|^Total|^ESCAPE' | cut -c1-430
  done > "$out/$1.txt"
}
out=$1
prove loan-nearest 3a845e7a 'computation write events*'
prove loan-red 3a845e7a 'kept computation context: *'
prove loan-green 0631731a 'kept computation context: *'
prove timer-nearest 0631731a 'a computation on the database as a whole keeps several timers*'
prove timer-red 0631731a '*async_return*dispatch'
prove timer-green fe10764b '*async_return*dispatch'
prove cleanup-nearest fe10764b 'async task table late registration*'
prove cleanup-red fe10764b 'a definition registered while the engine waits*'
prove cleanup-green 0a3efcc5 'a definition registered while the engine waits*'
prove names-nearest 0c1529e9 'async task table late registration*'
prove names-red 0c1529e9 '*task table*named as a*'
prove names-green e0e917a9 '*task table*named as a*'
