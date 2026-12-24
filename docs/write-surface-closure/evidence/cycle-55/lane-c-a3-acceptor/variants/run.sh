#!/bin/bash
# usage: run.sh <V> : the variant on M4, P1 and the verdicts of A3 on it
set -uo pipefail
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH" PYTHONDONTWRITEBYTECODE=1
D=<scratch>; V=$1; W=$D/cx/$V; NM=<checkout>/node_modules
E=docs/write-surface-closure/evidence; O=$E/cycle-54/lane-a; H=$E/cycle-55/lane-c-a3-prep
rm -rf $W; mkdir -p $W/out $W/w/p1 $W/w/seg
git clone -q -s $D/rerun $W/c && cd $W/c && git checkout -q --detach 91878994 && git rm -rq src && git checkout -q 3292a25a -- src || exit 2
ln -s $NM node_modules
[ $V = V0 ] || python3 -I $D/cx/edit.py $V || exit 2
for t in native js; do moon check --target $t > $W/check-$t.log 2>&1; echo "check $t exit $?"; done
moon info > $W/info.log 2>&1; echo "info exit $?"
git add src; git -c user.name=v -c user.email=v@localhost commit -q --allow-empty --no-verify -m "variant $V"; git diff 3292a25a HEAD -- src > $W/variant.diff
R=$(git rev-parse --short=7 HEAD); echo "variant $V $R"
git rev-parse --short=7 HEAD > $O/population/m4.txt
cp $D/rerun-out/step7/population/batches.tsv $O/population/; cp $D/rerun-out/step7/b3/p2-run.txt $O/b3/
TMPDIR=$W/w/p1 bash $O/p1/run.sh $R > $W/p1.log 2>&1; echo "p1 exit $?"
sed -n '/^## entries all/,$p' $O/p1/p1.txt | cut -c1-260 | head -30
bash $E/cycle-42/lane-a/f15_lists.sh $R > $O/f15/f15-lists-$R.txt 2>$W/f15.err; echo "f15 exit $?"
python3 -B $H/a3_rows.py $R 55 $W/w/p1/p1-$R/tv $W/w/seg $H/a3-planned.txt $W/out > $W/rows.log 2>&1; echo "a3_rows exit $?"
cut -c1-400 $W/rows.log
python3 -I - $D/rerun-out/a3-rows.txt $W/out/a3-rows.txt <<'P'
import sys
rd=lambda p:{f[0]:f for f in (l.rstrip('\n').split('\t') for l in open(p)) if len(f)==7}
a,b=rd(sys.argv[1]),rd(sys.argv[2])
ch=[i for i in a if a[i][2]!=b[i][2]]
print('verdict changed',len(ch),*[f'{i}:{b[i][2]}' for i in ch]); print('stops changed only',*[i for i in a if i not in ch and a[i][4]!=b[i][4]])
P
