#!/usr/bin/env python3
# Positive and negative controls for carry.py (M-03 step (3b)). One-off evidence tool, not a gate.
#
# Each control copies the raw tree of the target revision, applies one edit, runs carry.py against the copy
# (--target-dir) and compares the verdicts with the main run. The expected change is computed here
# independently of carry.py: from the population text alone (the 位置 cell and the backticked `path:line`,
# `:line` and `x`–`y` ranges of the 依据 cell and of the cited `(viii)-N` paragraphs, and cited row ids with
# their ranges), a row is expected to flip
# from 沿用 to 重裁 iff it was 沿用 in the main run and it names a line inside the base range of an edited
# declaration, directly or through a cited row's 位置. The base range of a declaration runs from its `///|`
# marker to the line before the next marker (for an interface item: its own lines).
#
# Usage (repository root): python3 -I controls.py <carry.py> <pop rev> <base rev> <target rev> <main rows.tsv> <work> <out>
import os, re, subprocess, sys

carry, poprev, base, target, main_rows, work, out = sys.argv[1:8]
POP = 'docs/write-surface-closure/population.md'
os.makedirs(out, exist_ok=True)
os.makedirs(work, exist_ok=True)


def git_show(rev, path):
    return subprocess.run(['git', 'show', f'{rev}:{path}'], capture_output=True, text=True, check=True).stdout


def verdicts(path):
    v = {}
    for l in open(path, encoding='utf-8').read().split('\n')[1:]:
        if l:
            c = l.split('\t')
            v[c[0]] = c[1]
    return v


MAIN = verdicts(main_rows)
CARRIED = {k for k, x in MAIN.items() if x == '沿用'}

# ---- population, read independently of carry.py
POPTEXT = git_show(poprev, POP)
rows = {}
for l in POPTEXT.split('\n'):
    if re.match(r'^\| [A-Z]{2}-[0-9]+ \|', l):
        c = [x.strip() for x in l.split('|')]
        rows[c[1]] = (c[4].strip('`'), '|'.join(c[7:-1]).strip())
_sec = POPTEXT[POPTEXT.index('### (viii)'):]
_sec = _sec[:_sec.index('\n### ', 1)]
PARAS = dict(re.findall(r'\*\*(\(viii\)-\d+)(.*?)(?=\n\*\*\(viii\)-\d+|\Z)', _sec, flags=re.S))


def cell_lines(text, own):
    """(file, lo, hi) named by one cell. carry.py's stated rule for a bare `:line`: every candidate among the
    closest preceding explicit path, the row's own file and every explicit path of the cell (a superset)."""
    explicit = sorted(set(re.findall(r'`(src/[^`\s]+?):\d+`', text)))
    toks = re.findall(r'`([^`]*)`|(–)', text)
    cur, seq = None, []
    for t, dash in toks:
        if dash:
            seq.append('DASH')
            continue
        m = re.match(r'^(src/\S+):(\d+)$', t)
        if m:
            cur = m.group(1)
            seq.append(([cur], int(m.group(2))))
        elif re.match(r'^:(\d+)$', t):
            seq.append((sorted({x for x in [cur, own] + explicit if x}), int(t[1:])))
        else:
            seq.append(None)
    out_, i = [], 0
    while i < len(seq):
        x = seq[i]
        if isinstance(x, tuple):
            hi = x[1]
            if i + 2 < len(seq) and seq[i + 1] == 'DASH' and isinstance(seq[i + 2], tuple):
                hi = seq[i + 2][1]
                i += 2
            out_ += [(f, x[1], hi) for f in x[0]]
        i += 1
    return out_


def named_lines(rid):
    """(file, lo, hi) named by the row: its 位置, its 依据 cell, and every cited (viii)-N paragraph."""
    pos, basis = rows[rid]
    f, n = pos.rsplit(':', 1)
    out_ = [(f, int(n), int(n))] + cell_lines(basis, f)
    for sname in set(re.findall(r'\(viii\)-\d+', basis)):
        out_ += cell_lines(PARAS.get(sname, ''), None)
    return out_


def cited_ids(rid):
    ids = set()
    for m in re.finditer(r'(?<![A-Za-z])(TR|HX|SC|OV|AD|SW|SN)-(\d{3})(?:–(?:(TR|HX|SC|OV|AD|SW|SN)-)?(\d{3}))?', rows[rid][1]):
        p, a, p2, b = m.groups()
        if b and (p2 in (None, p)):
            ids |= {f'{p}-{k:03d}' for k in range(int(a), int(b) + 1)}
        else:
            ids.add(f'{p}-{a}')
            if b:
                ids.add(f'{p2}-{b}')
    return ids & set(rows)


