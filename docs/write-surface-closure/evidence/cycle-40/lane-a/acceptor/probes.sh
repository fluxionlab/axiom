#!/usr/bin/env bash
# Acceptor's own README probes (cycle 40 lane A). Each probe: fresh copy of
# README.mbt.md at the step commit, one perl substitution, run README tests on
# native, report pass/fail counts. usage: probes.sh <clone>
set -u
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
W=$1
cd "$W" || exit 2
run() {
  local name=$1 expr=$2
  git checkout -q -- README.mbt.md
  if [ -n "$expr" ]; then
    perl -0pi -e "$expr" README.mbt.md
    if git diff --quiet -- README.mbt.md; then echo "== $name: SUBSTITUTION DID NOT APPLY"; return; fi
  fi
  echo "== $name"
  git diff -U0 -- README.mbt.md | grep -E '^[-+][^-+]' | head -6
  moon test --target native -p fluxionlab/axiom -F 'readme*' 2>&1 | grep -E 'Total tests|FAILED|failed|Error|error' | head -12
}
run "P0 unmodified" ""
run "P1 C2-01 identity removed" 's/identity=Some\(\@axiom\.EntityIdentity::new\("ws_slug", \["slug"\]\)\),\n//'
run "P2 C2-01 check constraint removed" 's/check_constraints=\[\n.*?\n    \],\n//s'
run "P3 C2-02 blob threshold raised" 's/max_inline_bytes=32/max_inline_bytes=100000/'
run "P4 C2-06 event ids" 's/(  inspect\(explicit\.id\(\)\.unwrap\(\), content="inv_9f2c1b7e4d6a"\)\n)/$1  inspect(ctrl.find_records(\@axiom.interaction_event_entity_name).map(fn(r) { r.id().unwrap() }), content="PROBE")\n/'
git checkout -q -- README.mbt.md
