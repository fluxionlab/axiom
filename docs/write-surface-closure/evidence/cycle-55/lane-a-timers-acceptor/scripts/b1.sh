#!/bin/bash
. /private/tmp/claude-501/s/189661908435/scratchpad/c55l-acceptor/env.sh
N="src/computation_timer_migration_test.mbt src/timers_set_in_migration_test.mbt src/async_tasks_after_migration_test.mbt"
C="src/core/plan_node_identity_test.mbt src/core/computation_id_owner_test.mbt"
( for g in native js; do for f in $N; do t new-red.txt base $g $f; done; done ) &
( for g in native js wasm-gc; do for f in $C; do t new-green.txt fix $g $f; t core-red.txt red0 $g $f; done; done
for g in native js; do for f in $N; do t new-green.txt fix $g $f; done; done ) &
wait; echo b1 done $(date +%T) >> $R/log/batches.txt
