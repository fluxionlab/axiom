#!/usr/bin/env python3
# The rows step (8) of M-04 has to adjudicate, and unadjudicated-m04-rows(down).
# Three sources: (a) appendix H of population.md, step 「M-04 末」; (b) population-additions.md, 归类 「未归类」; (c) the locked rows
# with a non-closing disposition and step 「不再裁定」 that carry_segments.py judges 重裁 on M4.
# A row of (a), (b) or (c) is done when it was adjudicated on M4: its basis has a part that starts 「裁定：第 <n> 圈，位置取自 <M4>」, or
# it was adjudicated in this step on an earlier commit (classified.d/) and carry-calibration.txt has it as carried to M4; or, for a row whose disposition is 加闸 in appendix H, closing-rows.txt has it as checked by contract 1 B (3). The latter need no
# judgement (design section 6, step (7)); they are counted apart.
# usage (repository root): python3 -B unadjudicated.py <rev the list is taken from | WORKTREE> [ids <file>]
#   the list is always the one of the starting commit 5e219b3 plus rows added since; <rev> only decides which rows are done
import collections, re, subprocess, sys
sys.path.insert(0, 'docs/write-surface-closure/evidence/cycle-6/derive')
import disposition as dp
O = 'docs/write-surface-closure/evidence/cycle-54/lane-a'
START, M4 = '5e219b3', open(f'{O}/population/m4.txt', encoding='utf-8').read().strip()   # written by derive-m4.sh
W, A = 'docs/write-surface-closure/population.md', 'docs/write-surface-closure/population-additions.md'


def text(rev, path):
    return open(path, encoding='utf-8').read() if rev == 'WORKTREE' else subprocess.run(['git', 'show', f'{rev}:{path}'], capture_output=True, text=True, check=True).stdout


def additions(rev):
    out = {}
    for l in text(rev, A).split('\n'):
        if re.match(r'^\| HX-\d+ \|', l):
            x = dp.split_row(l)
            out[x[0]] = (x[5], x[6])
    return out


def population(rev):
    rows, app = {}, {}
    for l in text(rev, W).split('\n'):
        if re.match(r'^\| (TR|HX|SC|OV|AD|SW|SN)-\d+ ', l):
            x = dp.split_row(l)
            rows[x[0]] = (x[5], x[6])
        elif re.match(r'^\| `(TR|HX|SC|OV|AD|SW|SN)-\d+` \|', l):
            x = dp.split_row(l)
            app[x[0].strip('`')] = x
    return rows, app


rev = sys.argv[1]
rows0, app0 = population(START)
now = {**population(rev)[0], **additions(rev)}
MOVED = ('HX-082', 'HX-083', 'HX-087')   # cycle 55: their step was 'M-06 末' on START, disposition.py now has 'M-04 末' (evidence/cycle-55/lane-b-m06/derive-changes.txt)
a = [i for i, x in app0.items() if x[5] == 'M-04 末' or i in MOVED]
gated = [i for i in a if app0[i][2] == '加闸']
b = [i for i, x in additions(rev).items() if x[0] == '未归类' or (i in additions(START) and additions(START)[i][0] == '未归类') or i not in additions(START)]
c = [l.split('\t')[0] for l in open(f'{O}/population/carry-segments.txt', encoding='utf-8') if l.split('\t')[1:2] == ['重裁']]
assert not set(a) & set(b) and not set(c) & (set(a) | set(b))
checked = {l.split('\t')[0] for l in open(f'{O}/closing-rows.txt', encoding='utf-8') if l.split('\t')[4:5] == ['ok']}
mark = re.compile(r'裁定：第 \d+ 圈，位置取自 ' + M4)
# Rows of this step adjudicated on an earlier commit stay adjudicated when carry-calibration.txt judges them 沿用 on M4.
carried = {l.split('\t')[0] for l in open(f'{O}/population/carry-calibration.txt', encoding='utf-8') if l.split('\t')[1:2] == ['沿用']}
done = {i for i in a + b + c if mark.search(now[i][1]) or i in carried and '位置取自 ' in now[i][1]}
byb3 = {i for i in gated if i in checked}
order = lambda s: sorted(s, key=lambda i: (i.split('-')[0], int(i.split('-')[1])))
total = 0
for name, s in (('(a) appendix H, M-04 末', a), ('(b) population-additions.md, 未归类', b), ('(c) locked rows to adjudicate again on M4', c)):
    pre = collections.Counter(i.split('-')[0] for i in s)
    print(f'{name}: {len(s)} rows (' + ', '.join(f'{k} {v}' for k, v in sorted(pre.items())) + ')')
    left = [i for i in s if i not in done and i not in byb3]
    total += len(left)
    print(f'   gated rows decided by contract 1 B (3): {len([i for i in s if i in byb3])}; adjudicated on {M4}, or carried to it: {len([i for i in s if i in done])}; left: {len(left)}')
print(f'rows to adjudicate on M4 in all: {len(a) + len(b) + len(c)}')
print(f'unadjudicated-m04-rows: {total}')
if len(sys.argv) > 2:
    open(sys.argv[3], 'w').write('\n'.join(order([i for i in a + b + c if i not in done and i not in byb3])) + '\n')
else:
    print('\n'.join([f'{k}: ' + ' '.join(order([i for i in s if i not in done and i not in byb3])) for k, s in (('left of (a)', a), ('left of (b)', b), ('left of (c)', c))]))
