#!/usr/bin/env python3
# Puts the new sentences of classified.d/c55-u5.py (ADDED) into the rows of population-additions.md. Run once, from the repository root;
# a second run stops, since every text may be put in once.
import re, runpy
F = 'docs/write-surface-closure/population-additions.md'
add = runpy.run_path('docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c55-u5.py')['ADDED']
out, seen = [], []
for l in open(F, encoding='utf-8').read().split('\n'):
    m = re.match(r'^\| ([A-Z]{2}-\d+) \|', l)
    if m and m[1] in add:
        cls, fn = add[m[1]]; head, basis = l[:-2].rsplit(' | ', 1)
        assert head.endswith('| ' + cls), m[1]
        l = head + ' | ' + fn(basis) + ' |'; seen.append(m[1])
    out.append(l)
assert sorted(seen) == sorted(add), set(add) ^ set(seen)
open(F, 'w', encoding='utf-8').write('\n'.join(out)); print(len(seen), 'rows:', ' '.join(seen))
