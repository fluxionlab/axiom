#!/usr/bin/env python3
# Compares the rows of this step in population.md with BASE. A position whose text around it is unchanged must name, on 62b9c9bf, the line it named on
# the commit of the last adjudication: the same text, in the same declaration. Every other difference of a basis is printed as old and new
# text, and the positions in the new text are printed with the line they name. No other line of population.md may differ.
# usage (repository root): check.py BASE [ROW,...]   (default: the rows of this step)
import difflib, re, subprocess, sys
A, NEW = 'docs/write-surface-closure/population.md', '62b9c9b'
STEP = [f'TR-{n:03}' for n in (*range(7, 13), 15, *range(17, 20), 22, 25, 31, 32, 35, 37, 54, 71)]
base, ids = sys.argv[1], sys.argv[2].split(',') if len(sys.argv) > 2 else STEP
files, bad = {}, 0
def err(*a):
    global bad
    bad += 1; print('ERROR', *a)
def lines(rev, path):
    if (rev, path) not in files: files[rev, path] = subprocess.run(['git', 'show', f'{rev}:{path}'], capture_output=True, text=True, check=True).stdout.split('\n')
    return files[rev, path]
DECL = re.compile(r'^(?:pub(?:\([a-z]+\))? |priv )?(?:async )?(?:fn(?:\[[^\]]*\])?|let|struct|enum|suberror|trait|type) ([A-Za-z0-9_:]+)|^(?:pub )?(impl .* with .*?fn(?:\[[^\]]*\])? \w+)')
def at(rev, path, k):
    L = lines(rev, path); t = L[k - 1].strip() if k <= len(L) else ''
    d = next((m[1] or m[2] for m in map(DECL.match, reversed(L[:k])) if m), None) if path.endswith('.mbt') else None
    return d, t
def tokens(basis):   # (text with its positions blanked, ...) as a list: plain pieces and (path, line)
    out, last, path = [], 0, None
    for q in re.finditer(r'`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`', basis):
        path = q[1] or path; k = q[2] or q[3]
        out += [*re.findall(r'[A-Za-z0-9_:.]+|.', basis[last:q.start()], re.S), (path, int(k), bool(q[1])) if k else q[0]]; last = q.end()
    return out + re.findall(r'[A-Za-z0-9_:.]+|.', basis[last:], re.S)
def show(ts): return ''.join(t if isinstance(t, str) else f'`{t[0]}:{t[1]}`' if t[2] else f'`:{t[1]}`' for t in ts)
key = lambda l: (re.match(r'^\| (TR-\d+) \| \(', l) or [None, None])[1]
old, new = lines(base, A), open(A, encoding='utf-8').read().split('\n')
if len(old) != len(new): err('number of lines')
changed, moved, same, inside = [], 0, 0, 0
for a, b in zip(old, new):
    if a == b: continue
    r = key(b); changed.append(r)
    ca, cb = a.split(' | '), b.split(' | ')
    if r not in ids or key(a) != r or ca[:6] != cb[:6]: err('changed outside the basis of a row of this step:', b[:60]); continue
    x, y = ' | '.join(ca[6:]), ' | '.join(cb[6:])
    # TR-071: the paragraph of its second adjudication is dropped, so the first one's commit is that of the text compared
    rev = re.findall(r'裁定：第 \d+ 圈，位置取自 ([0-9a-f]{7})', x)[0]
    x, cut, gone = x.partition('裁定：第 55 圈，位置取自 4219524。') if r == 'TR-071' else (x, '', '')
    if cut: print(f'{r}\t- {cut}{gone[:-2]}'); x += gone[-2:]
    if re.findall(r'裁定：第 \d+ 圈，位置取自 ([0-9a-f]{7})', y) != [NEW]: err(r, 'marker')
    x, y = (tokens(re.sub(r'^裁定：第 \d+ 圈，位置取自 [0-9a-f]{7}。', '', s)) for s in (x, y))
    blank = lambda ts: [t if isinstance(t, str) else ('position', t[0], at(rev if ts is x else NEW, t[0], t[1])) for t in ts]
    for tag, i, i2, j, j2 in difflib.SequenceMatcher(None, blank(x), blank(y), autojunk=False).get_opcodes():
        if tag == 'equal':
            for p, q in zip(x[i:i2], y[j:j2]):
                if not isinstance(p, str):
                    same += p[1] == q[1]; moved += p[1] != q[1]
            continue
        print(f'{r}\t- {show(x[i:i2])}\n{r}\t+ {show(y[j:j2])}')
        for t in y[j:j2]:
            if isinstance(t, str): continue
            d, s = at(NEW, t[0], t[1]); inside += 1
            print(f'{r}\t  {t[0]}:{t[1]}\t{d}\t{s[:100]}')
            if s == '' or s.startswith('//'): err(r, 'names no code', t)
if sorted(changed) != sorted(ids): err('rows changed:', changed)
print(f'rows {len(changed)}; positions moved {moved}, unmoved {same}, in changed text {inside}; errors {bad}')
sys.exit(bad > 0)
