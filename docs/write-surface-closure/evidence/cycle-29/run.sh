#!/usr/bin/env bash
# Cycle 29: the carry-over comparison with condition (5) (command and file premises, see carry.py), run on the 416
# population rows locked at M-02 (base 0a81e35, the tree their `文件:行` refer to) against the given target revision,
# then the controls. The cycle 28 version of this script is evidence/cycle-28/lane-b/run.sh.
# Usage (repository root): bash docs/write-surface-closure/evidence/cycle-29/run.sh <target-rev> <scratch-dir>
# Writes 01-carry/ and 02-rerun.txt … 09-against-cycle-28.txt next to this script.
set -euo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
T=$1; W=$2; E=$(cd "$(dirname "$0")" && pwd)
POP=d8989bb:docs/write-surface-closure/population.md   # population.md as locked at M-02 (unchanged since 14e37d2)
BASE=0a81e35
C28=docs/write-surface-closure/evidence/cycle-28/lane-b/01-carry   # the cycle 28 run on d8989bb (locked)
rm -rf "$W"; mkdir -p "$W"

# 1. the comparison
python3 -I "$E/carry.py" --pop $POP --base $BASE --target "$T" --work "$W/work" --out "$E/01-carry" > /dev/null
head -12 "$E/01-carry/summary.txt"

# 2. the same command again on a fresh work directory: identical output
python3 -I "$E/carry.py" --pop $POP --base $BASE --target "$T" --work "$W/work2" --out "$W/rerun" > /dev/null
{ echo "# second run on a fresh work directory, compared byte for byte with 01-carry/"
  for f in rows.tsv summary.txt premises.txt; do
    if cmp -s "$E/01-carry/$f" "$W/rerun/$f"; then echo "$f identical"; else echo "$f DIFFERS"; fi; done; } > "$E/02-rerun.txt"
cat "$E/02-rerun.txt"

# 3. the cycle 28 controls of condition (2) (declarations), unchanged, against this run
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

# 5. bare `:line` reading: the default (every plausible file a candidate) against the closest preceding path only
python3 -I "$E/carry.py" --pop $POP --base $BASE --target "$T" --bare-reading preceding --work "$W/work" --out "$W/preceding" > /dev/null
{ echo "# verdicts that differ between --bare-reading all (01-carry) and --bare-reading preceding"
  D=$(diff <(cut -f1,2 "$E/01-carry/rows.tsv") <(cut -f1,2 "$W/preceding/rows.tsv") | grep '^[<>]' || true)
  echo "${D:-none}"
  echo "# reasons under --bare-reading preceding for the rows that differ"
  for id in $(echo "$D" | awk '/^>/{print $2}' | sort -u); do awk -F'\t' -v id="$id" '$1==id{print $1"\t"$3}' "$W/preceding/rows.tsv" | cut -c1-400; done
  grep -E '^bare|^  of which more' "$E/01-carry/summary.txt"; } > "$E/05-bare-reading.txt"
cat "$E/05-bare-reading.txt"

# 6. the normalised base and target trees, compared file by file (outside src/internal/ and tests), and the same
#    for the import blocks and moon.pkg files that condition (2) does not read
TS=$(git rev-parse --short "$T"); BS=$(git rev-parse --short $BASE)
{ echo "# diff -r of the normalised trees $BS -> $TS (carry.py's own materialisation), non-test files under src/"
  (cd "$W/work" && diff -r -x '*_test.mbt' -x '*_wbtest.mbt' -x internal "norm-full-$BS/src" "norm-full-$TS/src") || true
} > "$E/06-normalised-diff.txt"
grep -E '^diff |^Only in' "$E/06-normalised-diff.txt"

