#!/usr/bin/env python3
# One-off (cycle 44 lane B): for each named declaration, one shortest call path from the D-19 P1 entries to it, over the
# edge table P1 reads, with P1's stop rule (a guarded declaration is not descended through). Each step is marked
# `static` (a chain row) or `dispatch T::M` (a dispatch_edges.py row). Not a gate, not maintained.
# usage (repository root): python3 -I paths.py <tables-dir> <targets-file> <check-name>...
#   <targets-file>: one declaration name per line, as P1 prints it
import collections, importlib.util, os, sys

D, tf, checks = sys.argv[1], sys.argv[2], sys.argv[3:]
spec = importlib.util.spec_from_file_location('p1t', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'p1t.py'))
down = collections.defaultdict(dict); names = {}
for line in open(D + '/all-edges2.tsv', encoding='utf-8'):
    f = line.rstrip('\n').split('\t')
    if len(f) < 6: continue
    lab = f[7] if len(f) > 7 else 'static'
    down[f[2]].setdefault(f[0], lab); names[f[0]] = f[1]; names[f[2]] = f[3]
def body(key):
    p, ln = key.rsplit(':', 1); ln = int(ln)
    L = open(p, encoding='utf-8').read().split('\n')
    out = [L[ln - 1]]
    for l in L[ln:]:
        if l.startswith('///|'): break
        out.append(l)
    return '\n'.join(out)
def guarded(k):
    return any(c in body(k) for c in checks)
# the entries of the five groups, as p1t.py computes them (its functions, without running its main part)
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'p1t.py'), encoding='utf-8').read()
ns = {'__name__': 'p1t_lib'}
head = src.split("print('checks:'")[0]
sys.argv = ['p1t.py', D, 'all'] + checks
exec(compile(head, 'p1t.py', 'exec'), ns)
entries = {}
for g in ['base', 'async', 'migration', 'fence', 'app']:
    for k in ns['entries_of'](g):
        entries.setdefault(k, g)
par = {k: None for k in entries}
q = collections.deque(entries)
while q:
    x = q.popleft()
    if guarded(x): continue
    for y, lab in sorted(down.get(x, {}).items()):
        if y not in par:
            par[y] = (x, lab); q.append(y)
want = [l.strip() for l in open(tf, encoding='utf-8') if l.strip() and not l.startswith('#')]
for n in want:
    ks = [k for k, v in names.items() if v == n]
    print(f'## {n}')
    for k in ks:
        if k not in par:
            print(f'  {k}: not reached'); continue
        chain = []; x = k
        while par[x] is not None:
            px, lab = par[x]; chain.append((x, lab)); x = px
        print(f'  entry [{entries[x]}] {names.get(x, x)} @ {x}')
        for y, lab in reversed(chain):
            print(f'    -{lab}-> {names.get(y, y)} @ {y}')
