#!/usr/bin/env bash
# In a clone of the commit under test: one change at a time to what a migration
# does with timers and tasks, against the tests of the step it belongs to.
# Usage: variants.sh left|stored|tasks
set -uo pipefail
S=src/migration/computation_succession.mbt
R=src/migration/recompute_executor.mbt
K=src/migration/keyset_batch.mbt
C=src/runtime/controller.mbt
D=src/migration/ddl_executor.mbt
case $1 in
  left) TESTS=(src/computation_timer_migration_test.mbt) ;;
  stored) TESTS=(src/timers_set_in_migration_test.mbt) ;;
  tasks) TESTS=(src/async_tasks_after_migration_test.mbt) ;;
esac
run() {
  for t in native js; do
    echo "-- $t"
    for f in "${TESTS[@]}" ${ALSO:-}; do
      moon test --target "$t" "$f" 2>&1 |
        grep -oE '\("[^"]*"\) failed|Total tests.*|^Error: .*|ECONNREFUSED|connection .*(refused|failed)'
    done
  done
}
variant() { # name, file, old, new; with ONLY=<name> the others are passed over
  if [[ -n ${ONLY:-} && $ONLY != "$1" ]]; then return; fi
  echo "== $1"
  F=$2 A=$3 B=$4 python3 - <<'P' || { echo "NOT APPLIED"; return; }
import os
p=os.environ['F']; s=open(p).read(); a=os.environ['A']
assert s.count(a)==1, s.count(a)
open(p,'w').write(s.replace(a,os.environ['B']))
P
  run
  git checkout -q -- src
}
STATE=src/migration/computation_replaced_wbtest.mbt
if [[ $1 == left ]]; then
echo "== none"; ALSO=$STATE run
variant 'no timer is cleared' $S '  clear_waiting_timers_in_tx(tx, catalog, ids)' '  clear_waiting_timers_in_tx(tx, catalog, ids[:0].to_owned())'
variant 'the timers of every computation are cleared' $S 'for c in [..moved, ..gone]' 'for c in [..next.computations, ..previous.computations]'
variant 'only of the ids the next version has' $S 'for c in [..moved, ..gone]' 'for c in [..moved, ..gone.filter(c => next.computations.iter().any(n => n.id == c.id))]'
variant 'only of the ids the version before had' $S 'for c in [..moved, ..gone]' 'for c in gone'
ALSO=$STATE variant 'the target does not count' $S 'same.id != c.id || same.data_context != c.data_context' 'same.id != c.id'
ALSO=$STATE variant 'the id does not count' $S 'same.id != c.id || same.data_context != c.data_context' 'same.data_context != c.data_context'
variant 'a leased timer stays' $S '::Pending, Leased]' '::Pending]'
variant 'only a leased timer goes' $S '[@async_computations.ScheduledTriggerStatus::Pending, Leased]' '[@async_computations.ScheduledTriggerStatus::Leased]'
variant 'one that has fired goes too' $S '::Pending, Leased]' '::Pending, Leased, Fired]'
variant 'a declared trigger of that name goes too' $S ' AND NOT (\{@storage.not_computation_timer_sql(column("trigger_key"))})' ''
variant 'whoever set it' $S '\{column("spec_name")} = \{d.placeholder(1)} AND' '\{d.placeholder(1)} <> '"''"' AND'
ALSO=$STATE variant 'not in batches' $K 'clear_leavings_of_earlier_targets_in_tx(
          controller, tx, previous_manifest, next_manifest, catalog_in_tx,
        )' '()'
ALSO=$STATE variant 'not in one transaction' $R 'clear_leavings_of_earlier_targets_in_tx(
    controller, tx, previous_manifest, next_manifest, catalog_in_tx,
  )' '()'
fi
if [[ $1 == stored ]]; then
echo "== none"; run
variant 'no timer is passed on' $C '    now_ms~,
    hooks=self.hooks,
    active_owner=Some(owner),' '    now_ms~,
    active_owner=Some(owner),'
variant 'the hooks are asked what they need of a row' $C '  ComputationContext::new(
    cap,
    storage=self.storage,
    tx~,
    now_ms~,
    hooks=self.hooks,
    active_owner=Some(owner),
  )' '  {
    ..ComputationContext::new(
      cap,
      storage=self.storage,
      tx~,
      now_ms~,
      hooks=self.hooks,
      active_owner=Some(owner),
    ),
    full_old_record_entities: Some(Map([])),
  }'
variant 'a simulation tells of timers' $R 'audit is Some({ mode: Simulate, .. })' 'false'
OLD='@runtime.ComputationContext::new(@kernel.Cap::mint(), storage=controller.storage(@kernel.Cap::mint()), tx~, now_ms=controller.now_ms(), active_owner=Some(@runtime.ComputationOwner::of_handle(handle)))'
for which in 0 1; do
  echo "== the context of batches, place $which, as before"
  OLD=$OLD W=$which python3 - <<'P'
import os,re
p='src/migration/keyset_batch.mbt'; s=open(p).read()
ms=list(re.finditer(r'controller\.rebuild_context\(.*?of_handle\(handle\),\s*\)',s,re.S)); assert len(ms)==2,len(ms)
m=ms[int(os.environ['W'])]; open(p,'w').write(s[:m.start()]+os.environ['OLD']+s[m.end():])
P
  run; git checkout -q -- src
done
variant 'a table only for RealTime and Custom' $D 'schema.computation_bindings.length() > 0' 'schema.computation_bindings.iter().any(binding => binding.spec is (RealTime(_) | Custom(_)))'
variant 'no table for computations' $D 'schema.computation_bindings.length() > 0' 'false'
fi
if [[ $1 == tasks ]]; then
echo "== none"; run
variant 'the id does not count' $R '!next_c.is_async || next_manifest.lacks(prev_c)' '!next_c.is_async'
variant 'the tasks of every computation go' $R '!next_c.is_async || next_manifest.lacks(prev_c)' 'true'
variant 'a task that waits stays' $R " IN ('pending', 'success')" " IN ('success')"
variant 'a task that is answered stays' $R " IN ('pending', 'success')" " IN ('pending')"
variant 'only an id that is no more' $R 'next_manifest.lacks(prev_c)' '!next_manifest.computations.iter().any(n => n.id == prev_c.id)'
variant 'not in batches' $K 'let inv_cnt = invalidate_retired_async_task_tables_in_tx(
          tx, previous_manifest, next_manifest, catalog_in_tx, inv_tables,
        )' 'let _ = inv_tables; let inv_cnt = 0L'
variant 'not in one transaction' $R 'invalidate_retired_async_task_tables_in_tx(
    tx, previous_manifest, next_manifest, catalog_in_tx, invalidated_tables,
  )' '0L'
fi
