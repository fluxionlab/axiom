#!/usr/bin/env bash
# P1 on the M-04 step (2a) second batch. Run from the repository root of a checkout whose src/ is <rev>.
# usage: bash docs/write-surface-closure/evidence/cycle-41/lane-b/p1/run.sh <rev>
# Input tables: out/chain-step/tables, re-derived on <rev> by evidence/cycle-40/lane-b/chain/chain.sh.
# p1x.py is evidence/cycle-40/lane-b/p1/p1x.py, unchanged. Output: p1-run.txt next to this script.
set -uo pipefail
P=docs/write-surface-closure/evidence/cycle-41/lane-b/p1
X=docs/write-surface-closure/evidence/cycle-40/lane-b/p1/p1x.py
T=docs/write-surface-closure/evidence/cycle-41/lane-b/out/chain-step/tables
C="require_entity_owner require_relation_owner require_global_owner require_property_owner require_patch_properties_owned"
REV=$(git rev-parse --short "$1")
run() { echo "\$ $*"; eval "$@"; echo "exit=$?"; }
{
  run "git diff --quiet $REV -- src"
  echo "## gate: stale_check on the tables P1 reads, at the working tree's src"
  for a in '0 sink-encl' '0 all-edges2' '2 all-edges2'; do
    set -- $a
    run "python3 -B docs/write-surface-closure/evidence/cycle-37/review-c36/stale_check.py --at $1 $T/$2.tsv $REV"
  done
  echo "## p1x.py without options is byte-identical to p1.py"
  run "cmp <(python3 -I docs/write-surface-closure/evidence/cycle-22/p1.py $T all $C) <(python3 -I $X $T all $C) && echo identical"
  echo "## the union without exclusions equals the first batch's (cycle 40) step-8 list, line numbers dropped"
  run "diff <(python3 -I $X $T all $C | sed -n '/^== union/,\$p' | grep -E '^(REPORT|GUARDED)' | cut -f1,2,3 | sed 's/:[0-9]*\t/\t/' | sort) <(sed 's/:[0-9]*\t/\t/' docs/write-surface-closure/evidence/cycle-40/lane-b/p1/step8-list.tsv | sort) && echo same-44"
  echo "## P1 with the exclusion table and the nineteen rows as focus"
  run "python3 -I $X --exclude $P/exclusion.tsv --focus $P/nineteen.txt $T all $C"
  echo "## outgoing call edges of schedule_timer and of apply_computation_output in the edge table"
  run "awk -F'\t' '\$3==\"src/runtime/protocol.mbt:306\" || \$3==\"src/runtime/scheduler.mbt:1513\"' $T/all-edges2.tsv"
} > "$P/p1-run.txt" 2>&1
cat "$P/p1-run.txt"
