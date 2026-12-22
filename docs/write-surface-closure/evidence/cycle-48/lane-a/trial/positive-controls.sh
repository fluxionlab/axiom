#!/usr/bin/env bash
# Cycle 48 lane A: positive controls of the trial run. Instruments da4a842
# (instrument.py), adds the probes of cycle 46 (the acceptor's probe A and
# migration probe M for card 3, the review's probe 04) and this submission's
# test of a binding whose column names differ in length, and prints the
# comparisons each of them produces, native and js.
# usage (lane worktree root): bash positive-controls.sh <scratch dir>
set -uo pipefail
L=$(git rev-parse --show-toplevel)
cd "$L"
S=${1:?scratch dir}
T=docs/write-surface-closure/evidence/cycle-48/lane-a/trial
C=docs/write-surface-closure/evidence/cycle-46
python3 -I "$T/instrument.py" da4a842 "$S/trial-pre" "$T/instrument-da4a842.diff"
cp "$C/lane-a/acceptor/acc46_probes_test.mbt.txt" "$S/trial-pre/src/zz_acc46_probes_test.mbt"
cp "$C/lane-a/acceptor/acc46_migration_probe_wbtest.mbt.txt" "$S/trial-pre/src/migration/zz_acc46_migration_probe_wbtest.mbt"
cp "$C/review-c46/04-manifest-order-probe_wbtest.mbt.txt" "$S/trial-pre/src/migration/zz_c46r_manifest_order_wbtest.mbt"
cp src/migration/async_task_table_target_identity_migration_wbtest.mbt "$S/trial-pre/src/migration/"
export NODE_PATH="$L/node_modules"
cd "$S/trial-pre"
run() { # <label> <pkg> <filter>
  for target in native js; do
    echo "## $1 ($target): moon test --target $target -p $2 -f '$3'"
    moon test --target "$target" -p "$2" -f "$3" >"$S/pc.out" 2>&1
    grep -E '^Total tests' "$S/pc.out"
    grep '^TRIAL48 ' "$S/pc.out" | sed -E 's/^TRIAL48 site=[^ ]+ //' | sort | uniq -c
  done
}
echo "# positive controls on da4a842 with instrument.py (comparisons counted over the statement sites)"
run "card 3, acceptor probe A (definitions in the declared order, reversed, a column twice, both orders)" fluxionlab/axiom 'acc46 probe A*'
run "card 3, acceptor migration probe M (reversed definition, then the declared order as its control)" fluxionlab/axiom/migration 'acc46 migration probe*'
run "review c46 probe 04 (declared [note, name], definition identical)" fluxionlab/axiom/migration 'c46 review probe*'
run "this submission's test: declared [name, nb], definition identical (red on da4a842)" fluxionlab/axiom/migration 'async task table target identity: a binding whose properties differ in length*'
