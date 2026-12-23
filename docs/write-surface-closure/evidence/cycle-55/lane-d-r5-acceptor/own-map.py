#!/usr/bin/env python3
"""Acceptor's own check of the positions, one-off. usage (repository root): own-map.py <start> <handed over> <code commit> > own-map.txt

The rows that differ between the two commits are taken from both documents. In a row with the same words, each position is mapped from the commit
it was taken from to the code commit by the difference of the file, and the result compared with the row. In a row with changed words the lines
pointed at are printed, to be read."""
import difflib, re, subprocess, sys
START, END, CODE = sys.argv[1:4]
D = 'docs/write-surface-closure/'
TOK = re.compile(r'`((?:src/)?[\w/.]*\.(?:mbt|mbti|pkg))?:(\d+)`')
cache, maps = {}, {}

def text(rev, f):
    if (rev, f) not in cache:
        p = subprocess.run(['git', 'show', f'{rev}:{f}'], capture_output=True, text=True)
        cache[rev, f] = p.stdout.split('\n') if p.returncode == 0 else []
    return cache[rev, f]

def rows(rev):
    out = {}
    for f in ('population.md', 'population-additions.md'):
        for l in text(rev, D + f):
            m = re.match(r'\| ([A-Z]+-\d+) \| .*位置取自', l)
            if m: out[m.group(1)] = l
    return out

def positions(l, additions):
    marks = [(m.start(), m.group(1)) for m in re.finditer(r'位置取自 ([0-9a-f]{7})', l)]
    f = None
    for m in TOK.finditer(l):
        rev = marks[0][1] if additions else '0a81e35'
        for p, c in marks:
            if p < m.start(): rev = c
        f = m.group(1) or f
        yield rev, f, int(m.group(2))

def mapped(a, b, f, n):
    if (a, b, f) not in maps:
        maps[a, b, f] = {i + q + 1: j + q + 1 for i, j, k in
            difflib.SequenceMatcher(None, text(a, f), text(b, f), autojunk=False).get_matching_blocks() for q in range(k)}
    return maps[a, b, f].get(n)

def words(l): return re.sub(r'(位置取自 )[0-9a-f]{7}', r'\1X', TOK.sub(lambda m: f'`{m.group(1) or ""}:N`', l))

a, b = rows(START), rows(END)
changed = [r for r in b if a.get(r) != b[r]]
print('rows that differ', len(changed), 'gone', sorted(set(a) - set(b)))
other = [r for r in changed if words(a[r]) != words(b[r])]
print('with changed words', len(other), ' '.join(other))
n = same = 0
for r in changed:
    x, y = list(positions(a[r], r[:2] == 'HX')), list(positions(b[r], r[:2] == 'HX'))
    if r in other:
        for rev, f, k in y:
            if rev == CODE[:7]: print('READ', r, f'{f}:{k}', text(CODE, f)[k - 1].strip()[:90], sep='\t')
        continue
    for p, q in zip(x, y):
        if p[0] == q[0]:
            if p != q: print('MOVED WITHOUT A NEW COMMIT', r, p, q)
            continue
        n += 1
        m = mapped(p[0], q[0], p[1], p[2])
        if p[1] == q[1] and m == q[2]: same += 1
        else: print('NOT MAPPED' if m is None else 'WRONG', r, f'{p[1]}:{p[2]}', text(p[0], p[1])[p[2] - 1].strip()[:70], f':{q[2]}', text(q[0], q[1])[q[2] - 1].strip()[:70], sep='\t')
print('positions compared', n, 'same', same)
