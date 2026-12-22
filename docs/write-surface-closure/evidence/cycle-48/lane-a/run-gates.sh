#!/usr/bin/env bash
# Cycle 48 lane A worker: the "不得退化" gates of evidence/cycle-46/lane-a/acceptance.md on the step commit (the same
# commands as evidence/cycle-46/lane-a/run-gates.sh), then on the same commit: the cycle-45 acceptor's three probes,
# the cycle-46 acceptor's two probes (card 3) and the review's probe 04, the cycle-46 acceptor's variants (mut46.py)
# and the cycle-42 acceptor's variants N1-N8. Run from the root of the lane worktree on a clean working tree whose
# HEAD has the src/ of <step-commit>; docs are read from HEAD. Outputs go to gates/ next to this file.
# usage: bash docs/write-surface-closure/evidence/cycle-48/lane-a/run-gates.sh <step-commit> <absolute scratch-dir>
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
R=$1; S=$2
REPO=$(git rev-parse --show-toplevel); cd "$REPO"
E=docs/write-surface-closure/evidence
O=$E/cycle-48/lane-a/gates; W=$S/gw48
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
# The probes of card 3 (cycle-46 acceptor) and the review's probe 04, on the step commit. A probe is a test file put
# into a copy of the tree; what it prints is the record (its own assertions, if any, were written for da4a842).
T=$W/tree-probes46; rm -rf "$T"; mkdir -p "$T"; git archive "$R" | tar -x -C "$T"
cp $E/cycle-46/lane-a/acceptor/acc46_probes_test.mbt.txt "$T/src/acc46_probes_test.mbt"
cp $E/cycle-46/lane-a/acceptor/acc46_migration_probe_wbtest.mbt.txt "$T/src/migration/acc46_migration_probe_wbtest.mbt"
cp $E/cycle-46/review-c46/04-manifest-order-probe_wbtest.mbt.txt "$T/src/migration/rc46_manifest_order_probe_wbtest.mbt"
for f in src/acc46_probes_test.mbt src/migration/acc46_migration_probe_wbtest.mbt src/migration/rc46_manifest_order_probe_wbtest.mbt; do
  b=$(basename $f .mbt)
  { echo "# $f on src/ of $R"; (cd "$T" && moon test --target native "$f" 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│|^ *$'); echo "exit=$?"; } > $O/$b-$R.txt
  echo "$b : $(grep -E '^Total tests' $O/$b-$R.txt | tail -n 1)"
done
# The cycle-46 acceptor's variants on the step commit.
python3 -I $E/cycle-46/lane-a/acceptor/mut46.py "$REPO" $R $W/mut46 > $O/mut46-on-$R.txt 2>&1; echo "mut46 exit $?"
# The cycle-42 acceptor's variants N1-N8 on the step commit (N2 and N8 edit the check this step deletes: their
# anchors no longer exist and the script stops there; the others are run one by one).
N=$W/n-tree; rm -rf "$N"; mkdir -p "$N"; git archive "$R" | tar -x -C "$N"
(cd "$N" && ln -s "$REPO/node_modules" node_modules 2>/dev/null; true)
: > $O/cycle42-n-variants-on-$R.txt
python3 -I - "$N" "$REPO/$O/cycle42-n-variants-on-$R.txt" "$REPO/$E/cycle-42/lane-a/acceptor/mutations.py" <<'PY'
import pathlib, subprocess, sys, re
wt, out, src = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3]).read_text()
ns = {}
exec(compile(src.split("\ndef ")[0].replace("WT = pathlib.Path(sys.argv[1])", "WT = None").replace("OUT = pathlib.Path(sys.argv[2])", "OUT = None").replace('TARGET = sys.argv[3] if len(sys.argv) > 3 else "native"', 'TARGET = "native"'), "mutations.py", "exec"), ns)
lines = []
for name, desc, path, old, new in ns["MUTATIONS"]:
    lines.append(f"## {name} {desc}")
    fp = None
    if path is not None:
        fp = wt / path
        orig = fp.read_text()
        n = orig.count(old)
        if n != 1:
            lines.append(f"   not run: the snippet this variant replaces occurs {n} time(s) in {path}")
            continue
        fp.write_text(orig.replace(old, new))
    try:
        for pkg, f in [("fluxionlab/axiom/async_computations", "async_declared_target_test.mbt"),
                       ("fluxionlab/axiom/runtime", "computation_handle_id_pinning_test.mbt")]:
            p = subprocess.run(["moon", "test", "--target", "native", "-p", pkg, "--file", f], cwd=wt, capture_output=True, text=True)
            o = p.stdout + p.stderr
            tot = [l for l in o.splitlines() if l.startswith("Total tests")]
            lines.append(f"   {f}: {tot[-1] if tot else 'NO TOTAL (build error?)'}")
            for l in o.splitlines():
                if " failed: " in l and "(\"" in l:
                    lines.append("      failed: " + l.split("(\"", 1)[1].split("\")", 1)[0])
    finally:
        if fp is not None:
            fp.write_text(orig)
out.write_text("\n".join(lines) + "\n")
PY
echo "cycle42 N variants exit $?"
git status --short -- . ":!$E/cycle-48/lane-a" > $O/repo-status-after-gates.txt
