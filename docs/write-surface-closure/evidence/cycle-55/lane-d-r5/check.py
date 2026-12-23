#!/usr/bin/env python3
# The rows of this step in population.md and population-additions.md, compared with BASE. A position whose text around it is unchanged must name, on
# 3292a25a, the line it named on the commit of the last adjudication: the same text in the same declaration, or one of SAME. Every other difference is
# printed as old and new text, and the positions in the new text with the line they name. No other row may differ; the lines that differ outside the
# rows (the generated counts and Appendix H) are printed. usage (repository root): check.py BASE
import difflib, re, subprocess, sys
E, NEW = 'docs/write-surface-closure/', '3292a25'
r = lambda p, *ns: [f'{p}-{n:03}' for n in ns]
STEP = {'population.md': r('TR', *range(7, 11), 13, 16, 17, 26, 27, 36, 37, 54, 93, 96, 101, 127, *range(151, 154), 165, 166, 168)
        + r('HX', *range(88, 91), 92, 94, 96, 97, 115, 122) + r('SC', *range(1, 5), *range(6, 26), 27, 28, 36, *range(39, 43))
        + r('OV', 1, 2, *range(4, 10), *range(11, 17), 18) + r('AD', 10, 11),
        'population-additions.md': r('HX', 141, 165, 167, 174, 203, 230, 231)}
# a line that lane B rewrote and that is still what the sentence names it for: file -> old text (start): new text (start)
SAME = {'src/async_computations/scheduled_trigger.mbt': ('controller.register_hook(bound', 'controller.register_engine_hook(@kernel.Cap::mint(), bound)'),
        'src/async_computations/external_process.mbt': ('controller.register_hook(bound', 'controller.register_engine_hook(@kernel.Cap::mint(), bound)'),
        'src/async_computations/outbox.mbt': ('controller.register_hook(bound', 'controller.register_engine_hook(@kernel.Cap::mint(), bound)'),
        'src/async_computations/handle.mbt': ('let rows = if ctx', 'let rows = if ctx'),
        'src/runtime/controller.mbt': ('ComputationContext::new(', '..ComputationContext::new('),
        'src/runtime/controller.mbt ': ('hooks=self.hooks,', 'hooks: self.hooks,')}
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
    return next((m[1] or m[2] for m in map(DECL.match, reversed(L[:k])) if m), None) if path.endswith('.mbt') else None, t
def tokens(s):
    out, last, path = [], 0, None
    for q in re.finditer(r'`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`', s):
        path = q[1] or path; k = q[2] or q[3]
        out += [*re.findall(r'[A-Za-z0-9_:.]+|.', s[last:q.start()], re.S), (path, int(k), bool(q[1])) if k else q[0]]; last = q.end()
    return out + re.findall(r'[A-Za-z0-9_:.]+|.', s[last:], re.S)
def show(ts): return ''.join(t if isinstance(t, str) else f'`{t[0]}:{t[1]}`' if t[2] else f'`:{t[1]}`' for t in ts)
def split(L):
    rows, rest = {}, []
    for l in L:
        m = re.match(r'\| ([A-Z]{2}-\d+) \| ', l)
        if m and len(l.split(' | ')) > 6: assert m[1] not in rows, m[1]; rows[m[1]] = l
        else: rest.append(l)
    return rows, rest
for f, ids in STEP.items():
    (a, ra), (b, rb) = split(lines(sys.argv[1], E + f)), split(open(E + f, encoding='utf-8').read().split('\n'))
    changed = [i for i in b if a.get(i) != b[i]]
    if list(a) != list(b) or sorted(changed) != sorted(ids): err(f, 'rows changed:', sorted(set(changed) ^ set(ids)))
    n = dict(same=0, moved=0, rewritten=0, text=0)
    for i in changed:
        x, y = a[i], b[i]; ca, cb = x.split(' | '), y.split(' | ')
        if ca[5] != cb[5]: print(f'{i}\tclass\t{ca[5]} -> {cb[5]}')
        k, j = x.rindex('裁定：第'), y.rindex('裁定：第')
        if f == 'population.md':     # the first six columns and the part before the marker stay
            if ca[:5] != cb[:5] or ' | '.join(ca[6:])[:-len(x[k:])] != ' | '.join(cb[6:])[:-len(y[j:])]: err(i, 'more than the class and the basis')
        else: k = j = 0
        x, y = x[k:], y[j:]
        rev = set(re.findall(r'位置取自 ([0-9a-f]{7})', x)); got = set(re.findall(r'位置取自 ([0-9a-f]{7})', y))
        if len(rev) != 1 or got != {NEW}: err(i, 'marker', rev, got)
        rev = rev.pop()
        x, y = (tokens(re.sub(r'位置取自 [0-9a-f]{7}', '', s)) for s in (x, y))
        def blank(ts, c):
            o = []
            for t in ts:
                if isinstance(t, str): o.append(t); continue
                d, s = at(c, t[0], t[1])
                for p, (u, v) in SAME.items():
                    if p.strip() == t[0] and s.startswith(u if c == rev else v) and (c == rev and rev != NEW): s = v; break
                    if p.strip() == t[0] and c == NEW and s.startswith(v): s = v; break
                o.append(('position', t[0], d, s))
            return o
        for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, blank(x, rev), blank(y, NEW), autojunk=False).get_opcodes():
            if tag == 'equal':
                for p, q in zip(x[i1:i2], y[j1:j2]):
                    if isinstance(p, str): continue
                    n['moved' if p[1] != q[1] else 'same'] += 1
                    s, t = at(rev, *p[:2])[1], at(NEW, *q[:2])[1]
                    if s != t: n['rewritten'] += 1; print(f'{i}\t  the line was rewritten: {p[0]}:{p[1]} {s} -> :{q[1]} {t}')
                continue
            print(f'{i}\t- {show(x[i1:i2])}\n{i}\t+ {show(y[j1:j2])}')
            for t in y[j1:j2]:
                if isinstance(t, str): continue
                d, s = at(NEW, *t[:2]); n['text'] += 1
                print(f'{i}\t  {t[0]}:{t[1]}\t{d}\t{s[:100]}')
                if s == '' or s.startswith('//'): err(i, 'names no code', t)
    for l in difflib.unified_diff(ra, rb, lineterm='', n=0):
        if l[:2] not in ('--', '++', '@@'): print(f'{f}\toutside the rows\t{l[:200]}')
    print(f"{f}: rows {len(changed)}; positions unmoved {n['same']}, moved {n['moved']}, of which on a rewritten line {n['rewritten']}; in changed text {n['text']}")
print('errors', bad)
sys.exit(bad > 0)
