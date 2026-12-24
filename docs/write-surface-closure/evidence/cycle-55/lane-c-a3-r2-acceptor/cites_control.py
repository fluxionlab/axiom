#!/usr/bin/env python3
# The check 「each cites rows of appendix F in one sentence and no other row」 of a3.sh, its own lines taken out of the script, on bases changed by hand.
# usage (repository root): python3 -B cites_control.py
import re, sys
P = 'docs/write-surface-closure/population.md'
sys.path.insert(0, 'docs/write-surface-closure/evidence/cycle-6/derive')
sh = open('docs/write-surface-closure/evidence/cycle-55/lane-c-a3-prep/a3.sh', encoding='utf-8').read()
exec(sh[sh.index("import disposition as dp\nF = set()"):sh.index('bases = {i: v[3]')])
g = {'GROUPS': [], 'ROWS': {}}
exec(open('docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c55-a3.py', encoding='utf-8').read(), g)
t = {i: v[3] for i, v in g['ROWS'].items()}
print('as committed: caught', sum(map(cites, t.values())), 'of', len(t))
for what, f in {
    'a row named before the sentence': lambda b: b.replace('生命周期后果', '归类同 TR-038。生命周期后果', 1),
    'a row named at the end': lambda b: b + '另见 HX-074。',
    'a row of appendix F named outside the sentence': lambda b: b + '另见 SW-034。',
    'a row that is not of appendix F inside the sentence': lambda b: b.replace('附录 F ', '附录 F TR-038、', 1),
    'a number appendix F does not have': lambda b: b.replace('附录 F ', '附录 F SW-999、', 1),
    'the sentence twice': lambda b: b + SAYS.search(b)[0],
    'no sentence': lambda b: SAYS.sub('', b),
    'another row of appendix F than the right one (known not to be seen)': lambda b: b.replace('附录 F ', '附录 F SW-032、' if 'SW-032' not in b else '附录 F SW-009、', 1),
}.items():
    n = {i: f(b) for i, b in t.items()}
    assert all(n[i] != t[i] for i in t)
    print(f'{what}: caught', sum(map(cites, n.values())), 'of', len(n))
