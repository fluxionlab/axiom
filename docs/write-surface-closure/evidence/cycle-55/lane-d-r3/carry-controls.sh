#!/usr/bin/env bash
# Controls of carry_segments.py reading population-additions.md (ledger N-243 (2)), one-off. BASE is the commit before the change of the command.
# usage (repository root): carry-controls.sh BASE WORK_DIR
set -uo pipefail
base=$1; work=$2; mkdir -p "$work"; work=$(cd "$work" && pwd)
C=docs/write-surface-closure/evidence/cycle-54/lane-a/population/carry_segments.py; B=docs/write-surface-closure/evidence/cycle-34/bases.tsv
A=docs/write-surface-closure/population-additions.md; T=36265844
git show "$base:$C" > "$work/old.py"
echo "== rows of population.md: the output before the change is the head of the output after it"
python3 -B "$work/old.py" "$base" $B $T "$work/t1" > "$work/old.txt"
python3 -B $C "$base" $B $T "$work/t2" > "$work/new.txt"
n=$(($(wc -l < "$work/old.txt"))); head -n $n "$work/new.txt" | cmp - "$work/old.txt" && echo "identical, $n lines"
L=TR-094,TR-097,SC-018,OV-002,HX-122
python3 -B "$work/old.py" "$base" $B $T "$work/t1" $L > "$work/l1.txt" && python3 -B $C "$base" $B $T "$work/t2" $L > "$work/l2.txt" &&
  cmp "$work/l1.txt" "$work/l2.txt" && echo "identical for a list of rows ($L), $(wc -l < "$work/l1.txt") lines"
rm -rf "$work/clone"; git clone -q --shared . "$work/clone"; cd "$work/clone" || exit 1
cp "$OLDPWD/$C" $C
git checkout -q --detach "$base"; cp "$OLDPWD/$C" $C
save() { git -c user.name=c -c user.email=c@localhost commit -qam "$1" --no-verify; git rev-parse HEAD; }
echo "== HX-230, HX-231 and nothing changed"
python3 -B $C "$base" $B $T "$work/t3" HX-230,HX-231
echo "== the same, with one statement added to the declaration of HX-231 on the target"
python3 -B - <<'P'
import re
p = 'src/computations/scoped_sequence.mbt'; t = open(p, encoding='utf-8').read().split('\n')
k = next(i for i in range(2410, 2300, -1) if re.match(r'(pub )?(async )?fn', t[i])); j = next(i for i in range(k, k + 60) if t[i].endswith('{'))
t.insert(j + 1, '  ignore(1)'); open(p, 'w', encoding='utf-8').write('\n'.join(t)); print('in', t[k])
P
changed=$(save changed)
python3 -B $C "$base" $B "$changed" "$work/t3" HX-230,HX-231
echo "== what cannot be read: HX-230 without its marks, a position of HX-231 past the end of the file, HX-131 with marks of two commits"
git checkout -q --detach "$base"; cp "$OLDPWD/$C" $C
python3 -B - <<'P'
import re
p = 'docs/write-surface-closure/population-additions.md'; t = open(p, encoding='utf-8').read().split('\n')
for i, l in enumerate(t):
    if l.startswith('| HX-230 '): t[i] = l.replace('位置取自 f921c81', '')
    if l.startswith('| HX-231 '): t[i] = l.replace('`src/computations/scoped_sequence.mbt:2304`', '`src/computations/scoped_sequence.mbt:99999`')
    if l.startswith('| HX-131 '): t[i] = l.replace('位置取自 b6663a9', '位置取自 2997531', 1)
open(p, 'w', encoding='utf-8').write('\n'.join(t))
P
unread=$(save unread)
python3 -B $C "$unread" $B $T "$work/t3" HX-131,HX-230,HX-231
echo "== a row neither file has with a class: HX-150 (without a class), HX-999"
python3 -B $C "$base" $B $T "$work/t3" HX-150,HX-999; echo "exit $?"
