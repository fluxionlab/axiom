#!/bin/bash
# ci.sh of the trial merge. Waits without the lock until the state table is below 2000 and the load at most 12, asks again under the lock.
W=/private/tmp/claude-501/s/189661908435/scratchpad/c55bc-acceptor; T=$W/trial2; LOCK=$W/../full-run.lock
inuse() { zprint pfstatepl | awk '/^pfstatepl/{print $(NF-2)}'; }
low() { [ "$(inuse)" -lt 2000 ] && [ "$(sysctl -n vm.loadavg | awk '{print int($2)}')" -lt 12 ]; }
if [ "$1" = locked ]; then
  low || exit 75
  echo "tree: $(git -C $T rev-parse --short HEAD) + $(cut -c1-8 $T/.git/MERGE_HEAD)  start $(date +%T) load $(sysctl -n vm.loadavg) states in use $(inuse)"
  ( while :; do echo "$(date +%T) $(inuse) $(sysctl -n vm.loadavg)"; sleep 10; done ) > $W/ci2-pf.txt & P=$!
  cd $T && bash scripts/ci.sh > $W/ci2.log 2>&1; rc=$?
  kill $P; wait $P 2>/dev/null
  echo "end $(date +%T) exit $rc states in use $(inuse), highest seen $(awk '{print $2}' $W/ci2-pf.txt | sort -n | tail -1)"
  grep -aE '^==>|^Total tests' $W/ci2.log; echo "ConnectionFailed: $(grep -ac ConnectionFailed $W/ci2.log)"
  exit 0
fi
while :; do low && { lockf -k -t 0 $LOCK bash $0 locked; rc=$?; [ $rc -eq 75 ] || exit $rc; }; sleep 15; done
