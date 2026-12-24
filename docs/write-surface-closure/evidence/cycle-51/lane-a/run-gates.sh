#!/usr/bin/env bash
# The "must not regress" gates on the step commit: the commands of cycle-50/lane-a/run-gates.sh with outputs in gates/, then
# mut48.py (cycle 48's variants). mut50.py (cycle 50's acceptor's variants of the record of writes) is not run here: this step
# changes nothing it varies, and the rest of step (6a) changes the write methods it varies. The two probes of card 4 are expected to be refused
# now. compare.txt: each output against the cycle-50 acceptor's on 374a350 (or, where it has none, the cycle-48 acceptor's
# on 7b1c270). One thing at a time on PostgreSQL.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-51/lane-a/run-gates.sh <step-commit> <absolute scratch-dir>
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
R=$1; S=$2
REPO=$(git rev-parse --show-toplevel); cd "$REPO"
E=docs/write-surface-closure/evidence; A=$E/cycle-48/lane-a/acceptor
O=$E/cycle-51/lane-a/gates; W=$S/gw51
mkdir -p "$O" "$W/tmp"; export TMPDIR="$W/tmp"
bash $E/cycle-38/lane-a/gates.sh $R $W/g38 > $O/gates38-on-$R.txt 2>&1; echo "gates38 exit $?"
for t in native js; do python3 -B $E/cycle-38/lane-a/acceptor/outsider_ts.py "$REPO" $R $t $W/ots-$t > $O/outsider-ts-$t.txt 2>&1; echo "outsider_ts $t exit $?"; done
python3 -I $E/cycle-40/lane-a/acceptor/body_cmp.py "$REPO" aefaae5 $R > $O/body-cmp-$R.txt 2>&1; echo "body_cmp exit $?"
bash $E/cycle-28/lane-a/06-new-pub-lines.sh $R > $O/new-pub-lines-$R.txt 2>&1; echo "06 exit $?"
bash $E/cycle-25/gate/07-ungated-storage-symbols.sh $R > $O/07-ungated-$R.txt 2>&1; echo "07 exit $?"
sed "s#/private/tmp/claude-501/s/189661908435/scratchpad/c34-outsider/#$W/c34-outsider/#" $E/cycle-34/outsider.py > "$W/outsider-c34.py"
for t in native js; do python3 -B "$W/outsider-c34.py" $R $t > $O/outsider34-$t.txt 2>&1; echo "outsider34 $t exit $?"; done
for t in native js; do python3 -B $E/cycle-41/lane-a/acceptor/outsider41.py $R $t $W/o41-$t > $O/outsider41-$t.txt 2>&1; echo "outsider41 $t exit $?"; done
# the attacker package of outsider42 answers SyncMutations(<events>), which no longer compiles since step (5b)
sed 's/AsyncComputeOutcome::SyncMutations(emitted)/AsyncComputeOutcome::SyncMutations/' $E/cycle-42/lane-a/acceptor/outsider42.py > "$W/outsider42-adapted.py"
for t in native js; do python3 -I "$W/outsider42-adapted.py" $R $t $W/o42a-$t > $O/outsider42-adapted-$t.txt 2>&1; echo "outsider42 adapted $t exit $?"; done
for t in native js; do python3 -I $E/cycle-43/lane-a/acceptor/outsider43.py $R $t $W/o43-$t > $O/outsider43-$t.txt 2>&1; echo "outsider43 $t exit $?"; done
bash $E/cycle-38/lane-b/b7/trace.sh $R $O/b7-$R HEAD > $O/b7-run-$R.txt 2>&1; echo "b7 exit $?"
bash $E/cycle-34/acceptor/m04-initial.sh > $O/m04-initial-$R.txt 2>&1; echo "m04 exit $?"
for p in compile longname probes; do
  f=acc45_${p}_probe_test.mbt; out=$O/$p-$R.txt; [ $p = probes ] && { f=acc45_probes_test.mbt; out=$O/probes45-$R.txt; }; [ $p = compile ] && out=$O/compile-probe-$R.txt
  bash $E/cycle-45/lane-a/acceptor/run-probes.sh $R "$REPO/$out" $W $f; echo "$f exit $?"
done
# the probes of card 4 and of D-11
T=$W/tree-card4; rm -rf "$T"; mkdir -p "$T"; git archive "$R" | tar -x -C "$T"
cp $A/acc48_comma_probe_test.mbt.txt "$T/src/acc48_comma_probe_test.mbt"
cp $A/acc48_comma_migration_probe_wbtest.mbt.txt "$T/src/migration/acc48_comma_migration_probe_wbtest.mbt"
for x in "src/acc48_comma_probe_test.mbt comma" "src/migration/acc48_comma_migration_probe_wbtest.mbt comma-migration"; do
  set -- $x
  { echo "# $1 on src/ of $R"; (cd "$T" && moon test --target native "$1" 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│|^ *$'); } > $O/$2-$R.txt
  echo "$2: $(grep -E '^Total tests' $O/$2-$R.txt)"
done
# the closure of the recorded events (cycle 50), with its outputs in gates/ and not in cycle-50/
mkdir -p "$O/closure"; sed "s#> \"\$HERE/\$t.txt\"#> \"$REPO/$O/closure/\$t.txt\"#" $E/cycle-50/lane-a/closure/run.sh > "$W/closure-run.sh"
grep -c "$O/closure" "$W/closure-run.sh"; STEP=$R bash "$W/closure-run.sh"; echo "closure exit $?"
python3 -I $A/mut48.py "$REPO" $R $W/mut48 > $O/mut48-$R.txt 2>&1; echo "mut48 exit $?"
bash "$(dirname "$0")/compare-gates.sh" $R