def expected_flips(ranges):
    """ranges: [(file, lo, hi)] on the base tree."""
    def hits(rid, own_only=False):
        ls = named_lines(rid)[:1] if own_only else named_lines(rid)
        return any(f == g and a <= hi and b >= lo for (f, a, b) in ls for (g, lo, hi) in ranges)
    exp = set()
    for rid in rows:
        if hits(rid) or any(hits(c, own_only=True) for c in cited_ids(rid)):
            exp.add(rid)
    return exp & CARRIED


def with_interface(path, header_re, symbol):
    """Base range of a source declaration plus the base interface line of the same public symbol, if any."""
    r = [base_range(path, header_re)]
    mbti = os.path.join(os.path.dirname(path), 'pkg.generated.mbti')
    L = git_show(base, mbti).split('\n')
    h = [i for i, l in enumerate(L) if re.match(r'^pub (async )?fn(\[[^\]]*\])? ' + re.escape(symbol) + r'\(', l)]
    assert len(h) <= 1
    return r + [(mbti, h[0] + 1, h[0] + 1)] if h else r


def base_range(path, header_re):
    L = git_show(base, path).split('\n')
    h = [i for i, l in enumerate(L) if re.match(header_re, l)]
    assert len(h) == 1, (path, header_re, h)
    if path.endswith('.mbti'):
        return (path, h[0] + 1, h[0] + 1)
    a = max(i for i in range(h[0] + 1) if L[i].startswith('///|'))
    b = min([i for i in range(h[0], len(L)) if L[i].startswith('///|')] + [len(L)])
    return (path, a + 1, b)


def raw_changed_expectation():
    """沿用 rows of the main run that name (on the base) a declaration with any line changed between base and
    target, per `git diff -U0` (old side; a pure insertion marks the old lines on both sides of it). Source
    declarations are `///|` blocks; an interface line names itself and, for a function, its source block."""
    diff = subprocess.run(['git', 'diff', '-U0', base, target, '--', 'src', ':!src/internal'],
                          capture_output=True, text=True, check=True).stdout
    changed, cur = {}, None
    for l in diff.split('\n'):
        if l.startswith('--- '):
            cur = l[6:] if l.startswith('--- a/') else None
        m = re.match(r'^@@ -(\d+)(?:,(\d+))? ', l)
        if m and cur:
            a, b = int(m.group(1)), int(m.group(2) or 1)
            changed.setdefault(cur, set()).update(range(a, a + b) if b else (a, a + 1))
    cache = {}

    def lines(path):
        if path not in cache:
            try:
                cache[path] = git_show(base, path).split('\n')
            except subprocess.CalledProcessError:
                cache[path] = []
        return cache[path]

    def block(path, n):
        L = lines(path)
        if path.endswith('.mbti'):
            return (n, n)
        a = max([i for i in range(min(n, len(L))) if L[i].startswith('///|')] + [0])
        b = min([i for i in range(n, len(L)) if L[i].startswith('///|')] + [len(L)])
        return (a + 1, b)

    def blocks_named(path, lo, hi):
        out_ = {(path,) + block(path, k) for k in range(lo, hi + 1)} if path.endswith('.mbti') else {(path,) + block(path, lo), (path,) + block(path, hi)}
        if path.endswith('.mbti'):
            for k in range(lo, hi + 1):
                m = re.match(r'^pub (async )?fn(\[[^\]]*\])? ([A-Za-z0-9_:]+)\(', lines(path)[k - 1] if k - 1 < len(lines(path)) else '')
                if m:
                    pkg = os.path.dirname(path)
                    hits = subprocess.run(['git', 'grep', '-n', '-E', r'^pub (async )?fn(\[[^]]*\])? ' + re.escape(m.group(3)) + r'\(', base, '--', pkg + '/*.mbt', ':!*_test.mbt', ':!*_wbtest.mbt'],
                                          capture_output=True, text=True).stdout.split('\n')
                    for h in hits:
                        if h:
                            _, f, ln = h.split(':', 3)[:3]
                            if os.path.dirname(f) == pkg:
                                out_.add((f,) + block(f, int(ln)))
        return out_

    exp = set()
    for rid in CARRIED:
        named = set()
        for (f, lo, hi) in named_lines(rid):
            named |= blocks_named(f, lo, hi)
        for c in cited_ids(rid):
            f, lo, hi = named_lines(c)[0]
            named |= blocks_named(f, lo, hi)
        if any(any(a <= k <= b for k in changed.get(f, ())) for (f, a, b) in named):
            exp.add(rid)
    return exp


