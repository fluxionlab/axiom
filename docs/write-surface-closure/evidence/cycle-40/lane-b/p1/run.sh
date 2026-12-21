#!/usr/bin/env bash
# P1 trial of the M-04 step (2a) first batch. Run from the repository root of a checkout whose src/ is <rev>.
# usage: bash docs/write-surface-closure/evidence/cycle-40/lane-b/p1/run.sh <rev>
# Input tables: out/chain-step/tables, re-derived by chain/chain.sh on the batch commit (run-chain.sh).
# Output: p1-run.txt next to this script.
set -uo pipefail
P=docs/write-surface-closure/evidence/cycle-40/lane-b/p1
T=docs/write-surface-closure/evidence/cycle-40/lane-b/out/chain-step/tables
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
  run "cmp <(python3 -I docs/write-surface-closure/evidence/cycle-22/p1.py $T all $C) <(python3 -I $P/p1x.py $T all $C) && echo identical"
  echo "## P1 with the exclusion table and the six declarations as focus"
  run "python3 -I $P/p1x.py --exclude $P/exclusion.tsv --focus $P/six.txt $T all $C"
  echo "## control: an exclusion row for a declaration the union reports once is applied"
  run "python3 -I $P/p1x.py --exclude $P/control-exclusion-applied.tsv $T all $C | grep -E '^(entries|EXCLUDED|EXCLUSION|== union)'"
  echo "## control: exclusion rows for a guarded stop and for a path are refused (exit 3)"
  run "python3 -I $P/p1x.py --exclude $P/control-exclusion-refused.tsv $T all $C | grep -E '^(== union|EXCLUSION)' ; test \${PIPESTATUS[0]} -eq 3"
} > "$P/p1-run.txt" 2>&1
cat "$P/p1-run.txt"
