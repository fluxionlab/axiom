#!/usr/bin/env python3
"""Puts the judgements of read-sites.tsv into one table of the derivation. usage: relabel.py <read-sites.tsv> <table>
A site not listed stays UNLABELED, which the derivation counts as a write."""
import os, sys
judged, table = sys.argv[1:3]
want = {}
for l in open(judged, encoding='utf-8'):
    if l.strip() and not l.startswith('#'):
        t, site, _ = l.rstrip('\n').split('\t')
        if t == os.path.basename(table): want[site] = {'storage-sites.tsv': '读', 'sites-s4.tsv': 'S4:query-read'}[t]
out = []
for l in open(table, encoding='utf-8'):
    f = l.rstrip('\n').split('\t')
    if f[0] in want:
        if 'UNLABELED' not in f[-1]: sys.exit(f'{f[0]} already has the judgement {f[-1]}')
        f[-1] = want.pop(f[0])
    out.append('\t'.join(f) + '\n')
if want: sys.exit(f'not in {table}: {sorted(want)}')
open(table, 'w', encoding='utf-8').write(''.join(out))
