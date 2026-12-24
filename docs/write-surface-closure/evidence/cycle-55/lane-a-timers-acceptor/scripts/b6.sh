#!/bin/bash
. /private/tmp/claude-501/s/189661908435/scratchpad/c55l-acceptor/env.sh
for x in fix base; do ( for g in native js; do t probes-3-$x.txt $x $g src/zz_acc_table_test.mbt;  t probes-3-$x.txt $x $g src/zz_acc_tasks_test.mbt; done ) & done
wait; echo b6 done $(date +%T) >> $R/log/batches.txt
