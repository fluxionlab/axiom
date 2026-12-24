#!/usr/bin/env bash
# Facts the bases of batch A2b use. usage (repository root): facts.sh COMMIT
set -uo pipefail
R=$1; P=src/async_computations
code() { git grep -n -E "$1" "$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$R://" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; }
# Every line of the declarations of FILE that writes, asks another package with a capability, or hands on to one that does, under its declaration.
marks() { git show "$R:$1" | awk -v f="$1" -v from="$2" -v to="$3" '
  /^(pub )?(async )?fn |^(pub )?impl .* with /{head=NR": "$0; shown=0}
  NR<from||NR>to||/^ *\/\//{next}
  /\.(execute|query)\(|"(UPDATE|DELETE FROM|INSERT INTO) |\) UPDATE "|(compare_and_set_record|set_global_value|propagate_mutations|propagate_mutations_with_phase1|notify_before_commit|cancel_scheduled_trigger_by_key|upsert_scheduled_trigger)_in_tx\(|advance_external_process_fence\(|controller\.dispatch[a-z_]*\(|spec\.host_entity,|proc\.host_entity,/{
    if(!shown){print f":"head; shown=1} print "\t:"NR"\t"$0}'; }
echo "# $(git rev-parse --short=7 "$R")"
echo '## 1. the drain and everything between the claim and it (scheduled_trigger.mbt), by declaration'
marks $P/scheduled_trigger.mbt 1490 4850
echo '## 2. on_schedule_timer and the two functions it writes with'
marks $P/scheduled_trigger.mbt 380 575; marks $P/scheduled_trigger.mbt 1070 1105
echo '## 3. the external process hook'
marks $P/external_process.mbt 1105 1325
echo '## 4. the cleanup and the two reads (engine.mbt)'
marks $P/engine.mbt 895 956; marks $P/engine.mbt 1375 1770
echo '## 5. handle.mbt: id and resolve_target_ids (none = no output)'
marks $P/handle.mbt 396 400; marks $P/handle.mbt 488 527
echo '## 6. where these functions are called or named outside tests'
code '(\.|[^A-Za-z_:])(drain_due_triggers|poll_triggers_once|tick_once|cleanup_async_tasks|cleanup_single_task_table_in_tx|list_tasks|find_task|resolve_target_hosts)\('
code '\.(on_schedule_timer|after_propagation_before_finalize|resolve_target_ids|register_computation|register_declared_computation|register_handle|register_declared_handle)\('
echo '## 7. who makes a context that may advance a fence, and who gives a pinned handle its id'
code 'allow_external_process_fence|pinned_id'
echo '## 8. where the id of a handle is read, where a scheduler is made, and who makes a phase 1 context'
code '(^|[^A-Za-z_.])(handle|h|inner|core|self\.inner|self\.core)\.id\(\)|Scheduler::new(_with_schema)?\(|for_runtime_hook\(|resolve_schema_handles\('
