#!/bin/bash
. /private/tmp/claude-501/s/189661908435/scratchpad/c55h-acceptor/env.sh
cd $R/var
E=docs/write-surface-closure/evidence/cycle-55/lane-a-ids
python3 -I $R/variants.py $R/var $R/own-variants.json > $R/log/variants-own.txt 2>&1
NODE_PATH=$R/var/node_modules bash $E/variants.sh > $R/log/variants-worker.txt 2>&1
NODE_PATH=$R/var/node_modules bash $E/plan-variants.sh > $R/log/plan-variants-worker.txt 2>&1
git status --short >> $R/log/variants-own.txt
echo batch3 done $(date +%T) >> $R/log/batches.txt
