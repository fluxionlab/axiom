#!/usr/bin/env bash
# The added rule of cycle-29/carry.py (`.table_map()` read as `.table_map`), with controls. Works in a clone only.
# usage (repository root): bash carry-controls.sh <scratch dir>
# The adjudicated rows are compared with four trees, by the comparison as it was and as it is now. The trees are made of
# 8efac751, on which most rows still carry; on the commits of this step most are reported already for what came between.
#   before   8efac751
#   after    the mapping closed there, by the script of the survey (cycle-55/lane-c-survey/trial-table-map.py)
#   renamed  after it, every read of the mapping in src/runtime by another call        (must be reported)
#   other    after it, every read of the mapping in src/runtime by another argument    (must be reported)
set -euo pipefail
W=$(mkdir -p "$1" && cd "$1" && pwd); BEFORE=$(git rev-parse 8efac751)
OLD=$(git rev-parse ee694b70); X=docs/write-surface-closure/evidence
git clone -q -s . "$W/clone"; cp $X/cycle-29/carry.py "$W/new.py"; cd "$W/clone"
git config user.name x; git config user.email x@localhost
git checkout -q "$BEFORE"; git show "$OLD:$X/cycle-55/lane-c-survey/trial-table-map.py" > "$W/trial.py"; python3 -B "$W/trial.py" > /dev/null
git commit -qam after; AFTER=$(git rev-parse HEAD)
edit() { git checkout -q "$AFTER"; python3 - "$1" "$2" <<'P'
import glob, re, sys
for f in glob.glob('src/runtime/*.mbt'):
    s = open(f, encoding='utf-8').read(); t = re.sub(r'\.table_map\(\s*@kernel\.Cap::mint\(\),?\s*\)', sys.argv[2], s)
    if t != s: open(f, 'w', encoding='utf-8').write(t)
P
  git commit -qam "$1"; git rev-parse HEAD; }
RENAMED=$(edit renamed '.mapping_of(@kernel.Cap::mint())'); OTHER=$(edit other '.table_map(@kernel.Cap::mint(), fresh)')
git checkout -q "$OLD"
ROWS=$(cd $X/cycle-6/derive/classified.d && cat c5[45]-*.py | grep -oE "^    '(TR|HX|SC|OV|AD)-[0-9]+': \(" | grep -oE '[A-Z]+-[0-9]+' | sort -u | paste -sd, -)
echo "adjudicated rows compared: $(tr ',' '\n' <<<"$ROWS" | wc -l | tr -d ' ')"
for rule in was now; do
  [ $rule = now ] && cp "$W/new.py" $X/cycle-29/carry.py
  for t in before after renamed other; do
    case $t in before) r=$BEFORE ;; after) r=$AFTER ;; renamed) r=$RENAMED ;; other) r=$OTHER ;; esac
    python3 -B $X/cycle-54/lane-a/population/carry_segments.py "$OLD" $X/cycle-34/bases.tsv "$r" "$W/w-$rule-$t" "$ROWS" > "$W/$rule-$t.tsv"
    awk -F'\t' '$2=="重裁"{print $1}' "$W/$rule-$t.tsv" | sort > "$W/$rule-$t"
    echo "$rule, $t: $(wc -l < "$W/$rule-$t" | tr -d ' ') to adjudicate again; more than before: $(comm -13 "$W/$rule-before" "$W/$rule-$t" | paste -sd' ' -)"
  done
done
echo "why, of those the step itself still changes:"
comm -13 "$W/now-before" "$W/now-after" | while read -r id; do awk -F'\t' -v i="$id" '$1==i' "$W/now-after.tsv"; done | cut -c1-260
