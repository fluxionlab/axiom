#!/usr/bin/env python3
"""Cycle 38 lane A acceptor: compare the acceptor's own census and division with the worker's files.
usage: python3 -I compare.py <clone> <own-dir>
"""
import csv, re, subprocess, sys
from collections import Counter
clone, own = sys.argv[1:3]
L = clone + '/docs/write-surface-closure/evidence/cycle-38/lane-a'

def sites_own(p):
    s = set()
    for l in open(p):
        if l.startswith('#') or l.startswith('round'):
            continue
        r = l.rstrip('\n').split('\t')
        s.add((r[1], r[2], r[3], r[4], r[5]))
    return s

def sites_w(p):
    s = set()
    for l in open(p).read().splitlines()[1:]:
        a = l.split('\t')
        s.add((a[0].replace('src/README.mbt.md', 'README.mbt.md'), a[1], a[2], a[3], a[4]))
    return s

print('## 1. call sites: own compiler census vs worker census (path, line, col, receiver, method)')
on, oj = sites_own(own + '/own-native-sites.tsv'), sites_own(own + '/own-js-sites.tsv')
wn, wj = sites_w(L + '/census/296daad-m05-native-sites.tsv'), sites_w(L + '/census/296daad-m05-js-sites.tsv')
print(f'own native {len(on)}, own js {len(oj)}, own native^js {len(on ^ oj)}')
print(f'worker native {len(wn)}, worker js {len(wj)}; own-native vs worker-native: only own {len(on - wn)}, only worker {len(wn - on)}')
print('receivers', dict(Counter(s[3] for s in on)))

print('\n## 2. units: own unit mapping and own R1/R2/M-06 overlap vs worker division/units.tsv')
W = list(csv.DictReader(open(L + '/division/units.tsv'), delimiter='\t'))
O = {(r['file'], int(r['start'])): r for r in csv.DictReader(open(own + '/own-class.tsv'), delimiter='\t')}
print(f'own units {len(O)}, worker units {len(W)}')
mapped, diffs = {}, []
for w in W:
    a, b = map(int, w['lines_rev'].split('-'))
    c = [k for k in O if k[0] == w['path'] and a <= k[1] <= b]
    if len(c) != 1:
        print('  unmapped worker unit', w['path'], w['lines_rev'], c)
        continue
    mapped[c[0]] = w
    o = O[c[0]]
    same = (bool(w['R1']) == bool(o['R1']) and bool(w['R2']) == bool(o['R2'])
            and (w['also_m06'] == 'yes') == bool(o['R3(m06)']))
    if not same:
        diffs.append(('RULE-HITS', c[0], w['R1'], w['R2'], o['R1'], o['R2']))
    if w['class'] != o['class']:
        diffs.append(('CLASS', c[0], w['class'], w['adjudicated_in'], 'readme' if w['readme'] else '', w['R4'], 'own', o['class']))
print(f'mapped {len(mapped)}; own units not mapped {len([k for k in O if k not in mapped])}')
print('differences in R1/R2/M-06-overlap hits:', sum(1 for d in diffs if d[0] == 'RULE-HITS'))
for d in diffs:
    print('  ', d)
print('class counts worker', dict(Counter(w['class'] for w in W)), 'own (R1/R2/M-06 only)', dict(Counter(o['class'] for o in O.values())))

print('\n## 3. test-changes.md tables vs own division (unit by line range, class, site count)')
t = open(clone + '/docs/write-surface-closure/test-changes.md').read()
rows = re.findall(r'^\| (C[12]-\d+) \| `([^`]+)` \| `(.*?)` \| ([^|]+) \| ([^|]+) \| (\d+) \|', t, re.M)
print('rows', dict(Counter(r[0][:2] for r in rows)))
bad, tot = 0, Counter()
for cid, f, name, base, rev, n in rows:
    a, b = [int(x) for x in rev.strip().replace('–', '-').split('-')]
    c = [k for k in O if k[0] == f and a <= k[1] <= b]
    if len(c) != 1:
        print('  nomatch', cid, f, rev); bad += 1; continue
    o = O[c[0]]
    exp = 'C1' if (o['class'] == '1' and f != 'README.mbt.md') else 'C2'
    if exp != cid[:2] or int(n) != int(o['nsites']):
        print('  MISMATCH', cid, f, name[:50], n, o['nsites'], o['class']); bad += 1
    tot[cid[:2]] += int(n)
print(f'mismatches {bad}; sites per table {dict(tot)}, total {sum(tot.values())}')

print('\n## 4. line ranges in the tables: at e225a67 (base) and 296daad (rev) each range starts at a separator or header,')
print('##    contains the named unit, and is followed by a blank line, a separator, a fence or EOF')
cache = {}
def lines(rev, f):
    if (rev, f) not in cache:
        p = subprocess.run(['git', '-C', clone, 'show', f'{rev}:{f}'], capture_output=True, text=True)
        cache[(rev, f)] = p.stdout.split('\n') if p.returncode == 0 else None
    return cache[(rev, f)]
checked = badr = 0
for cid, f, name, base, rev, n in rows:
    for which, r, rng in (('base', 'e225a67', base), ('rev', '296daad', rev)):
        rng = rng.strip()
        if rng == '新增':
            continue
        a, b = [int(x) for x in rng.replace('–', '-').split('-')]
        Ls = lines(r, f)
        seg = '\n'.join(Ls[a - 1:b])
        ok = ('"' + name + '"') in seg or re.search(r'\bfn\s+' + re.escape(name) + r'\b', seg)
        first = Ls[a - 1]
        ok2 = first.startswith('///|') or first.startswith('```') or re.match(r'^(async )?(test|fn)', first)
        nxt = Ls[b] if b < len(Ls) else ''
        ok3 = nxt.strip() == '' or nxt.startswith('///|') or nxt.startswith('```')
        checked += 1
        if not (ok and ok2 and ok3):
            badr += 1; print('  BAD', cid, which, rng, name[:50])
print(f'ranges checked {checked}, bad {badr}')
