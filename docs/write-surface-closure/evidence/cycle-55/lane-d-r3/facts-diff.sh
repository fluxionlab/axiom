#!/usr/bin/env bash
# The commands whose output the rows of this step cite, on the commit they were run on and on 36265844: the lines that differ once the line numbers
# are taken out and each is cut to 110 characters. A line that is there more or less often is not told. One-off. usage (repository root): facts-diff.sh
set -uo pipefail
C=docs/write-surface-closure/evidence/cycle-55; N=36265844
masked() { grep -v '^#' | sed -E 's/^[0-9a-f]{7,8}://; s/([:-])[0-9]+/\1/g; s/(line )[0-9]+/\1/; s/^ *[0-9]+([: 	])/\1/; s/[[:space:]]+/ /g' | cut -c1-110 | sort -u; }
show() { echo "=== $1"; shift; local old=$1; shift
  diff <("$@" "$old" 2>&1 | masked) <("$@" "$N" 2>&1 | masked) | grep '^[<>]' | cut -c1-230; }
show 'lane-c-a5a/facts.sh (OV rows)' 8efac751 bash $C/lane-c-a5a/facts.sh
show 'lane-c-a6a/facts.sh (HX-062, HX-073, HX-079, HX-122)' 8efac751 bash $C/lane-c-a6a/facts.sh
show 'lane-c-a7a/facts.sh (HX-088)' 8efac751 bash $C/lane-c-a7a/facts.sh
show 'lane-c-a6a/reached.py (TR-094, TR-097)' 8efac751 python3 -B $C/lane-c-a6a/reached.py
show 'lane-b-m06/premises.sh (TR-111; lane-b-savepoint/premises.txt)' b7c9f6ca bash $C/lane-b-m06/premises.sh
show 'lane-b-m06/premises.sh (TR-100, TR-101, HX-058, HX-085)' fb0990e bash $C/lane-b-m06/premises.sh
exit 0
