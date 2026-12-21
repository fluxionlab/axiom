#!/usr/bin/env bash
# Acceptor's follow-up README probes (cycle 40 lane A), after the advisor call.
# P5: what the second same-key CreateWorkspace dispatch (C2-01 A1) returns as latest_record("Workspace").
# P6: whether any Text column of any _InteractionEvent_ row in C2-05 contains the raw signing key.
# Each probe inserts an inspect(..., content="PROBE") so the test fails and prints the actual value.
# usage: probes2.sh <clone at the step commit>
set -u
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
cd "$1" || exit 2
run() {
  local name=$1 expr=$2
  git checkout -q -- README.mbt.md
  perl -0pi -e "$expr" README.mbt.md
  echo "## $name (README lines changed: $(git diff --numstat -- README.mbt.md | cut -f1,2 | tr '\t' '/'))"
  moon test --target native -p fluxionlab/axiom -F 'readme*' 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E 'Total tests|PROBE|^\+|^-|expect|actual|Diff' | head -12
  git checkout -q -- README.mbt.md
}
run "P5 C2-01 second dispatch latest_record" 's/\n  let _ = ctrl\.dispatch\(\n    "CreateWorkspace",/\n  let second = ctrl.dispatch(\n    "CreateWorkspace",/; s/(  assert_eq\(alpha\[0\]\.id\(\), ws1\.id\(\)\)\n)/$1  inspect(match second.latest_record("Workspace") { None => "none"; Some(_) => "some" }, content="PROBE")\n/'
run "P6 C2-05 raw signing key in event rows" 's/(  let studio_id = studio\.id\(\)\.unwrap\(\)\n)/$1  let ev_rows = rt.find_records(\@axiom.interaction_event_entity_name)\n  let ev_hits = ev_rows.map(fn(r) { r.fields.iter().filter(fn(kv) { match kv.1 { \@axiom.SqlValue::Text(s) => s.contains("sk-owner-private"); _ => false } }).count() })\n  inspect((ev_rows.length(), ev_hits), content="PROBE")\n/'
echo "## restored"
moon test --target native -p fluxionlab/axiom -F 'readme*' 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E 'Total tests'
git status --short
