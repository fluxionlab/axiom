#!/usr/bin/env bash
# Facts the bases of the first part of batch A10 use. usage (repository root): facts.sh COMMIT B7_DIR
#   B7_DIR  output directory of evidence/cycle-38/lane-b/b7/trace.sh on COMMIT
set -uo pipefail
R=$1; B7=$2; T=$(mktemp); H=docs/write-surface-closure/evidence/cycle-55/lane-d-a9a/handle-base.txt
code() { git grep -n -E "$1" "$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$R://" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; }
face() { git grep -n -E "$1" "$R" -- '*pkg.generated.mbti' | sed "s/^$R://" | cut -c1-420; }
body() { git show "$R:$1" | awk -v f="$1" -v s="$2" 'index($0,s)==1{on=1} on{printf "%s:%d:%s\n",f,NR,$0} on&&/^}/{exit}'; }
PURE='declared_async_computation|ComputationContext::declared_sequence|ComputationContext::own_timer|ComputationTarget::record_name|TimerScheduleRequest::new|not_computation_timer_sql|ComputationTimer::key|ComputationTimer::from_key|InternalStateSlot::family|output_write_error|ComputationTarget::of_binding_target|ERStorage::match_foreign_key_hosts|authorize_computation_write'
REST='ComputationContext::require_own_timer|ERStorage::clear_internal_state_in_tx|ERStorage::change_global_value_in_tx|ManagedRuntime::close'
SINK='\.(execute|query|begin_transaction)\(|_in_tx\(|\.(put|delete)\(|blob_store|Cap::mint|async |spawn'
echo "# $(git rev-parse --short=7 "$R")"
echo '## 1. the rows in the interface files'
face "^pub (async )?fn ($PURE|$REST)\(|^pub let external_process_settlement_prefix|^pub\(all\) struct ComputationTimer |^  fn keeps_tasks_of\("
echo '## 2. declared_computation_id: this commit, the baseline e225a67 (none = no output), then 8b7dec2'
face 'fn declared_computation_id'
git grep -n 'fn declared_computation_id' e225a67 -- '*pkg.generated.mbti'
echo '--'; git grep -n 'fn declared_computation_id' 8b7dec2 -- '*pkg.generated.mbti'
echo '## 3. bodies'
{ P=src/runtime/protocol.mbt; for n in declared_async_computation ComputationContext::declared_sequence ComputationContext::own_timer ComputationTarget::record_name TimerScheduleRequest::new ComputationTarget::of_binding_target; do body $P "pub fn $n("; done
P=src/runtime/write_authorization.mbt; body $P 'fn sequence_of_owner('; body $P 'pub fn output_write_error('; body $P 'pub fn authorize_computation_write('
P=src/storage/computation_timer_key.mbt; for n in ComputationTimer::key ComputationTimer::from_key not_computation_timer_sql; do body $P "pub fn $n("; done
P=src/storage/internal_state_key.mbt; body $P 'pub fn InternalStateSlot::family('; for n in escape_key_part unescape_key_part read_key_part read_key_number; do body $P "fn $n("; done
body src/storage/filtered_views.mbt 'pub fn ERStorage::match_foreign_key_hosts('; body src/storage/table_map.mbt 'fn merged_inputs_of('; } > "$T"
cat "$T"
echo '## 4. in the bodies of section 3: a statement, a write method, the object store, a minted capability, a started task (none = no output)'
grep -E "$SINK" "$T"; rm -f "$T"
echo '-- control: the same search in the two gated methods'
{ body src/storage/internal_state_key.mbt 'pub async fn ERStorage::clear_internal_state_in_tx('; body src/storage/global_state.mbt 'pub async fn ERStorage::change_global_value_in_tx('; } | grep -E "$SINK"
echo '## 5. the bodies that mint or ask, the trait method and its implementations'
body src/runtime/protocol.mbt 'pub fn ComputationContext::require_own_timer('; body src/runtime/write_authorization.mbt 'fn ComputationContext::authorize_write('
body src/facade.mbt 'pub async fn ManagedRuntime::close('; body src/runtime/controller.mbt 'pub fn Controller::driver('
code 'fn keeps_tasks_of\(|\.keeps_tasks_of\('
body src/async_computations/engine.mbt 'impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook with fn keeps_tasks_of('
echo '## 6. callers of the gated methods and of require_own_timer outside tests'
code '\.(clear_internal_state_in_tx|change_global_value_in_tx|require_own_timer)\('
echo '## 7. types of the derived handle base in the signatures (receivers are written Self)'
face "^pub (async )?fn ($PURE|$REST)\(|^  fn keeps_tasks_of\(" | while IFS= read -r l; do
  n=$(sed -E 's/^[^:]+:[0-9]+: *(pub )?(async )?fn ([A-Za-z_:]+)\(.*/\3/' <<< "$l"); s=${l#*"$n"}
  echo "$n: $(grep -oE '[A-Z][A-Za-z]+' <<< "$s" | sort -u | grep -xFf "$H" | paste -sd, -)"; done
echo "ComputationTimer in base: $(grep -cx ComputationTimer "$H")"
git show "$R:src/storage/pkg.generated.mbti" | awk '/^pub\(all\) struct ComputationTimer /{on=1} on{printf "src/storage/pkg.generated.mbti:%d:%s\n",NR,$0} on&&/^}/{exit}'
echo '## 8. the F-15 lists: lines that name one of these symbols (none = no output), and the public functions the climb from the minted capabilities reaches'
bash docs/write-surface-closure/evidence/cycle-42/lane-a/f15_lists.sh "$R" | grep -nE "$PURE|$REST|keeps_tasks_of|settlement_prefix|ComputationTimer"
grep -E "^($PURE|$REST)	|keeps_tasks_of" "$B7/functions.tsv"
grep -E "ComputationContext::require_own_timer|ManagedRuntime::close" "$B7/trace.tsv"
sed -n '1,/^private declarations/p' "$B7/summary.txt"
echo '## 9. the implementations of DatabaseDriver::close outside tests, searched as in section 4 (none = no output)'
for f in $(git grep -l -E 'DatabaseDriver for [A-Za-z]+ with fn close' "$R" -- 'src/*.mbt' ':!*test.mbt' | sed "s/^$R://"); do
  p=$(git show "$R:$f" | grep -E 'DatabaseDriver for [A-Za-z]+ with fn close'); echo "$f $p"; body "$f" "$p" | grep -E "$SINK"; done
