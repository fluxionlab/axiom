#!/usr/bin/env bash
# M-04 step (2a) fourth (last) batch, cycle 45 lane B: P1 with the cycle-44 edge method (trait-dispatch edges plus the
# driver-trait edges) on <rev>, the fourth batch's focus, and the coverage check over every accepted batch list.
# One-off evidence tool, not a gate, not maintained.
# Run from the repository root of a checkout whose src/ is <rev>.
# usage: TMPDIR=<scratch> bash docs/write-surface-closure/evidence/cycle-45/lane-b/p1t/run.sh <rev>
# Inputs:
#   ../out/chain-step/tables : chain.sh's tables derived on <rev> (evidence/cycle-40/lane-b/chain/chain.sh <rev> ... HEAD)
#   cycle-44 p1t/dispatch/   : the compiler-resolved trait call sites; dispatch_probe.py was rerun on <rev> outside this
#                              script and its output compared with this directory (dispatch-rerun.txt)
#   cycle-44 p1t/*.py        : p1t.py, dispatch_edges.py, driver_edges.py, paths.py, rows.py, used unchanged
#   batch.txt, exclusion.tsv, batches.tsv, coverage.py : this step's inputs, next to this script
# Output: p1t-run.txt next to this script.
set -uo pipefail
P=docs/write-surface-closure/evidence/cycle-45/lane-b/p1t
Q=docs/write-surface-closure/evidence/cycle-44/lane-b/p1t
T=docs/write-surface-closure/evidence/cycle-45/lane-b/out/chain-step/tables
SC=docs/write-surface-closure/evidence/cycle-37/review-c36/stale_check.py
C="require_entity_owner require_relation_owner require_global_owner require_property_owner require_patch_properties_owned"
REV=$(git rev-parse --short "$1")
TMP=$(mktemp -d "${TMPDIR:-/tmp}/p1t.XXXXXX")
run() { echo "\$ $*"; eval "$@"; echo "exit=$?"; }
{
  run "git diff --quiet $REV -- src"
  echo "## the chain tables of this step against the cycle-44 ones (derived on d7035e6; src/ is the same on both revs)"
  run "git diff --quiet d7035e6 $REV -- src && echo 'src identical'"
  run "for f in $T/*.tsv; do cmp -s \$f $Q/../out/chain-step/tables/\$(basename \$f) || echo DIFF \$f; done; ls $T/*.tsv | wc -l"
  echo "## trait-dispatch edges (cycle-44 dispatch_edges.py) on this step's chain tables, compared with cycle-44 tables-dispatch/"
  run "python3 -B $Q/dispatch_edges.py $T $Q/dispatch $TMP/td > /dev/null && for f in sink-encl all-edges2 dispatch-edges; do cmp $TMP/td/\$f.tsv $Q/tables-dispatch/\$f.tsv || exit 1; done && echo same"
  echo "## driver-trait edges (cycle-44 driver_edges.py) on top"
  run "python3 -B $Q/driver_edges.py $T $TMP/td $TMP/tv > /dev/null && wc -l < $TMP/tv/driver-edges.tsv"
  echo "## gate: stale_check on the chain tables, the dispatch tables and the driver tables"
  for t in "$T" "$TMP/td" "$TMP/tv"; do
    for a in '0 sink-encl' '0 all-edges2' '2 all-edges2'; do
      set -- $a
      echo "\$ python3 -B $SC --at $1 <${t##*/}>/$2.tsv $REV"; python3 -B $SC --at $1 $t/$2.tsv $REV | tail -1; echo "exit=${PIPESTATUS[0]}"
    done
  done
  echo "## P1 union on the driver tables, without the exclusion table: REPORT and GUARDED names"
  run "python3 -I $Q/p1t.py $TMP/tv all $C | sed -n '/^== union/,\$p' | grep -E '^(REPORT|GUARDED)' | cut -f1,3 | sort"
  echo "## P1 on the driver tables, with this step's exclusion table and the fourth batch as focus"
  run "(python3 -I $Q/p1t.py --exclude $P/exclusion.tsv --focus $P/batch.txt $TMP/tv all $C > $TMP/excl.txt; e=\$?; cat $TMP/excl.txt; exit \$e)"
  echo "## coverage: every REPORT, GUARDED and EXCLUDED declaration of the union above against the accepted batch lists"
  run "python3 -I $P/coverage.py $P/batches.tsv $TMP/excl.txt"
  echo "## one shortest path from the entries to each fourth-batch row (driver tables)"
  run "python3 -I $Q/paths.py $TMP/tv $P/batch.txt $C"
  echo "## nearest public callers of each fourth-batch row and their population.md rows (chain tables; the four driver"
  echo "## implementations are not nodes there, their rows are their own: population.md TR-088..TR-091)"
  run "python3 -I $Q/rows.py $T docs/write-surface-closure/population.md $P/batch.txt"
} > "$P/p1t-run.txt" 2>&1
rm -rf "$TMP"
cat "$P/p1t-run.txt"
