#!/bin/bash
R=/private/tmp/claude-501/s/189661908435/scratchpad/c55l-acceptor; . $R/env.sh
P=/Users/camus/Work/fluxionlab/axiom/.claude/worktrees/charming-noyce-71b73c/prompt/output/lanes/lane-a/docs/write-surface-closure/evidence/cycle-55/lane-a-ids-acceptor/variants/run.py
( for g in native js; do
  for f in src/timers_set_in_migration_test.mbt src/async_tasks_after_migration_test.mbt src/engine_registration_test.mbt src/async_task_table_target_key_test.mbt; do t again-green.txt fix $g $f; done
  t again-red.txt base $g src/timers_set_in_migration_test.mbt; t again-red.txt base $g src/async_tasks_after_migration_test.mbt
  for f in table timers tasks swap; do t again-probes-fix.txt fix $g src/zz_acc_${f}_test.mbt; done
  t again-probes-base.txt base $g src/zz_acc_table_test.mbt
done ) &
python3 $P $R/var $R/v3.json > $R/log/variants-3.txt 2>&1 &
wait; echo b9 done $(date +%T) >> $R/log/batches.txt
