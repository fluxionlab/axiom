#!/usr/bin/env python3
"""Contract 3, classes B and C and the number of tests, checked on one revision. No database, nothing compiled. See contract3.sh.

usage (repository root): python3 -I contract3.py <scratch-dir> [<rev>] [--write]
--write writes residual.diff (what is left after the replacements) instead of comparing with it."""
import collections, re, subprocess, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = Path.cwd()
EV = ROOT / 'docs/write-surface-closure/evidence'
args = [a for a in sys.argv[1:] if a != '--write']
WRITE = '--write' in sys.argv
S, REV = Path(args[0]), (args[1] if len(args) > 1 else 'HEAD')
BASE = 'e225a67'
R = {}
exec(compile((HERE / 'rules.py').read_text(), 'rules.py', 'exec'), R)
RULES = R['RULES']
failures = []


def sh(*a, **k): return subprocess.run(a, capture_output=True, text=True, **k)
def fail(msg): failures.append(msg); print('FAIL ' + msg)
def section(t): print(f'\n== {t}')


def export(rev, to):
    sh('rm', '-rf', str(to)); to.mkdir(parents=True)
    subprocess.run(f'git archive {rev} -- . ":(exclude)docs" | tar -x -C "{to}"', shell=True, check=True)


REV = sh('git', 'rev-parse', '--short=8', REV).stdout.strip()
print(f'revision {REV}, baseline {BASE}')
is_test = lambda f: bool(re.search(r'(_test|_wbtest)\.mbt$|\.mbt\.md$', f)) and not f.startswith('docs/')
ls = lambda rev: {f for m, f in re.findall(r'^(\d+) \S+ \S+\t(.+)$', sh('git', 'ls-tree', '-r', rev).stdout, re.M) if is_test(f) and m != '120000'}   # src/README.mbt.md is a link
OLDF, NOWF = ls(BASE), ls(REV)
B, T, F, C = S / 'base', S / 'tree', S / 'round', S / 'control'
for rev, d in ((BASE, B), (REV, T), (REV, F), (REV, C)): export(rev, d)
base = {f: (B / f).read_text() for f in OLDF}
now = {f: (T / f).read_text() for f in NOWF}
CHANGED = sorted(f for f in OLDF & NOWF if base[f] != now[f])
NEWF = sorted(NOWF - OLDF)

DOC = (ROOT / 'docs/write-surface-closure/test-changes.md').read_text() if REV == sh('git', 'rev-parse', '--short=8', 'HEAD').stdout.strip() \
    else sh('git', 'show', f'{REV}:docs/write-surface-closure/test-changes.md').stdout
SECT = {}                                             # title -> text, for ##, ### and ####
TOP = set(re.findall(r'^## (.+)$', DOC, re.M))
for lv in ('##', '###', '####'):
    for t, body in re.findall(r'(?ms)^%s ([^#\n][^\n]*)\n(.*?)(?=^#{2,%d} |\Z)' % (lv, len(lv)), DOC): SECT[t] = body

# the units of the second class and what was decided for each group of them
KINDS = ('留在测试支撑入口', '迁到交互派发', '随写面删除', '留在加闸的入口', '改名')
disp = collections.defaultdict(collections.Counter)
c2 = {m[1]: (m[2], int(m[3]), int(m[4])) for m in re.finditer(r'^\| (C2-\d+) \| `([^`]+)` \| .+? \| (\d+)–(\d+) \|', DOC, re.M)}
m6 = {m[1]: (m[3], int(m[4]), int(m[5]), m[2]) for m in re.finditer(r'^\| (M6-\d+)(?:（(C2-\d+)）)? \| `([^`]+)` \| .+? \| (\d+)–(\d+) \|', DOC, re.M)}
for title, body in SECT.items():
    if title in TOP: continue                         # a `##` section holds the `###` ones, which are read by themselves
    unit = re.match(r'(C2-\d+|W2-\w)\b', title)
    groups = collections.Counter()
    for l in body.split('\n'):
        if not l.startswith('| '): continue
        c = [x.strip() for x in re.split(r'(?<!\\)\|', l)[1:-1]]
        k = [x for x in KINDS if any(y.startswith(x) for y in c)]
        m = re.match(r'(C2-\d+|M6-\d+)\b', c[0])
        if k and (m or unit): disp[(m or unit)[1]][k[0]] += 1; groups[k[0]] += 1
    if (m := re.search(r'\*\*处置合计。\*\* (\d+) 组', body)) and int(m[1]) != sum(groups.values()): fail(f'{title[:30]}: says {m[1]} groups, has {sum(groups.values())} rows')
