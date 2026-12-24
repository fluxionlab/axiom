#!/usr/bin/env bash
# Positions of this step on src/ of 87702f60, one-off. population.md: check.py of the first step with the commit and the rows of this one; the part of
# TR-150 to TR-157 before the marker must be as in BASE. population-additions.md: only the nine rows differ, the class of none does, each names one
# commit, and every position is printed with the line it names on 87702f60, which must name the symbol, the function called or the end of a body.
# usage (repository root): check.sh BASE
set -uo pipefail
python3 -B - "$1" "TR-145,TR-146,$(seq -f 'TR-%g' -s, 148 157 | sed 's/,$//')" <<'P'
t = open('docs/write-surface-closure/evidence/cycle-55/lane-d-r1/check.py', encoding='utf-8').read()
for old, new in (("'21e7066'", "'87702f6'"), (r'(SC-\d+)', r'((?:TR|HX|OV)-\d+)'),
                 ("' | '.join(cb[6:])\n", "' | '.join(cb[6:])\n    i, j = x.rindex('裁定：第'), y.rindex('裁定：第')\n    if x[:i] != y[:j]: err(r, 'the part before the marker')\n    x, y = x[i:], y[j:]\n")):
    assert t.count(old) == 1, old
    t = t.replace(old, new)
exec(compile(t, 'check.py', 'exec'))
P
a=$?
python3 -B - "$1" <<'P'
import re, subprocess, sys
F, N = 'docs/write-surface-closure/population-additions.md', '87702f6'
show = lambda c, p: subprocess.run(['git', 'show', f'{c}:{p}'], capture_output=True, text=True, check=True).stdout.split('\n')
old, new = show(sys.argv[1], F), open(F, encoding='utf-8').read().split('\n')
bad, rows, n = 0, [], 0
def err(*x):
    global bad
    bad += 1; print('ERROR', *x)
if len(old) != len(new): err('number of lines')
for a, b in zip(old, new):
    if a == b: continue
    r = b.split(' | ')[0].strip('| '); rows.append(r)
    ca, cb = a.split(' | '), b.split(' | ')
    if [ca[i] for i in (0, 1, 2, 5)] != [cb[i] for i in (0, 1, 2, 5)]: err(r, 'more than the position, the sinks and the basis')
    if set(re.findall(r'位置取自 (?:\D{0,16})?([0-9a-f]{7})', b)) != {N}: err(r, 'commit')
    name, path = re.search(r'`(\w+::\w+)`', cb[2])[1], None
    for q in re.finditer(r'`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`', b):
        path = q[1] or path; k = q[2] or q[3]
        # in the fifth column a bare position is one of the definition's file
        if not k: continue
        p = path if q[1] or not path.endswith('.mbti') else 'src/runtime/test_writer.mbt'
        s = show(N, p)[int(k) - 1]; n += 1
        print(f'{r}\t{p}:{k}\t{s.strip()[:110]}')
        if not (name in s or s == '}' or re.search(r'_in_tx\(', s)): err(r, p, k)
if rows != ['HX-127'] + [f'HX-{i}' for i in range(132, 140)]: err('rows', rows)
print(f'additions: rows {len(rows)}; positions {n}; errors {bad}')
sys.exit(bad > 0)
P
b=$?
exit $((a || b))
