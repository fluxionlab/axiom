set -u
T=$1; cd $T/tree
D=docs/write-surface-closure/evidence/cycle-6/derive
gg() { git -c user.name=regen -c user.email=regen@localhost "$@"; }
regen() { python3 -B $D/gen_population.py $D > docs/write-surface-closure/population.md; }
echo "shards in base: $(ls $D/classified.d | wc -l)"
regen && gg add -A && gg commit -qm base-sharded
base=$(git rev-parse HEAD)
git checkout -q -b lane-a && cp $T/hold/06-m03-4-a.json $D/classified.d/ && regen && gg add -A && gg commit -qm lane-a
git checkout -q -b lane-b $base && cp $T/hold/07-m03-4-b.json $D/classified.d/ && regen && gg add -A && gg commit -qm lane-b
echo "files changed a: $(git diff --name-only $base lane-a | tr '\n' ' ')"
echo "files changed b: $(git diff --name-only $base lane-b | tr '\n' ' ')"
echo "rows changed a: $(git diff $base lane-a -- docs/write-surface-closure/population.md | grep -cE '^\+\| `?[A-Z]{2}-[0-9]{3}')  b: $(git diff $base lane-b -- docs/write-surface-closure/population.md | grep -cE '^\+\| `?[A-Z]{2}-[0-9]{3}')"
git checkout -q lane-a
gg merge -q lane-b -m merge 2>&1 | tail -3
git status --short | head -5
echo "conflict markers: $(grep -c '^<<<<<<<' docs/write-surface-closure/population.md)"
regen && cmp docs/write-surface-closure/population.md $T/out/base.md && echo MERGED-REGEN-IDENTICAL-TO-777da16
