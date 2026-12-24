#!/usr/bin/env bash
# The queries on src/ that the sentences of this step which count something rest on, run on a commit (default 3292a25a). One-off, not a gate.
# usage (repository root): premises.sh [COMMIT]
set -uo pipefail
R=${1:-3292a25a}; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; git archive "$R" src | tar -x -C "$T"; cd "$T" || exit 2
CODE=(--include='*.mbt' --exclude='*_test.mbt' --exclude='*_wbtest.mbt')
C=src/runtime/controller.mbt K=src/runtime/compliance.mbt P=src/runtime/post_commit.mbt G=src/runtime/pkg.generated.mbti
body() { awk -v n="$2" 'index($0,"fn " n "(") && /^(pub )?(async )?fn/ {on=1} on && /^\/\/\/\|/ {exit} on {print FILENAME":"NR": "$0}' "$1"; }
WRITE='(claim_dispatch_idempotency|finish_dispatch_idempotency|delete_dispatch_idempotency_entries|delete|delete_relation|update|update_relation_by_id)_in_tx\(|insert_entity_rows?_in_tx\(|insert_relation_link_in_tx\(|store\.(put|delete)\('
echo "commit $R"
echo; echo '## 1 ActionWriteContext: private fields, points of construction, where handlers are kept'
awk '/^pub struct ActionWriteContext/,/^}/' $C | grep -c '^  priv '; awk '/^pub struct ActionWriteContext/,/^}/' $C | grep -vc '^  priv '
grep -rnE 'ActionWriteContext = \{|ActionWriteContext::\{' "${CODE[@]}" src; grep -rnE 'action_handlers\.(get|set)\(' "${CODE[@]}" src
echo; echo '## 2 who calls the private functions a dispatch runs in'
grep -rnE '(execute_dispatch_attempt_in_tx(_inner)?|dispatch_with_post_commit_depth|dispatch_event_source_with_post_commit_depth|erase_subject_in_tx)\(' "${CODE[@]}" src
echo; echo '## 3 PostCommitContext: points of construction, who calls run_post_commit_handlers, who calls the phase'
grep -rnE 'PostCommitContext = \{|PostCommitContext::\{|run_post_commit_handlers\(|run_post_commit_phase\(' "${CODE[@]}" src
echo; echo '## 4 own calls of storage writes and of the blob store, in each private function'
for f in execute_dispatch_attempt_in_tx_inner dispatch_with_post_commit_depth dispatch_event_source_with_post_commit_depth erase_subject_in_tx reclaim_committed_external_blobs serialize_interaction_payload_json; do
  for p in $C $K; do body $p "Controller::$f" | grep -E "$WRITE" | sed "s/^/$f /"; done; done
echo 'raw .execute( and .query( in the three files:' "$(cat $C $K $P | grep -cE '\.(execute|query)\(')"
echo; echo '## 5 who serializes a payload, thus puts blobs'
grep -rnE '\.serialize_interaction_payload_json\(' "${CODE[@]}" src
echo; echo '## 6 each write method of ActionWriteContext: guard, storage call, the array its events go to'
for m in create_fact create_facts_batch update_fact delete_fact create_relation update_relation delete_relation atomic_increment atomic_compare_and_set; do
  body $C "ActionWriteContext::$m" | grep -E "derived_guard|atomic_[a-z_]*_in_tx\(|baseline_(if|after)|: +written,|$WRITE|self\.events" | sed "s/^/$m /"; done
body $C ActionWriteContext::write | grep -E 'self\.events'
echo; echo '## 7 contexts that only read: methods other than reads and the refusing dispatch'
grep -E '^pub (async )?fn (AfterDispatchContext|SideEffectContext)::' $G | grep -cvE '::(aggregate|count|current_isolation|dispatch|find_one|find_page|find_records|find_relations|get_global_value|hydrate_lookups|now_ms)\('
echo; echo '## 8 retention: propagation and deletion'
grep -nE 'propagate_with_async_hooks\(|delete_in_tx\(|delete_beyond_cap_window_in_tx\(|can_use_direct_window_cap_delete' src/runtime/retention.mbt
echo; echo '## 9 DerivedFieldGuard: checksum of its functions, with this commit and the ones of the last adjudication'
cd - >/dev/null; for r in "$R" de04ad1 7a7b9b8 0a81e35; do echo "$r $(git show "$r:src/runtime/protocol.mbt" | awk '/fn DerivedFieldGuard::/ {on=1} /^\/\/\/\|/ {on=0} on' | shasum | cut -c1-12)"; done