# 7. condition (5) on its own: the premises whose state is not same, and the 沿用 rows that cite a directory
{ echo "# premises of 01-carry/summary.txt whose state is not same, and the rows they reach"
  awk '/^premises: /{p=1} p' "$E/01-carry/summary.txt" | grep -vE '^  [CF][0-9]+	same	' | grep -vE '^沿用: |^重裁: '
} > "$E/07-premises.txt"
grep -E '^  [CF][0-9]+	' "$E/07-premises.txt" | cut -c1-160

# 8. controls of condition (5)
python3 -I "$E/premise_controls.py" "$E/carry.py" "${POP%%:*}" $BASE "$T" "$E/01-carry" "$W/pc-work" "$W/pc" > /dev/null
cp "$W/pc/premise-controls.txt" "$E/08-premise-controls.txt"
grep -E '^##|^RESULT' "$E/08-premise-controls.txt"

# 9. against the cycle 28 run (same population, base and target d8989bb): verdicts row by row, and the cycle 28
#    definition reproduced by --premises off
python3 -I "$E/carry.py" --pop $POP --base $BASE --target "$T" --premises off --work "$W/work" --out "$W/off" > /dev/null
git show "eb18a4e:$C28/rows.tsv" > "$W/c28-rows.tsv"   # eb18a4e: the merge of cycle 28 lane B
{ echo "# --premises off against $C28/rows.tsv, columns 1-11 (the cycle 28 columns), byte for byte"
  if cmp -s <(cut -f1-11 "$W/off/rows.tsv") "$W/c28-rows.tsv"; then echo "identical"; else echo "DIFFERS"; fi
  echo "# verdicts of 01-carry against $C28 (rows whose verdict differs, with this run's reasons)"
  join -t $'\t' <(cut -f1,2 "$W/c28-rows.tsv" | tail -n +2 | sort) <(cut -f1-3 "$E/01-carry/rows.tsv" | tail -n +2 | sort) \
    | awk -F'\t' '$2!=$3 {print $1"\t"$2" -> "$3"\t"$4}'
  echo "# count of rows whose verdict differs"
  join -t $'\t' <(cut -f1,2 "$W/c28-rows.tsv" | tail -n +2 | sort) <(cut -f1,2 "$E/01-carry/rows.tsv" | tail -n +2 | sort) \
    | awk -F'\t' '$2!=$3' | wc -l | tr -d ' '
  echo "# columns 1-11 other than verdict and reasons (declarations compared, sections not expanded) against $C28"
  if cmp -s <(cut -f1,4-11 "$E/01-carry/rows.tsv") <(cut -f1,4-11 "$W/c28-rows.tsv"); then echo "identical"; else echo "DIFFERS"; fi
} > "$E/09-against-cycle-28.txt"
cat "$E/09-against-cycle-28.txt"

# 10. base fidelity (one-off table, not a gate): each command premise's base run against the result the population
#     text states after it (`→ N`), with the MISSING / NO-MATCH counts
python3 -I "$E/base_fidelity.py" "${POP%%:*}" $BASE "$W/fid" > "$E/10-base-fidelity.txt"
awk -F'\t' 'NR>2 && $1!="-" {n++; if ($1==$2 || ($1==$3 && $3>0) || ($1==$4)) ok++} END {print "stated results: " n ", matching the base run: " ok}' "$E/10-base-fidelity.txt"

# 11. trial on the only later target there is (da991a5: cycle 28 lane A merged), kept apart from the d8989bb figures
python3 -I "$E/carry.py" --pop $POP --base $BASE --target da991a5 --work "$W/work" --out "$W/trial" > /dev/null
{ echo "# trial: target da991a5 (not part of the d8989bb figures); summary head, premise states not same, 沿用 list"
  head -12 "$W/trial/summary.txt"
  awk '/^premises: /{p=1} p' "$W/trial/summary.txt" | grep -E '^premises: |^  [CF][0-9]+	' | grep -vE '^  [CF][0-9]+	same	' | cut -c1-160
  grep -E '^沿用: ' "$W/trial/summary.txt"; } > "$E/11-trial-da991a5.txt"
cat "$E/11-trial-da991a5.txt"
