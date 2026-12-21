#!/usr/bin/env bash
# Acceptor's own discrimination run for src/runtime/test_writer_test.mbt after the bodies were moved (cycle 40 lane A).
# Each mutation edits the moved body in src/runtime/test_writer.mbt, runs the test file on native and js, restores.
# usage: tw_mutations.sh <clone at the step commit>
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
cd "$1" || exit 2
F=src/runtime/test_writer.mbt
run() {
  echo "## $1"
  for t in native js; do
    moon test --target $t -p fluxionlab/axiom/runtime -F 'test-support writer*' 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E 'Total tests|FAILED' | sed "s/^/[$t] /"
  done
}
mut() {
  git checkout -q -- $F
  perl -0pi -e "$2" $F
  if git diff --quiet -- $F; then echo "## $1: SUBSTITUTION DID NOT APPLY"; return; fi
  git diff -U0 -- $F | grep -E '^[-+][^-+]'
  run "$1"
}
run "unmodified"
mut "M1 update_fact writes an empty patch" 's/(update_in_tx\(\n\s+\@kernel\.Cap::mint\(\),\n\s+tx,\n\s+entity_name,\n\s+match_exp,\n\s+)patch,/${1}Map([]),/'
mut "M2 delete_relation swaps source and target" 's/(delete_relation_in_tx\(\n\s+\@kernel\.Cap::mint\(\),\n\s+tx,\n\s+relation_name,\n\s+)source_id,\n(\s+)target_id,/${1}target_id,\n${2}source_id,/'
mut "M3 create_relation drops the properties" 's/(insert_relation_link_in_tx\(\n\s+self\.storage,\n\s+tx,\n\s+relation_name,\n\s+source_id,\n\s+target_id,\n\s+)properties,/${1}Map([]),/'
git checkout -q -- $F
run "restored"
