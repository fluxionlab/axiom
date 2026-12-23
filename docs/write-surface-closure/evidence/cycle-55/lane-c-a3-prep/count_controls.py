#!/usr/bin/env python3
# Controls of the counting command (N-208): the number has to follow the dispositions. Each case edits a copy of the two population files,
# runs closing_rows.py and unadjudicated.py there, and compares the number with that of the unedited copy. `former` is the command as it was
# (commit 14e8a5c5) on the same copy. The tables of derive-m4.sh are those of <tables>, a directory that has population/ and b3/ of a run.
# usage (repository root, src/ = the commit of the run): python3 -B count_controls.py <tables> <scratch dir>
import os, re, shutil, subprocess, sys
sys.path.insert(0, 'docs/write-surface-closure/evidence/cycle-6/derive')
import disposition as dp
tables, work = map(os.path.abspath, sys.argv[1:3])
D, O = 'docs/write-surface-closure', 'docs/write-surface-closure/evidence/cycle-54/lane-a'
C = os.path.join(work, 'copy')
shutil.rmtree(C, ignore_errors=True)
for d in (f'{D}/evidence/cycle-6/derive', O):
    shutil.copytree(d, f'{C}/{d}')
for f in ('m4.txt', 'carry-segments.txt', 'carry-calibration.txt'):
    shutil.copy(f'{tables}/population/{f}', f'{C}/{O}/population/{f}')
shutil.copy(f'{D}/write-surface-closure.md', f'{C}/{D}/')
for f in subprocess.run(['git', 'ls-files', 'src/*.mbti', 'src/**/*.mbti'], capture_output=True, text=True, check=True).stdout.split():
    os.makedirs(os.path.dirname(f'{C}/{f}'), exist_ok=True); shutil.copy(f, f'{C}/{f}')
show = lambda x: subprocess.run(['git', 'show', x], capture_output=True, text=True, check=True).stdout
former = show(f'14e8a5c5:{O}/population/unadjudicated.py')
GIT = "['git', 'show', f'{rev}:{path}']"     # the copy has no history: what the former command takes from its starting commit is put into start/
assert former.count(GIT) == 1
open(f'{C}/{O}/population/former.py', 'w').write(former.replace(GIT, "['cat', 'start/' + path.split('/')[-1]]"))
os.mkdir(f'{C}/start')
P, A = f'{D}/population.md', f'{D}/population-additions.md'
for p in (P, A):
    open(f"{C}/start/{p.split('/')[-1]}", 'w', encoding='utf-8').write(show(f'5e219b3:{p}'))
orig = {p: open(p, encoding='utf-8').read() for p in (P, A)}
M4 = open(f'{C}/{O}/population/m4.txt').read().strip()


def cells(text, rid, fn, appendix=False):
    """The line of `rid` with its cells put through fn (None: line removed)."""
    head = f'| `{rid}` |' if appendix else f'| {rid} |'
    out, n = [], 0
    for l in text.split('\n'):
        if l.startswith(head):
            n += 1
            x = fn(dp.split_row(l))
            if x is None:
                continue
            l = '| ' + ' | '.join(x) + ' |'
        out.append(l)
    assert n == 1, (rid, n)
    return '\n'.join(out)


def put(i, v):
    return lambda x: x[:i] + [v] + x[i + 1:]


def new(rid, sym):
    return lambda t: t.rstrip('\n') + f'\n| {rid} | control | `{sym}` | - | - | 未归类 | - |\n'


