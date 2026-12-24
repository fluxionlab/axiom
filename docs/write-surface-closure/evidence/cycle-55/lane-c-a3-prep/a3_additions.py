#!/usr/bin/env python3
# Puts the class and the basis a3_rows.py wrote (a3-additions.tsv) into the rows of population-additions.md, and moves the positions of the row to the
# target: a `path:line` is moved to the one line there that has the same text.
# usage (repository root, src/ = target): python3 -B a3_additions.py <a3-additions.tsv> <target, 7 characters>
import re, subprocess, sys
sys.path.insert(0, 'docs/write-surface-closure/evidence/cycle-6/derive')
import disposition as dp
P = 'docs/write-surface-closure/population-additions.md'
given = dict((f[0], f[1:]) for f in (l.rstrip('\n').split('\t') for l in open(sys.argv[1], encoding='utf-8') if l.strip()))
target, out, done = sys.argv[2], [], set()
for l in open(P, encoding='utf-8').read().split('\n'):
    rid = (re.match(r'\| (HX-\d+) \|', l) or [None, None])[1]
    if rid in given:
        x = dp.split_row(l)
        old = re.findall(r'位置取自 ([0-9a-f]{7})', x[3])
        assert len(x) == 7 and x[5] == '未归类' and len(old) == 1 and '|' not in given[rid][1], (rid, old)

        def moved(m):
            was = subprocess.run(['git', 'show', f'{old[0]}:{m[1]}'], capture_output=True, text=True, check=True).stdout.split('\n')[int(m[2]) - 1]
            now = [n for n, y in enumerate(open(m[1], encoding='utf-8').read().split('\n'), 1) if y == was]
            assert len(now) == 1, (rid, m[0], now)
            return f'`{m[1]}:{now[0]}`'
        x[3] = re.sub(r'`(src/[^`:]+):(\d+)`', moved, x[3]).replace(old[0], target)
        x[5:] = given[rid]
        l = '| ' + ' | '.join(c.replace('|', '\\|') for c in x) + ' |'
        done.add(rid)
    out.append(l)
assert done == set(given), (done, set(given))
open(P, 'w', encoding='utf-8').write('\n'.join(out))
print('rows of population-additions.md adjudicated: ' + (' '.join(sorted(done)) or '-'))
