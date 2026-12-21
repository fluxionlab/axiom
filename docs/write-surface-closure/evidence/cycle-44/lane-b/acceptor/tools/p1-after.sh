#!/usr/bin/env bash
# Acceptor c44 lane B: stale_check on the extended tables, then P1 before/after the dispatch edges (checkout root).
S=$1
C="require_entity_owner require_relation_owner require_global_owner require_property_owner require_patch_properties_owned"
X=docs/write-surface-closure/evidence/cycle-40/lane-b/p1/p1x.py
G=docs/write-surface-closure/evidence/cycle-37/review-c36/stale_check.py
for a in '0 sink-encl' '0 all-edges2' '2 all-edges2'; do set -- $a; echo "## stale_check --at $1 $2 (with dispatch edges)"; python3 -B $G --at $1 $S/disp/tables/$2.tsv HEAD; echo "exit=$?"; done
echo "## P1 before (chain tables)"; python3 -I $X $S/chain/tables all $C > $S/p1-before.txt; echo "exit=$?"
echo "## P1 after (chain tables + closure extension + dispatch edges)"; python3 -I $X $S/disp/tables all $C > $S/p1-after.txt; echo "exit=$?"
