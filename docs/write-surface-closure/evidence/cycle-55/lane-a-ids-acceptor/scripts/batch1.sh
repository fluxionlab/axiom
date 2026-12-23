#!/bin/bash
. /private/tmp/claude-501/s/189661908435/scratchpad/c55h-acceptor/env.sh
cd $R/log && rm -f probes-*.txt new-*.txt red-*.txt
for g in native js; do
  t probes-timer.txt fix $g src/zz_acc_timer_move_test.mbt
  t probes-rank.txt fix $g src/zz_acc_rank_test.mbt
done
for c in base fix; do
  t probes-core-$c.txt $c native src/core/zz_acc_ids_test.mbt src/core/zz_acc_plan_test.mbt
  t probes-deleted-$c.txt $c native src/zz_acc_deleted_test.mbt
  for f in "" 2 3; do t probes-a1-$c.txt $c native src/zz_acceptor_id_probe${f}_test.mbt; done
done
for f in src/migration/kill_resume_contract_wbtest.mbt src/migration/hard_delete_output_wbtest.mbt src/migration/execution_contract_wbtest.mbt src/migration/computation_replaced_wbtest.mbt src/migration/migration_generative_fuzz_wbtest.mbt; do t ci-js-rerun-2.txt ci js $f; done
echo batch1 done $(date +%T) >> $R/log/batches.txt
