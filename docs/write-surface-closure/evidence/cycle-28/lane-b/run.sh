#!/usr/bin/env bash
# M-03 step (3b): runs the carry-over comparison of the 416 population rows locked at M-02 (base 0a81e35, the
# tree their `文件:行` refer to) against the given target revision, then the controls.
# Usage (repository root): bash docs/write-surface-closure/evidence/cycle-28/lane-b/run.sh <target-rev> <scratch-dir>
# Writes 01-carry/ and 02-rerun.txt … 07-controller-rows.txt next to this script.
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

# 5. bare `:line` reading: the default (every plausible file a candidate) against the closest preceding path only
python3 -I "$E/carry.py" --pop $POP --base $BASE --target "$T" --bare-reading preceding --work "$W/work" --out "$W/preceding" > /dev/null
{ echo "# verdicts that differ between --bare-reading all (01-carry) and --bare-reading preceding"
  D=$(diff <(cut -f1,2 "$E/01-carry/rows.tsv") <(cut -f1,2 "$W/preceding/rows.tsv") | grep '^[<>]' || true)
  echo "${D:-none}"
  echo "# reasons under --bare-reading preceding for the rows that differ"
  for id in $(echo "$D" | awk '/^>/{print $2}' | sort -u); do awk -F'\t' -v id="$id" '$1==id{print $1"\t"$3}' "$W/preceding/rows.tsv" | cut -c1-400; done
  grep -E '^bare|^  of which more' "$E/01-carry/summary.txt"; } > "$E/05-bare-reading.txt"
cat "$E/05-bare-reading.txt"

# 6. checks independent of carry.py's attribution
#    (a) the normalised base and target trees, compared file by file (outside src/internal/ and tests)
TS=$(git rev-parse --short "$T"); BS=$(git rev-parse --short $BASE)
{ echo "# diff -r of the normalised trees $BS -> $TS (carry.py's own materialisation), non-test files under src/"
  (cd "$W/work" && diff -r -x '*_test.mbt' -x '*_wbtest.mbt' -x internal "norm-full-$BS/src" "norm-full-$TS/src") || true
} > "$E/06-normalised-diff.txt"
grep -E '^diff |^Only in' "$E/06-normalised-diff.txt"
#    (b) rows whose 依据 cites `struct Controller` (its line range, or HX-053, which is that declaration)
{ echo "# adjudicated rows whose 依据 cites HX-053 or a line inside struct Controller at $BS (src/runtime/controller.mbt)"
  git show $BASE:src/runtime/controller.mbt > "$W/controller-base.mbt"
  R=$(awk '/^(pub(\(all\))? )?struct Controller \{/{s=NR} s&&/^}/{print s" "NR; exit}' "$W/controller-base.mbt")
  echo "struct Controller lines: $R"
  git show ${POP} > "$W/population.md"
  python3 -I -c '
import re, sys
lo, hi = map(int, sys.argv[1].split())
ids = []
for l in sys.stdin:
    if not re.match(r"^\| [A-Z]{2}-[0-9]+ \|", l): continue
    c = [x.strip() for x in l.split("|")]
    if c[6] == "未归类": continue
    basis = "|".join(c[7:-1])
    hit = "HX-053" in basis or c[1] == "HX-053"
    for f, a, b in re.findall(r"`(src/runtime/controller\.mbt):(\d+)`(?:–`(?::|src/runtime/controller\.mbt:)(\d+)`)?", basis):
        a = int(a); b = int(b or a)
        hit |= a <= hi and b >= lo
    hit |= c[4].strip("`").startswith("src/runtime/controller.mbt:") and lo <= int(c[4].strip("`").rsplit(":",1)[1]) <= hi
    if hit: ids.append(c[1])
print(len(ids)); print(" ".join(ids))' "$R" < "$W/population.md"
  echo "# the same rows among 01-carry 重裁 rows whose reasons name type Controller:"
  awk -F'\t' '$3 ~ /type Controller/ {n++; s=s" "$1} END {print n; print substr(s,2)}' "$E/01-carry/rows.tsv"
} > "$E/07-controller-rows.txt"
cat "$E/07-controller-rows.txt"
