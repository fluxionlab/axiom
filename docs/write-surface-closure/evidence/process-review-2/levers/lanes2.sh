set -u
T=$1; cd $T/tree
D=docs/write-surface-closure/evidence/cycle-6/derive
gg() { git -c user.name=regen -c user.email=regen@localhost "$@"; }
regen() { python3 -B $D/gen_population.py $D > docs/write-surface-closure/population.md; }
git checkout -q -f master 2>/dev/null || git checkout -q -f main 2>/dev/null; git branch -D lane-a lane-b 2>/dev/null; git clean -fdq
rm -f $D/classified.d/06* $D/classified.d/07*
python3 - $T/hold/06-m03-4-a.json $T/hold <<'PY'
import json, sys
s = json.load(open(sys.argv[1], encoding='utf-8'))
gs = s['groups']
for name, keep in (('06a', gs[:1]), ('06b', gs[1:])):
    keys = {g[1] for g in keep}
    json.dump({'groups': keep, 'rows': {k: v for k, v in s['rows'].items() if v[0] in keys}}, open(f'{sys.argv[2]}/{name}.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print(name, [g[1] for g in keep], sum(1 for v in s['rows'].values() if v[0] in keys), 'rows')
PY
echo "shards in base: $(ls $D/classified.d | wc -l)"
regen && gg add -A && gg commit -qm base-sharded
base=$(git rev-parse HEAD)
git checkout -q -b lane-a && cp $T/hold/06a.json $D/classified.d/06a-m03-4-a1.json && regen && gg add -A && gg commit -qm lane-a
git checkout -q -b lane-b $base && cp $T/hold/06b.json $D/classified.d/06b-m03-4-a2.json && regen && gg add -A && gg commit -qm lane-b
echo "files changed a: $(git diff --name-only $base lane-a | tr '\n' ' ')"
echo "files changed b: $(git diff --name-only $base lane-b | tr '\n' ' ')"
git diff $base lane-a -- docs/write-surface-closure/population.md | grep -oE '^\+\| `?[A-Z]{2}-[0-9]{3}' | tr -d '+|` ' | sort -u > $T/out/rows-a.txt
git diff $base lane-b -- docs/write-surface-closure/population.md | grep -oE '^\+\| `?[A-Z]{2}-[0-9]{3}' | tr -d '+|` ' | sort -u > $T/out/rows-b.txt
echo "row ids changed a: $(wc -l < $T/out/rows-a.txt) b: $(wc -l < $T/out/rows-b.txt) intersection: $(comm -12 $T/out/rows-a.txt $T/out/rows-b.txt | wc -l)"
git checkout -q lane-a
gg merge lane-b -m merge 2>&1 | tail -3
echo "conflict markers in population.md: $(grep -c '^<<<<<<<' docs/write-surface-closure/population.md)"
git checkout -q --theirs docs/write-surface-closure/population.md 2>/dev/null
cp $T/hold/07-m03-4-b.json $D/classified.d/
regen && cmp docs/write-surface-closure/population.md $T/out/base.md && echo MERGED-PLUS-B-REGEN-IDENTICAL-TO-777da16
