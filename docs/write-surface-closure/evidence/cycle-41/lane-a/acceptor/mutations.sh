#!/usr/bin/env bash
# Cycle 41 lane A acceptor: the variants behind mutations-fix.txt, mutations-fixtures.txt and probe-fuzz-secret.txt.
# One-off evidence tool, not a gate. Run from the root of a git work tree whose HEAD has the src/ of ef32873; every
# variant is applied with mutate.py (exact text, must occur once) and undone with `git checkout -- src`.
# usage: bash mutations.sh <dir-of-mutate.py>
set -u
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
MU="python3 -I $1/mutate.py"
P=src/runtime/protocol.mbt
EP=src/async_computations/external_process_test.mbt
FZ=src/async_computations/managed_effects_generative_fuzz_test.mbt
show() { grep -E "failed:|Total tests|^Error" | sed -E 's/@fluxionlab[^ ]* FAILED/ FAILED/' | cut -c1-330; }
mut() { # name file old new pkg filter
  git checkout -q -- src; $MU "$2" "$3" "$4" || { echo "MUTATION $1 NOT APPLIED"; return; }
  echo "### $1"; moon test --target native "$5" -f "$6" 2>&1 | show; }
PIN='computation owner pinning*'

# --- the fix (D-11 (ii)(iii)); expected: each of M1-M6 fails at least one pinning test
mut M1-check-always-passes $P 'if !reported_target_is_declared(reported, declared, state_machine_owned) {' 'if false && !reported_target_is_declared(reported, declared, state_machine_owned) {' src/runtime "$PIN"
mut M2-target-asks-factory-handle-again $P 'impl ComputationHandle for PinnedHandle with fn target(self) {
  self.pinned.owned_copy()' 'impl ComputationHandle for PinnedHandle with fn target(self) {
  self.inner.target()' src/runtime "$PIN"
mut M3-target-returns-pinned-without-copy $P 'impl ComputationHandle for PinnedHandle with fn target(self) {
  self.pinned.owned_copy()' 'impl ComputationHandle for PinnedHandle with fn target(self) {
  self.pinned' src/runtime "$PIN"
mut M4a-factory-gets-callers-value $P 'let handle = self.build_handle_from_binding_unchecked(
    id,
    target.owned_copy(),' 'let handle = self.build_handle_from_binding_unchecked(
    id,
    target,' src/runtime "$PIN"
mut M5-reported-not-copied $P 'let reported = handle.target().owned_copy()' 'let reported = handle.target()' src/runtime "$PIN"
mut M6-with_owner_scope-no-copy $P '    active_owner: owner.map(fn(t) { t.owned_copy() }),' '    active_owner: owner,' src/runtime "$PIN"
# not required by the step's red-test list; printed to show what the tests do not cover
mut M7-id-forwarded $P 'impl ComputationHandle for PinnedHandle with fn id(self) {
  self.pinned_id' 'impl ComputationHandle for PinnedHandle with fn id(self) {
  self.inner.id()' src/runtime "$PIN"
mut M8-ctx-new-no-copy $P '    active_owner: active_owner.map(fn(t) { t.owned_copy() }),' '    active_owner,' src/runtime "$PIN"

# --- the two F-10 fixtures
mut F1-render-fixture-without-owned_properties $EP '    owned_properties=["retry_count", "held_credits", "refunded_credits"],
' '' src/async_computations 'ExternalProcess*'
mut F1b-same-v2_managed_effects_pg $EP '    owned_properties=["retry_count", "held_credits", "refunded_credits"],
' '' src/async_computations 'v2_managed_effects_pg*'
mut F2-fuzz-fixture-without-owned_properties $FZ '    owned_properties=["held_credits", "sla_fence", "sla_due_at", "secret_token"],
' '' src/async_computations 'managed_effects_generative_fuzz*'
mut F3-fuzz-sla-update-not-applied $FZ '  if iname == "UpdateFuzzJobSla" {
' '  if iname == "UpdateFuzzJobSla" {
    return @runtime.ComputationOutput::Skip
' src/async_computations 'managed_effects_generative_fuzz*'

# --- P1: after each create, the stored FuzzJob.secret_token equals the secret the oracle tracks
PROBE_OLD='      oracle.on_create_job(
        jid,
        aid,
        note,
        sec,'
PROBE_NEW='      let probe_rows = controller
        .find_records("FuzzJob")
        .filter(fn(r) { r.get("id") == Some(@driver.SqlValue::Text(jid)) })
      if probe_rows.length() != 1 {
        fail("PROBE: created job row count for " + jid)
      }
      if probe_rows[0].get("secret_token") != Some(@driver.SqlValue::Text(sec)) {
        fail("PROBE: stored secret_token differs from the secret the oracle tracks for " + jid)
      }
      oracle.on_create_job(
        jid,
        aid,
        note,
        sec,'
BACK_OLD='    match payload_obj.get("secret_tag") {
      Some(Json::String(tag)) =>
        patch.set("secret_token", @driver.SqlValue::Text("tok-sec-" + tag))'
BACK_NEW='    match payload_obj.get("secret_token") {
      Some(Json::String(tag)) =>
        patch.set("secret_token", @driver.SqlValue::Text(tag))'
mut P1-probe $FZ "$PROBE_OLD" "$PROBE_NEW" src/async_computations 'managed_effects_generative_fuzz*'
echo "### P1-neg (probe plus the create branch reading secret_token from the stored event payload)"
$MU $FZ "$BACK_OLD" "$BACK_NEW" && moon test --target native src/async_computations -f 'managed_effects_generative_fuzz (mulberry32*' 2>&1 | grep -o 'PROBE[^"]*' | head -1
mut P1-neg-without-probe $FZ "$BACK_OLD" "$BACK_NEW" src/async_computations 'managed_effects_generative_fuzz*'
git checkout -q -- src
