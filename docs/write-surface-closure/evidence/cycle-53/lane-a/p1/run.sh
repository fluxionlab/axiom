#!/usr/bin/env bash
# D-19 P1 on the source commit of M-04 step (6c), run-time side. Every table is derived on that commit: the chain of cycle 40, the
# trait-dispatch probe and edges and the driver edges of cycle 44; then stale_check, then p1t.py with the rule as the only
# stop, with exclusion.tsv next to this script (reasons in facts.md), over the entries at run time. The entries of the migration are
# the other lane's; they are run on the merge.
# One-off evidence tool. usage (repository root): TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-53/lane-a/p1/run.sh <commit>
# From cycle 52 only the exclusion table and the entries differ. read-sites.tsv is that of cycle 52: the four statements are
# where they were, and relabel.py stops when one is not.
# Output: chain/ (stale-check.txt, log.txt), dispatch-log.txt, p1.txt, next to this script; the tables stay in the scratch directory.
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH" PYTHONDONTWRITEBYTECODE=1
V=docs/write-surface-closure/evidence; O=$V/cycle-53/lane-a/p1; Q=$V/cycle-44/lane-b/p1t; SC=$V/cycle-37/review-c36/stale_check.py
REV=$(git rev-parse --short "$1"); W=${TMPDIR:?}/p1-$REV; rm -rf "$W"; mkdir -p "$W" "$O/chain"
RULE="authorize_computation_write authorize_write authorize_output_write own_state_key"
git diff --quiet "$REV" -- src || { echo "src/ of the checkout is not $REV"; exit 2; }
python3 -I - <<'PY' || exit 2
import re
L = open('src/runtime/protocol.mbt').read().split('///|')
b = [x for x in L if 'fn ComputationContext::own_state_key(' in x]
assert len(b) == 1 and 0 < b[0].index('self.authorize_write(InternalState(family~))') < b[0].index('@storage.internal_state_key(')
users = sorted(re.search(r'fn (ComputationContext::\w+)', x).group(1) for x in L if 'self.own_state_key(slot)' in x)
print('own_state_key asks the rule first; callers:', ', '.join(users)); assert len(users) == 5
PY
CH=$V/cycle-40/lane-b/chain/chain.sh; R="python3 -I $PWD/$O/relabel.py $PWD/$O/read-sites.tsv"
awk -v r="$R" '{print} /derive_sites.py storage-sites > /{print "run \"" r " $O/storage-sites.tsv\""} /derive_sites.py s4 > /{print "run \"" r " $O/sites-s4.tsv\""}' $CH > "$W/chain.sh"
diff $CH "$W/chain.sh" | sed "s#$PWD/##g" > "$O/chain/chain.diff"
bash "$W/chain.sh" "$REV" "$W/chain" HEAD; echo "chain exit $?"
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
  for g in base,async,fence,app; do
    echo; echo "## entries $g"
    python3 -I $Q/p1t.py --exclude $O/exclusion.tsv "$W/tv" $g $RULE > "$W/p1-$g.txt"; echo "(p1t.py exit $?)"
    sed -n '/^== union/,$p' "$W/p1-$g.txt"
  done; } > "$O/p1.txt" 2>&1
cat "$O/p1.txt"
