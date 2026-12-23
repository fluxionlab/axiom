#!/usr/bin/env bash
# Facts the bases of this batch use beside reached.txt and consumers.txt. usage (repository root): facts.sh COMMIT
set -uo pipefail
R=$1
code() { git grep -n -E "$1" "$R" -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | sed "s/^$R://" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; }
face() { git grep -n -E "$1" "$R" -- '*pkg.generated.mbti' | sed "s/^$R://" | cut -c1-230; }
echo "# $(git rev-parse --short=8 "$R")"
echo '## 1. the four set-up methods of open traits: declaration in the interface file, and where the kernel calls them'
face '^  async fn (on_setup|before_setup|after_setup)\('
code '\.(on_setup|before_setup|after_setup)\('
echo '## 2. FaultInjectingDriver: calls of wrap; where its two private values are made'
code 'FaultInjectingDriver::wrap\('
code 'FaultInjectingTxConn::\{'
echo '## 3. who needs the capability: the kernel driver and storage, the context, the scheduler, direct registration'
face '^pub (async )?fn (Controller::(driver|storage|register_computation)|ComputationContext::new|Scheduler::(new|new_with_schema|initialize_all|initialize_all_with_async_hooks|propagate|propagate_with_async_hooks)|ComputationRegistry::register_handle)\('
echo '## 4. methods of ERStorage without the capability'
face '^pub (async )?fn ERStorage::' | grep -v 'kernel\.Cap' | sed -E 's/^[^:]+:([0-9]+):pub (async )?fn (ERStorage::[a-z_]+).*/\1 \3/'
echo '## 5. src/computations/lookup.mbt: what it asks of the context, the outputs it makes, the callbacks'
for w in 'ctx$|ctx\.' 'ComputationOutput::' 'callbacks'; do git show "$R:src/computations/lookup.mbt" | grep -nE "$w" | grep -vE '^[0-9]+:[[:space:]]*//'; echo --; done
echo '## 6. callbacks of the application that get the context: custom.mbt, real_dictionary.mbt'
for f in custom real_dictionary; do git show "$R:src/computations/$f.mbt" | grep -nE '(_fn|resolver)\((ctx|$)' | sed "s/^/$f.mbt:/"; done
echo '## 7. what a rollback does not undo: put on a blob store, the id counter'
code 'store\.put\(|nextval|setval|self\.next_id = '
echo '## 8. the transaction a caller gives up: with_transaction, and the end of the simulation'
code 'SimulationRollbackSentinel|driver\.commit\(tx\)|driver\.rollback\(tx\)'
echo '## 9. names of the framework tables written by the rows'
code '^(pub )?let (migration_manifest_table_name|migration_manifest_current_key|migration_run_state_table_name|migration_op_log_table_name|migration_lock_table_name|outbox_[a-z_]*table[a-z_]*|scheduled_trigger_[a-z_]*table[a-z_]*)'
