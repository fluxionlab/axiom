#!/usr/bin/env python3
# Contract 1, clause of review c51 (ii): no basis of a batch may cite a row that the batch running beside it is adjudicating.
# usage: python3 -I cite_check.py <population.md> <population-additions.md> <batches.tsv> [<batch> <batch>]
#   with two batches: citations between them, in either direction; exit 1 if there is one (to be run before the two are merged)
#   without: for every row of every batch that has a basis already, the rows it cites that are decided in the same or a later round
import re, sys
split = lambda l: [c.strip() for c in re.split(r'(?<!\\)\|', l)[1:-1]]
rows = {}
for p in sys.argv[1:3]:
    for l in open(p, encoding='utf-8'):
        if re.match(r'^\| (TR|HX|SC|OV|AD|SN)-\d+ \|', l):
            x = split(l); rows[x[0]] = x
batch, wave = {}, {}
for l in open(sys.argv[3], encoding='utf-8'):
    f = l.rstrip('\n').split('\t')
    if len(f) == 7 and f[0] != 'batch':
        k = f[0].split()[0]; wave[k] = int(f[1])
        for i in f[6].split(): batch[i] = k


def cited(t):
    out = set(re.findall(r'\b(?:TR|HX|SC|OV|AD|SN)-\d{3}\b', t))
    for p, a, b in re.findall(r'\b(TR|HX|SC|OV|AD|SN)-(\d{3})\s*(?:–|—|至|\.\.)\s*(?:(?:TR|HX|SC|OV|AD|SN)-)?(\d{3})\b', t):
        out |= {f'{p}-{n:03d}' for n in range(int(a), int(b) + 1)}
    return out


only, bad = sys.argv[4:6], 0
for i, k in sorted(batch.items(), key=lambda e: (wave[e[1]], e[1], e[0])):
    c = sorted(j for j in cited(rows[i][6]) - {i} if j in batch and batch[j] != k and (batch[j] in only and k in only if only else wave[batch[j]] >= wave[k]))
    if c:
        bad += 1; print(k, i, 'cites', ' '.join(f'{j}({batch[j]})' for j in c))
print('# rows citing:', bad)
sys.exit(1 if bad and only else 0)
