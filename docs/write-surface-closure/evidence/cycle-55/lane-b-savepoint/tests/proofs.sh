#!/usr/bin/env bash
# The red and green runs of the fixes, and the nearest tests there were, as the entries under docs/escaped-defects give them.
# usage: proofs.sh <directory for the outputs>     (from the root of the repository, under the lock of the variants)
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
prove() { # name, package, commit, filter
  for t in native js; do
    echo "\$ bash scripts/escape-proof.sh --target $t $2 $3 '$4'"
    bash scripts/escape-proof.sh --target $t "$2" "$3" "$4" 2>&1 | grep -E '^\[fluxionlab|^Total|^ESCAPE|[Ee]rror' | cut -c1-430
  done > "$out/$1.txt"
}
out=$1
prove savepoint-nearest src/runtime 1a72a1b9 'kept scope: *'
prove savepoint-red src/runtime 1a72a1b9 'savepoint scope: *'
prove savepoint-green src/runtime dce6fa90 'savepoint scope: *'
prove read-red src/runtime fd866899 'running read: *'
prove read-green src/runtime b7c9f6ca 'running read: *'
prove dispatch-before src/runtime 1a72a1b9 'running dispatch: *'
prove dispatch-after src/runtime dce6fa90 'running dispatch: *'
prove commit-nearest src/driver 1a72a1b9 'single-process multi-task non-blocking PG lock wait*'
prove commit-red-driver src/driver 1a72a1b9 'commit: *'
prove commit-red-runtime src/runtime 1a72a1b9 'lost commit: *'
prove commit-green src/driver 7069623a 'commit: *'
prove commit-green-runtime src/runtime 7069623a 'lost commit: *'
