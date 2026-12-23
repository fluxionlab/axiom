#!/bin/bash
R=/private/tmp/claude-501/s/189661908435/scratchpad/c55l-acceptor; . $R/env.sh
P=/Users/camus/Work/fluxionlab/axiom/.claude/worktrees/charming-noyce-71b73c/prompt/output/lanes/lane-a/docs/write-surface-closure/evidence/cycle-55/lane-a-ids-acceptor/variants/run.py
rm -f $R/var/src/zz_acc_*
python3 $P $R/var $R/v0.json > $R/log/variants-0.txt 2>&1 &
python3 $P $R/var2 $R/v1.json > $R/log/variants-1.txt 2>&1 &
wait; echo b3 done $(date +%T) >> $R/log/batches.txt
