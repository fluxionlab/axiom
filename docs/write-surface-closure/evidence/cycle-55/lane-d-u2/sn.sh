#!/usr/bin/env bash
# (viii)-8 on 3292a25a: which public methods of ERStorage reach a statement that is not a read, and not a DML one.
# usage (repository root, src/ = 3292a25a): sn.sh <scratch dir>
set -uo pipefail
D=docs/write-surface-closure/evidence/cycle-6/derive; S=$1; export TMPDIR=$S PYTHONDONTWRITEBYTECODE=1
git diff --quiet 3292a25a -- src || { echo 'src/ is not that of 3292a25a'; exit 2; }
sites() { git grep -n -E "$1" HEAD -- 'src/storage/*.mbt' ':!src/storage/*_test.mbt' ':!src/storage/*_wbtest.mbt' | cut -d: -f2,3 | python3 -B $D/wsc_pop.py enclose . | awk -F'\t' '{split($1,a,":"); print a[1]"\t"$5"\t"$2}' | sort -u; }
sites '\.(execute|query)\(' > $S/all.tsv
# every declaration that issues a statement: which kinds of SQL words its body holds (comments left out)
python3 - $S <<'P'
import re, sys
S = sys.argv[1]; dml, non = [], []
NON = {'ERStorage::setup', 'setup_real_dictionary_table', 'setup_dispatch_idempotency_table', 'ERStorage::find_in_tx', 'ERStorage::find_page_in_tx'}
for l in open(S + '/all.tsv'):
    p, n, name = l.rstrip('\n').split('\t')
    src = open(p).read().split('\n')[int(n) - 1:]
    end = next((i for i, x in enumerate(src) if i and x.startswith('///|')), len(src))
    code = '\n'.join(x for x in src[:end] if not x.strip().startswith('//'))
    words = sorted(set(re.findall(r'"[^"\n]*?\b(INSERT INTO|(?<!FOR )UPDATE|DELETE FROM|MERGE|CREATE|ALTER|nextval|setval|SET LOCAL)\b', code)) | set(re.findall(r'(hnsw_iterative_scan_sql|\.execute\()', code)))
    print(f'{p}:{n}\t{name}\t{" ".join(words) or "read only"}')
    if name in NON: non.append(l)
    elif set(words) - {'nextval', 'setval', 'CREATE'}: dml.append(l)
open(S + '/dml.tsv', 'w').writelines(dml); open(S + '/non.tsv', 'w').writelines(non)
P
pubm() { while read -r n; do grep -qE "^pub (async )?fn(\[[^]]*\])? ${n}\(" src/storage/pkg.generated.mbti && echo "$n"; done | sort -u; }
for k in dml non; do python3 -B $D/closure.py HEAD $S/$k.tsv all src/storage/ > $S/$k-edges.tsv; { awk -F'\t' '$5=="pub"{print $4}' $S/$k-edges.tsv; cut -f3 $S/$k.tsv; } | sort -u | pubm > $S/$k-pub.txt; echo "$k: seeds $(wc -l < $S/$k.tsv), edges $(wc -l < $S/$k-edges.tsv), public methods $(wc -l < $S/$k-pub.txt)"; done
echo '-- reach a statement that is neither a read nor DML, and no DML one'
comm -13 $S/dml-pub.txt $S/non-pub.txt
echo '-- public methods that reach DML, without a capability in the signature'
while read -r n; do grep -E "^pub (async )?fn(\[[^]]*\])? ${n}\(" src/storage/pkg.generated.mbti | grep -v 'kernel.Cap'; done < $S/dml-pub.txt | grep . || echo '(none)'
