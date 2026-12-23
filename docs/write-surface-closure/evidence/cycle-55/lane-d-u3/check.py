#!/usr/bin/env python3
# Rows changed since BASE in the two population files are exactly the given ones; class and every cell but the basis are as before; the basis
# is the old one with text put in (nothing taken out, HX-062/073/079 apart), and no position is new. usage (repository root): check.py BASE ID,... [-v]
import difflib, re, subprocess, sys
F = ('population.md', 'population-additions.md'); P = 'docs/write-surface-closure/'
base, ids = sys.argv[1], sys.argv[2].split(',')
key = lambda l: (re.match(r'^\| ([A-Z]{2}-\d+) \|', l) or [None, None])[1]
old = [l for f in F for l in subprocess.run(['git', 'show', f'{base}:{P}{f}'], capture_output=True, text=True, check=True).stdout.split('\n')]
new = [l for f in F for l in open(P + f, encoding='utf-8').read().split('\n')]
a, b = ({key(l): l for l in L if key(l)} for L in (old, new)); bad = 0
def err(*x):
    global bad; bad += 1; print('ERROR', *x)
ch = [k for k in b if a.get(k) != b[k]]
if sorted(ch) != sorted(ids) or a.keys() != b.keys(): err('changed', set(ch) ^ set(ids))
o, n = ([l for l in L if not key(l)] for L in (old, new))
for l in [*(set(n) - set(o)), *(set(o) - set(n))]: err('other line', l[:150])
POS = re.compile(r'`(?:src/[^`:]+)?:\d+`')
for k in ch:
    x, y = (r[2:-2].split(' | ') for r in (a[k], b[k]))
    if x[:-1] != y[:-1]: err(k, 'another cell changed')
    if len(POS.findall(x[-1])) != len(POS.findall(y[-1])): err(k, 'positions')
    ops = [t for t in difflib.SequenceMatcher(None, x[-1], y[-1], autojunk=False).get_opcodes() if t[0] != 'equal']
    if any(t[0] != 'insert' for t in ops): print('taken out:', k, [x[-1][t[1]:t[2]] for t in ops if t[0] != 'insert'])
    if '-v' in sys.argv: print(k, '+', ' // '.join(y[-1][t[3]:t[4]] for t in ops))
print('rows changed', len(ch), 'errors', bad); sys.exit(bad > 0)
