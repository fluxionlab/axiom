#!/bin/bash
. /private/tmp/claude-501/s/189661908435/scratchpad/c55h-acceptor/env.sh
N="src/core/computation_id_owner_test.mbt src/core/plan_node_identity_test.mbt"
for g in native js wasm-gc; do
  t new-red.txt red1 $g $N; t new-green.txt fix $g $N; t probes-core-fix.txt fix $g src/core/zz_acc_ids_test.mbt src/core/zz_acc_plan_test.mbt
done
for g in native js; do
  t new-red.txt red1 $g src/computation_id_shared_test.mbt; t new-green.txt fix $g src/computation_id_shared_test.mbt
  t probes-deleted-fix.txt fix $g src/zz_acc_deleted_test.mbt
done
for f in "" 2 3; do t probes-a1-fix.txt fix js src/zz_acceptor_id_probe${f}_test.mbt; done
echo batch2 done $(date +%T) >> $R/log/batches.txt
