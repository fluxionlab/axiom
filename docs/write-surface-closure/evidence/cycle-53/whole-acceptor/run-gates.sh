#!/usr/bin/env bash
# The "must not regress" gates on the commit under acceptance: cycle-52/lane-a-acceptor/run-gates.sh in two parts, because the
# closure runs whole packages and takes the lock. As there, no variants
# (they run through variants.py), outputs in gates/ and closure/. The instrumentation of the closure reads the owner's target,
# which step (6b) moved into ComputationOwner; nothing else of it changed.
# usage (root of a clean clone): bash docs/write-surface-closure/evidence/cycle-53/whole-acceptor/run-gates.sh <commit> <absolute scratch-dir> [gates|closure]
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
R=$1; S=$2
REPO=$(git rev-parse --show-toplevel); cd "$REPO"
E=docs/write-surface-closure/evidence; A=$E/cycle-48/lane-a/acceptor
O=$E/cycle-53/whole-acceptor/gates; W=$S/gw53; PART=${3:-gates}
mkdir -p "$O" "$W/tmp"; export TMPDIR="$W/tmp"
if [ "$PART" = gates ]; then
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
exit
fi
# the closure of the recorded events (cycle 50)
C=$E/cycle-53/whole-acceptor/closure; mkdir -p "$C" "$W/cl"
python3 -I - $E/cycle-50/lane-a/closure/instrument.py "$W/cl/instrument.py" <<'PY'
# instrument.py of cycle 50 with what has changed since: the owner's target (step (6b)), and the signature of
# apply_return_result_in_tx, which takes the computation's id and returns nothing (step (6c))
import sys
s = open(sys.argv[1], encoding="utf-8").read()
def sub(old, new):
    global s
    assert s.count(old) == 1, (s.count(old), old)
    s = s.replace(old, new)
sub("    Some(t) => t.source_key()", "    Some(o) => o.target.source_key()")
sub("""async fn apply_return_result_in_tx(
  ctx :""", """async fn apply_return_result_in_tx(
  computation : String,
  ctx :""")
sub(") -> @storage.RecordMutationEvent? raise", ") -> Unit raise")
sub("apply_return_result_in_tx_inner(ctx,", "apply_return_result_in_tx_inner(computation, ctx,")
open(sys.argv[2], "w", encoding="utf-8").write(s)
PY
cp $E/cycle-50/lane-a/closure/summarize.py "$W/cl/"
sed "s#^HERE=.*#HERE=\"$W/cl\"#; s#> \"\$HERE/\$t.txt\"#> \"$REPO/$C/\$t.txt\"#" $E/cycle-50/lane-a/closure/run.sh > "$W/cl/run.sh"
STEP=$R bash "$W/cl/run.sh"; echo "closure exit $?"
# a package that does not compile leaves no count, and the residual of the others is still 0
for t in native js; do for x in core driver storage runtime computations async_computations migration write_model_prototype root; do
  grep -q "^$t-$x: Total tests" "$C/$t.txt" || echo "NO COUNT: $t $x"; done; done