same = {v[3]: k for k, v in m6.items() if v[3]}
REWRITTEN = {u for u in {**c2, **m6} for c in [disp[u] + disp.get(same.get(u), collections.Counter())] if c['迁到交互派发'] or c['随写面删除'] or c['改名']}

# ---------------------------------------------------------------------------------------------- class B
section('class B: files')
for f in sorted(OLDF - NOWF): fail(f'an existing test file is gone: {f}')
print(f'test files and executable documents: {len(OLDF)} at the baseline, {len(NOWF)} now; the same text {len(OLDF & NOWF) - len(CHANGED)}, changed {len(CHANGED)}, new {len(NEWF)}')

section('class B: the replacements added here')
undone = {}
for f in CHANGED:
    s = now[f]
    for k, (undo, _) in RULES.items():
        t = undo(f, s)
        if t != s: undone.setdefault(k, {})[f] = 1
        s = t
    (T / f).write_text(s)
    for k, (_, redo) in reversed(RULES.items()): s = redo(f, s)
    (F / f).write_text(s)
for k in RULES:
    pre = sum(len(re.findall(R['NEW'][k], x)) for x in base.values())
    places = sum(len(re.findall(R['NEW'][k], now[f])) for f in CHANGED)
    print(f'  {k}: {len(undone.get(k, {}))} file(s), {places} place(s) of the notation; at the baseline {pre}')
    if pre or not undone.get(k): fail(f'rule {k}: the notation is at the baseline ({pre}) or nowhere now')

payloads = (EV / 'cycle-50/lane-a/restore/restore_payloads.py').read_text().partition('\nif sys.argv[1] == "--control":')[0]
P = {}
exec(compile(payloads, 'restore_payloads.py', 'exec'), P)
PF = [f for f in sh('git', 'diff', '--name-only', '--diff-filter=M', 'b3fda4d', '8e161af').stdout.split() if is_test(f) and f in CHANGED]
REVERSE = str(EV / 'cycle-38/lane-a/reverse.py')


def older_rules(tree):
    for f in PF: (tree / f).write_text(P['restore']((tree / f).read_text())[0])
    r = sh('python3', '-I', REVERSE, *CHANGED, cwd=tree)
    if r.returncode: fail('reverse.py: ' + r.stderr[-400:])


# negative controls: one change of meaning in today's text for each rule
for k, (f, a, b) in R['CONTROL'].items():
    s = (C / f).read_text()
    t, n = re.subn(a, b, s, count=1)
    if n != 1: fail(f'negative control {k}: nothing to change in {f}')
    (C / f).write_text(t)
for f in CHANGED:
    s = (C / f).read_text()
    for undo, _ in RULES.values(): s = undo(f, s)
    (C / f).write_text(s)
for tree in (T, C): older_rules(tree)
ps = [subprocess.Popen(['moon', 'fmt'], cwd=t, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) for t in (T, F, C)]
for t, p in zip((T, F, C), ps):
    out = p.communicate()[0]
    if p.returncode: fail(f'moon fmt in {t.name}: {out[-600:]}')
lost = [f for f in CHANGED if (F / f).read_text() != now[f]]
print(f'redo(undo(text)) is the text itself: {len(CHANGED) - len(lost)} of {len(CHANGED)} files')
for f in lost: fail(f'not restored by the inverse: {f}')
for k, (f, *_) in R['CONTROL'].items():
    seen = (C / f).read_text() != (T / f).read_text()
    print(f'  negative control {k}: {f}: ' + ('shows' if seen else 'does NOT show'))
    if not seen: fail(f'negative control {k} does not show')

section('class B: what is left')
rest = {f: (T / f).read_text() for f in CHANGED}
DIFF = [f for f in CHANGED if rest[f] != base[f]]
ROWS = collections.defaultdict(list)                  # file -> (first, last, unit, section): a unit of the second class, or a declaration listed with one
for title, body in SECT.items():
    for m in re.finditer(r'^\|(?: ([\w-]+)[^|]* \|)? `((?:src/|README)[^`]+)` \|(.*)$', body, re.M):
        if (m[1] or '').startswith('C1'): continue
        r = re.search(r'\| (\d+)–(\d+) \|', '|' + m[3])
        if r and (m[1] in REWRITTEN or m[1].startswith('M6') if m[1] else title.startswith('M-06 ')): ROWS[m[2]].append((int(r[1]), int(r[2]), m[1] or 'declaration', title))
