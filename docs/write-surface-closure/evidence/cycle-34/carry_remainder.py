#!/usr/bin/env python3
# M-03 end, design contract 1 C 「里程碑末的重裁」 second item: the rows that the comparison judges 重裁 and whose disposition is
# not a closing one (不关闭 / 保留 / 不适用) are re-adjudicated at the milestone end. Every such row of a carry.py run is put in
# exactly one of:
#   (a) adjudicated at this step: its basis carries the marker 「裁定：第 34 圈，位置取自 2997531」;
#   (b) last adjudicated on a commit whose src/ and README.mbt.md equal the target's (the commit named by its last marker,
#       `git diff --quiet <commit> <target> -- src README.mbt.md`), so the adjudication was already made on this code;
#   (c) its appendix H step is not 「不再裁定」 (it is adjudicated at that later step);
#   (r) none of these: a remainder, to be re-adjudicated now.
# usage (repo root): python3 -B docs/write-surface-closure/evidence/cycle-34/carry_remainder.py <rows.tsv> <target> [<label>]
import re, subprocess, sys
rows_tsv, target = sys.argv[1], sys.argv[2]
label = sys.argv[3] if len(sys.argv) > 3 else rows_tsv
pop = subprocess.run(['git', 'show', f'{target}:docs/write-surface-closure/population.md'],
                     capture_output=True, text=True, check=True).stdout
basis = {}
for l in pop.split('\n'):
    m = re.match(r'^\| ((?:TR|HX|SC|OV|AD|SW|SN)-\d{3}) \|', l)
    if m:
        basis[m.group(1)] = l.split(' | ')[-1]
same_src = {}
def src_same(rev):
    if rev not in same_src:
        same_src[rev] = subprocess.run(['git', 'diff', '--quiet', rev, target, '--', 'src', 'README.mbt.md']).returncode == 0
    return same_src[rev]
out = {'a': [], 'b': [], 'c': [], 'r': []}
for l in open(rows_tsv, encoding='utf-8'):
    c = l.rstrip('\n').split('\t')
    if c[0] == 'id' or c[1] != '重裁' or c[4] not in ('不关闭', '保留', '不适用'):
        continue
    rid, step = c[0], c[3]
    marks = re.findall(r'裁定：第 (\d+) 圈，位置取自 ([0-9a-f]{7})', basis[rid])
    if marks and marks[-1] == ('34', '2997531'):
        out['a'].append(rid)
    elif marks and src_same(marks[-1][1]):
        out['b'].append(f'{rid}@{marks[-1][1]}')
    elif step != '不再裁定':
        out['c'].append(f'{rid}:{step}')
    else:
        out['r'].append(rid)
n = sum(len(v) for v in out.values())
print(f'# {label}: locked rows with disposition 不关闭 / 保留 / 不适用 judged 重裁: {n}')
print('# commits named by a last marker, src/ and README.mbt.md equal to the target:',
      ', '.join(f'{k}={v}' for k, v in sorted(same_src.items())))
for k, name in (('a', 'adjudicated at this step'), ('b', 'last adjudicated on a commit with the same src/'),
                ('c', 'appendix H step later than M-03 末'), ('r', 'REMAINDER (to re-adjudicate now)')):
    print(f'({k}) {name}: {len(out[k])}: {" ".join(out[k])}')
