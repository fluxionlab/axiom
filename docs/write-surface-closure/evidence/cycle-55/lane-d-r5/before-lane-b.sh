#!/usr/bin/env bash
# The rows of this step as they stood before it (16a53289), against 21e7066f, the commit the diffs of proposal.md section 3 start from: what changed in
# a cited declaration before lane B. before-lane-b.txt. usage (repository root): before-lane-b.sh <scratch dir>
set -euo pipefail
E=docs/write-surface-closure; O=$PWD/$E/evidence/cycle-55/lane-d-r5; T=$1/before-lane-b
R=$(awk '/^\| [A-Z][A-Z]-[0-9]+ \|/{print $2}' $O/rows.md | paste -sd, -)
rm -rf "$T"; git clone -q --shared . "$T/repo"; cd "$T/repo"; git checkout -q 16a53289
python3 -B $E/evidence/cycle-54/lane-a/population/carry_segments.py HEAD $E/evidence/cycle-34/bases.tsv 21e7066f "$T/w" "$R" > $O/before-lane-b.txt 2>&1
