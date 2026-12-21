#!/usr/bin/env bash
# Facts cited by the M-03 step (4) batch A adjudication (cycle 32). One-off, not a gate.
# Run from the repository root on the adjudication commit; reads only the working tree.
# usage: bash docs/write-surface-closure/evidence/cycle-32/premises.sh > docs/write-surface-closure/evidence/cycle-32/premises.txt
set -uo pipefail
run() { echo "\$ $*"; bash -c "$*"; echo "[exit $?]"; echo; }
NT="':!*_test.mbt' ':!*_wbtest.mbt'"

echo "## commit"
run "git rev-parse --short HEAD; git diff --stat 49bba66 HEAD -- src README.mbt.md | tail -1; echo src-diff-vs-49bba66-done"

echo "## (1) ActionWriteContext: fields private, one construction point, handlers keyed by interaction"
run "sed -n '72,73p' src/runtime/pkg.generated.mbti; sed -n '469,485p' src/runtime/controller.mbt"
run "git grep -nE 'ActionWriteContext = \{' HEAD -- 'src/*.mbt'"
run "git grep -nE 'action_handlers\.(get|set)\(' HEAD -- 'src/*.mbt' $NT"
run "git grep -nE 'execute_dispatch_attempt_in_tx(_inner)?\(' HEAD -- 'src/*.mbt' $NT"
run "sed -n '411p' src/runtime/pkg.generated.mbti; sed -n '3419,3422p' src/runtime/controller.mbt"

echo "## (2) ActionWriteContext write methods: body range, guard call, store or helper call (per-row facts of the group)"
run "for m in create_facts_batch delete_fact create_relation update_relation delete_relation atomic_increment atomic_compare_and_set; do s=\$(grep -nE \"^pub async fn ActionWriteContext::\$m\\(\" src/runtime/controller.mbt | cut -d: -f1); awk -v s=\$s -v m=\$m 'NR>=s { if (NR>s && /^\/\/\/\|/) {exit} if (!g && match(\$0, /derived_guard\.check_[a-z_]+/)) {g=substr(\$0,RSTART,RLENGTH)\" @\"NR} if (!k && match(\$0, /(self\.storage\.[a-z_]+_in_tx|insert_[a-z_]+_in_tx)\(/)) {k=substr(\$0,RSTART,RLENGTH-1)\" @\"NR} if (!v && /self\.events,/) {v=\"self.events @\"NR} e=NR } END {printf \"%s %d-%d guard=%s write=%s events=%s\n\", m, s, e-1, (g?g:\"NONE\"), (k?k:\"NONE\"), (v?v:\"NONE\")}' src/runtime/controller.mbt; done"

echo "## (3) Controller dispatch path (TR-130, TR-131; forwarded by TR-004, TR-005)"
run "sed -n '378p;380p' src/runtime/pkg.generated.mbti; sed -n '234,235p' src/pkg.generated.mbti"
run "grep -nE 'self\.controller\.dispatch(_internal)?\(' src/facade.mbt"
run "sed -n '3823,3827p;3853,3858p' src/runtime/controller.mbt"
run "sed -n '3875,3881p;3889p;3943,3946p' src/runtime/controller.mbt"
run "awk 'NR>=3209 && NR<=3778 && /Cap::mint\(\)|insert_entity_row_in_tx\(|propagate_with_async_hooks\(|run_phase1_hooks_and_propagate_once\(|erase_subject_in_tx\(|run_transactional_audit_callbacks_in_tx\(|hook\.before_commit\(|action_fn\(|acquire_admission_snapshot\(|evaluate_conditions\(|AdmissionDenied/ {print FILENAME\":\"NR\": \"\$0}' src/runtime/controller.mbt"
run "awk 'NR>=3862 && NR<=4122 && /run_post_commit_phase\(|maintain_entity_retention\(|reclaim_committed_external_blobs\(/ {print FILENAME\":\"NR\": \"\$0}' src/runtime/controller.mbt"
run "sed -n '3509,3512p;3524,3535p' src/runtime/controller.mbt"
run "sed -n '3377p;3394,3398p;3633,3638p;3654p' src/runtime/controller.mbt"
run "grep -nE 'schedule_erase_subject' src/runtime/pkg.generated.mbti"
run "awk 'NR>=2829 && NR<=2960 && /store\.put\(/ {print FILENAME\":\"NR\": \"\$0}' src/runtime/controller.mbt"
run "awk '/^pub struct AfterDispatchContext/,/^}/' src/runtime/pkg.generated.mbti; sed -n '412p' src/runtime/pkg.generated.mbti"
run "sed -n '837,870p' src/runtime/post_commit.mbt | grep -nE 'fn |run_post_commit_handlers|run_record_mutation_side_effects'"

