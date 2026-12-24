#!/usr/bin/env bash
# Cycle 46 lane A worker: the "不得退化" gates of evidence/cycle-45/lane-a/acceptance.md on the step commit, and the
# cycle-45 acceptor's three probes. Run from the root of the lane worktree on a clean working tree whose HEAD has the
# src/ of <step-commit>; docs are read from HEAD. Outputs go to gates/ next to this file.
# usage: bash docs/write-surface-closure/evidence/cycle-46/lane-a/run-gates.sh <step-commit> <absolute scratch-dir>
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
R=$1; S=$2
REPO=$(git rev-parse --show-toplevel); cd "$REPO"
E=docs/write-surface-closure/evidence
O=$E/cycle-46/lane-a/gates; W=$S/gw
mkdir -p "$O" "$W/tmp"; export TMPDIR="$W/tmp"
bash $E/cycle-38/lane-a/gates.sh $R $W/g38 > $O/gates38-on-$R.txt 2>&1; echo "gates38 exit $?"
bash $E/cycle-40/lane-a/gates.sh $R $W/g40 > $O/gates40-on-$R.txt 2>&1; echo "gates40 exit $?"
for t in native js; do python3 -B $E/cycle-38/lane-a/acceptor/outsider_ts.py "$REPO" $R $t $W/ots-$t > $O/outsider-ts-$t.txt 2>&1; echo "outsider_ts $t exit $?"; done
python3 -I $E/cycle-40/lane-a/acceptor/body_cmp.py "$REPO" aefaae5 $R > $O/body-cmp-$R.txt 2>&1; echo "body_cmp exit $?"
bash $E/cycle-25/gate/07-ungated-storage-symbols.sh $R > $O/07-ungated-$R.txt 2>&1; echo "07 exit $?"
for t in native js; do python3 -B $E/cycle-34/outsider.py $R $t > $O/outsider34-$t.txt 2>&1; echo "outsider34 $t exit $?"; done
for t in native js; do python3 -B $E/cycle-41/lane-a/acceptor/outsider41.py $R $t $W/o41-$t > $O/outsider41-$t.txt 2>&1; echo "outsider41 $t exit $?"; done
for t in native js; do python3 -I $E/cycle-42/lane-a/acceptor/outsider42.py $R $t $W/o42-$t > $O/outsider42-$t.txt 2>&1; echo "outsider42 $t exit $?"; done
for t in native js; do python3 -I $E/cycle-43/lane-a/acceptor/outsider43.py $R $t $W/o43-$t > $O/outsider43-$t.txt 2>&1; echo "outsider43 $t exit $?"; done
bash $E/cycle-38/lane-b/b7/trace.sh $R $O/b7-$R HEAD > $O/b7-run-$R.txt 2>&1; echo "b7 exit $?"
bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R > $O/new-pub-lines-$R.txt 2>&1; echo "06 exit $?"
bash $E/cycle-34/acceptor/m04-initial.sh > $O/m04-initial-$R.txt 2>&1; echo "m04 exit $?"
for p in acc45_compile_probe_test.mbt acc45_longname_probe_test.mbt acc45_probes_test.mbt; do
  bash $E/cycle-45/lane-a/acceptor/run-probes.sh $R "$REPO/$O/${p%_test.mbt}-$R.txt" $W $p; echo "$p exit $? : $(tail -n 1 $O/${p%_test.mbt}-$R.txt)"
done
git status --short > $O/repo-status-after-gates.txt
