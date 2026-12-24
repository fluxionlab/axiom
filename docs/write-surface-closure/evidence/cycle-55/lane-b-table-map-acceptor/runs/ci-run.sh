#!/bin/bash
# ci.sh of the trial merge, with the pf state table sampled every 10 s
W=$(cd "$(dirname "$0")" && pwd)
T=$W/trial
inuse() { zprint pfstatepl | awk '/^pfstatepl/{print $(NF-2)}'; }
echo "tree: 87702f60 + $(cat $T/.git/MERGE_HEAD)  start $(date +%T) load $(sysctl -n vm.loadavg) pf $(inuse)"
( while :; do echo "$(date +%T) $(inuse) $(sysctl -n vm.loadavg)"; sleep 10; done ) > $W/ci-pf.txt & P=$!
cd $T && bash scripts/ci.sh > $W/ci.log 2>&1; rc=$?
kill $P; wait $P 2>/dev/null
echo "end $(date +%T) exit $rc pf $(inuse)"
grep -nE '==>|Total tests|failed' $W/ci.log | tail -30