def run(edit):
    t = dict(orig)
    for p, fn in edit:
        t[p] = fn(t[p])
    for p in t:
        open(f'{C}/{p}', 'w', encoding='utf-8').write(t[p])
    with open(f'{C}/{O}/closing-rows.txt', 'w') as h:
        subprocess.run([sys.executable, '-B', f'{O}/closing_rows.py'], cwd=C, stdout=h)
    out = subprocess.run([sys.executable, '-B', f'{O}/population/unadjudicated.py', 'WORKTREE', 'states', 'st.tsv'], cwd=C, capture_output=True, text=True, check=True).stdout
    st = dict(l.split('\t')[:2] for l in open(f'{C}/st.tsv', encoding='utf-8'))
    o = subprocess.run([sys.executable, '-B', f'{O}/population/former.py', 'WORKTREE'], cwd=C, capture_output=True, text=True)
    m = re.search(r'unadjudicated-m04-rows: (\d+)', o.stdout)
    return int(re.search(r'unadjudicated-m04-rows: (\d+)', out).group(1)), st, m.group(1) if m else 'fails: ' + (o.stderr.strip().split('\n') or ['?'])[-1][:80]


base, st0, was = run([])
print(f'M4 {M4}; unedited: {base} (former command: {was})')
for n, a in (('unadjudicated', 'ids n.txt'), ('former', 'ids o.txt')):
    subprocess.run(f'{sys.executable} -B {O}/population/{n}.py WORKTREE {a}', shell=True, cwd=C, stdout=subprocess.DEVNULL, check=True)
n, o = (set(open(f'{C}/{f}').read().split()) for f in ('n.txt', 'o.txt'))
print('  counted by the former command only:', ' '.join(sorted(o - n)))
print('  counted by the corrected one only: ', ' '.join(sorted(n - o)))
marked = lambda rev: put(6, f'裁定：第 55 圈，位置取自 {rev}。control')
both = lambda rid, cls, basis, disp, step: [(P, lambda t: cells(t, rid, lambda x: x[:5] + [cls, basis] + x[7:])), (P, lambda t: cells(t, rid, lambda x: x[:2] + [disp] + x[3:5] + [step] + x[6:], True))]
CASES = [
    ('a row leaves the population (HX-003)', 'HX-003', -1, [(P, lambda t: cells(t, 'HX-003', lambda x: None)), (P, lambda t: cells(t, 'HX-003', lambda x: None, True))]),
    ('a row leaves population-additions.md (HX-140)', 'HX-140', -1, [(A, lambda t: cells(t, 'HX-140', lambda x: None))]),
    ('a row is given another step (HX-082, M-04 末 -> M-06 末)', 'HX-082', -1, [(P, lambda t: cells(t, 'HX-082', put(5, 'M-06 末'), True))]),
    ('a row is added (HX-900)', 'HX-900', +1, [(A, new('HX-900', 'control'))]),
    ('a carried row is given the step M-04 末 (TR-004)', 'TR-004', +1, [(P, lambda t: cells(t, 'TR-004', put(5, 'M-04 末'), True))]),
    ('a row is put into a closing class, its symbol takes a capability (HX-205)', 'HX-205', -1, [(A, lambda t: cells(t, 'HX-205', put(5, '本项关闭（处置：加闸）')))]),
    ('a row is put into a closing class, its symbol does not take one (TR-043)', 'TR-043', 0, both('TR-043', '本项关闭（处置：加闸）', 'control', '加闸', '不再裁定')),
    ('a row of population.md is adjudicated on M4 (TR-043)', 'TR-043', -1, both('TR-043', '由声明驱动的框架写', f'裁定：第 55 圈，位置取自 {M4}。control', '不关闭', '不再裁定')),
    ('a row is adjudicated on another commit, not compared with M4 yet (TR-043)', 'TR-043', 0, both('TR-043', '由声明驱动的框架写', '裁定：第 55 圈，位置取自 0000000。control', '不关闭', '不再裁定')),
]
bad = 0
for name, rid, want, edit in CASES:
    n, st, w = run(edit)
    moved = {i for i in set(st) | set(st0) if st.get(i) != st0.get(i)}
    ok = n - base == want and moved == {rid}
    bad += not ok
    print(f'{"ok" if ok else "WRONG"}\t{n} ({n - base:+d}, expected {want:+d})\t{rid}: {st0.get(rid, "absent")} -> {st.get(rid, "absent")}; other rows moved: {len(moved - {rid})}\t{name}\tformer command: {w}')
print(f'cases {len(CASES)}, wrong {bad}')
sys.exit(bad > 0)
