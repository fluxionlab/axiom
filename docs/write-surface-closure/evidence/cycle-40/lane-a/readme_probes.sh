#!/usr/bin/env bash
# M-05 step (5) (cycle 40, lane A): probes and negative controls for the README units migrated to interaction dispatch
# (C2-01..C2-06). Each case edits README.mbt.md in place (python, one exact replacement), runs the named README test
# on native, prints the relevant lines and restores the file from git. Run from the repository root on a clean
# working tree whose README.mbt.md is the step commit's.
# usage: bash docs/write-surface-closure/evidence/cycle-40/lane-a/readme_probes.sh
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
F=README.mbt.md
edit() { # $1 old, $2 new (exact, must occur once)
  python3 -I - "$F" "$1" "$2" <<'EOF'
import sys
p, a, b = sys.argv[1:4]
s = open(p).read()
assert s.count(a) == 1, a
open(p, 'w').write(s.replace(a, b))
EOF
}
t() { # $1 test-name glob
  moon test --target native -p fluxionlab/axiom -F "$1" 2>&1 | grep -E 'PROBE|failed|FAILED|Total tests|expected|actual|^[-+]rec' | sed "s#$PWD/##g"
}
restore() { git checkout -- "$F"; git status --short -- "$F"; }

echo "## 1. C2-01a: the second CreateWorkspace dispatch with the same slug (converged by Entity.identity) carries no"
echo "##    Workspace mutation, so its created record is not observable from the DispatchResult"
edit '  let _ = ctrl.dispatch(
    "CreateWorkspace",
    @axiom.InteractionContext::new(
      payload=Map([
        ("slug", @axiom.SqlValue::Text("studio-alpha")),
        ("credit_balance", @axiom.SqlValue::Decimal(dec_100)),
      ]),
    ),
  )' '  let second = ctrl.dispatch(
    "CreateWorkspace",
    @axiom.InteractionContext::new(
      payload=Map([
        ("slug", @axiom.SqlValue::Text("studio-alpha")),
        ("credit_balance", @axiom.SqlValue::Decimal(dec_100)),
      ]),
    ),
  )
  println("PROBE second-dispatch Workspace mutations=\{second.final_records("Workspace").length()} latest_record_is_none=\{second.latest_record("Workspace") is None} first_id=\{ws1.id()}")'
t 'readme: open schema*'
restore

echo "## 2. C2-06b: ids drawn from the shared sequence (event rows and the automatic Invoice id)"
edit '  inspect(automatic.id().unwrap(), content="rec_3")' '  inspect(automatic.id().unwrap(), content="rec_3")
  for e in ctrl.find_records(@axiom.interaction_event_entity_name) {
    let name = e.get("interaction_name").unwrap().as_text().unwrap()
    println("PROBE event id=\{e.id().unwrap()} interaction=\{name}")
  }
  println("PROBE automatic invoice id=\{automatic.id().unwrap()}")'
t 'readme: application*'
restore

echo "## 3. C2-05a: the _InteractionEvent_ row of CreateStudioOwner does not hold the raw signing_key (payload item Secret)"
edit '  let studio_id = studio.id().unwrap()' '  let studio_id = studio.id().unwrap()
  for e in rt.controller.find_records(@axiom.interaction_event_entity_name) {
    let name = e.get("interaction_name").unwrap().as_text().unwrap()
    let mut raw = false
    let mut payload_text = ""
    for k, v in e.fields {
      match v.as_text() {
        Some(text) => {
          if text.contains("sk-owner-private") {
            raw = true
          }
          if k == "payload_json" {
            payload_text = text
          }
        }
        None => ()
      }
    }
    if name == "CreateStudioOwner" {
      println("PROBE event interaction=\{name} raw_key_in_any_text_column=\{raw} payload_json=\{payload_text}")
    }
  }'
t 'readme: v2.1 schema*'
restore

echo "## 4. negative control C2-01a: without Entity.identity on Workspace the convergence assertion fails"
edit '    identity=Some(@axiom.EntityIdentity::new("ws_slug", ["slug"])),' ''
t 'readme: open schema*'
restore

echo "## 5. negative control C2-01b: without the CheckConstraint the negative-credit dispatch succeeds and the assertion fails"
edit '    check_constraints=[
      @axiom.CheckConstraint::new(
        "ws_credit_non_negative",
        @axiom.ScalarExpr::gte(
          @axiom.ScalarExpr::col("credit_balance"),
          @axiom.ScalarExpr::int(0L),
        ),
      ),
    ],' ''
t 'readme: open schema*'
restore

echo "## 6. negative control C2-02a: with a large inline limit the seeded document is not offloaded and the blob assertion fails"
edit 'storage_mode=@axiom.StorageMode::ExternalBlobRef(max_inline_bytes=32),' 'storage_mode=@axiom.StorageMode::ExternalBlobRef(max_inline_bytes=4096),'
t 'readme: backward inference*'
restore

echo "## 7. restored: all README tests"
t 'readme*'
