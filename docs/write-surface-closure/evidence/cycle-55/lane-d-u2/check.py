#!/usr/bin/env python3
# Checks population.md and population-additions.md after step U2: of the rows of the tables only those given changed against BASE
# (the counts and the group list that follow from them are printed), their class is a legal value, and every position in the 依据 cell
# (of an added row also in the 位置 cell) names a line of 3292a25 that is neither empty nor a comment, and the basis names the
# declaration each of its positions lies in (of a trait implementation, the method). usage (repository root): check.py BASE SC-010,...
import re, subprocess, sys
W = ('docs/write-surface-closure/population.md', 'docs/write-surface-closure/population-additions.md')
D = 'docs/write-surface-closure/evidence/cycle-6/derive/'
base, ids = sys.argv[1], sys.argv[2].split(',')
LEGAL = re.compile(r'^(本项关闭（处置：(删除|改为私有|加闸|保留(；前提：[^）]+)?)）|由声明驱动的框架写|内核跨包管道|交互之内的写（属第 2、3 项）|范围外并已登记|测试支撑例外|非人口成员)$')
git = lambda *a: subprocess.run(['git', *a], capture_output=True, text=True, check=True).stdout
old = [l for A in W for l in git('show', f'{base}:{A}').split('\n')]
new = [l for A in W for l in open(A, encoding='utf-8').read().split('\n')]
key = lambda l: (re.match(r'^\| ((?:TR|HX|SC|OV|AD|SW|SN)-\d+) \|', l) or [None, None])[1]
added = {key(l) for l in open(W[1], encoding='utf-8') if key(l)}
bad = 0
def err(*a):
    global bad
    bad += 1; print('ERROR', *a)
rows = lambda L: {key(l): l for l in L if key(l)}
a, b = rows(old), rows(new)
changed = [k for k in sorted(a.keys() | b.keys()) if a.get(k) != b.get(k)]
if changed != sorted(ids): err('changed rows are not the rows given:', changed)
rest = [l for l in [*(set(old) - set(new)), *(set(new) - set(old))] if not key(l) and not re.match(r'^\| `(' + '|'.join(ids) + r')` \|', l)]
for l in sorted(rest): print('other line changed:', l[:160])
others = [l for l in git('diff', '--name-only', base).split() if not l.startswith('docs/write-surface-closure/evidence/cycle-55/lane-d-u2/') and l not in (*W, *(D + f for f in ('population-head.tmpl', 'classified.d/c55-u2.py', 'classified.d/c55-u3.py')))]
if others: err('other files changed:', others)
files, n, positions = {}, 0, 0
DECL = re.compile(r'^(?:pub(?:\([a-z]+\))? |priv )?(?:async )?(?:fn(?:\[[^\]]*\])?|let|struct|enum|suberror|trait) ([A-Za-z0-9_:]+)')
IMPL = re.compile(r'^(?:pub )?impl .* with (?:async )?fn ([a-z_]+)\(')
def enclosing(rev, path, k):
    for t in reversed(files[rev, path][:k]):
        m = DECL.match(t) or IMPL.match(t)
        if m: return m[1]
def line(rev, path, k):
    if (rev, path) not in files: files[rev, path] = git('show', f'{rev}:{path}').split('\n')
    L = files[rev, path]
    return L[k - 1].strip() if k <= len(L) else 'PAST THE END'
for l in new:
    if key(l) not in ids: continue
    c = l[2:-2].split(' | '); n += 1
    own = c[2].strip('`').split('（')[0]; own = (own, own.split('::')[-1].strip())
    if len(c) != 7: err(key(l), 'cells', len(c)); continue
    if not LEGAL.match(c[5]): err(key(l), 'class', c[5])
    if '裁定：第 55 圈，位置取自 3292a25。' not in c[6]: err(key(l), 'no marker')
    for name, cell in (('basis', c[6]), *([('position', c[3])] if key(l) in added else [])):
        path = None; rev = '3292a25'
        for q in re.finditer(r'(?<![0-9a-z])(e225a67|1b09462|d1d86c7|3292a25)(?![0-9a-z])|`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`', cell):
            if q[1]: rev = q[1]; continue
            path = q[2] or path; k = q[3] or q[4]
            if not k: continue
            t = line(rev, path, int(k)); positions += 1
            if t in ('', 'PAST THE END') or t.startswith('//'): err(key(l), name, f'{path}:{k}', t)
            if name == 'basis' and t:
                d = enclosing(rev, path, int(k))
                if not d: err(key(l), 'no declaration above', f'{path}:{k}')
                if d and '`' + d + '`' not in c[6] and d not in own: err(key(l), 'the basis does not name', d, f'{path}:{k}')
            print(f'{key(l)}\t{rev}\t{path}:{k}\t{enclosing(rev, path, int(k))}\t{t[:90]}')
print(f'rows {n} positions {positions} errors {bad}')
sys.exit(bad > 0)
