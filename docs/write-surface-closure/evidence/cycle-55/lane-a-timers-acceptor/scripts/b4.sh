#!/bin/bash
. /private/tmp/claude-501/s/189661908435/scratchpad/c55l-acceptor/env.sh
Z="src/zz_acc_timers_test.mbt src/zz_acc_tasks_test.mbt"
( for f in $Z; do t probes-fix.txt fix native $f; done; for f in $Z; do t probes-fix.txt fix js $f; done ) &
( for f in $Z; do t probes-base.txt base native $f; done; for f in $Z; do t probes-base.txt base js $f; done ) &
wait; echo b4 done $(date +%T) >> $R/log/batches.txt
