#!/bin/bash
# Worker cycle 27 (adapted from evidence/cycle-25/acceptance/probes.sh): export <rev>, moon check each contract-2 probe copied into src/ as a root blackbox test, one at a time. Usage: bash 10-probes.sh <rev>
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
S=/private/tmp/claude-501/s/189661908435/scratchpad/probe27; R=${1:-HEAD}; W=$PWD
rm -rf $S; mkdir -p $S/head; git archive $R | tar -x -C $S/head; cd $S/head
E=$W/docs/write-surface-closure/evidence
for p in cycle-2/atomic_write_owned_target_holder_probe_test cycle-3/atomic_write_downstream_holder_probe_test cycle-3/atomic_write_unowned_global_key_downstream_probe_test cycle-1/audit_callback_write_propagation_probe_test cycle-1/bt_dispatch_planned_isolation_probe_test cycle-2/action_context_atomic_write_owned_target_probe_test cycle-3/action_context_atomic_write_downstream_probe_test; do
  n=$(basename $p)
  cp $E/$p.mbt.txt src/zz_$n.mbt
  out=$(moon check --target native 2>&1 | sed 's/\x1b\[[0-9;]*m//g'); code=$?
  rm src/zz_$n.mbt
  echo "== $n exit=$code"
  printf '%s\n' "$out" | grep -oE 'Error: \[[0-9]+\]' | sort | uniq -c | sed 's/^/   /'
  printf '%s\n' "$out" | grep -oE "zz_$n.mbt:[0-9]+" | sed 's/.*://' | sort -n | uniq -c | tr '\n' ' '; echo
done
