#!/usr/bin/env python3
# Where the design, the ledger and the disposition list name a row of batch A3: by id, ranges written out, or by its symbol.
# One-off evidence tool. usage (repository root): python3 -B named_rows.py <ids file>   -> doc line TAB ids TAB symbols TAB the passage
import re, sys
sys.path.insert(0, 'docs/write-surface-closure/evidence/cycle-6/derive')
import disposition as dp
ids = open(sys.argv[1]).read().split()
pop = {r['id']: r for r in dp.parse_population('docs/write-surface-closure/population.md')}
sym = {}
for i in ids:
    s = pop[i]['sym'].split('（')[0]
    s = re.sub(r'^(type|trait) ', '', s)
    m = re.match(r'^impl .*? for (\w+) :: (\w+)$', s)
    sym[i] = [f'{m.group(1)}::{m.group(2)}'] if m else [s] + ([s.replace('.', '::')] if '.' in s else [])
f = 'docs/write-surface-closure/write-surface-closure.md'
for n, l in enumerate(open(f, encoding='utf-8'), 1):
    by_id = set(re.findall(r'\b((?:TR|HX|SC|OV|AD|SN)-\d{3})\b', l))
    for p, a, b in re.findall(r'\b(TR|HX|SC|OV|AD|SN)-(\d{3})`?\s*(?:–|—|至|到|\.\.)\s*`?(?:(?:TR|HX|SC|OV|AD|SN)-)?(\d{3})\b', l):
        by_id |= {f'{p}-{k:03d}' for k in range(int(a), int(b) + 1)}
    hit = sorted(by_id & set(ids))
    s = sorted({x for i in ids for x in sym[i] if re.search(r'(?<![\w:])' + re.escape(x) + r'(?![\w])', l)})
    if hit or s:
        print(f'{n}\t{" ".join(hit) or "-"}\t{" ".join(s) or "-"}\t{l.strip()}')