# ---- control trees
sha = subprocess.run(['git', 'rev-parse', '--short', target], capture_output=True, text=True, check=True).stdout.strip()
raw = os.path.join(work, f'ctlraw-{sha}')
if not os.path.isdir(raw):
    os.makedirs(raw)
    subprocess.run(f'git archive {sha} | tar -x -C "{raw}"', shell=True, check=True)


def fresh(name):
    d = os.path.join(work, 'ctl-' + name)
    subprocess.run(['rm', '-rf', d], check=True)
    subprocess.run(['cp', '-R', raw, d], check=True)
    return d


def edit_body(tree, path, header_re, stmt='  let _control_marker = 0'):
    p = os.path.join(tree, path)
    L = open(p, encoding='utf-8').read().split('\n')
    h = [i for i, l in enumerate(L) if re.match(header_re, l)]
    assert len(h) == 1, (path, header_re, h)
    j = next(i for i in range(h[0], len(L)) if L[i].rstrip().endswith('{'))
    L.insert(j + 1, stmt)
    open(p, 'w', encoding='utf-8').write('\n'.join(L))


def prepend_block(tree, path, name):
    p = os.path.join(tree, path)
    s = open(p, encoding='utf-8').read()
    i = s.index('///|')
    s = s[:i] + f'///|\nfn {name}() -> Unit {{\n  ()\n}}\n\n' + s[i:]
    open(p, 'w', encoding='utf-8').write(s)


def run(name, tree, norm='full', expected=None, note=''):
    o = os.path.join(out, name)
    cmd = ['python3', '-I', carry, '--pop', f'{poprev}:{POP}', '--base', base, '--norm', norm,
           '--work', os.path.join(work, 'carry-work'), '--out', o]
    cmd += ['--target-dir', tree] if tree else ['--target', target]
    subprocess.run(cmd, capture_output=True, text=True, check=True)
    v = verdicts(os.path.join(o, 'rows.tsv'))
    flips = sorted(k for k in v if MAIN[k] == '沿用' and v[k] == '重裁')
    back = sorted(k for k in v if MAIN[k] == '重裁' and v[k] == '沿用')
    lines = [f'## {name}', note, f'沿用 {sum(1 for x in v.values() if x == "沿用")} (main run: {len(CARRIED)})',
             f'沿用 -> 重裁: {len(flips)}: {" ".join(flips) or "-"}', f'重裁 -> 沿用: {len(back)}: {" ".join(back) or "-"}']
    if expected is not None:
        exp = sorted(expected)
        lines.append(f'expected 沿用 -> 重裁 (computed independently from the population text): {len(exp)}: {" ".join(exp) or "-"}')
        ok = flips == exp and not back
        lines.append('RESULT: ' + ('as expected' if ok else 'NOT AS EXPECTED'))
    else:
        lines.append('RESULT: no independent expectation (see note)' if not back else 'RESULT: NOT AS EXPECTED (重裁 -> 沿用)')
    for k in flips[:60]:
        reasons = [l.split('\t')[2] for l in open(os.path.join(o, 'rows.tsv'), encoding='utf-8') if l.startswith(k + '\t')][0]
        lines.append(f'  {k}\t{reasons}')
    txt = '\n'.join(lines) + '\n\n'
    print(txt, end='')
    return txt


report = []
# N1: body of a declaration that 依据 cells cite but that is no row's own declaration
t = fresh('n1')
H1 = r'^async fn Controller::execute_dispatch_attempt_in_tx_inner\('
edit_body(t, 'src/runtime/controller.mbt', H1)
report.append(run('n1-cited-declaration-body', t, expected=expected_flips(with_interface('src/runtime/controller.mbt', H1, 'Controller::execute_dispatch_attempt_in_tx_inner')),
                  note='edit: one statement added to the body of Controller::execute_dispatch_attempt_in_tx_inner (cited, not a row of its own)'))
# N2: body of another cited declaration with many citing rows
t = fresh('n2')
H2 = r'^pub fn Controller::new\('
edit_body(t, 'src/runtime/controller.mbt', H2)
report.append(run('n2-cited-declaration-body', t, expected=expected_flips(with_interface('src/runtime/controller.mbt', H2, 'Controller::new')),
                  note='edit: one statement added to the body of Controller::new'))
# N3: a row's own declaration (TR-133); rows citing TR-133 must follow
t = fresh('n3')
H3 = r'^pub async fn Controller::create_fact\('
edit_body(t, 'src/runtime/controller.mbt', H3)
report.append(run('n3-own-declaration-body', t, expected=expected_flips(with_interface('src/runtime/controller.mbt', H3, 'Controller::create_fact')),
                  note='edit: one statement added to the body of Controller::create_fact (TR-133)'))
