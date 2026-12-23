#!/usr/bin/env bash
# Facts the bases of the first part of batch A5 use. usage (repository root): facts.sh COMMIT
set -uo pipefail
R=$1
code() { git grep -n -E "$1" "$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$R://" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; }
face() { git grep -n -E "$1" "$R" -- '*pkg.generated.mbti' | sed "s/^$R://" | cut -c1-230; }
body() { git show "$R:$1" | awk -v a="$2" -v b="$3" 'NR>=a && NR<=b && /'"$4"'/ {printf "%s:%d:%s\n", "'"$1"'", NR, $0}'; }
echo "# $(git rev-parse --short=8 "$R")"
echo '## 1. where an output of a computation is applied, and with which last arguments the migration applies it'
code '(apply_computation_output|apply_migration_computation_output_in_tx|execute_compute_outcome_in_tx|apply_return_result_in_tx)\('
for p in src/migration/recompute_executor.mbt src/migration/keyset_batch.mbt; do
  git show "$R:$p" | awk -v p="$p" '/apply_migration_computation_output_in_tx\($/ && !/async fn/ {on=1} on && /^ *(false|is_prop_takeover &&.*|comp_manifest.computation_type != "Lookup"),?( *&&)?,?$/ {printf "%s:%d:%s\n", p, NR, $0} on && /^ *\) *$/ {on=0}'
done
echo '## 2. the branches of the two functions that apply ComputationOutput, and of the one that turns AsyncComputeOutcome into it'
body src/runtime/scheduler.mbt 1522 1644 'ComputationOutput::[A-Za-z]+(\([a-z_]+\))? =>'
body src/migration/recompute_executor.mbt 2647 2723 'ComputationOutput::[A-Za-z]+(\([a-z_]+\))? =>'
body src/async_computations/handle.mbt 294 358 'AsyncComputeOutcome::[A-Za-z]+(\(.*\))? =>'
echo '## 3. the variants in the interface files'
for p in runtime async_computations; do git show "$R:src/$p/pkg.generated.mbti" | awk -v p="$p" '/enum (ComputationOutput|AsyncComputeOutcome|AsyncReturnApplyResult) /{on=1} on{printf "src/%s/pkg.generated.mbti:%d:%s\n",p,NR,$0} /^}/{on=0}'; done
echo '## 4. how a handle reaches the scheduler: the entries, who calls them, where a scheduler is made'
face '^pub (async )?fn .*(::register_handle|::register_declared_handle|::register_computation|::register_declared_computation|Scheduler::new|Scheduler::new_with_schema|::resolve_schema_handles)\('
code '(register_handle|register_declared_handle|register_computation|register_declared_computation|resolve_schema_handles|Scheduler::new|Scheduler::new_with_schema)\('
echo '## 5. writes to the two private arrays of the registry, and to the private handles of the scheduler'
git show "$R:src/runtime/protocol.mbt" | grep -nE '(self\.)?(handles|needs_declaration)(\.push|:| :)' | sed 's/^/src\/runtime\/protocol.mbt:/'
git show "$R:src/runtime/scheduler.mbt" | grep -nE 'priv handles|handles: handles' | sed 's/^/src\/runtime\/scheduler.mbt:/'
echo '## 6. the owner of the contexts the scheduler runs a handle with'
code 'ComputationOwner::of_handle\('
echo '## 7. the methods of the context that write, and where each asks the rule (own_state_key asks it for the state of a computation)'
git show "$R:src/runtime/protocol.mbt" | awk '/^(pub )?(async )?fn(\[[A-Z]\])? /{f=NR; n=$0; sub(/\(.*/,"",n)} /self\.authorize_write\(|self\.own_state_key\(|\.require_own_timer\(/{t=$0; gsub(/^ +/,"",t); printf "src/runtime/protocol.mbt:%d\t%s\tline %d: %s\n", f, n, NR, substr(t,1,60)}'
echo '   the calls with the capability in the methods of the context, by the method that holds them'
git show "$R:src/runtime/protocol.mbt" | awk '/^(pub )?(async )?fn(\[[A-Z]\])? /{f=NR; n=$0; sub(/\(.*/,"",n)} n ~ /ComputationContext::/ && /@kernel\.Cap::mint\(\)|insert_entity_row_in_tx\(|insert_relation_link_in_tx\(/{printf "src/runtime/protocol.mbt:%d\t%s\tline %d\n", f, n, NR}'
echo '## 8. every place of src that tells the variants of ComputationOutput or AsyncComputeOutcome apart'
code '(ComputationOutput|AsyncComputeOutcome)::[A-Za-z]+(\([^)]*\))? *(=>|\|)|is (Some\()?(@runtime\.)?(ComputationOutput|AsyncComputeOutcome)::'
git show "$R:src/runtime/protocol.mbt" | awk '/^fn ComputationOutput::settled/{on=1} on && /=>/{printf "src/runtime/protocol.mbt:%d:%s\n",NR,$0} on && /^}/{on=0}'
echo '## 9. every place of src that tells the variants of AsyncReturnApplyResult apart, and who applies one'
code 'AsyncReturnApplyResult::[A-Za-z]+(\([^)]*\))? *(=>|\||$)|is (Some\()?AsyncReturnApplyResult::'
git show "$R:src/async_computations/handle.mbt" | awk '/^fn AsyncReturnApplyResult::settled/{on=1} on && /=>/{printf "src/async_computations/handle.mbt:%d:%s\n",NR,$0} on && /^}/{on=0}'
code '(\(entry\.def\.async_return\)|\(def\.async_return\)|apply_return_result_in_tx)\('
echo '## 10. which computations the migration calls asynchronous, where it leaves them to a handler, and every place it takes or runs a handle'
code 'let is_async =|comp_manifest\.is_async|let handle_opt = (meta\.)?handle_by_id|= handle\.[a-z_]+\(' | grep '^src/migration/'
echo '## 11. the exception of the rule for the columns of other declarations, and where a method takes such a column out of a patch'
code 'accepts_manual_value\(|owned_by_other\(|take_settled_values\(' | grep '^src/runtime/'
