#!/usr/bin/env python3
# unadjudicated-m04-rows(down): the rows step (8) of M-04 still has to adjudicate on M4, and why each is one.
#
# The population is what population.md and population-additions.md say now: every row of both gets exactly one state from its class, its
# disposition and its step in appendix H. No list is taken from an earlier commit and no row is named here, so a row that is added, removed,
# given another step or another class changes the number by itself (N-208; control/, evidence/cycle-55/lane-c-a3-prep/).
#   counted:
#     open      not adjudicated: class 未归类, and in population.md step 「M-04 末」 with a disposition that is not a closing one
#     premise   adjudicated before step (8), its basis has a premise that lands in a milestone (a step that is not 「不再裁定」), not adjudicated since
#     locked    adjudicated before step (8) without such a premise; carry-segments.txt judges it 重裁 on M4
#     again     adjudicated in cycle 54 or later on another commit; carry-calibration.txt judges it 重裁 on M4
#     unread    adjudicated, but the carry command cannot read a position or a declaration the row cites (读不出): somebody has to read it
#     unknown   one of the two files should judge the row and does not name it, or closing-rows.txt does not name a closing row or has it as FAIL
#   not counted:
#     done      adjudicated in cycle 54 or later on M4, or on another commit and 沿用
#     carried   adjudicated before step (8), 沿用
#     closing   disposition 删除, 改为私有 or 加闸, checked by contract 1 B (2)(3) (closing-rows.txt): needs no judgement, whether 归类 is filled in or not
#     rule      a row of population-additions.md that contract 1 B (5) decided when it was added (非人口成员, 测试支撑例外)
#     later     未归类 with another step than 「M-04 末」: printed by name, it is somebody else's to adjudicate
# m4.txt, carry-segments.txt, carry-calibration.txt and closing-rows.txt are written by derive-m4.sh. A row whose class changed since shows as unknown
# until that is run again.
# usage (repository root): python3 -B unadjudicated.py <rev | WORKTREE> [ids <file>] [all <file>] [states <file>]
#                          python3 -B unadjudicated.py <rev | WORKTREE> marked      ; the rows with a marker of step (8), for carry_segments.py
#   ids: the rows counted; all: those, and the rows done in step (8); states: id TAB state TAB class of every row
import collections, re, subprocess, sys
sys.path.insert(0, 'docs/write-surface-closure/evidence/cycle-6/derive')
import disposition as dp
O = 'docs/write-surface-closure/evidence/cycle-54/lane-a'
W, A = 'docs/write-surface-closure/population.md', 'docs/write-surface-closure/population-additions.md'
M4 = open(f'{O}/population/m4.txt', encoding='utf-8').read().strip()
MARK = re.compile(r'裁定：第 (\d+) 圈，位置取自 ([0-9a-f]{7})')
FIRST_CYCLE = 54                                     # step (8) began in this cycle
CLOSING = ('删除', '改为私有', '加闸')
COUNTED = ('open', 'premise', 'locked', 'again', 'unread', 'unknown')


def text(rev, path):
    return open(path, encoding='utf-8').read() if rev == 'WORKTREE' else subprocess.run(['git', 'show', f'{rev}:{path}'], capture_output=True, text=True, check=True).stdout


def table(name, column):
    out = {}
    for l in open(f'{O}/{name}', encoding='utf-8'):
        f = l.rstrip('\n').split('\t')
        if re.match(r'^[A-Z]{2}-\d+$', f[0]) and len(f) > column:
            out.setdefault(f[0], f[column])           # closing-rows.txt lists the 保留 rows again further down
    return out


def population(rev):
    """id -> (class, basis, disposition, step); the last two are None for a row of population-additions.md."""
    rows, app = {}, {}
    for l in text(rev, W).split('\n'):
        if re.match(r'^\| (TR|HX|SC|OV|AD|SW|SN)-\d+ ', l):
            x = dp.split_row(l)
            assert x[0] not in rows, x[0]
            rows[x[0]] = (x[5], x[6])
        elif re.match(r'^\| `(TR|HX|SC|OV|AD|SW|SN)-\d+` \|', l):
            x = dp.split_row(l)
            app[x[0].strip('`')] = (x[2], x[5])
    assert set(rows) == set(app), sorted(set(rows) ^ set(app))
    out = {i: rows[i] + app[i] for i in rows}
    for l in text(rev, A).split('\n'):
        if re.match(r'^\| HX-\d+ \|', l):
            x = dp.split_row(l)
            assert x[0] not in out, x[0]
            out[x[0]] = (x[5], x[6], None, None)
    return out


def state(i, cls, basis, disp, step, segments, calibration, closing):
    if disp is None:
        m = re.search(r'处置：(删除|改为私有|加闸)', cls)
        disp = m.group(1) if m else None
        added = True
    else:
        added = False
    if disp in CLOSING:
        return 'closing' if closing.get(i, 'FAIL') != 'FAIL' else 'unknown'
    if cls == '未归类':
        return 'open' if added or step == 'M-04 末' else 'later'
    marks = [m for m in MARK.findall(basis) if int(m[0]) >= FIRST_CYCLE]
    if marks:
        if marks[-1][1] == M4:
            return 'done'
        return {'沿用': 'done', '重裁': 'again', '读不出': 'unread'}.get(calibration.get(i), 'unknown')
    if added:
        return 'rule'
    if step != '不再裁定':
        return 'premise'
    return {'沿用': 'carried', '重裁': 'locked'}.get(segments.get(i), 'unknown')


def main():
    if sys.argv[2:] == ['marked']:
        print(','.join(i for i, r in population(sys.argv[1]).items() if r[0] != '未归类' and any(int(m[0]) >= FIRST_CYCLE for m in MARK.findall(r[1]))))
        return
    rev, opts = sys.argv[1], dict(zip(sys.argv[2::2], sys.argv[3::2]))
    assert set(opts) <= {'ids', 'all', 'states'}, opts
    pop = population(rev)
    segments, calibration, closing = table('population/carry-segments.txt', 1), table('population/carry-calibration.txt', 1), table('closing-rows.txt', 4)
    st = {i: state(i, *r, segments, calibration, closing) for i, r in pop.items()}
    order = lambda s: sorted(s, key=lambda i: (i.split('-')[0], int(i.split('-')[1])))
    by = collections.defaultdict(list)
    for i in order(st):
        by[st[i]].append(i)
    print(f'rows {len(st)}: population.md {sum(r[2] is not None for r in pop.values())}, population-additions.md {sum(r[2] is None for r in pop.values())}; M4 {M4}')
    print('not counted: ' + ', '.join(f'{k} {len(by[k])}' for k in ('done', 'carried', 'closing', 'rule', 'later')))
    print('counted: ' + ', '.join(f'{k} {len(by[k])}' for k in COUNTED))
    total = sum(len(by[k]) for k in COUNTED)
    print(f'unadjudicated-m04-rows: {total}')
    for k in COUNTED + ('later',):
        print(f'{k}: ' + (' '.join(by[k]) or '-'))
    left = [i for i in st if st[i] in COUNTED]
    if 'ids' in opts:
        open(opts['ids'], 'w').write('\n'.join(order(left)) + '\n')
    if 'all' in opts:
        open(opts['all'], 'w').write('\n'.join(order(left + by['done'])) + '\n')
    if 'states' in opts:
        open(opts['states'], 'w', encoding='utf-8').write(''.join(f'{i}\t{st[i]}\t{pop[i][0]}\n' for i in order(st)))


if __name__ == '__main__':
    main()
