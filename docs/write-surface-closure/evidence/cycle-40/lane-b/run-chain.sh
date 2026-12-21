#!/usr/bin/env bash
# M-04 step (2a) first batch, lane B: the derivation chain (with the card-1 fix) on 0a81e35 and on the batch tree, run
# from the repository root of a PLAIN clone (not a worktree). One-off, not a gate.
# usage: bash docs/write-surface-closure/evidence/cycle-40/lane-b/run-chain.sh <src-rev> <scratch-dir>
#   <src-rev>      the tree whose src/ P1 reports on (the batch commit or any commit with the same src/)
#   <scratch-dir>  an empty directory outside the repository
# Outputs under out/ next to this script:
#   chain-0a81e35/  positive control: control.txt (every table against evidence/cycle-6/derive/), log.txt, p1-output.txt,
#                   rerun.log, historic-reads.txt (the segments of 01-rerun.sh that read earlier commits)
#   chain-step/     the chain on <src-rev>: tables/, log.txt, view.md, stale-check.txt, p1-output.txt, rerun.log,
#                   historic-reads.txt
#   environment.txt whether the checkout is a worktree, and its git-common-dir as git prints it
#   stale-prev.txt  stale_check.py on the tables cycle 38 derived on 7e20c0a, at <src-rev>
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
REV=$(git rev-parse --short "$1")
mkdir -p "$2"; SC=$(cd "$2" && pwd)
export TMPDIR="$SC/tmp"; mkdir -p "$TMPDIR"
L=docs/write-surface-closure/evidence/cycle-40/lane-b
E=docs/write-surface-closure/evidence
O=$L/out
mkdir -p "$O"
{
  echo "\$ git rev-parse --git-common-dir --git-dir --show-toplevel"
  git rev-parse --git-common-dir --git-dir --show-toplevel
  echo "\$ git worktree list | wc -l"
  git worktree list | wc -l
  echo "\$ git diff --quiet 8fa5caf $REV -- src; echo exit=\$?"
  if git diff --quiet 8fa5caf "$REV" -- src; then echo exit=0; else echo exit=1; fi
} > "$O/environment.txt"
historic() {  # the 11 segments of 01-rerun.sh that read earlier commits (cycle-38 card 1), and any failure to read one
  local log=$1
  echo "segments reading earlier commits (git show / git archive / git diff <rev>):"
  grep -c -E 'git (show|archive|diff) [^-]' "$E/cycle-6/01-rerun.sh" || true
  echo "lines 'invalid object name|bad revision|bad object|fatal:' in rerun.log:"
  grep -c -E 'invalid object name|bad revision|bad object|fatal:' "$log" || true
  echo "segments ending exit=128:"
  grep -c '^exit=128' "$log" || true
  echo "exit-status histogram:"
  grep '^exit=' "$log" | sort | uniq -c
}
rm -rf "$O/chain-0a81e35" "$O/chain-step"
bash $L/chain/chain.sh 0a81e35 "$O/chain-0a81e35" HEAD
rm -rf "$O/chain-0a81e35/tables" "$O/chain-0a81e35/population.md" "$O/chain-0a81e35/rerun-archive.log"
historic "$O/chain-0a81e35/rerun.log" > "$O/chain-0a81e35/historic-reads.txt"
bash $L/chain/chain.sh "$REV" "$O/chain-step" HEAD
historic "$O/chain-step/rerun.log" > "$O/chain-step/historic-reads.txt"
{
  for a in '0 sink-encl' '0 all-edges2' '2 all-edges2'; do
    set -- $a
    echo "\$ python3 -B $E/cycle-37/review-c36/stale_check.py --at $1 $E/cycle-38/lane-b/out/chain-step/tables/$2.tsv $REV"
    if python3 -B $E/cycle-37/review-c36/stale_check.py --at "$1" "$E/cycle-38/lane-b/out/chain-step/tables/$2.tsv" "$REV" > "$SC/stale.out" 2>&1; then st=0; else st=$?; fi
    cat "$SC/stale.out"; echo "exit=$st"
  done
} > "$O/stale-prev.txt"
echo "run-chain.sh completed on $REV"
