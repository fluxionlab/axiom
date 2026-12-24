#!/usr/bin/env python3
# The public functions the climb of contract 1 B (7) reports with no population row: to which callee is the capability handed at each mint site they reach?
# The callee is read from the text: the call whose argument list holds the `Cap::mint()`. usage (repository root): python3 -I without_a_row.py
import collections, re
B = 'docs/write-surface-closure/evidence/cycle-54/lane-a/b7/'
rows = [l.rstrip('\n').split('\t') for l in open(B + 'run.txt', encoding='utf-8') if l.startswith('  not-a-row\t')]
want = {(r[1], r[2]) for r in rows}
src = {}


def callee(site):
    f, n = site.rsplit(':', 1)
    t = src.setdefault(f, open(f, encoding='utf-8').read().split('\n'))
    head = '\n'.join(t[max(0, int(n) - 12):int(n) - 1]) + '\n'
    line = t[int(n) - 1]
    out = []
    for m in re.finditer(r'@kernel\.Cap::mint\(\)', line):
        s = head + line[:m.start()]
        depth = 0
        for i in range(len(s) - 1, -1, -1):
            if s[i] in ')]}':
                depth += 1
            elif s[i] in '([{':
                if depth == 0:
                    out.append(re.search(r'([\w@.:]*)$', s[:i])[1] or '?' + line.strip())
                    break
                depth -= 1
        else:
            out.append('?' + line.strip())
    return out


by, sites = collections.defaultdict(collections.Counter), collections.defaultdict(set)
for l in open(B + 'trace.tsv', encoding='utf-8'):
    p = l.rstrip('\n').split('\t')
    if len(p) > 3 and (p[3], p[2]) in want:
        sites[p[3], p[2]].add(p[0])
for k, ss in sites.items():
    for s in ss:
        for c in callee(s):
            by[k][re.sub(r'^.*\.(?=\w+$)', '.', c)] += 1
groups = collections.defaultdict(list)
for k in sorted(want):
    groups[tuple(sorted(by[k]))].append(k)
for g, ks in sorted(groups.items(), key=lambda x: (len(x[0]), x[0])):
    print(f'## {len(ks)}: ' + (', '.join(g) or 'NO SITE'))
    for k in ks:
        print('  ' + k[0] + '\t' + k[1] + '\t' + ', '.join(f'{c} {n}' for c, n in sorted(by[k].items())))
print('# functions', len(want), 'groups', len(groups))
