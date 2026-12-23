#!/usr/bin/env bash
# What a change of the six arrays in the schema itself does to the mapping of the kernel and to what it writes.
# usage (repository root): bash schema-changed.sh <commit> <empty directory to use>
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$PWD; git clone -q --shared "$repo" "$2" && cd "$2" && git checkout -q "$1" && ln -s "$repo/node_modules" node_modules || exit 9
cat "$repo/docs/write-surface-closure/evidence/cycle-55/lane-b-table-map/probes/schema-changed_test.mbt.txt" >> src/kernel_map_changed_by_the_application_test.mbt
for t in native js; do echo "== $(git log -1 --format=%h) $t"; moon test --target $t src/kernel_map_changed_by_the_application_test.mbt -f 'zz *' 2>&1 | grep -aE '^ZZ|^Total|Error' | cut -c1-600; done
