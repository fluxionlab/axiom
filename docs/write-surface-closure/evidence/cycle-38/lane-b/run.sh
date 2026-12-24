#!/usr/bin/env bash
# M-04 step (2a0), lane B: run the four deliverables on one commit and write their outputs under out/. One-off, not a gate.
# usage (from the repository root): bash docs/write-surface-closure/evidence/cycle-38/lane-b/run.sh <rev> <scratch-dir>
#   <rev>          the step commit (scripts and docs are taken from it; src/ of the derived tree too)
#   <scratch-dir>  an empty directory outside the repository (trees, compiler probes and carry.py's work trees go there)
# Outputs (out/ next to this script):
#   chain-0a81e35/  the derivation chain on the population tree 0a81e35 (positive control: control.txt, every table
#                   against evidence/cycle-6/derive/ byte for byte; the generated population.md against the docs one;
#                   P1 against evidence/cycle-22/p1-output.txt)
#   chain-step/     the derivation chain on <rev>: tables/, log.txt, view.md, stale-check.txt, p1-output.txt
#   stale-old.txt   stale_check.py on the archived evidence/cycle-6/derive/ tables at <rev> (must exit non-zero)
#   b7-step/        the B (7) trace-up command on <rev>
#   b7-control/     the same on a copy of <rev> with control.mbt.txt appended
#   carry/          the carry.py --bases control
#   unchanged.txt   src/ and evidence/cycle-6/derive/ at <rev> against the fork point 76abaa2
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
REV=$(git rev-parse --short "$1")
mkdir -p "$2"; SC=$(cd "$2" && pwd)
export TMPDIR="$SC/tmp"; mkdir -p "$TMPDIR"
L=docs/write-surface-closure/evidence/cycle-38/lane-b
E=docs/write-surface-closure/evidence
O=$L/out
rm -rf "$O"; mkdir -p "$O"
{
  echo "# rev $REV"
  echo "\$ git diff --stat 76abaa2 $REV -- src README.mbt.md; echo exit=\$?"
  git diff --stat 76abaa2 "$REV" -- src README.mbt.md; echo "exit=$?"
  echo "\$ git diff --quiet 76abaa2 $REV -- $E/cycle-6/derive; echo exit=\$?"
  if git diff --quiet 76abaa2 "$REV" -- $E/cycle-6/derive; then echo exit=0; else echo exit=1; fi
} > "$O/unchanged.txt"
bash $L/chain/chain.sh 0a81e35 "$O/chain-0a81e35" "$REV"
rm -rf "$O/chain-0a81e35/tables"   # byte-identical to evidence/cycle-6/derive/ (control.txt); population.md likewise
rm -f "$O/chain-0a81e35/population.md" "$O/chain-0a81e35/rerun-archive.log"   # identical to docs / to rerun.log (log.txt)
bash $L/chain/chain.sh "$REV" "$O/chain-step" "$REV"
{
  for a in '0 sink-encl' '0 all-edges2' '2 all-edges2'; do
    set -- $a
    echo "\$ python3 -B $E/cycle-37/review-c36/stale_check.py --at $1 $E/cycle-6/derive/$2.tsv $REV"
    if python3 -B $E/cycle-37/review-c36/stale_check.py --at "$1" "$E/cycle-6/derive/$2.tsv" "$REV" > "$SC/stale.out" 2>&1; then st=0; else st=$?; fi
    cat "$SC/stale.out"
    echo "exit=$st"
  done
} > "$O/stale-old.txt"
bash $L/b7/trace.sh "$REV" "$O/b7-step" "$REV"
bash $L/b7/trace.sh "$REV" "$O/b7-control" "$REV" control
bash $L/carry/run.sh "$O/carry" "$SC/carry"
echo "run.sh completed on $REV"
