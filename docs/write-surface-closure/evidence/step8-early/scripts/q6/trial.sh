#!/usr/bin/env bash
# two adjudication lanes, one input file per batch; placeholder text only (no adjudication). usage: trial.sh <repo> <scratch>
set -u
R=$1; X=$2; T=$X/q6/tree; rm -rf "$T"; mkdir -p "$T" "$X/q6/out"
git -C "$R" archive 0a81e35 src | tar -x -C "$T"
git -C "$R" archive HEAD docs/write-surface-closure | tar -x -C "$T"
cd "$T"; O=$X/q6/out
D=docs/write-surface-closure/evidence/cycle-6/derive; P=docs/write-surface-closure/population.md
gg() { git -c user.name=t -c user.email=t@localhost "$@"; }
regen() { python3 -B $D/gen_population.py $D > "$O/p.tmp" && cp "$O/p.tmp" $P; }
chk() { python3 -B $D/disposition.py check docs/write-surface-closure/write-surface-closure.md $P | grep -E '^violations'; }
git init -q -b main . && git add -A && gg commit -qm head
cp $P "$O/head.md"; regen; cmp $P "$O/head.md" && echo "0. HEAD inputs regenerate HEAD population.md byte-identical; $(chk)"
mk() { python3 -B "$X/q6/mk.py" "$@"; }
echo "=== variant 1: both lanes append to classified.py"
git checkout -q -b v1a main; mk append a $D; regen; git add -A; gg commit -qm a
git checkout -q -b v1b main; mk append b $D; regen; git add -A; gg commit -qm b
echo "files a: $(git diff --name-only main v1a|xargs -n1 basename|tr '\n' ' ') | files b: $(git diff --name-only main v1b|xargs -n1 basename|tr '\n' ' ')"
git checkout -q v1a; gg merge v1b -m m 2>&1 | grep CONFLICT
echo "conflict blocks: classified.py $(grep -c '^<<<<<<<' $D/classified.py), population.md $(grep -c '^<<<<<<<' $P)"
git diff --name-only --diff-filter=U >/dev/null; git merge --abort
echo "=== variant 2: loader in classified.py + one file per batch"
git checkout -q -b base2 main; python3 -B "$X/q6/mk.py" loader $D; mkdir -p $D/classified.d; echo "# batch files, applied in file-name order" > $D/classified.d/README; regen
cmp $P "$O/head.md" && echo "loader only: population.md byte-identical to HEAD"; git add -A; gg commit -qm loader; git diff --stat main base2 | cat
git checkout -q -b a base2; mk file a $D; regen; echo "lane a $(chk)"; git add -A; gg commit -qm a
git checkout -q -b b base2; mk file b $D; regen; echo "lane b $(chk)"; git add -A; gg commit -qm b
echo "files a: $(git diff --name-only base2 a|tr '\n' ' ')"; echo "files b: $(git diff --name-only base2 b|tr '\n' ' ')"
for z in a b; do git diff base2 $z -- $P | grep -oE '^\+\| `?[A-Z]{2}-[0-9]{3}' | tr -d '+|` ' | sort -u > "$O/ids-$z"; done
echo "row ids a $(wc -l < $O/ids-a) b $(wc -l < $O/ids-b) intersection $(comm -12 $O/ids-a $O/ids-b | wc -l)"
# serial reference: a, then b on top of a
git checkout -q -b serial a; mk file b $D; regen; cp $P "$O/serial.md"; echo "serial $(chk)"; git add -A; gg commit -qm serial
for o in "a b" "b a"; do set -- $o
  git checkout -q -B "m$1$2" $1; gg merge $2 -m m 2>&1 | grep CONFLICT
  echo "merge $1<-$2: unmerged files: $(git diff --name-only --diff-filter=U | tr '\n' ' ') conflict blocks $(grep -c '^<<<<<<<' $P)"
  [ "$o" = "a b" ] && grep -A12 '^<<<<<<<' $P | cut -c1-150 > "$O/conflicts.txt"
  regen; cmp $P "$O/serial.md" && echo "merge $1<-$2 + regenerate: byte-identical to serial; $(chk)"
  git add -A; gg commit -qm "merge $1 $2"
done