# N4: a cited row reached only through a row id (TR-109 is cited by id)
t = fresh('n4')
H4 = r'^pub async fn StorageTransactionScope::create_fact\('
edit_body(t, 'src/runtime/business_transaction.mbt', H4)
report.append(run('n4-row-cited-by-id', t, expected=expected_flips(with_interface('src/runtime/business_transaction.mbt', H4, 'StorageTransactionScope::create_fact')),
                  note='edit: one statement added to the body of StorageTransactionScope::create_fact (TR-109)'))
# N5: an interface item cited by 依据 cells
t = fresh('n5')
p = os.path.join(t, 'src/runtime/pkg.generated.mbti')
s = open(p, encoding='utf-8').read()
assert s.count('pub fn Controller::new(@core.Schema, ') == 1
open(p, 'w', encoding='utf-8').write(s.replace('pub fn Controller::new(@core.Schema, ', 'pub fn Controller::new(@core.Schema, Int, '))
report.append(run('n5-cited-interface-item', t,
                  expected=expected_flips([base_range('src/runtime/pkg.generated.mbti', r'^pub fn Controller::new\(')]),
                  note='edit: one parameter added to the interface line of Controller::new'))
# N8: a guard cited only through a shared-condition paragraph ((viii)-1 (c)), not by any row's own cell
t = fresh('n8')
H8 = r'^pub fn DerivedFieldGuard::check_write\('
edit_body(t, 'src/runtime/protocol.mbt', H8)
report.append(run('n8-guard-cited-by-section', t,
                  expected=expected_flips(with_interface('src/runtime/protocol.mbt', H8, 'DerivedFieldGuard::check_write')),
                  note='edit: one statement added to the body of DerivedFieldGuard::check_write, which no row cell cites; it is cited by (viii)-1 (c)'))
# N9: a private helper cited by the SN rows and by (viii)-8 (b), on rows whose 处置 is 不关闭
t = fresh('n9')
H9 = r'^fn hnsw_iterative_scan_sql\('
edit_body(t, 'src/storage/sql_compiler.mbt', H9)
report.append(run('n9-helper-cited-by-section-and-cells', t,
                  expected=expected_flips(with_interface('src/storage/sql_compiler.mbt', H9, 'hnsw_iterative_scan_sql')),
                  note='edit: one statement added to the body of hnsw_iterative_scan_sql (private), cited by (viii)-8 (b) and by 依据 cells'))
# P1: positions move, no declaration text changes
t = fresh('p1')
for f in ['src/runtime/controller.mbt', 'src/runtime/protocol.mbt', 'src/runtime/business_transaction.mbt',
          'src/storage/er_storage.mbt', 'src/facade.mbt']:
    prepend_block(t, f, 'control_position_padding')
p = os.path.join(t, 'src/runtime/pkg.generated.mbti')
s = open(p, encoding='utf-8').read()
s = s.replace('// Values\n', '// Values\npub fn control_position_padding() -> Unit\n\npub fn control_position_padding_2() -> Unit\n', 1)
open(p, 'w', encoding='utf-8').write(s)
report.append(run('p1-positions-moved', t, expected=set(),
                  note='edit: a new declaration inserted before the first declaration of five source files and two items at the top of the runtime interface; every later line moves'))
# P2: a declaration that no row compares changes
cmp_cells = ' '.join(l.split('\t')[9] for l in open(main_rows, encoding='utf-8'))
L = open(os.path.join(raw, 'src/runtime/controller.mbt'), encoding='utf-8').read().split('\n')
cand = None
for l in L:
    m = re.match(r'^(pub )?(async )?fn (Controller::[A-Za-z0-9_]+)\(', l)
    if m and ('{fn ' + m.group(3) + '}') not in cmp_cells:
        cand = m.group(3)
        break
t = fresh('p2')
H6 = r'^(pub )?(async )?fn ' + re.escape(cand) + r'\('
edit_body(t, 'src/runtime/controller.mbt', H6)
report.append(run('p2-uncompared-declaration', t, expected=set(),
                  note=f'edit: one statement added to the body of {cand}, which no row compares'))
# Normalisation controls on the real target
report.append(run('n6-no-normalisation', None, norm='none', expected=raw_changed_expectation(),
                  note='no normalisation: the rows whose declarations changed only by the capability notation of M-03 steps (1)(2) must turn 重裁'))
report.append(run('n7-wrong-order', None, norm='wrong-order',
                  note='rule 2 before rule 1: accessor calls are left as `.storage()` and differ from the base field read'))
open(os.path.join(out, 'controls.txt'), 'w', encoding='utf-8').write(''.join(report))
