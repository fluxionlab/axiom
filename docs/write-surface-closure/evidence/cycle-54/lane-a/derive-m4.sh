#!/usr/bin/env bash
# Step (7) of M-04 on <M4>: P1, the exclusion list, the F-15 lists, the climb of contract 1 B (7), contract 1 B (2)(3), what locked rows
# to adjudicate again, the P2 probes, B3, the count of what is left. src/ of the checkout must be that of <M4>. Everything written goes to this directory.
# usage (repository root): [P2_LOCK=<file>] bash docs/write-surface-closure/evidence/cycle-54/lane-a/derive-m4.sh <M4, 7 characters> <scratch dir>
# With P2_LOCK the tests of P2 run under lockf on that file. Rows of step (8) are read from HEAD: commit them first.
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH" PYTHONDONTWRITEBYTECODE=1
E=docs/write-surface-closure/evidence; O=$E/cycle-54/lane-a; M4=$1; W=$2
git diff --quiet "$M4" -- src || { echo "src/ of the checkout is not $M4"; exit 2; }
mkdir -p "$W/p1" "$W/b7" "$W/seg"
git rev-parse --short=7 "$M4" > $O/population/m4.txt
TMPDIR=$W/p1 bash $O/p1/run.sh "$M4" > "$W/p1.log" 2>&1; echo "p1 exit $?"
python3 -B $O/p1/exclusion_carry.py "$M4" "$W/seg" > $O/p1/exclusion-carry.txt; echo "exclusion carry exit $?"
bash $E/cycle-42/lane-a/f15_lists.sh "$M4" > $O/f15/f15-lists-$M4.txt; echo "f15 exit $?"
rm -rf "$W/b7/out"; TMPDIR=$W/b7 bash $E/cycle-38/lane-b/b7/trace.sh "$M4" "$W/b7/out" HEAD > "$W/b7.log" 2>&1; echo "b7 exit $?"
cp "$W"/b7/out/* $O/b7/
python3 -B $O/closing_rows.py > $O/closing-rows.txt; echo "closing rows exit $?"
# the locked rows as of the start of the step; the rows of step (8) committed since, on whatever commit each was adjudicated, are compared apart
python3 -B $O/population/carry_segments.py 5e219b3 $E/cycle-34/bases.tsv "$M4" "$W/seg" > $O/population/carry-segments.txt; echo "carry exit $?"
DONE=$(git grep -hoE "^    '(TR|HX|SC|OV|AD|SW|SN)-[0-9]+': \(" HEAD -- $E/cycle-6/derive/classified.d | grep -oE '[A-Z]+-[0-9]+' | sort -u | paste -sd, -)
python3 -B $O/population/carry_segments.py HEAD $E/cycle-34/bases.tsv "$M4" "$W/seg" "$DONE" > $O/population/carry-calibration.txt; echo "carry of the rows of step (8) exit $?"
bash $E/cycle-34/acceptor/m04-initial.sh > $O/gates/m04-initial.txt; echo "m04-initial exit $?"
bash $E/cycle-25/gate/07-ungated-storage-symbols.sh "$M4" > $O/gates/ungated-storage-symbols.txt; echo "ungated storage symbols exit $?"
${P2_LOCK:+lockf -k "$P2_LOCK"} bash $O/b3/p2-run.sh "$M4" "$W" > "$W/p2.log" 2>&1; echo "p2 exit $?"
# every row to adjudicate on M4, those adjudicated since included: what was left at the start, and the rows added since
python3 -B $O/population/unadjudicated.py 5e219b3 ids "$W/ids-start.txt" > /dev/null && python3 -B $O/population/unadjudicated.py WORKTREE ids "$W/ids.txt" > /dev/null; echo "ids exit $?"
sort -u "$W/ids-start.txt" "$W/ids.txt" > "$W/ids-all.txt"
python3 -B $O/b3/b3.py "$M4" "$W/p1/p1-$M4/tv" "$W/seg" "$W/ids-all.txt" > $O/b3/b3.txt; echo "b3 exit $?"
python3 -B $O/population/unadjudicated.py WORKTREE > $O/population/unadjudicated.txt; python3 -B $O/population/batches.py "$W/ids.txt" > $O/population/batches.tsv; echo "batches exit $?"
