#!/usr/bin/env bash
# D-19 P1 for M-04 step (6c) on the merge of both lanes, over all entries: evidence/cycle-53/lane-a/p1/run.sh with its exclusion.tsv
# and one more stop. The migration asks the rule through authorize_rebuild_write, so that is a stop too, as authorize_write is; the
# run fails unless its body asks the rule and does nothing else, and prints the declarations that call it. read-sites.tsv has the
# sites of this commit.
# One-off evidence tool. usage (repository root): TMPDIR=<scratch dir> bash docs/write-surface-closure/evidence/cycle-53/lane-b/p1/run.sh <commit>
# Output: chain/ (stale-check.txt, log.txt), dispatch-log.txt, p1.txt, next to this script; the tables stay in the scratch directory.
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH" PYTHONDONTWRITEBYTECODE=1
V=docs/write-surface-closure/evidence; O=$V/cycle-53/lane-b/p1; Q=$V/cycle-44/lane-b/p1t; SC=$V/cycle-37/review-c36/stale_check.py
REV=$(git rev-parse --short "$1"); W=${TMPDIR:?}/p1-$REV; rm -rf "$W"; mkdir -p "$W" "$O/chain"
RULE="authorize_computation_write authorize_write authorize_output_write own_state_key authorize_rebuild_write"
git diff --quiet "$REV" -- src || { echo "src/ of the checkout is not $REV"; exit 2; }
python3 -I - <<'PY' || exit 2
import re
L = open('src/runtime/protocol.mbt').read().split('///|')
b = [x for x in L if 'fn ComputationContext::own_state_key(' in x]
assert len(b) == 1 and 0 < b[0].index('self.authorize_write(InternalState(family~))') < b[0].index('@storage.internal_state_key(')
users = sorted(re.search(r'fn (ComputationContext::\w+)', x).group(1) for x in L if 'self.own_state_key(slot)' in x)
print('own_state_key asks the rule first; callers:', ', '.join(users)); assert len(users) == 5
import glob
A = [(f, x) for f in glob.glob('src/migration/*.mbt') if 'test.mbt' not in f for x in open(f).read().split('///|')]
w = [x for f, x in A if re.search(r'fn authorize_rebuild_write\(', x)]
assert len(w) == 1 and w[0].count('@runtime.authorize_computation_write(') == 1 and w[0].count('raise MigrationError::Runtime(@runtime.output_write_error(owner.id, err))') == 1
names = [re.search(r'fn (\w+(?:::\w+)?)', x).group(1) for f, x in A if 'authorize_rebuild_write(' in x and x != w[0]]
print('authorize_rebuild_write asks the rule; callers:', ', '.join(sorted(names)))
PY
CH=$V/cycle-40/lane-b/chain/chain.sh; R="python3 -I $PWD/$V/cycle-52/lane-a2/p1/relabel.py $PWD/$O/read-sites.tsv"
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
  for g in base,async,fence,app all; do
    echo; echo "## entries $g"
    python3 -I $Q/p1t.py --exclude $V/cycle-53/lane-a/p1/exclusion.tsv "$W/tv" $g $RULE > "$W/p1-$g.txt"; echo "(p1t.py exit $?)"
    sed -n '/^== union/,$p' "$W/p1-$g.txt"
  done; } > "$O/p1.txt" 2>&1
cat "$O/p1.txt"
