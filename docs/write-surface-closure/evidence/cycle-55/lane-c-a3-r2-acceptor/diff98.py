#!/usr/bin/env python3
# The rework of the 98 rows of batch A3, by text alone: every row that differs between two commits, with the added sentences taken out, must be the row
# as it was (less the two writes struck in three rows); and the rows of appendix F each cites are those of appendix-f.tsv, with the one of N-265 (3) in
# every row that has the added passage. Nothing of the generator is used.   usage (repository root): python3 -I diff98.py 17334820 00293eaf
import collections, re, subprocess, sys
A, B = sys.argv[1:3]
D = 'docs/write-surface-closure/'
show = lambda r, p: subprocess.run(['git', 'show', f'{r}:{D}{p}'], capture_output=True, text=True, check=True).stdout.split('\n')
def rows(r):
    out, cur = {}, None
    for p in ('population.md', 'population-additions.md'):
        sect = ''
        for l in show(r, p):
            if l.startswith('## '): sect = l[:9]
            m = re.match(r'^\| `?([A-Z]{2}-\d+)`? \|', l)
            if m: out[(m[1], p[:12] + sect)] = l
    return out
a, b = rows(A), rows(B)
ch = {k for k in a if a[k] != b.get(k)}
new = sorted(k[0] for k in b if k not in a)
rework = {k for k in ch if '附录 H' not in k[1]}
print('changed:', len(rework), 'rows; of appendix H:', sorted(k[0] for k in ch - rework), '; new:', new[0], '-', new[-1], len(new), '; removed:', [k for k in a if k not in b])
want = {l.split('\t')[0]: (l.split('\t')[1], set(l.rstrip('\n').split('\t')[2].split())) for l in show('HEAD', 'evidence/cycle-55/lane-c-a3-acceptor/appendix-f.tsv') if l and l[0] != '#'}
LIFE = re.compile(r'生命周期后果：(没有；)?附录 F ([^。]*?) (?:各)?行(「由声明决定」的全部对象|除点名的记录外没有别的对象)。')
VIA = re.compile(r'带能力的方法(?:回调|这段代码)不能直接调；.*?属主还是原来的那一个，问的是同一条规则。')
CUT = '(3) 已有的行上属主目标的列（`update_owned_property` `src/runtime/protocol.mbt:1356` 写一列；规则 `src/runtime/write_authorization.mbt:239`）：表与许可的列是属主的目标；哪一行、目标是几列时写其中哪几列、取值由计算的代码定。(4) `_RealDictionary_` 里目标字典项的一行（`set_owned_global_value` `src/runtime/protocol.mbt:968` 写入；规则 `src/runtime/write_authorization.mbt:296`）：键是属主的目标；值由计算的代码定。'
bad, kinds, vias, cuts, n58 = [], collections.Counter(), collections.Counter(), [], []
for k in sorted(rework):
    o, n = a[k], b[k]
    f, v = LIFE.findall(n), VIA.findall(n)
    left = VIA.sub('', LIFE.sub('', n))
    if left != o:
        if o.count(CUT) == 1 and o.replace(CUT, '') == left: cuts.append(k[0])
        else: bad.append((k[0], 'other text differs'))
    if len(f) != 1 or len(v) > 1: bad.append((k[0], len(f), len(v)))
    got = {x.strip('`') for x in f[0][1].split('、')}
    kind, exp = want[k[0]]
    if v: exp = exp | {'ensure_entity_row_by_key_in_tx'}; n58.append(k[0])
    if got != exp or (kind == 'none') != bool(f[0][0]) or (kind == 'none') != f[0][2].startswith('除'): bad.append((k[0], sorted(got ^ exp)))
    kinds[(bool(v), f[0][1])] += 1
    for x in v: vias[x] += 1
print('same rows as appendix-f.tsv:', {k[0] for k in rework} == set(want), '; with the passage of N-265 (3):', len(n58), '; struck:', cuts, '; bad:', bad)
for k, c in sorted(kinds.items(), key=str): print(c, *k)
for v, c in vias.items(): print(c, v)
