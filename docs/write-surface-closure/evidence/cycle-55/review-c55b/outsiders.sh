#!/bin/bash
# Contract 1 A on M4: the attacks written from a module outside, by the scripts of the steps that closed each. usage (root of a clean clone):
# outsiders.sh <M4> <work dir>. No PostgreSQL. Segments: 34 (1)-(4), 41 and 42 (5), 42 (6), 43 (7), 51 (8), 50 (9); ts and map: the test support, the mapping and the graph. The outputs go to <work dir>/<name>-<target>.txt.
R=$1; W=$2; E=docs/write-surface-closure/evidence; mkdir -p "$W/tmp"; export TMPDIR="$W/tmp" PYTHONDONTWRITEBYTECODE=1; REPO=$(git rev-parse --show-toplevel)
sed "s#/private/tmp/claude-501/s/189661908435/scratchpad/c34-outsider/#$W/c34-outsider/#" $E/cycle-34/outsider.py > "$W/outsider34.py"
sed 's/AsyncComputeOutcome::SyncMutations(emitted)/AsyncComputeOutcome::SyncMutations/' $E/cycle-42/lane-a/acceptor/outsider42.py > "$W/outsider42.py"
for t in native js; do
  python3 -B $E/cycle-38/lane-a/acceptor/outsider_ts.py "$REPO" "$R" $t "$W/ots-$t" > "$W/ts-$t.txt" 2>&1; echo "ts $t exit $?"
  python3 -B "$W/outsider34.py" "$R" $t > "$W/34-$t.txt" 2>&1; echo "34 $t exit $?"
  python3 -B $E/cycle-41/lane-a/acceptor/outsider41.py "$R" $t "$W/o41-$t" > "$W/41-$t.txt" 2>&1; echo "41 $t exit $?"
  python3 -I "$W/outsider42.py" "$R" $t "$W/o42-$t" > "$W/42-$t.txt" 2>&1; echo "42 $t exit $?"
  python3 -I $E/cycle-43/lane-a/acceptor/outsider43.py "$R" $t "$W/o43-$t" > "$W/43-$t.txt" 2>&1; echo "43 $t exit $?"
  python3 -B $E/cycle-50/lane-a/outsider/outsider50.py "$R" $t after "$W/o50-$t" > "$W/50-$t.txt" 2>&1; echo "50 $t exit $?"
  python3 -B $E/cycle-51/lane-a-acceptor/probes/outsider51a.py "$R" $t "$W/o51-$t" > "$W/51-$t.txt" 2>&1; echo "51 $t exit $?"
  bash $E/cycle-55/lane-b-table-map/tests/outsider.sh "$R" "$W" $t > "$W/map-$t.txt" 2>&1; echo "map $t exit $?"
done
# the rest of segment (5): a scheduler and a context of one's own from outside; the four ways through a factory, which only run, are tests of the kernel
for t in native js; do
  python3 -B $E/cycle-35/acceptor/outsider-own.py "$R" $t "$W/o35-$t" > "$W/35-$t.txt" 2>&1; echo "35 $t exit $?"
  python3 -B $E/cycle-36/acceptor/outsider-own.py "$R" $t "$W/o36-$t" > "$W/36-$t.txt" 2>&1; echo "36 $t exit $?"
  rm -rf "$W/tree"; mkdir -p "$W/tree"; git archive "$R" | tar -x -C "$W/tree"; [ -d node_modules ] && ln -s "$REPO/node_modules" "$W/tree/node_modules"
  { for f in computation_owner_pinning_test computation_handle_id_pinning_test; do echo "# $f"; (cd "$W/tree" && moon test --target $t src/runtime/$f.mbt 2>&1 | grep -E '^Total|failed:|rror' ); done; } > "$W/pinning-$t.txt"; cat "$W/pinning-$t.txt"
done
