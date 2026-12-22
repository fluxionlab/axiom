#!/usr/bin/env bash
# D-19 P1 on the commit of the second part of M-04 step (6a). Every table is derived on that commit: the chain of cycle 40, the
# trait-dispatch probe and edges and the driver edges of cycle 44; then stale_check, then p1t.py with the rule as the only
# stop, with the exclusion table of cycle 45, over the entries at run time and over all entries.
# One-off evidence tool. usage (repository root): TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-51/lane-a2/p1/run.sh <commit>
# Output: chain/ (stale-check.txt, log.txt), dispatch-log.txt, p1.txt, scope.txt, next to this script; the tables stay in the scratch directory.
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH" PYTHONDONTWRITEBYTECODE=1
V=docs/write-surface-closure/evidence; O=$V/cycle-51/lane-a2/p1; Q=$V/cycle-44/lane-b/p1t; SC=$V/cycle-37/review-c36/stale_check.py
REV=$(git rev-parse --short "$1"); W=${TMPDIR:?}/p1-$REV; rm -rf "$W"; mkdir -p "$W" "$O/chain"
RULE="authorize_computation_write authorize_write authorize_output_write"
git diff --quiet "$REV" -- src || { echo "src/ of the checkout is not $REV"; exit 2; }
bash $V/cycle-40/lane-b/chain/chain.sh "$REV" "$W/chain" HEAD; echo "chain exit $?"
cp "$W/chain/stale-check.txt" "$W/chain/log.txt" "$O/chain/"
python3 -B $Q/dispatch_probe.py "$REV" "$W/probe" "$W/dispatch" > "$W/probe.out" 2>&1; echo "dispatch probe exit $?"
tail -4 "$W/dispatch/log.txt" > "$O/dispatch-log.txt"
T=$W/chain/tables
python3 -B $Q/dispatch_edges.py "$T" "$W/dispatch" "$W/td" > /dev/null; echo "dispatch edges exit $?"
python3 -B $Q/driver_edges.py "$T" "$W/td" "$W/tv" > /dev/null; echo "driver edges exit $?"
{ echo "# P1 on $REV; stops: $RULE"
  echo "## stale_check on the tables p1t.py reads"
  for a in '0 sink-encl' '0 all-edges2' '2 all-edges2'; do set -- $a
    echo "--at $1 $2.tsv: $(python3 -B $SC --at "$1" "$W/tv/$2.tsv" "$REV" | tail -1) exit=${PIPESTATUS[0]}"; done
  for g in base,async,fence,app all; do
    echo; echo "## entries $g"
    python3 -I $Q/p1t.py --exclude $V/cycle-45/lane-b/p1t/exclusion.tsv "$W/tv" $g $RULE > "$W/p1-$g.txt"; echo "(p1t.py exit $?)"
    sed -n '/^== union/,$p' "$W/p1-$g.txt"
  done; } > "$O/p1.txt" 2>&1
cat "$O/p1.txt"
