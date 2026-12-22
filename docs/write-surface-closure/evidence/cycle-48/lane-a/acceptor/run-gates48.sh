#!/usr/bin/env bash
# Cycle 48 lane A acceptor: "不得退化" gates on src/ of 7b1c270, run from the clean clone at 85caee0 (cycle 46 acceptor's run-gates46.sh with the revision and paths changed).
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
S=/private/tmp/claude-501/s/189661908435/scratchpad/c48a-acceptor
O=$S/out; W=$S/gw; mkdir -p $W
E=docs/write-surface-closure/evidence
R=7b1c270
cd $S/ci-85caee0
bash $E/cycle-38/lane-a/gates.sh $R $W/g38 > $O/gates38-on-$R.txt 2>&1; echo "gates38 exit $?"
for t in native js; do python3 -B $E/cycle-38/lane-a/acceptor/outsider_ts.py $S/ci-85caee0 $R $t $W/ots-$t > $O/outsider-ts-$t.txt 2>&1; echo "outsider_ts $t exit $?"; done
python3 -I $E/cycle-40/lane-a/acceptor/body_cmp.py $S/ci-85caee0 aefaae5 $R > $O/body-cmp-$R.txt 2>&1; echo "body_cmp exit $?"
bash $E/cycle-25/gate/07-ungated-storage-symbols.sh $R > $O/07-ungated-$R.txt 2>&1; echo "07 exit $?"
for t in native js; do python3 -B $E/cycle-34/outsider.py $R $t > $O/outsider34-$t.txt 2>&1; echo "outsider34 $t exit $?"; done
for t in native js; do python3 -B $E/cycle-41/lane-a/acceptor/outsider41.py $R $t $W/o41-$t > $O/outsider41-$t.txt 2>&1; echo "outsider41 $t exit $?"; done
for t in native js; do python3 -I $E/cycle-42/lane-a/acceptor/outsider42.py $R $t $W/o42-$t > $O/outsider42-$t.txt 2>&1; echo "outsider42 $t exit $?"; done
for t in native js; do python3 -I $E/cycle-43/lane-a/acceptor/outsider43.py $R $t $W/o43-$t > $O/outsider43-$t.txt 2>&1; echo "outsider43 $t exit $?"; done
bash $E/cycle-38/lane-b/b7/trace.sh $R $O/b7-$R 04e0447 > $O/b7-run-$R.txt 2>&1; echo "b7 exit $?"
bash $E/cycle-28/lane-a/06-new-pub-lines.sh > $O/new-pub-lines-$R.txt 2>&1; echo "06 exit $?"
bash $E/cycle-34/acceptor/m04-initial.sh > $O/m04-initial-$R.txt 2>&1; echo "m04 exit $?"
P=$E/cycle-45/lane-a/acceptor/run-probes.sh
bash $P $R $O/compile-probe-$R.txt $W acc45_compile_probe_test.mbt; echo "compile probe exit $?"
bash $P $R $O/longname-$R.txt $W acc45_longname_probe_test.mbt; echo "longname probe exit $?"
bash $P $R $O/probes45-$R.txt $W acc45_probes_test.mbt; echo "probes45 exit $?"
git status --short > $O/repo-status-after-gates.txt