PLACES = [l.split('\t') for l in (HERE / 'places.tsv').read_text().split('\n') if l and l[0] != '#']


def blocks(text):
    """(first, last, header) of every declaration; what stands before it since the last one belongs to it."""
    L, out, a = text.split('\n'), [], 1
    heads = [i for i, l in enumerate(L, 1) if l == '///|'] or [1]
    for x, y in zip(heads, heads[1:] + [len(L) + 1]):
        h = next((l for l in L[x:y - 1] if l and not l.startswith(('//', '#'))), '')
        out.append((x, y - 1, h))
    if heads[0] > 1: out.insert(0, (1, heads[0] - 1, '(head)'))
    return out


seen_units = set()
hunks, used, text_out, by = 0, collections.Counter(), [], collections.Counter()
for f in DIFF:
    d = subprocess.run(['diff', '-U0', str(B / f), str(T / f)], capture_output=True, text=True).stdout.split('\n')[2:]
    text_out += [f'=== {f}'] + d
    decl = blocks(base[f])
    L = base[f].split('\n')
    for i, l in enumerate(d):
        m = re.match(r'@@ -(\d+)(?:,(\d+))? ', l)
        if not m: continue
        a, n = int(m[1]), int(m[2] or 1)
        hunks += 1
        if n > 1 and not (d[i + n + 1:i + n + 2] or [''])[0].startswith('+'):   # nothing put in its place: the same deletion may be read
            while L[a - 1] != '///|' and L[a - 1] == L[a + n - 1]: a += 1        # some lines lower, from the head of a declaration
        for x, y, h in decl:                          # a hunk over two declarations has two parts
            lo, hi = max(a, x), min(a + max(n, 1) - 1, y)
            if lo > hi: continue
            while n and lo < hi and L[hi - 1] in ('', '///|'): hi -= 1
            while n and lo < hi and L[lo - 1] in ('', '///|'): lo += 1
            if n > 1 and L[lo - 1] in ('', '///|'): continue   # only the separator of two declarations
            pl = [i for i, p in enumerate(PLACES) if p[0] == f and int(p[1]) <= lo and hi <= int(p[2])]
            un = [r for r in ROWS[f] if r[0] <= lo and hi <= r[1]]
            for i in pl: used[i] += 1
            seen_units.update(r[2] for r in un)
            if un: by['in a unit of the second class that was rewritten, or a declaration listed with one'] += 1
            elif pl: by['listed in places.tsv'] += 1
            else: fail(f'no place in test-changes.md: {f} baseline {lo}-{hi} in {h[:90]}')
for u in sorted(REWRITTEN - {u for u in REWRITTEN if u in seen_units or same.get(u) in seen_units}): fail(f'{u} was rewritten, says test-changes.md, and nothing in it differs')
print(f'the same as the baseline: {len(CHANGED) - len(DIFF)} of {len(CHANGED)}; left: {len(DIFF)} files, {hunks} hunks')
for k, n in by.items(): print(f'  parts {k}: {n}')
for i, p in enumerate(PLACES):
    if not used[i]: fail(f'places.tsv: nothing differs any more at {p[0]} {p[1]}-{p[2]}')
    t = [t for t in SECT if t.startswith(p[3])]
    if len(t) != 1: fail(f'places.tsv: section {p[3]!r} is {len(t)} times in test-changes.md'); continue
    if p[0] not in t[0] + SECT[t[0]]: fail(f'section {t[0][:40]!r} does not name {p[0]}')
    if p[4] and p[4] not in SECT[t[0]]: fail(f'section {t[0][:40]!r} does not say {p[4]!r} ({p[0]})')
text_out = re.sub(r'^@@ (-\S+) \S+ @@.*$', r'@@ \1 @@', '\n'.join(text_out), flags=re.M) + '\n'
if WRITE: (HERE / 'residual.diff').write_text(text_out)
frozen = (HERE / 'residual.diff').read_text()
if text_out != frozen:
    (S / 'residual.diff').write_text(text_out)
    fail(f'what is left is not what was read (residual.diff); now in {S}/residual.diff')
else: print(f'what is left is, line for line, what was read: residual.diff, {frozen.count(chr(10))} lines')

section('class B: the assertions that are gone')
flat = lambda s: re.sub(r'\s+', '', s).replace(',)', ')').replace(',]', ']')