echo "## (4) dispatch_event_source (TR-132; TR-143)"
run "sed -n '4224,4227p;4246,4258p' src/runtime/controller.mbt"
run "awk 'NR>=4214 && NR<=4640 && /Cap::mint\(\)|insert_entity_row_in_tx\(|propagate_with_async_hooks\(|run_phase1_hooks_and_propagate_once\(|hook\.before_commit\(|run_post_commit_phase\(|maintain_entity_retention\(|admission|evaluate_conditions|validate_payload|enforce_internal/ {print FILENAME\":\"NR\": \"\$0}' src/runtime/controller.mbt"
run "sed -n '4123,4130p;4161,4168p' src/runtime/controller.mbt"
run "sed -n '400,427p' src/runtime/post_commit.mbt | grep -nE 'depth|dispatch_event_source_with_post_commit_depth'"
run "git grep -nE 'dispatch_event_source_with_post_commit_depth\(' HEAD -- 'src/*.mbt' $NT"
run "sed -n '626p' src/runtime/pkg.generated.mbti; sed -n '233,238p' src/runtime/post_commit.mbt; git grep -nE ': PostCommitContext = \{|PostCommitContext::\{' HEAD -- 'src/*.mbt' $NT; sed -n '423p' src/runtime/pkg.generated.mbti; sed -n '683,684p' src/runtime/post_commit.mbt"

echo "## (5) erase_subject (TR-112; TR-144)"
run "sed -n '384p' src/runtime/pkg.generated.mbti; sed -n '2285,2291p' src/runtime/compliance.mbt"
run "awk 'NR>=2285 && NR<=2345 && /run_with_transaction_retry|erase_subject_in_tx\(|reclaim_committed_external_blobs\(|after_commit\(/ {print FILENAME\":\"NR\": \"\$0}' src/runtime/compliance.mbt"
run "awk 'NR>=1305 && NR<=2280 && /pii_bindings_for_subject|Cap::mint\(\)|propagate_with_async_hooks\(|run_phase1_hooks_and_propagate_once\(|notify_pii_erasure_hooks_with_context_in_tx\(|hook\.before_commit\(|match mode/ {print FILENAME\":\"NR\": \"\$0}' src/runtime/compliance.mbt"
run "awk 'NR>=1272 && NR<=1300 && /store\.delete|fn Controller::reclaim/ {print FILENAME\":\"NR\": \"\$0}' src/runtime/compliance.mbt"
run "awk '/^pub\(all\) enum PiiErasureMode/,/^}/' src/runtime/pkg.generated.mbti"
run "sed -n '429,450p' src/runtime/post_commit.mbt | grep -nE 'depth|self\.controller\.'"
run "git grep -nE 'erase_subject_in_tx\(' HEAD -- 'src/*.mbt' $NT"

echo "## (6) setup (TR-128, TR-129; TR-001 forwards to them)"
run "sed -n '437,438p' src/runtime/pkg.generated.mbti"
run "awk 'NR>=2079 && NR<=2160 && /before_setup|after_setup|storage\.setup|on_setup|initialize_all_with_async_hooks|with_hooked_transaction|setup_with_mode\(SetupMode|return|SkipInit|Attach/ {print FILENAME\":\"NR\": \"\$0}' src/runtime/controller.mbt"
run "sed -n '699,709p' src/facade.mbt"

echo "## (7) open-trait methods that hand out only the kernel's transaction (HX-063-HX-065, HX-071, HX-072, HX-075)"
run "awk 'NR>=861 && NR<=920' src/runtime/pkg.generated.mbti | grep -nE 'TransactionConn' "
run "grep -nE '^pub\(open\) trait (AsyncTaskLifecycleHook|PiiErasureHook|RuntimeHook) ' src/runtime/pkg.generated.mbti; grep -nE '^  async fn (on_sync_output_produced|on_async_scheduled|on_mutations_propagated|on_erase_subject|on_erase_subject_with_context|before_commit)\(Self, &@driver\.TransactionConn' src/runtime/pkg.generated.mbti"
run "awk 'NR>=321 && NR<=330' src/runtime/pkg.generated.mbti | sed -n '/^pub(all) enum ComputationTarget/,/^}/p'"
run "awk '/^pub\(all\) struct PiiErasureHookContext/,/^}/' src/runtime/pkg.generated.mbti"
run "git grep -nE '\.(on_sync_output_produced|on_async_scheduled|on_mutations_propagated|on_erase_subject|on_erase_subject_with_context|before_commit)\(' HEAD -- 'src/runtime/*.mbt' $NT"
run "sed -n '413p;420p;421p' src/runtime/pkg.generated.mbti"

