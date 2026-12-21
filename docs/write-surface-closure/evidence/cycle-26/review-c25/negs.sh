#!/usr/bin/env bash
# Negative controls for the combined M-03 step (2) reverse substitution (scratch tree only).
set -u
E=/private/tmp/claude-501/s/189661908435/scratchpad/review-c25; S=$E/scripts; cd $E/tree
F=$(grep -rl --include='*_test.mbt' 'storage(@kernel.Cap::mint())\.find(' src | head -1); echo "neg file: $F"
rm -rf $E/neg1 && cp -R $E/tree $E/neg1
python3 -I $S/neg1.py "$E/neg1/$F"
$S/cmp.sh $E/neg1 neg1 $S/rev_storage_accessor.py $S/05-reverse.py $S/rev_facade_wtx.py | grep -v '^@@' > $E/cmp_neg1.txt; echo "neg1:"; grep -E "DIFFERS|identical" $E/cmp_neg1.txt
rm -rf $E/neg2 && cp -R $E/tree $E/neg2
python3 -I $S/neg2.py "$E/neg2/$F"
$S/cmp.sh $E/neg2 neg2 $S/rev_storage_accessor.py $S/05-reverse.py $S/rev_facade_wtx.py | grep -v '^@@' > $E/cmp_neg2.txt; echo "neg2:"; grep -E "DIFFERS|identical" $E/cmp_neg2.txt
$S/cmp.sh $E/tree neg3 $S/05-reverse.py $S/rev_storage_accessor.py $S/rev_facade_wtx.py | grep -v '^@@' > $E/cmp_neg3.txt; echo "neg3 (wrong order):"; grep -E "identical" $E/cmp_neg3.txt
sed 's/    if p not in FILES: continue/    pass/' $S/rev_facade_wtx.py > $S/rev_facade_wtx_global.py
$S/cmp.sh $E/tree neg4 $S/rev_storage_accessor.py $S/05-reverse.py $S/rev_facade_wtx_global.py | grep -v '^@@' > $E/cmp_neg4.txt; echo "neg4 (facade rule global):"; grep -E "DIFFERS|identical" $E/cmp_neg4.txt
