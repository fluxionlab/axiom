#!/bin/bash
. /private/tmp/claude-501/s/189661908435/scratchpad/c55l-acceptor/env.sh
t variant-O8-by-probe.txt var native src/zz_acc_tasks_test.mbt
(cd $R/var && git checkout -q -- src && rm -f src/zz_acc_*)
echo b5 done $(date +%T) >> $R/log/batches.txt
