#!/usr/bin/env bash
# Facts the bases of the first part of batch A7 use. usage (repository root): facts.sh COMMIT
set -uo pipefail
R=$1
code() { git grep -n -E "$1" "$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$R://" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; }
face() { git grep -n -E "$1" "$R" -- '*pkg.generated.mbti' | sed "s/^$R://" | cut -c1-330; }
echo "# $(git rev-parse --short=8 "$R")"
echo '## 1. the rows in the interface files, and what gives a Scheduler or a ComputationContext'
face '^pub (async )?fn (build_computation_handle|build_computation_handle_from_binding|ComputationRegistry::(build|register|registered|resolve)[a-z_]*|Controller::(register_[a-z_]*computation[a-z_]*|resolved_handles|initialize_scheduler_only|rebuild_context)|Scheduler::[a-z_]+|ComputationContext::new)\('
face '^pub type Computation(Binding)?Builder|^pub using @runtime \{type Computation(Binding)?Builder|^  outbox :'
echo '## 2. every place outside tests that calls or defines them'
code '(^|[^a-z_])(build_handle|build_handle_from_binding|build_handle_from_binding_unchecked|registered_handles|resolve_schema_handles|resolved_handles|initialize_scheduler_only|last_routed_candidate_count|last_routed_computation_ids|build_computation_handle|build_computation_handle_from_binding|register_factory|register_binding_factory|register_custom_factory|register_custom_binding_factory|register_computation_factory|register_computation_binding_factory|register_custom_computation_factory|register_custom_computation_binding_factory)\('
echo '## 3. the private tables of the registry, and the two counters of the scheduler'
git show "$R:src/runtime/protocol.mbt" | grep -nE '(factories|custom_factories|binding_factories|custom_binding_factories|handles|needs_declaration)( : (Map|Array)|\.(set|get|push|copy|contains)\(|\[idx\])|in self\.handles' | sed 's/^/src\/runtime\/protocol.mbt:/'
code 'last_propagation_routed_(candidates|ids)'
echo '## 4. every call of a writing method of the context in src/computations, with the four lines after it'
git grep -n -E -A4 'ctx\.(create_owned|update_owned|upsert_owned|delete_owned|atomic_|compare_and_set|set_owned|set_internal|lock_internal|ensure_group|schedule_timer|advance_external)[a-z_]*\(' "$R" -- 'src/computations/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$R://"
echo '## 5. the outputs with a content that src/computations makes, and the capability it mints'
code 'ComputationOutput::(Value|RecordPatch|EntityRecords|RelationLinks|AsyncScheduled)|Cap::mint\(\)' | grep '^src/computations/'
echo '## 6. auto_create_host and join_key on the way into a handle, and the branches of the rule'
code 'auto_create_host|join_key(=|~)' | grep -E '^src/computations/(computations|agg_common)\.mbt'
git show "$R:src/runtime/write_authorization.mbt" | grep -nE '^    \(?(EntityRows|RelationLinks|RecordColumns|GroupHost|GlobalValue|InternalState|Timer|ProcessFence|\()|^      (RelationLinks|GroupHost|Timer)|binding\.(auto_create_host|join_key|target|spec)|spec\.join_key|host_columns' | sed 's/^/src\/runtime\/write_authorization.mbt:/'
echo '## 7. the engine behind ManagedRuntime.outbox: its interface, its fields, its hook methods'
git show "$R:src/async_computations/pkg.generated.mbti" | grep -nE 'OutboxEngine' | cut -c1-200 | sed 's/^/src\/async_computations\/pkg.generated.mbti:/'
git show "$R:src/async_computations/outbox.mbt" | awk '/^pub struct OutboxEngine/{on=1} on{printf "src/async_computations/outbox.mbt:%d:%s\n",NR,$0} on&&/^}/{exit}'
code '^pub impl .* for OutboxEngine with|^impl (RuntimeHook|PiiErasureHook) with|^pub (async )?fn OutboxEngine::'
git show "$R:src/facade.mbt" | grep -nE 'OutboxEngine|outbox' | sed 's/^/src\/facade.mbt:/'
echo '## 8. the fields of the specs that name a callback, by type, and where src/computations looks a callback up'
git show "$R:src/core/pkg.generated.mbti" | awk '/^pub\(all\) (struct|enum) /{t=$3} /^  (callback_name|next_recompute_name|compute_[a-z]+_name) : /||(t=="CustomComputationSpec"&&/^  name : /){printf "src/core/pkg.generated.mbti:%d:%s.%s\n",NR,t,$1}'
code 'cbs\.get_[a-z_]+\(' | grep '^src/computations/'
