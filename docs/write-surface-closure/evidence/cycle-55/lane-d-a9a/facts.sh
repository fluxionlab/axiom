#!/usr/bin/env bash
# Facts the bases of the first part of batch A9 use. usage (repository root): facts.sh COMMIT HANDLE_TYPES
#   HANDLE_TYPES  output of evidence/cycle-6/derive/handle_types.py --derived, one type per line
set -uo pipefail
R=$1; H=$2; T=$(mktemp)
code() { git grep -n -E "$1" "$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$R://" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; }
face() { git grep -n -E "$1" "$R" -- '*pkg.generated.mbti' | sed "s/^$R://" | cut -c1-330; }
body() { git show "$R:$1" | awk -v f="$1" -v s="$2" 'index($0,s)==1{on=1} on{printf "%s:%d:%s\n",f,NR,$0} on&&/^}/{exit}'; }
FNS='task_table_collision|table_name_key|canonical_target_properties|authorize_computation_write|internal_state_key|internal_state_key_sql|internal_state_namespace|decode_internal_state_key|schema_declares_async_computation_on'
echo "# $(git rev-parse --short=7 "$R")"
echo '## 1. the rows in the interface files'
face "^pub (async )?fn (($FNS)|ComputationOwner::of_[a-z]+|ComputationTarget::owned_copy|ComputationContext::take_recorded_events|Schema::accepts_manual_value|ManagedRuntime::settle_external_process|Controller::register_declared_computation|ComputationRegistry::register_declared_handle|AsyncComputationEngine::attach|ERStorage::clear_internal_state_in_tx)\("
face '^pub\(all\) (struct|enum) (ComputationOwner|ComputationWriteRequest|InternalStateFamily|InternalStateSlot|RealTimePart) |^  OlderInternalState'
echo '## 2. absent: the free clear_internal_state_in_tx, and an implementation of the lifecycle hook (none = no output)'
face '^pub (async )?fn clear_internal_state_in_tx|^pub impl .*AsyncTaskLifecycleHook'
echo '-- on the baseline e225a67'
git grep -n -E '^pub (async )?fn clear_internal_state_in_tx|^pub impl .*AsyncTaskLifecycleHook' e225a67 -- '*pkg.generated.mbti'
echo '## 3. bodies'
body src/facade.mbt 'pub async fn ManagedRuntime::settle_external_process('
body src/runtime/controller.mbt 'pub fn Controller::register_declared_computation('
body src/runtime/protocol.mbt 'pub fn ComputationRegistry::register_declared_handle('
body src/async_computations/engine.mbt 'pub fn AsyncComputationEngine::attach('
P=src/async_computations/ddl.mbt
{ body $P 'pub fn table_name_key('; body $P 'pub fn task_table_collision('; body $P 'fn other_table_names('; body $P 'fn collision_with_tables('
body src/core/open_schema.mbt 'pub fn canonical_target_properties('; body src/core/schema.mbt 'pub fn Schema::accepts_manual_value('; body src/core/schema.mbt 'fn derived_field_cache_key('
P=src/runtime/protocol.mbt; body $P 'pub fn schema_declares_async_computation_on('; body $P 'pub fn declared_async_computation('; body $P 'pub fn ComputationTarget::owned_copy('; body $P 'pub fn ComputationContext::take_recorded_events('
P=src/runtime/write_authorization.mbt; for n in of_binding of_handle of_sequence; do body $P "pub fn ComputationOwner::$n("; done; body $P 'pub fn authorize_computation_write('
P=src/storage/internal_state_key.mbt; for n in internal_state_namespace internal_state_key internal_state_key_sql decode_internal_state_key; do body $P "pub fn $n("; done; } > "$T"
cat "$T"
echo '## 4. in the bodies of section 3 from table_name_key on: a statement, a write method, the object store, a minted capability, a started task (none = no output)'
grep -E '\.(execute|query|begin_transaction)\(|_in_tx\(|\.(put|delete)\(|blob_store|Cap::mint|async |spawn' "$T"; rm -f "$T"
echo '## 5. callers outside tests'
code "(^|[^a-z_.])($FNS)\(|ComputationOwner::of_[a-z]+\(|\.owned_copy\(|\.take_recorded_events\(|\.accepts_manual_value\(|\.register_declared_(computation|handle)\("
echo '## 6. types of the derived handle base that the signatures or payloads of these symbols name'
echo "base: $(wc -l < "$H" | tr -d ' ') types"
face "^pub (async )?fn (($FNS)|ComputationOwner::of_[a-z]+|ComputationTarget::owned_copy|ComputationContext::take_recorded_events|Schema::accepts_manual_value)\(" | while IFS= read -r l; do
  n=$(sed -E 's/^[^:]+:[0-9]+:pub fn ([A-Za-z_:]+)\(.*/\1/' <<< "$l"); s=${l#*"$n"}
  echo "$n: $(grep -oE '[A-Z][A-Za-z]+' <<< "$s" | sort -u | grep -xFf "$H" | paste -sd, -)"; done
for t in ComputationOwner ComputationTarget ComputationWriteRequest InternalStateFamily InternalStateSlot RealTimePart StorageError DriverError EntityToTableMap RecordMutationEvent; do echo "$t in base: $(grep -cx "$t" "$H")"; done
echo '## 7. what the three F-15 lists of cycle 42 say of these symbols (a call of one of them on a listed line does not make it a member; the variants of the three output enums are none of them)'
bash docs/write-surface-closure/evidence/cycle-42/lane-a/f15_lists.sh "$R" | grep -nE "($FNS)\(|of_(binding|handle|sequence)|owned_copy|take_recorded|accepts_manual|ComputationWriteRequest|InternalState|RealTimePart|OlderInternal|register_declared|attach\(" | cut -c1-260
echo '## 8. resolving a declared handle, the hooks of the controller, the scopes of the scheduler, the entrances an owner value goes through'
git show "$R:src/runtime/protocol.mbt" | awk '/fn ComputationRegistry::resolve_schema_handles\(/{on=1} on&&/needs_declaration|declared_async_computation|raise RuntimeError::Unsupported|PinnedHandle::\{|pinned(_id)?: |in self.handles/{printf "src/runtime/protocol.mbt:%d:%s\n",NR,$0} on&&/^}/{exit}'
code 'async_hooks\.push|async_hooks : Array|struct ControllerBoundHook|pinned_id : |authorize_output_write\($|ComputationOwner::of_handle'
face 'ComputationOwner'
echo '## 9. every place that asks the rule'
code 'authorize_computation_write\('
echo '## 10. statements, minted capabilities and async functions in the two files the pure functions live in, and the tables an engine was attached to'
for f in src/runtime/write_authorization.mbt src/storage/internal_state_key.mbt; do git show "$R:$f" | grep -nE '\.(execute|query)\(|_in_tx\(|Cap::mint|async ' | sed "s#^#$f:#"; done
git show "$R:src/async_computations/engine.mbt" | grep -nE 'self\.bound\b|self\.bound_entry\(' | sed 's#^#src/async_computations/engine.mbt:#'
echo '## 11. every line of src, tests included, that names schema_declares_async_computation_on'
git grep -n 'schema_declares_async_computation_on' "$R" -- src | sed "s/^$R://"
echo '## 12. the synchronous functions cannot reach a sink: the sinks and the declarations they are made of, and those of them that are not async (none = no output)'
S='^pub (async )?fn ERStorage::[a-z_]+\(Self, @kernel.Cap, &@driver|^  (async )?fn (execute|query|put|delete)\('
face "$S" | wc -l; face "$S" | grep -v 'async fn'
echo '-- code outside tests that would run an async function from one that is not (none = no output)'
code '%async\.|run_async|async_run|with_event_loop'
echo '-- control for the search of section 4: its hits in ERStorage::clear_internal_state_in_tx'
body src/storage/internal_state_key.mbt 'pub async fn ERStorage::clear_internal_state_in_tx(' | grep -E '\.(execute|query|begin_transaction)\(|_in_tx\(|Cap::mint|async '
