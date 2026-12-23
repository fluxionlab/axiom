#!/usr/bin/env python3
# Checks population-additions.md after the first part of batch A10: only the rows given changed against BASE, their class is a legal
# value, and every position in their 位置, 到达 and 依据 cells names a line of the commit the row gives that is neither empty nor a
# comment (a position given for another commit is read on that commit), and the basis names the declaration each of its positions
# lies in (of a trait implementation, the method). usage (repository root): check.py BASE HX-131,HX-140,...
import re, subprocess, sys
A = 'docs/write-surface-closure/population-additions.md'
base, ids = sys.argv[1], sys.argv[2].split(',')
LEGAL = re.compile(r'^(本项关闭（处置：(删除|改为私有|加闸|保留)）|由声明驱动的框架写|内核跨包管道|交互之内的写（属第 2、3 项）|范围外并已登记|测试支撑例外|非人口成员)$')
git = lambda *a: subprocess.run(['git', *a], capture_output=True, text=True, check=True).stdout
old, new = git('show', f'{base}:{A}').split('\n'), open(A, encoding='utf-8').read().split('\n')
key = lambda l: (re.match(r'^\| (HX-\d+) \|', l) or [None, None])[1]
bad = 0
def err(*a):
    global bad
    bad += 1; print('ERROR', *a)
changed = [key(b) or f'line {i + 1}' for i, (a, b) in enumerate(zip(old, new)) if a != b]
if len(old) != len(new) or sorted(changed) != sorted(ids): err('changed rows are not the rows given:', changed)
others = [l for l in git('diff', '--name-only', base).split() if not l.startswith('docs/write-surface-closure/evidence/cycle-55/lane-d-a10a/') and l != A]
if others: err('other files changed:', others)
files, n, positions = {}, 0, 0
DECL = re.compile(r'^(?:pub(?:\([a-z]+\))? |priv )?(?:async )?(?:fn(?:\[[^\]]*\])?|let|struct|enum|suberror) ([A-Za-z0-9_:]+)')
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
    if len(c) != 7: err(key(l), 'cells', len(c)); continue
    if not LEGAL.match(c[5]): err(key(l), 'class', c[5])
    if '裁定：第 55 圈，位置取自 b6663a9。' not in c[6]: err(key(l), 'no marker')
    for name, cell in (('position', c[3]), ('reach', c[4]), ('basis', c[6])):
        path = None; rev = 'b6663a9'
        for q in re.finditer(r'(?<![0-9a-z])(e225a67|21c9d46|8b7dec2|b6663a9)(?![0-9a-z])|`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`', cell):
            if q[1]: rev = q[1]; continue
            path = q[2] or path; k = q[3] or q[4]
            if not k: continue
            t = line(rev, path, int(k)); positions += 1
            if t in ('', 'PAST THE END') or t.startswith('//'): err(key(l), name, f'{path}:{k}', t)
            if name == 'position' and rev == 'b6663a9' and q[2] and '.mbti' in path:
                s = c[2].strip('`').split('::')[-1]
                if not re.search(r'\b' + s + r'\b', t): err(key(l), 'the interface line does not name the symbol:', t)
            if name == 'basis' and t:
                d = enclosing(rev, path, int(k))
                if d and '`' + d + '`' not in c[6] and d != c[2].strip('`') and d != c[2].strip('`').split('::')[-1]: err(key(l), 'the basis does not name', d, f'{path}:{k}')
            print(f'{key(l)}\t{rev}\t{path}:{k}\t{t[:110]}')
print(f'rows {n} positions {positions} errors {bad}')
sys.exit(bad > 0)
