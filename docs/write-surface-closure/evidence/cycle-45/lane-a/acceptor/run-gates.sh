#!/usr/bin/env bash
# Cycle 45 lane A acceptor: "不得退化" gates on the rework (src of 04e0447), run from the clean clone at 0054564.
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
S=/private/tmp/claude-501/s/189661908435/scratchpad/c45a-acceptor
O=$S/out; W=$S/gw; mkdir -p $W
E=docs/write-surface-closure/evidence
R=04e0447
cd $S/repo
bash $E/cycle-38/lane-a/gates.sh $R $W/g38 > $O/gates38-on-$R.txt 2>&1; echo "gates38 exit $?"
for t in native js; do python3 -B $E/cycle-38/lane-a/acceptor/outsider_ts.py $S/repo $R $t $W/ots-$t > $O/outsider-ts-$t.txt 2>&1; echo "outsider_ts $t exit $?"; done
python3 -I $E/cycle-40/lane-a/acceptor/body_cmp.py $S/repo aefaae5 $R > $O/body-cmp-$R.txt 2>&1; echo "body_cmp exit $?"
bash $E/cycle-25/gate/07-ungated-storage-symbols.sh $R > $O/07-ungated-$R.txt 2>&1; echo "07 exit $?"
for t in native js; do python3 -B $E/cycle-34/outsider.py $R $t > $O/outsider34-$t.txt 2>&1; echo "outsider34 $t exit $?"; done
for t in native js; do python3 -B $E/cycle-41/lane-a/acceptor/outsider41.py $R $t $W/o41-$t > $O/outsider41-$t.txt 2>&1; echo "outsider41 $t exit $?"; done
for t in native js; do python3 -I $E/cycle-42/lane-a/acceptor/outsider42.py $R $t $W/o42-$t > $O/outsider42-$t.txt 2>&1; echo "outsider42 $t exit $?"; done
for t in native js; do python3 -I $E/cycle-43/lane-a/acceptor/outsider43.py $R $t $W/o43-$t > $O/outsider43-$t.txt 2>&1; echo "outsider43 $t exit $?"; done
bash $E/cycle-38/lane-b/b7/trace.sh $R $O/b7-$R 40ff5e7 > $O/b7-run-$R.txt 2>&1; echo "b7 exit $?"
bash $E/cycle-28/lane-a/06-new-pub-lines.sh > $O/new-pub-lines-$R.txt 2>&1; echo "06 exit $?"
bash $E/cycle-34/acceptor/m04-initial.sh > $O/m04-initial-$R.txt 2>&1; echo "m04 exit $?"
git status --short > $O/repo-status-after-gates.txt
