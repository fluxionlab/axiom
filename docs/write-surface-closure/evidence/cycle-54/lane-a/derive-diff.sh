#!/usr/bin/env bash
# Compares the results of derive-m4.sh in the checkout with those a commit holds: lines that differ, and those that differ once positions, the
# commit's name and the seconds a command took are masked; then the masked differences of the files small enough to read.
# usage (repository root): bash docs/write-surface-closure/evidence/cycle-54/lane-a/derive-diff.sh <commit with the former results> <former M4, 7 characters> <M4, 7 characters>
set -uo pipefail
O=docs/write-surface-closure/evidence/cycle-54/lane-a; C=$1; A=$2; B=$3
mask() { sed -E "s/${A}[0-9a-f]?/<M4>/g; s/${B}[0-9a-f]?/<M4>/g; s/(mbti?):[0-9]+(-[0-9]+)?/\1:n/g; s/\`:[0-9]+\`/\`:n\`/g; s/[0-9]+(\.[0-9]+)?s\b/<s>/g; s/#L?[0-9]+/#n/g"; }
cols() { case $1 in *mint-sites.tsv|*climb-seeds.tsv|*functions.tsv) awk -F'\t' -v OFS='\t' '{for(i=1;i<=NF;i++) if($i ~ /^[0-9]+$/) $i="n"; print}';; *) cat;; esac; }
show() { git show "$C:$O/$1"; }
F="p1/p1.txt p1/exclusion-carry.txt p1/dispatch-log.txt p1/chain/stale-check.txt p1/chain/log.txt closing-rows.txt gates/m04-initial.txt gates/ungated-storage-symbols.txt
b7/summary.txt b7/run.txt b7/cap-forms.txt b7/functions.tsv b7/trace.tsv b7/climb-edges.tsv b7/mint-sites.tsv b7/climb-seeds.tsv b3/p2-run.txt b3/b3.txt population/carry-segments.txt"
n() { grep -c '^[<>]' || true; }
echo "file	lines that differ	differ once masked"
for f in $F; do
  echo "$f	$(diff <(show $f) $O/$f | n)	$(diff <(show $f | cols $f | mask) <(cols $f < $O/$f | mask) | n)"; done
echo "f15/f15-lists-<M4>.txt	$(diff <(show f15/f15-lists-$A.txt) $O/f15/f15-lists-$B.txt | n)	$(diff <(show f15/f15-lists-$A.txt | mask) <(mask < $O/f15/f15-lists-$B.txt) | n)"
for f in p1/p1.txt p1/exclusion-carry.txt p1/dispatch-log.txt closing-rows.txt gates/m04-initial.txt gates/ungated-storage-symbols.txt b7/summary.txt b7/functions.tsv b7/climb-seeds.tsv b3/p2-run.txt b3/b3.txt; do
  d=$(diff <(show $f | cols $f | mask) <(cols $f < $O/$f | mask)) || { echo; echo "# $f"; echo "$d" | cut -c1-200; }; done
echo; echo "# population/carry-segments.txt, id and verdict"; diff <(show population/carry-segments.txt | grep -v '^#' | cut -f1,2) <(grep -v '^#' $O/population/carry-segments.txt | cut -f1,2)
echo; echo "# f15/f15-lists-<M4>.txt"; diff <(show f15/f15-lists-$A.txt | mask) <(mask < $O/f15/f15-lists-$B.txt)
