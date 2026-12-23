#!/bin/bash
# The acceptor's own controls of rule 3 of cycle-29/carry.py.  usage: carry-own.sh <repository> <empty dir>
# Compared with 8efac751, the adjudicated rows; every tree but `before` is `after` (the mapping closed) with one edit more.
export PATH="$HOME/.moon/bin:/opt/homebrew/bin:$PATH"; set -euo pipefail
W=$2; X=docs/write-surface-closure/evidence; git clone -q -s "$1" $W/c; cd $W/c; git config user.name x; git config user.email x@localhost
git checkout -q 87702f60; cp $X/cycle-55/lane-c-survey/trial-table-map.py $W/trial.py
ROWS=$(cd $X/cycle-6/derive/classified.d && cat c5[45]-*.py | grep -oE "^    '(TR|HX|SC|OV|AD)-[0-9]+': \(" | grep -oE '[A-Z]+-[0-9]+' | sort -u | paste -sd, -)
B=$(git rev-parse 8efac751); git checkout -q $B; python3 -B $W/trial.py >/dev/null; git commit -qam after; A=$(git rev-parse HEAD)
mk() { git checkout -q $A; python3 - "$2" "$3" <<'P'
import glob, re, sys
n = 0
for f in glob.glob('src/**/*.mbt', recursive=True):
    if f.endswith('_test.mbt') or f.endswith('_wbtest.mbt'): continue
    s = open(f, encoding='utf-8').read(); t, k = re.subn(sys.argv[1], sys.argv[2], s); n += k
    if k: open(f, 'w', encoding='utf-8').write(t)
print('   places:', n, file=sys.stderr)
P
git commit -qam "$1"; git rev-parse HEAD; }
G='\.table_map\(\s*@kernel\.Cap::mint\(\),?\s*\)'
declare -a names=(before after); declare -a revs=($B $A)
add() { echo "$1" >&2; r=$(mk "$1" "$2" "$3"); names+=("$1"); revs+=($r); }
add 'silent: broken over lines, a comma more' "$G" '.table_map(\n    @kernel.Cap::mint(),\n  )'
add 'silent: a blank inside the parentheses' "$G" '.table_map( @kernel.Cap::mint() )'
add 'told: another question asked of it' "($G\s*)\.is_relation_or_relation_view" '\1.is_entity_or_entity_view'
add 'told: another key' "($G\s*)\.resolve_base_entity_name\((\w+)\)" '\1.resolve_base_entity_name("x" + \2)'
add 'told: made anew instead of read' "(\w+(?:\.storage)?)$G" '@storage.EntityToTableMap::from_schema(\1.schema)'
add 'told: read of another receiver' "\bself\.storage$G" 'self.other.table_map(@kernel.Cap::mint())'
git checkout -q 87702f60
for i in "${!names[@]}"; do
  python3 -B $X/cycle-54/lane-a/population/carry_segments.py 87702f60 $X/cycle-34/bases.tsv ${revs[$i]} $W/w$i "$ROWS" > $W/$i.tsv
  awk -F'\t' '$2=="重裁"{print $1}' $W/$i.tsv | sort > $W/$i
  echo "${names[$i]}: $(wc -l < $W/$i | tr -d ' ') to adjudicate again; more than before: $(comm -13 $W/0 $W/$i | wc -l | tr -d ' ') ($(comm -13 $W/0 $W/$i | head -8 | paste -sd' ' -))"
done
