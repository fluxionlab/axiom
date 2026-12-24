#!/usr/bin/env python3
# Takes the class and the basis batch A3 wrote out of the rows of population-additions.md, for a3.sh with REDO=1.
# usage (repository root): python3 -B a3_undo.py
import re, sys
sys.path.insert(0, 'docs/write-surface-closure/evidence/cycle-6/derive')
import disposition as dp
P, out, done = 'docs/write-surface-closure/population-additions.md', [], []
for l in open(P, encoding='utf-8').read().split('\n'):
    if re.match(r'\| HX-\d+ \|', l) and '（M-04 第 (8) 步 A3；' in l:
        x = dp.split_row(l)
        x[5:] = ['未归类', '']
        l = '| ' + ' | '.join(c.replace('|', '\\|') for c in x) + ' |'
        done.append(x[0])
    out.append(l)
open(P, 'w', encoding='utf-8').write('\n'.join(out))
print('taken out: ' + ' '.join(done))
