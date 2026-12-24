#!/usr/bin/env bash
# Facts the bases of batch A6b use. usage (repository root): facts.sh COMMIT B7_DIR
#   B7_DIR  output directory of evidence/cycle-38/lane-b/b7/trace.sh on COMMIT
set -uo pipefail
R=$1; B7=$2; H=docs/write-surface-closure/evidence/cycle-55/lane-d-a9a/handle-base.txt
code() { git grep -n -E "$1" "$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$R://" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; }
face() { git grep -n -E "$1" "$R" -- '*pkg.generated.mbti' | sed "s/^$R://" | cut -c1-420; }
body() { git show "$R:$1" | awk -v f="$1" -v s="$2" 'index($0,s)==1{on=1} on{printf "%s:%d:%s\n",f,NR,$0} on&&/^}/{exit}'; }
SINK='\.(execute|query|begin_transaction)\(|_in_tx\(|\.(put|delete)\(|blob_store|Cap::mint|async |spawn'
echo "# $(git rev-parse --short=7 "$R")"
echo '## 1. where the variant of OV-005 and IncrementalPlan::Async are named, and the two functions that hand the payload on'
code 'AsyncScheduled|IncrementalPlan::Async|[^_a-z](tell_async_scheduled|notify_async_scheduled)\('
echo '## 2. the contexts apply_computation_output is given (with_owner_scope), and its callers'
code '\.with_owner_scope\(|[^_a-z]apply_computation_output\('
echo '## 3. where the migration asks the rule, and where it takes the owner from'
code 'authorize_rebuild_write\(|[^_a-z]rebuilt_computation_owner\(|ComputationOwner::of_(binding|handle)\(' | grep 'src/migration/'
echo '## 4. the public methods of MigrationEngine and MigrationSetupHook, their fields, and the trait'
face '^pub (async )?fn Migration(Engine|SetupHook)::|^pub impl .* for Migration(Engine|SetupHook)'
body src/migration/setup_acceptance.mbt 'pub struct MigrationEngine '; body src/migration/setup_acceptance.mbt 'pub struct MigrationSetupHook '
body src/runtime/setup_hook.mbt 'pub(open) trait SetupAcceptanceHook '
echo '## 5. on_registered: default implementations, the implementations of the engines, and what they call'
body src/runtime/protocol.mbt 'impl RuntimeHook with fn on_registered('; body src/runtime/protocol.mbt 'impl PiiErasureHook with fn on_registered('
code 'for [A-Za-z]+ with fn on_registered\(|\.on_registered\('
for x in 'outbox.mbt|pub impl @runtime.RuntimeHook for OutboxEngine' 'outbox.mbt|pub impl @runtime.PiiErasureHook for OutboxEngine' 'external_process.mbt|pub impl @runtime.RuntimeHook for ExternalProcessEngine' 'scheduled_trigger.mbt|pub impl @runtime.RuntimeHook for ScheduledTriggerEngine'; do
  body "src/async_computations/${x%%|*}" "${x#*|} with fn on_registered("; done
for n in 'EngineSchema::registered_at(' 'EngineSchema::against(' 'SchemaStanding::then(' 'same_declarations(' 'written_out('; do body src/async_computations/engine_schema.mbt "fn $n"; done
echo '## 6. the pure functions: bodies, then a statement, a write method, the object store, a minted capability, a started task in them or in section 5 (none = no output)'
pure() { body src/core/open_schema.mbt 'pub fn ComputationBinding::computation_id('; body src/runtime/scheduler.mbt 'pub fn is_hard_deletion_truthy('
  body src/async_computations/ddl.mbt 'pub fn task_table_event_name_collision('; body src/async_computations/ddl.mbt 'fn other_event_names('; }
reg() { for n in 'EngineSchema::registered_at(' 'EngineSchema::against(' 'SchemaStanding::then(' 'same_declarations(' 'written_out('; do body src/async_computations/engine_schema.mbt "fn $n"; done; }
pure; echo '-- search'; { pure; reg; } | grep -E "$SINK"
echo '-- control: the same search in a method that writes'; body src/storage/internal_state_key.mbt 'pub async fn ERStorage::clear_internal_state_in_tx(' | grep -E "$SINK"
echo '## 7. the interface lines of the added rows, and the types of the derived handle base in them (receivers are written Self)'
face '^pub (async )?fn (ComputationBinding::computation_id|is_hard_deletion_truthy|ActionWriteContext::schedule_erase_subject|task_table_event_name_collision)\(|^  fn on_registered\(|^  InsufficientIsolation\(' | while IFS= read -r l; do
  echo "$l"; s=${l#*:*:}; echo "	in base: $(grep -oE '[A-Z][A-Za-z]+' <<< "${s#*(}" | sort -u | grep -xFf "$H" | paste -sd, -)"; done
echo '## 8. the F-15 lists: lines that name one of these symbols (none = no output), and whether the climb from the minted capabilities reaches one (none = no output)'
P='on_registered|computation_id\(|is_hard_deletion_truthy|InsufficientIsolation|schedule_erase_subject|task_table_event_name_collision'
bash docs/write-surface-closure/evidence/cycle-42/lane-a/f15_lists.sh "$R" | grep -nE "$P"
cut -f1 "$B7/functions.tsv" | grep -E 'on_registered|ComputationBinding::computation_id|is_hard_deletion_truthy|InsufficientIsolation|schedule_erase_subject|task_table_event_name_collision'
echo '-- control: the public methods of MigrationEngine the climb reaches'; grep -E '^MigrationEngine::' "$B7/functions.tsv" | cut -f1,2
echo '## 9. the five rows decision D-04 names: contract 1 B (3) (closing_rows.py), and the interface lines'
python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/closing_rows.py | grep -E '^TR-(124|125|126|140|141)	'
face '^pub async fn Controller::(claim_idempotency_in_tx|finish_idempotency_in_tx|propagate_mutations_in_tx|propagate_mutations_with_phase1_in_tx|notify_before_commit_in_tx)\(' | cut -c1-150
echo '## 10. the list of erasures of a dispatch'
code 'scheduled_erasures|ActionWriteContext = \{|\.erase_subject_in_tx\('
echo '## 11. the rows the bases of the handles name: class, and whether without a premise (population.md of the working tree)'
for r in TR-086 TR-087 TR-093 TR-095 TR-096 TR-097; do
  awk -F' [|] ' -v k="| $r" '$1==k && NF==7 {print substr(k,3)"\t"$6"\t"($7 ~ /不带前提/ ? "不带前提" : "PREMISE")}' docs/write-surface-closure/population.md; done
