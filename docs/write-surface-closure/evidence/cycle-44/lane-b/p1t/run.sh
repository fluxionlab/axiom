#!/usr/bin/env bash
# P1 before and after the trait-dispatch edges (P-22 supplementary conclusion 5), M-04 step (2a) third batch.
# Run from the repository root of a checkout whose src/ is <rev>.
# usage: bash docs/write-surface-closure/evidence/cycle-44/lane-b/p1t/run.sh <rev>
# Inputs, all derived on <rev> and committed next to this script:
#   ../out/chain-step/tables  : chain.sh's tables (evidence/cycle-40/lane-b/chain/chain.sh <rev> ... HEAD)
#   dispatch/                 : dispatch_probe.py <rev> (compiler-resolved trait call sites; slow, not rerun here)
#   tables-dispatch/          : dispatch_edges.py ../out/chain-step/tables dispatch tables-dispatch (rerun and compared here)
# Output: p1t-run.txt next to this script.
set -uo pipefail
P=docs/write-surface-closure/evidence/cycle-44/lane-b/p1t
T=docs/write-surface-closure/evidence/cycle-44/lane-b/out/chain-step/tables
TD=$P/tables-dispatch
SC=docs/write-surface-closure/evidence/cycle-37/review-c36/stale_check.py
C="require_entity_owner require_relation_owner require_global_owner require_property_owner require_patch_properties_owned"
REV=$(git rev-parse --short "$1")
TMP=$(mktemp -d)
run() { echo "\$ $*"; eval "$@"; echo "exit=$?"; }
{
  run "git diff --quiet $REV -- src"
  echo "## gate: stale_check on the chain tables and on the tables with dispatch edges, at the working tree's src"
  for t in "$T" "$TD"; do
    for a in '0 sink-encl' '0 all-edges2' '2 all-edges2'; do
      set -- $a
      run "python3 -B $SC --at $1 $t/$2.tsv $REV"
    done
  done
  echo "## tables-dispatch is what dispatch_edges.py makes from the chain tables and dispatch/"
  run "python3 -B $P/dispatch_edges.py $T $P/dispatch $TMP/td > /dev/null && for f in sink-encl all-edges2 dispatch-edges; do cmp $TMP/td/\$f.tsv $TD/\$f.tsv || exit 1; done && echo same"
  echo "## p1t.py without options on the chain tables is byte-identical to evidence/cycle-22/p1.py"
  run "cmp <(python3 -I docs/write-surface-closure/evidence/cycle-22/p1.py $T all $C) <(python3 -I $P/p1t.py $T all $C) && echo identical"
  echo "## P1 union before (chain tables) and after (dispatch edges): declarations that change status"
  run "diff <(python3 -I $P/p1t.py $T all $C | sed -n '/^== union/,\$p' | grep -E '^(REPORT|GUARDED)' | cut -f1,3 | sort) <(python3 -I $P/p1t.py $TD all $C | sed -n '/^== union/,\$p' | grep -E '^(REPORT|GUARDED)' | cut -f1,3 | sort)"
  echo "## positive control before the edges (chain tables)"
  run "python3 -I $P/p1t.py --focus $P/control.txt $T all $C | sed -n '/^== focus/,\$p'"
  echo "## positive control after the edges"
  run "python3 -I $P/p1t.py --focus $P/control.txt $TD all $C | sed -n '/^== focus/,\$p'"
  echo "## one shortest path from the entries to each declaration the union reports only after the edges"
  run "python3 -I $P/p1t.py $T all $C | sed -n '/^== union/,\$p' | grep '^REPORT' | cut -f3 | sort > $TMP/before.txt; python3 -I $P/p1t.py $TD all $C | sed -n '/^== union/,\$p' | grep '^REPORT' | cut -f3 | sort > $TMP/after.txt; comm -13 $TMP/before.txt $TMP/after.txt > $TMP/new.txt; cat $TMP/new.txt | wc -l"
  run "python3 -I $P/paths.py $TD $TMP/new.txt $C"
  run "python3 -I $P/paths.py $TD $P/control.txt $C"
  echo "## entry set (P-22 supplementary conclusion 5 (e)): every ComputationHandle implementation in non-test src/"
  echo "## (dispatch/impls.tsv), whether it is a node of the edge table, and whether the base group takes it as an entry"
  run "python3 -I - $P/dispatch/impls.tsv $TD <<'PY'
import re, sys
imp, td = sys.argv[1], sys.argv[2]
nodes = set()
for l in open(td + '/all-edges2.tsv', encoding='utf-8'):
    f = l.rstrip('\n').split('\t'); nodes.add(f[0]); nodes.add(f[2])
for l in open(td + '/sink-encl.tsv', encoding='utf-8'):
    f = l.rstrip('\n').split('\t'); nodes.add(f[0] + ':' + f[1])
rows = [l.rstrip('\n').split('\t') for l in open(imp, encoding='utf-8')]
rows = [r for r in rows if r[0] == 'ComputationHandle' and r[5] == 'src']
bad = 0; per = {}
for t, m, at, name, ty, _ in rows:
    entry = bool(re.match(r'impl (@runtime\.)?ComputationHandle for ', name))
    node = at in nodes
    per.setdefault(ty, [0, 0, 0])
    per[ty][0] += 1; per[ty][1] += node; per[ty][2] += (node and entry)
    if not entry: bad += 1; print('NOT-AN-ENTRY-BY-NAME', at, name)
for ty in sorted(per):
    n, nd, en = per[ty]
    print(f'{ty}\timpl methods {n}\tnodes {nd}\tnodes taken as base entries {en}')
print('implementations', len(rows), 'types', len(per), 'not matched by the base rule', bad)
sys.exit(1 if bad else 0)
PY"
  echo "## P1 after the edges, with the exclusion table and the third batch's 28 candidate rows and the 4 driver implementations as focus"
  run "python3 -I $P/p1t.py --exclude $P/exclusion.tsv --focus $P/batch.txt $TD all $C"
  echo "## the dispatch points cycle 41 found reached but not reported (acceptor/07-trait-dispatch-reached.txt): each"
  echo "## implementation with a write sink below it, and the P1 status (with the exclusion table) of every sink-enclosing"
  echo "## declaration below it"
  run "python3 -I $P/p1t.py --exclude $P/exclusion.tsv $TD all $C > $TMP/excl.txt; python3 -I $P/dispatch_reach.py $TD $TMP/excl.txt $C"
  echo "## closures in non-test src/ whose body holds a write sink (D-19 P1, second point of review c42): the declaration"
  echo "## that writes each, whether the P1 entries reach it, and the call or binding that receives the closure"
  run "python3 -I $P/closures.py $T $TD $C"
  echo "## the two driver traits dispatch_probe.py does not probe (DatabaseDriver, TransactionConn): every chain S3/S4 site"
  echo "## gets an edge to every non-test src/ implementation of execute/query (driver_edges.py, over-approximation);"
  echo "## stale check of the new table, then the union REPORT/GUARDED diff against the dispatch tables"
  run "python3 -B $P/driver_edges.py $T $TD $TMP/tv && for a in '0 sink-encl' '0 all-edges2' '2 all-edges2'; do set -- \$a; python3 -B $SC --at \$1 $TMP/tv/\$2.tsv $REV | tail -1; done"
  run "diff <(python3 -I $P/p1t.py $TD all $C | sed -n '/^== union/,\$p' | grep -E '^(REPORT|GUARDED)' | cut -f1,2,3 | sort) <(python3 -I $P/p1t.py $TMP/tv all $C | sed -n '/^== union/,\$p' | grep -E '^(REPORT|GUARDED)' | cut -f1,2,3 | sort)"
  run "python3 -I $P/p1t.py --exclude $P/exclusion.tsv --focus $P/batch.txt $TMP/tv all $C | grep '^entries' | tail -1"
} > "$P/p1t-run.txt" 2>&1
rm -rf "$TMP"
cat "$P/p1t-run.txt"
