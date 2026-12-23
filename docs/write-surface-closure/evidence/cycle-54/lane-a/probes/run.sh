#!/usr/bin/env bash
# A rebuild and the patch a computation returned: what is written when the application changes the patch after the write rule has been asked.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-54/lane-a/probes/run.sh <commit> <scratch dir>
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH" NODE_PATH="$PWD/node_modules"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
P=$PWD/docs/write-surface-closure/evidence/cycle-54/lane-a/probes; T=$2/probe-$1
rm -rf "$T"; mkdir -p "$T"; git archive "$1" | tar -x -C "$T"; cp "$P/patch_alias_wbtest.mbt.txt" "$T/src/migration/zz_patch_alias_wbtest.mbt"; cd "$T" || exit 2
{ echo "# src/ of $1; id:fact:code of the rows of Out after the migration"
  for t in native js js js; do echo "== $t"; moon test --target $t src/migration/zz_patch_alias_wbtest.mbt 2>&1 | grep -E '^ZZ|^Total|rror' ; done; } > "$P/patch-alias.txt"
