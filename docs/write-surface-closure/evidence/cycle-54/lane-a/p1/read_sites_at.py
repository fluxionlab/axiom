#!/usr/bin/env python3
"""read-sites.tsv with its lines moved to <commit>: a site keeps its judgement when the `///|` block that holds it has the same text there, once.
usage (repository root): python3 -I read_sites_at.py <read-sites.tsv> <commit>   ; stops when a block changed: that site has to be read again."""
import re, subprocess, sys
table, target = sys.argv[1:3]
src = open(table, encoding='utf-8').read()
base = re.search(r'the lines are those of ([0-9a-f]{7,})', src).group(1)
show = lambda rev, f: subprocess.run(['git', 'show', f'{rev}:{f}'], capture_output=True, text=True, check=True).stdout.split('\n')


def blocks(ls):
    at = [i for i, l in enumerate(ls) if l.startswith('///|')] + [len(ls)]
    return [(a, '\n'.join(ls[a:b]).rstrip()) for a, b in zip(at, at[1:])]


for l in src.rstrip('\n').split('\n'):
    if l.startswith('#'):
        print(l.replace(base, target))
        continue
    t, site, why = l.split('\t')
    f, n = site.rsplit(':', 1)
    a, text = [b for b in blocks(show(base, f)) if b[0] < int(n)][-1]
    there = [x for x, y in blocks(show(target, f)) if y == text]
    if len(there) != 1:
        sys.exit(f'{site}: the declaration that holds it is there {len(there)} times on {target}; read it again')
    print(f'{t}\t{f}:{there[0] + int(n) - a}\t{why}')
