#!/usr/bin/env python3
# What the bases of the 98 rows of batch A3 say of P2 (design contract 1 C, 「计算族保留行的依据（D-19）」), and the request kinds of each:
#   from the basis    the arms of the rule it cites (src/runtime/write_authorization.mbt:<line of an arm>)
#   from b3.txt       column 「request kinds」 of the row
# and whether p2-probes.tsv has a refused and an accepted probe of each kind. usage (repository root): python3 -B p2_kinds.py
import collections, re
D = 'docs/write-surface-closure/'; O = D + 'evidence/cycle-54/lane-a/b3/'
src = open('src/runtime/write_authorization.mbt', encoding='utf-8').read().split('\n')
KINDS = 'EntityRows RelationLinks RecordColumns GroupHost GlobalValue InternalState Timer ProcessFence'.split()
def arm(n):
    for k in KINDS:
        if any(k + '(' in x for x in src[n - 1:n + 1]):
            return k
rows = {}
for p in ('population.md', 'population-additions.md'):
    for l in open(D + p, encoding='utf-8'):
        m = re.match(r'^\| (\w\w-\d+) \|', l)
        if m and '步 A3；' in l:
            rows[m[1]] = l[l.rfind('裁定：第'):]
b3 = {f[0]: f for f in (l.rstrip('\n').split('\t') for l in open(O + 'b3.txt', encoding='utf-8')) if len(f) > 6}
side = collections.defaultdict(set)
for l in open(O + 'p2-probes.tsv', encoding='utf-8'):
    if l[0] != '#':
        side[l.split('\t')[0]].add(l.split('\t')[1])
both = {k for k in side if side[k] == {'refused', 'accepted'}}
c = collections.Counter(); out = []
for i, t in sorted(rows.items()):
    got = {arm(int(n)) for n in re.findall(r'规则 `src/runtime/write_authorization\.mbt:(\d+)`', t)}
    assert None not in got and got, (i, got)
    want = set(b3[i][5].split(','))
    c[('names P2' if re.search(r'\bP2\b', t) else 'does not name P2', 'cites p2-probes.tsv' if 'p2-probes' in t else 'does not cite p2-probes.tsv', 'cites b3.txt' if 'b3/b3.txt' in t else '-',
       'basis more than b3.txt: ' + (','.join(sorted(got - want)) or '-'), 'b3.txt more than basis: ' + (','.join(sorted(want - got)) or '-'))] += 1
    out.append((i, ' '.join(k for k in KINDS if k in got)))
print('# rows', len(rows), '; kinds with a refused and an accepted probe:', ' '.join(k for k in KINDS if k in both))
for k, n in c.most_common():
    print('#', n, '; '.join(k))
print('# row, request kinds of the writes the basis names: the sentence of P2 has to name these')
for r in out:
    print('\t'.join(r))
assert all(set(k.split()) <= both for _, k in out)
