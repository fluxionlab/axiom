#!/bin/bash
. /private/tmp/claude-501/s/189661908435/scratchpad/c55h-acceptor/env.sh
rm -f $R/log/probes-rank*.txt $R/log/probes-cycle.txt
C="src/core/zz_acc_ids_test.mbt src/core/zz_acc_cycle_test.mbt"
for c in base fix; do t probes-cycle.txt $c native $C; done
for g in js wasm-gc; do t probes-cycle.txt fix $g $C; done
for g in native js; do t probes-rank.txt fix $g src/zz_acc_rank_test.mbt; done
t probes-rank-base.txt base native src/zz_acc_rank_test.mbt
t probes-timer-base.txt base native src/zz_acc_timer_move_test.mbt
cp $R/fix/src/core/zz_acc_*_test.mbt $R/var/src/core/
python3 -I $R/variants-2.py $R/var $R/own-variants-2.json > $R/log/variants-own-2.txt 2>&1
echo batch4 done $(date +%T) >> $R/log/batches.txt
