#!/usr/bin/env python3
"""Map census sites to units (top-level test block or top-level function).
A unit starts at a column-0 item header; the item header line gives the name.
usage: units.py <repo-at-unrewritten-tree> <sites.tsv> <out.tsv>
"""
import csv, os, re, sys
from collections import defaultdict, OrderedDict

repo, sites_p, out = sys.argv[1:4]
HDR = re.compile(r'^(?:pub(?:\([a-z]+\))?\s+|priv\s+)?(?:async\s+)?(test|fn)\b\s*(?:\[[^\]]*\]\s*)?("(?:[^"\\]|\\.)*"|[\w:]+)?')
OTHER0 = re.compile(r'^(?:pub(?:\([a-z]+\))?\s+|priv\s+)?(let|const|struct|enum|type|trait|impl|suberror|typealias|fnalias|using|extern)\b')

def items(path):
    lines = open(path, encoding='utf-8').read().split('\n')
    res = []  # (start_line, kind, name)
    for i, l in enumerate(lines, 1):
        m = HDR.match(l)
        if m:
            res.append((i, m.group(1), (m.group(2) or '').strip()))
        elif OTHER0.match(l) or l.startswith('```'):
            res.append((i, 'other', l[:40]))
    return res, len(lines)

rows = [r for r in csv.reader((l for l in open(sites_p) if not l.startswith('#')), delimiter='\t') if r[0] != 'round']
cache = {}
units = OrderedDict()
for r in rows:
    f, ln, ty, meth = r[1], int(r[2]), r[4], r[5]
    if f not in cache:
        cache[f] = items(os.path.join(repo, f))
    its, n = cache[f]
    prev = [it for it in its if it[0] <= ln]
    it = prev[-1] if prev else (0, 'none', '')
    key = (f, it[0])
    u = units.setdefault(key, {'kind': it[1], 'name': it[2], 'sites': [], 'types': set(), 'methods': set()})
    u['sites'].append(ln)
    u['types'].add(ty)
    u['methods'].add(meth)
with open(out, 'w') as fh:
    fh.write('file\tstart\tkind\tname\tnsites\treceivers\tmethods\tsite_lines\n')
    for (f, s), u in units.items():
        fh.write('\t'.join([f, str(s), u['kind'], u['name'], str(len(u['sites'])), ','.join(sorted(u['types'])),
                            ','.join(sorted(u['methods'])), ','.join(map(str, sorted(u['sites'])))]) + '\n')
from collections import Counter
print(len(units), Counter(u['kind'] for u in units.values()), file=sys.stderr)
