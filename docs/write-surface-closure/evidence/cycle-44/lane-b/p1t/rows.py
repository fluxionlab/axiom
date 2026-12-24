#!/usr/bin/env python3
# One-off (cycle 44 lane B): for each named write declaration, its nearest public callers over the static edge table
# (the chain's all-edges2.tsv; climbing stops at the first public declaration on each path), and the population.md
# rows whose symbol is one of them. Gives the "which population row is this a write of" column of the fact table
# mechanically. Not a gate, not maintained.
# usage (repository root): python3 -I rows.py <chain-tables-dir> <population.md> <names-file>
import collections, re, sys

D, pop, nf = sys.argv[1], sys.argv[2], sys.argv[3]
up = collections.defaultdict(set); names = {}; vis = {}
for line in open(D + '/all-edges2.tsv', encoding='utf-8'):
    f = line.rstrip('\n').split('\t')
    if len(f) < 6: continue
    up[f[0]].add(f[2]); names[f[0]] = f[1]; names[f[2]] = f[3]; vis[f[2]] = f[4]
for line in open(D + '/sink-encl.tsv', encoding='utf-8'):
    f = line.rstrip('\n').split('\t'); k = f[0] + ':' + f[1]; names.setdefault(k, f[2]); vis.setdefault(k, f[3])
rows = collections.defaultdict(list)
for line in open(pop, encoding='utf-8'):
    m = re.match(r'^\| ((?:TR|HX|SC|AD|OV|SN|SW)-\d+) \| [^|]+ \| `([^`]+)`', line)
    if m:
        rows[re.sub(r'（.*$', '', m.group(2)).strip()].append(m.group(1))
for n in [l.strip() for l in open(nf, encoding='utf-8') if l.strip() and not l.startswith('#')]:
    ks = [k for k, v in names.items() if v == n]
    for k in ks:
        seen, st, pubs = {k}, [k], set()
        if vis.get(k) == 'pub': pubs.add(k)
        while st:
            x = st.pop()
            for c in up.get(x, ()):
                if c in seen: continue
                seen.add(c)
                if vis.get(c) == 'pub': pubs.add(c)
                else: st.append(c)
        out = []
        for p in sorted(pubs):
            out.append(f'{names[p]} [{",".join(rows.get(names[p], ["no-row"]))}]')
        print(f'{n}\t{k}\t' + ('; '.join(out) if out else '(no public caller in the static table)'))
