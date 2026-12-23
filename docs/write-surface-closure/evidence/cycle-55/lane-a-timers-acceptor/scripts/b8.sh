#!/bin/bash
R=/private/tmp/claude-501/s/189661908435/scratchpad/c55l-acceptor; . $R/env.sh
P=/Users/camus/Work/fluxionlab/axiom/.claude/worktrees/charming-noyce-71b73c/prompt/output/lanes/lane-a/docs/write-surface-closure/evidence/cycle-55/lane-a-ids-acceptor/variants/run.py
( for x in fix base; do for g in native js; do t probes-4-$x.txt $x $g src/zz_acc_swap_test.mbt; done; done ) &
python3 $P $R/var $R/v2.json > $R/log/variants-2.txt 2>&1 &
wait; echo b8 done $(date +%T) >> $R/log/batches.txt
