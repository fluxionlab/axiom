#!/usr/bin/env bash
# Facts the bases of batch A4b use. usage (repository root): facts.sh COMMIT
set -uo pipefail
R=$1; P=src/async_computations
code() { git grep -n -E "$1" "$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$R://" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; }
echo "# $(git rev-parse --short=7 "$R")"
echo '## 1. where a variant of the three outputs is named, and the two functions that apply them'
code '(AsyncComputeOutcome|AsyncReturnApplyResult)::[A-Z]|AsyncScheduled|IncrementalPlan::Async|[^_a-z](apply_return_result_in_tx|execute_compute_outcome_in_tx|tell_async_scheduled|notify_async_scheduled)\('
echo '## 2. the public methods and trait implementations of the engines and the worker; SQL = the body itself sends a statement (query or execute), by kind'
for f in engine scheduled_trigger external_process outbox managed_worker; do
  git show "$R:$P/$f.mbt" | awk -v f="$f" '
    function out(){ if(name!="") print f".mbt:"at"\t"name"\t"(sql==""?"-":sql) }
    /^\/\/\/\|/{out(); name=""; sql=""}
    /^pub (async )?fn (AsyncComputationEngine|ScheduledTriggerEngine|ExternalProcessEngine|OutboxEngine|ManagedWorker)::/{n=$0; sub(/^pub (async )?fn /,"",n); sub(/\(.*/,"",n); name=n; at=NR}
    /^pub impl .* with (async )?fn /{n=$0; sub(/^pub impl /,"",n); sub(/ with (async )?fn /," :: ",n); sub(/\(.*/,"",n); name=n; at=NR}
    name!="" && !/^ *\/\//{ if(/\.query\(/) sql=sql" query:"NR; if(/\.execute\(/) sql=sql" execute:"NR }
    END{out()}'
done
echo '## 3. the write methods of a context the application of a result calls'
code '(ctx|comp_ctx)\.(set_owned_global_value|update_owned_property|create_owned_entity|delete_owned_entity|create_owned_relation|delete_owned_relation)\(' | grep "$P/"
echo '## 4. the status of a task row, and what recompute_time_dependent hands on'
code '[^_a-z]mark_task_status_in_tx\(|clock_tick_event_record_name'
git show "$R:src/runtime/pkg.generated.mbti" | grep -nE 'recompute_time_dependent|Scheduler::propagate_with_async_hooks'
echo '## 5. the rows the bases of the handles name: class, and whether without a premise (population.md of the working tree)'
for r in $(seq -f 'TR-%03g' 11 18) $(seq -f 'TR-%03g' 22 38) TR-040 TR-041 TR-042; do
  awk -F' [|] ' -v k="| $r" '$1==k && NF==7 {print substr(k,3)"\t"$6"\t"($7 ~ /不带前提/ ? "不带前提" : "PREMISE")}' docs/write-surface-closure/population.md
done