echo "## (8) own writes of TR-131, TR-132, TR-112 against appendix A (cycle-32 advisor review)"
echo "# Appendix A rows (positions on 0a81e35) in the three files, grouped by their enclosing declaration; then the same"
echo "# calls on this tree inside each private enclosing function (body: declaration line to the next ///| marker)."
run "git show de04ad1:docs/write-surface-closure/population.md | awk 'NR>=987 && NR<=1385' | grep -E '^\| \`src/runtime/(controller|compliance|post_commit)\.mbt' | awk -F'|' '{print \$5\" <-\"\$4\"@\"\$2}' | sed 's/  */ /g' | sort"
run "for f in execute_dispatch_attempt_in_tx_inner dispatch_event_source_with_post_commit_depth erase_subject_in_tx reclaim_committed_external_blobs serialize_interaction_payload_json; do for p in src/runtime/controller.mbt src/runtime/compliance.mbt; do s=\$(grep -nE \"^(pub )?(async )?fn Controller::\$f\\(\" \$p | cut -d: -f1); [ -n \"\$s\" ] && awk -v s=\$s -v f=\$f -v p=\$p 'NR>=s { if (NR>s && /^\/\/\/\|/) {exit} if (/(self\.storage|storage)\.(claim_dispatch_idempotency|finish_dispatch_idempotency|delete_dispatch_idempotency_entries|delete|delete_relation|update|update_relation_by_id)_in_tx\(|insert_entity_rows?_in_tx\(|insert_relation_link_in_tx\(|store\.(put|delete)\(/) print f\" \"p\":\"NR\": \"\$0 }' \$p; done; done; true"
echo "# raw .execute( / .query( outside storage and driver in the three files (appendix A S3/S4): expected none"
run "grep -nE '\.(execute|query)\(' src/runtime/controller.mbt src/runtime/compliance.mbt src/runtime/post_commit.mbt | wc -l"

echo "## (9) after-dispatch handlers and record-mutation side effects: what their contexts expose"
run "grep -nE '^pub (struct|(async )?fn|impl) [^(]*(AfterDispatchContext|SideEffectContext)\\b' src/runtime/pkg.generated.mbti"
run "grep -nE 'AfterDispatchContext|SideEffectContext' src/runtime/pkg.generated.mbti | grep -nE '^[0-9]+:pub (async )?fn (AfterDispatchContext|SideEffectContext)::' | wc -l; grep -nE '^pub (async )?fn (AfterDispatchContext|SideEffectContext)::' src/runtime/pkg.generated.mbti | grep -vE '::(aggregate|count|current_isolation|dispatch|find_one|find_page|find_records|find_relations|get_global_value|hydrate_lookups|now_ms)\(' | wc -l"
run "sed -n '208,222p' src/runtime/post_commit.mbt"
run "grep -nE 'after_dispatch_handlers\.get\(' src/runtime/controller.mbt; grep -nE 'run_record_mutation_side_effects\(|hook\.after_commit\(|^async fn Controller::run_post_commit_phase' src/runtime/post_commit.mbt"
run "sed -n '412p;424p;426p;909p' src/runtime/pkg.generated.mbti"

echo "## (10) erase_subject_in_tx: rows selected by the subject id beyond the @pii bindings (TR-112)"
run "sed -n '1518,1537p' src/runtime/compliance.mbt"
run "sed -n '1547,1560p;1576,1600p' src/runtime/compliance.mbt"
run "sed -n '1725,1738p;1919,1924p;1970,1980p;2024,2030p' src/runtime/compliance.mbt"
run "sed -n '2196,2240p' src/runtime/compliance.mbt"
run "sed -n '614,617p' src/runtime/compliance.mbt"

echo "## (11) event-source row data: payload keys copied by the entity's column map, which holds inline foreign keys (TR-132, TR-143)"
run "sed -n '4155,4164p' src/runtime/controller.mbt"
run "sed -n '2470,2486p' src/storage/table_map.mbt"
run "sed -n '1991,2017p' src/runtime/protocol.mbt | grep -nE 'fn |is_derived_entity|derived_fields'"