def statements(t):
    """Every call of an assertion with its arguments, white space aside."""
    return collections.Counter(flat(t[m.start():R['close'](t, m.end()) + 1]) for m in re.finditer(r'\b(?:assert_\w+|fail|inspect)\(', t))


# file, number, assertion, what became of it, section of test-changes.md; `moved:<file>` is looked up there
GONE = {(l.split('\t')[0], l.split('\t')[2]): l.split('\t') for l in (HERE / 'assertions.tsv').read_text().split('\n') if l and l[0] != '#'}
kinds, found = collections.Counter(), set()
for f in DIFF:
    for a, n in (statements(base[f]) - statements(rest[f])).items():
        found.add((f, a))
        g = GONE.get((f, a))
        if not g or int(g[1]) != n: fail(f'an assertion is gone and assertions.tsv does not say so: {f}: {n} x {a[:150]}'); continue
        kinds[g[3].split(':')[0]] += n
        if g[3].startswith('moved:') and a not in statements(now.get(g[3][6:], '')): fail(f'not in {g[3][6:]}: {a[:150]}')
        if len([t for t in SECT if t.startswith(g[4])]) != 1: fail(f'assertions.tsv: no one section {g[4]!r}')
for k in sorted(set(GONE) - found): fail(f'assertions.tsv: not gone: {k[0]}: {k[1][:150]}')
total = sum(sum(statements(x).values()) for f, x in base.items())
print(f'assertions at the baseline {total}; without a word changed {total - sum(kinds.values())}; ' + ', '.join(f'{k} {n}' for k, n in sorted(kinds.items())))

section('class B: new files')
new = SECT['新增测试文件']
row, last = {}, ''
for m in re.finditer(r'^\| `([^`]+)` \| ([^|]*) \|', new, re.M):
    last = m[2] if not m[2].startswith('同上') else f'{m[2]} [{last}]'
    row[m[1]] = last
WHY = re.compile(r'台账|账本|契约|D-\d|F-\d|M-0\d|N-\d|R-\d|P-\d|S-\d')
for f in NEWF:
    if f not in row: fail(f'not in 「新增测试文件」: {f}')
    elif not WHY.search(row[f]): fail(f'「新增测试文件」 names no ledger entry or contract: {f}: {row[f]}')
for f in sorted(set(row) - set(NOWF)): fail(f'「新增测试文件」 lists a file that is not there: {f}')
for led in sorted({l for f in NEWF for l in re.findall(r'docs/escaped-defects/[\w.-]+\.md', row.get(f, ''))}):
    if sh('git', 'cat-file', '-e', f'{REV}:{led}').returncode: fail(f'「新增测试文件」 names a ledger that is not there: {led}')
print(f'new files {len(NEWF)}, registered with what they serve {sum(f in row and bool(WHY.search(row[f])) for f in NEWF)}')
print(f'changed files outside the four sections of test-changes.md: {sum("no place" in x or "not in 「新增" in x for x in failures)}')

# ---------------------------------------------------------------------------------------------- class C
section('class C: every unit has a disposition')
for t in ('F-10 夹具一', 'F-10 夹具二'):
    if '处置：迁到交互派发' in next(b for h, b in SECT.items() if h.startswith(t)): disp[t]['迁到交互派发'] += 1
W2 = ('W2-A', 'W2-B', 'W2-C')
people = {**{u: disp[u] + disp.get(same.get(u), collections.Counter()) for u in c2}, **{u: disp[u] for u in m6}, **{u: disp[u] for u in W2}, **{u: disp[u] for u in ('F-10 夹具一', 'F-10 夹具二')}}
print(f'units: {len(c2)} (C2), {len(m6)} (M6, {len(same)} of them also C2), {len(W2)} (W2), 2 fixtures')
if (len(c2), len(m6)) != (66, 32): fail('the population is not 66 and 32')
for u, c in people.items():
    if not c: fail(f'no disposition: {u}')
tot = collections.Counter()
for u in list(c2) + list(m6) + list(W2) + ['F-10 夹具一', 'F-10 夹具二']: tot.update(disp[u])
print('groups by disposition: ' + ', '.join(f'{k} {n}' for k, n in tot.items()))
for u, (f, a, b, *_) in {**c2, **m6}.items():
    if f not in now: fail(f'{u}: {f} is gone')

