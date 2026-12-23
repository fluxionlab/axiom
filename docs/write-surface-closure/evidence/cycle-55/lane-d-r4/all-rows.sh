#!/usr/bin/env bash
# The rows of HEAD that carry a marker of cycle 54 or 55, and HX-127, against 87702f60, with the carry.py of 87702f60 (its rule 3 is not on this branch):
# all-rows-carry.txt. One-off. usage (repository root): all-rows.sh <scratch dir>
set -euo pipefail
E=docs/write-surface-closure; O=$PWD/$E/evidence/cycle-55/lane-d-r4/all-rows-carry.txt; T=$1/all-rows
rm -rf "$T"; git clone -q --shared . "$T/repo"; cd "$T/repo"
git show 87702f60:$E/evidence/cycle-29/carry.py > $E/evidence/cycle-29/carry.py
R=$(grep -hoE '^\| (TR|HX|SC|OV|AD|SW|SN)-[0-9]+ .*裁定：第 5[45] 圈，位置取自' $E/population.md $E/population-additions.md | awk '{print $2}' | sort -u | paste -sd, -)
python3 -B $E/evidence/cycle-54/lane-a/population/carry_segments.py HEAD $E/evidence/cycle-34/bases.tsv 87702f60 "$T/w" "$R,HX-127" > "$O" 2>&1
