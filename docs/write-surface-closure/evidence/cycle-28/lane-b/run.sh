#!/usr/bin/env bash
# M-03 step (3b): runs the carry-over comparison of the 416 population rows locked at M-02 (base 0a81e35, the
# tree their `文件:行` refer to) against the given target revision, then the controls.
# Usage (repository root): bash docs/write-surface-closure/evidence/cycle-28/lane-b/run.sh <target-rev> <scratch-dir>
# Writes 01-carry/, 02-rerun.txt, 03-controls.txt and 04-bases.txt next to this script.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
T=$1; W=$2; E=$(cd "$(dirname "$0")" && pwd)
POP=d8989bb:docs/write-surface-closure/population.md   # population.md as locked at M-02 (unchanged since 14e37d2)
BASE=0a81e35
rm -rf "$W"; mkdir -p "$W"

# 1. the comparison
python3 -I "$E/carry.py" --pop $POP --base $BASE --target "$T" --work "$W/work" --out "$E/01-carry" > /dev/null
head -20 "$E/01-carry/summary.txt"

# 2. the same command again on a fresh work directory: identical output
python3 -I "$E/carry.py" --pop $POP --base $BASE --target "$T" --work "$W/work2" --out "$W/rerun" > /dev/null
{ echo "# second run on a fresh work directory, compared byte for byte with 01-carry/"
  for f in rows.tsv summary.txt; do
    if cmp -s "$E/01-carry/$f" "$W/rerun/$f"; then echo "$f identical"; else echo "$f DIFFERS"; fi; done; } > "$E/02-rerun.txt"
cat "$E/02-rerun.txt"

# 3. controls (expectations computed independently of carry.py, see controls.py)
python3 -I "$E/controls.py" "$E/carry.py" "${POP%%:*}" $BASE "$T" "$E/01-carry/rows.tsv" "$W/ctl-work" "$W/ctl" > /dev/null
cp "$W/ctl/controls.txt" "$E/03-controls.txt"
grep -E '^##|^RESULT' "$E/03-controls.txt"

# 4. --bases: a premise row whose base is declared adjudicated at its own 裁定步 loses the premise reason;
#    a wrong step keeps it
{ echo "# --bases check on HX-001 (附录 H 裁定步: M-03 末)"
  for step in 'M-03 末' 'M-04 末'; do
    printf 'HX-001\t%s\t%s\n' $BASE "$step" > "$W/bases.tsv"
    python3 -I "$E/carry.py" --pop $POP --base $BASE --bases "$W/bases.tsv" --target "$T" --work "$W/work" --out "$W/bases" > /dev/null
    echo "step given: $step -> $(awk -F'\t' '$1=="HX-001"{print $2" | "$3}' "$W/bases/rows.tsv")"
  done; } > "$E/04-bases.txt"
cat "$E/04-bases.txt"