section('class C: what a disposition rests on elsewhere')
n = 0
for l in (HERE / 'cites.tsv').read_text().split('\n'):
    if not l or l[0] == '#': continue
    unit, f, block, *texts = l.split('\t')
    n += 1
    bl = [(a, b) for a, b, h in blocks(now.get(f, '')) if re.search(r'(?:fn |test ")' + re.escape(block), h)]
    if len(bl) != 1: fail(f'{unit}: {len(bl)} declarations {block!r} in {f}'); continue
    body = flat('\n'.join(now[f].split('\n')[bl[0][0] - 1:bl[0][1]]))
    miss = [t for t in texts if t and flat(t) not in body]
    for t in miss: fail(f'{unit}: {block} in {f} no longer says {t!r}')
print(f'references {n}; the declaration is there and says what it is cited for, except as listed above')

# ---------------------------------------------------------------------------------------------- numbers
section('test blocks')
HEAD = re.compile(r'^(?:async )?test(?: "((?:[^"\\]|\\.)*)")?', re.M)


def count(texts, tree):
    """Blocks per target: a package by its supported_targets, a file by `targets`, a block by #cfg(target=..)."""
    n = collections.Counter()
    for f, x in texts.items():
        p = tree / Path(f).parent / 'moon.pkg'
        pkg = p.read_text() if f.startswith('src/') else 'supported_targets = "native+js"'   # the README is a test of the package src
        t = {'native', 'js'} if not f.startswith('src/core/') else {'native', 'js', 'wasm-gc'}
        if (m := re.search(r'^supported_targets = "([^"]+)"', pkg, re.M)): t = set(m[1].split('+'))
        if (m := re.search(rf'"{re.escape(Path(f).name)}": \[([^\]]*)\]', pkg)): t &= set(re.findall(r'"([\w-]+)"', m[1]))
        for a, b, h in (blocks(x) if '///|' in x else [(1, 1, '')]):
            part = '\n'.join(x.split('\n')[a - 1:b])
            c = re.findall(r'^#cfg\(target="([\w-]+)"\)', part, re.M)
            for k in (set(c) if c else t) & t: n[k] += len(HEAD.findall(part))
    return tuple(n[k] for k in ('wasm-gc', 'native', 'js'))


allm = lambda tree, texts: {**texts, **{str(p.relative_to(tree)): p.read_text() for p in (tree / 'src').rglob('*.mbt') if not is_test(str(p.relative_to(tree))) and '_build' not in p.parts and HEAD.search(p.read_text())}}
was, isn = count(allm(B, base), B), count(allm(F, now), F)
print(f'wasm-gc / native / js: {" / ".join(map(str, was))} at the baseline, {" / ".join(map(str, isn))} now')
if was != (82, 839, 806): fail('the count at the baseline is not 82 / 839 / 806')
if any(b < a for a, b in zip(was, isn)): fail('fewer tests than at the baseline')
names = lambda x: collections.Counter(m[1] or '(no name)' for m in HEAD.finditer(x))
BL = {}
for l in (HERE / 'blocks.tsv').read_text().split('\n'):
    if l and l[0] != '#':
        f, old, new_, sec, *_ = l.split('\t'); BL[f, old] = (new_, sec)
missing = {(f, x) for f in OLDF & NOWF for x in (names(base[f]) - names(now[f])).elements()}
less = 0
for k in sorted(missing):
    if k not in BL: fail(f'a test block is gone or renamed and blocks.tsv does not say so: {k[0]}: {k[1]}'); continue
    new_, sec = BL[k]
    t = [x for x in SECT if x.startswith(sec)]
    if len(t) != 1: fail(f'blocks.tsv: section {sec!r} is {len(t)} times in test-changes.md'); continue
    if new_ == '-':
        less += 1
        if '随写面删除' not in SECT[t[0]] or '删除' not in SECT[t[0]].split('测试数')[-1][:60]: fail(f'{t[0][:30]}: no 「随写面删除」 for {k[1]}')
    elif new_ not in names(now[k[0]]): fail(f'{k[0]}: the new name is not there: {new_}')
for k in sorted(set(BL) - missing): fail(f'blocks.tsv: still there under the old name: {k}')
fewer = {f: sum(names(base[f]).values()) - sum(names(now[f]).values()) for f in OLDF & NOWF}
fewer = {f: n for f, n in fewer.items() if n > 0}
print(f'existing blocks no longer there under their name: {len(missing)}; renamed {len(missing) - less}, removed {less}')
print('existing files with fewer blocks: ' + (', '.join(f'{f} {n}' for f, n in fewer.items()) or 'none'))

print(f'\n{len(failures)} failure(s)' if failures else '\nall as expected')
sys.exit(1 if failures else 0)
