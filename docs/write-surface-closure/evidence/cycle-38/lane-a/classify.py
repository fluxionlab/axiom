#!/usr/bin/env python3
"""One-off: units and the two-class division for M-05 (design contract 3 "two classes" and "four readings").

Usage (repository root): python3 -I classify.py <rev> <m05-sites.tsv> <m06-sites.tsv> <out-dir>

Units. A unit is a top-level `test` block or a top-level function of a test file (contract 3). A unit starts at
a column-0 top-level item line, or at the `///|` separator right above it when only `///` doc-comment lines stand
in between (the doc comments are inside the unit's range), and ends before the next top-level item, the next `///|` separator, or (in an
executable document) the closing code fence; trailing blank lines are dropped. Every call site of <rev> is
placed in the unit that contains it. The same unit at the baseline e225a67 is the one with the same kind, name
and occurrence index in the baseline version of the file.

Rules (contract 3), applied per unit to the M-05 call sites:
  R1  the unit's name or the file's base name, lower-cased with runs of space, `_`, `-` taken as one space,
      contains a deleted method name or one of the eight fixed words;
  R2  read literally ("four readings", first item): a deleted call
      (a) lies inside the argument list of an assertion call (assert_*, inspect, debug_inspect, fail, abort, panic),
      (b) lies inside a `try` / `try?` / `try!` expression (an enclosing block or parenthesis opened right after
          the keyword, or the keyword directly before the call's receiver chain),
      (c) is followed by a `catch` block that contains an assertion; a `catch` block without an assertion is a
          fixture and does not count. A return value bound with `let` and asserted later, or used as a
          `match` / `guard` subject, does not count;
  R3  M-05: every deleted symbol has a same-name, same-parameter method on TestWriter (the two ManagedRuntime
      forwards included, "four readings" third item), so R3 never fires;
  R4  units named by a decision (listed in NAMED below).
"Four readings", second item: a unit that also calls a symbol M-06 deletes is class 2 as a unit, adjudicated
once in M-06; it is listed with M-06 as the adjudicating milestone. Fourth item: every README unit is class 2.
Outputs: units.tsv (all units with rules hit), summary.txt, table-class1.md, table-class2.md.
"""
import collections, os, re, subprocess, sys

rev, m05_tsv, m06_tsv, out = sys.argv[1:5]
BASE = 'e225a67'
os.makedirs(out, exist_ok=True)

METHODS = ['create_fact', 'create_facts_batch', 'update_fact', 'delete_fact',
           'create_relation', 'update_relation', 'delete_relation']
WORDS = ['direct write', 'direct create', 'direct update', 'direct delete', 'insert path',
         'batch create', 'storage transaction', 'audit callback']
R1_TERMS = [m.replace('_', ' ') for m in METHODS] + WORDS
ASSERT_RE = re.compile(r'^(assert_\w+|inspect|debug_inspect|fail|abort|panic)$')
ASSERT_IN_BLOCK = re.compile(r'\b(assert_\w+|inspect|debug_inspect|fail|abort|panic)\s*\(')
# Units named by a decision (contract 3 R4): (file, unit name) -> decision
NAMED = {
    ('src/async_computations/external_process_test.mbt', 'build_render_lifecycle_schema'): 'D-11 fixture (F-10)',
    ('src/async_computations/managed_effects_generative_fuzz_test.mbt', 'build_managed_effects_fuzz_schema'): 'D-11 fixture (F-10)',
    ('src/async_computations/managed_effects_generative_fuzz_test.mbt', 'FuzzJobRsmHandle::new'): 'D-11 fixture (F-10)',
    ('src/v2_patch_and_rsm_contracts_test.mbt', 'run_computation_context_encapsulation_negative_suite'): 'R-07 unit (review c36; M-04 step (3))',
}
NAMED_SUBSTR = [  # (file, substring of the unit name) -> decision
    ('src/runtime/v2_properties_and_routing_test.mbt', 'RecordPatch unowned-column rejection, _isDeleted_ hard delete', 'D-13 (i) (M-04 step (5))'),
    (None, 'restores tx_baseline_snapshots', 'D-14 (M-06)'),
]


def show(r, path):
    p = subprocess.run(['git', 'show', f'{r}:{path}'], capture_output=True, text=True)
    return p.stdout if p.returncode == 0 else None


def norm_path(p):
    return 'README.mbt.md' if p == 'src/README.mbt.md' else p


def read_sites(tsv):
    rows = []
    for line in open(tsv).read().splitlines()[1:]:
        f = line.split('\t')
        rows.append((norm_path(f[0]), int(f[1]), int(f[2]), f[3], f[4]))
    return rows


TOP_RE = re.compile(r'^(?:pub(?:\([a-z]+\))?\s+|priv\s+)?(?:async\s+)?'
                    r'(test|fn|impl|let|const|struct|enum|type|trait|typealias|fnalias|suberror|extern|using|traitalias)\b')


def units_of(text, is_md):
    """Return a list of units: dict(kind, name, start, end) with 1-based inclusive lines."""
    lines = text.split('\n')
    in_code = not is_md
    bounds = []  # (line_no, kind, name) ; kind None marks a pure boundary
    for i, l in enumerate(lines, 1):
        if is_md and l.startswith('```'):
            in_code = not in_code
            bounds.append((i, None, None))
            continue
        if not in_code:
            continue
        if l.startswith('///|'):
            bounds.append((i, None, None)); continue
        m = TOP_RE.match(l)
        if m:
            kw = m.group(1)
            if kw == 'test':
                mm = re.match(r'^(?:async\s+)?test\s+"((?:[^"\\]|\\.)*)"', l)
                name = mm.group(1) if mm else '(anonymous test)'
            elif kw == 'fn':
                mm = re.match(r'^(?:pub(?:\([a-z]+\))?\s+|priv\s+)?(?:async\s+)?fn\s*(?:\[[^\]]*\]\s*)?([\w:]+)', l)
                name = mm.group(1) if mm else '(fn?)'
            else:
                name = l.strip()[:60]
            bounds.append((i, kw, name))
    bounds.append((len(lines) + 1, None, None))
    units = []
    for k in range(len(bounds) - 1):
        ln, kw, name = bounds[k]
        if kw is None:
            continue
        end = bounds[k + 1][0] - 1
        while end > ln and lines[end - 1].strip() == '':
            end -= 1
        # Line-range convention: a unit's range starts at its `///|` separator when only `///` doc-comment lines
        # stand between the separator and the item line, so doc comments fall inside the unit's range.
        start = ln
        j = ln - 1
        while j >= 1 and lines[j - 1].startswith('///') and not lines[j - 1].startswith('///|'):
            j -= 1
        if j >= 1 and lines[j - 1].startswith('///|'):
            start = j
        units.append({'kind': 'test' if kw == 'test' else ('fn' if kw == 'fn' else kw),
                      'name': name, 'start': start, 'end': end})
    seen = collections.Counter()
    for u in units:
        key = (u['kind'], u['name'])
        u['occ'] = seen[key]
        seen[key] += 1
    return units


def mask(s, is_md):
    """Blank comments, string contents and char literals (interpolations `\\{...}` stay code); in an
    executable document, everything outside code fences."""
    out = list(s)
    n = len(s)
    if is_md:
        pos = 0
        in_code = False
        for line in s.split('\n'):
            end = pos + len(line)
            if line.startswith('```'):
                in_code = not in_code
                for j in range(pos, end):
                    out[j] = ' '
            elif not in_code:
                for j in range(pos, end):
                    out[j] = ' '
            pos = end + 1

    def blank(a, b):
        for j in range(a, b):
            if s[j] != '\n':
                out[j] = ' '

    def code(i, stop):
        depth = 0
        while i < n:
            if out[i] == ' ' and s[i] != ' ' and is_md:
                i += 1; continue
            c = s[i]
            if s.startswith('//', i):
                j = s.find('\n', i); j = n if j < 0 else j
                blank(i, j); i = j; continue
            if s.startswith('#|', i) or s.startswith('$|', i):
                j = s.find('\n', i); j = n if j < 0 else j
                blank(i, j); i = j; continue
            if c == '"':
                i = string(i + 1); continue
            if c == "'":
                j = i + 1
                if j < n and s[j] == '\\':
                    j += 2
                    while j < n and s[j] != "'" and s[j] != '\n':
                        j += 1
                else:
                    j += 1
                if j < n and s[j] == "'":
                    blank(i + 1, j); i = j + 1; continue
                i += 1; continue
            if stop:
                if c == '{':
                    depth += 1
                elif c == '}':
                    if depth == 0:
                        return i
                    depth -= 1
            i += 1
        return i

    def string(i):
        while i < n:
            c = s[i]
            if c == '\\':
                if i + 1 < n and s[i + 1] == '{':
                    blank(i, i + 2)
                    j = code(i + 2, True)
                    if j < n:
                        out[j] = ' '
                    i = j + 1; continue
                blank(i, min(i + 2, n)); i += 2; continue
            if c == '"':
                return i + 1
            if c == '\n':
                return i
            out[i] = ' '; i += 1
        return i

    code(0, False)
    return ''.join(out)


def structure(m):
    """Matching brackets and, for each position, the stack of enclosing openers (computed lazily)."""
    match = {}
    stack = []
    for i, c in enumerate(m):
        if c in '([{':
            stack.append(i)
        elif c in ')]}':
            if stack:
                o = stack.pop()
                match[o] = i; match[i] = o
    return match


def enclosing(m, match, pos):
    res = []
    depth = {')': 0, ']': 0, '}': 0}
    i = pos - 1
    # walk backwards using the match table to skip closed groups
    while i >= 0:
        c = m[i]
        if c in ')]}':
            i = match.get(i, i) - 1; continue
        if c in '([{':
            res.append(i)
        i -= 1
    return res


def prev_word(m, i):
    """The token that ends right before position i (skipping whitespace): identifier with an optional ?/! suffix."""
    j = i - 1
    while j >= 0 and m[j] in ' \t\n\r':
        j -= 1
    end = j + 1
    suffix = ''
    if j >= 0 and m[j] in '?!':
        suffix = m[j]; j -= 1
    k = j
    while k >= 0 and (m[k].isalnum() or m[k] == '_'):
        k -= 1
    return m[k + 1:j + 1] + suffix, k + 1


def offset_of(text, line, col):
    lines = text.split('\n')
    return sum(len(l) + 1 for l in lines[:line - 1]) + col - 1


def r2(text, m, match, line, col, name):
    pos = offset_of(text, line, col)
    assert text[pos:pos + len(name)] == name, (line, col, name, text[pos:pos + 20])
    hits = []
    # (a)/(b) enclosing openers
    for o in enclosing(m, match, pos):
        w, _ = prev_word(m, o)
        if m[o] == '(' and ASSERT_RE.match(w):
            hits.append('R2a:' + w)
        if w in ('try', 'try?', 'try!'):
            hits.append('R2b:' + w + ('{' if m[o] == '{' else '('))
    # (b) keyword directly before the receiver chain
    j = pos - 1
    while j >= 0 and m[j] in ' \t\n\r':
        j -= 1
    if j >= 0 and m[j] == '.':
        j -= 1
        while True:
            while j >= 0 and m[j] in ' \t\n\r':
                j -= 1
            if j >= 0 and m[j] in ')]':
                j = match.get(j, j) - 1; continue
            if j >= 0 and (m[j].isalnum() or m[j] == '_'):
                while j >= 0 and (m[j].isalnum() or m[j] == '_'):
                    j -= 1
                k = j
                while k >= 0 and m[k] in ' \t\n\r':
                    k -= 1
                if k >= 0 and m[k] == '.':
                    j = k - 1; continue
                if k >= 1 and m[k - 1:k + 1] == '::':
                    j = k - 2; continue
                if k >= 0 and m[k] == '@':
                    j = k - 1
                break
            break
        w, _ = prev_word(m, j + 1)
        if w in ('try', 'try?', 'try!'):
            hits.append('R2b:' + w + ' prefix')
    # (c) postfix catch on the call expression (with its chained .x / .x(...))
    k = pos + len(name)
    while k < len(m) and m[k] in ' \t\n\r':
        k += 1
    catch_kind = None
    if k < len(m) and m[k] == '(' and k in match:
        k = match[k] + 1
        while True:
            while k < len(m) and m[k] in ' \t\n\r':
                k += 1
            if k < len(m) and m[k] == '.':
                k += 1
                while k < len(m) and (m[k].isalnum() or m[k] == '_'):
                    k += 1
                while k < len(m) and m[k] in ' \t\n\r':
                    k += 1
                if k < len(m) and m[k] == '(' and k in match:
                    k = match[k] + 1
                continue
            break
        if m.startswith('catch', k) and not (m[k + 5].isalnum() or m[k + 5] == '_'):
            b = m.find('{', k)
            if b >= 0 and b in match:
                block = m[b:match[b] + 1]
                if ASSERT_IN_BLOCK.search(block):
                    hits.append('R2c')
                    catch_kind = 'assert'
                else:
                    catch_kind = 'fixture(raise)' if re.search(r'\braise\b', block) else 'fixture(other)'
    return hits, catch_kind


def enclosing_catch(m, match, line_text, pos):
    """Diagnostic beyond the literal R2c: every group (parenthesis or brace) enclosing the call that is directly
    followed by `catch {...}`; reports whether that catch block contains an assertion."""
    res = []
    for o in enclosing(m, match, pos):
        if o not in match:
            continue
        k = match[o] + 1
        while k < len(m) and m[k] in ' \t\n\r':
            k += 1
        if m.startswith('catch', k) and not (m[k + 5].isalnum() or m[k + 5] == '_'):
            b = m.find('{', k)
            if b >= 0 and b in match:
                block = m[b:match[b] + 1]
                res.append('assert' if ASSERT_IN_BLOCK.search(block) else 'no-assert')
    return res


def main():
    m05 = read_sites(m05_tsv)
    m06 = read_sites(m06_tsv)
    files = sorted({s[0] for s in m05} | {s[0] for s in m06})
    unit_rows = {}
    m06_units = set()
    notes = []
    for path in files:
        is_md = path.endswith('.mbt.md')
        text = show(rev, path)
        base = show(BASE, path)
        us = units_of(text, is_md)
        bus = units_of(base, is_md) if base is not None else []
        bidx = {(u['kind'], u['name'], u['occ']): u for u in bus}
        mk = mask(text, is_md)
        match = structure(mk)

        def unit_at(line):
            for u in us:
                if u['start'] <= line <= u['end']:
                    return u
            return None

        for (p, line, col, recv, meth) in [s for s in m06 if s[0] == path]:
            u = unit_at(line)
            if u is None:
                notes.append(f'M-06 site outside every unit: {p}:{line}:{col}')
                continue
            m06_units.add((path, u['start']))
        for (p, line, col, recv, meth) in [s for s in m05 if s[0] == path]:
            u = unit_at(line)
            if u is None:
                notes.append(f'M-05 site outside every unit: {p}:{line}:{col}')
                continue
            key = (path, u['start'])
            row = unit_rows.get(key)
            if row is None:
                b = bidx.get((u['kind'], u['name'], u['occ']))
                row = unit_rows[key] = {
                    'path': path, 'kind': u['kind'], 'name': u['name'], 'start': u['start'], 'end': u['end'],
                    'bstart': b['start'] if b else None, 'bend': b['end'] if b else None,
                    'sites': [], 'r2': collections.OrderedDict(), 'fixture_catch': [], 'enc_catch': [], 'recv': set(),
                }
            row['sites'].append((line, col, meth))
            row['recv'].add(recv)
            hits, ck = r2(text, mk, match, line, col, meth)
            for e in enclosing_catch(mk, match, text, offset_of(text, line, col)):
                row['enc_catch'].append(f'{line}:{e}')
            for h in hits:
                row['r2'].setdefault(h, []).append(line)
            if ck and ck.startswith('fixture'):
                row['fixture_catch'].append(f'{line}:{ck}')
    rows = sorted(unit_rows.values(), key=lambda r: (r['path'], r['start']))
    for r in rows:
        base_name = os.path.basename(r['path'])
        base_name = re.sub(r'(\.mbt\.md|\.mbt)$', '', base_name)
        hits1 = []
        for label, s in (('name', r['name']), ('file', base_name)):
            ns = re.sub(r'[ _\-]+', ' ', s.lower())
            for t in R1_TERMS:
                if t in ns:
                    hits1.append(f'R1:{label}:"{t}"')
        r['r1'] = hits1
        r4 = [d for (f, n), d in NAMED.items() if f == r['path'] and n == r['name']]
        r4 += [d for (f, sub, d) in NAMED_SUBSTR if (f is None or f == r['path']) and sub in r['name']]
        r['r4'] = r4
        r['m06'] = (r['path'], r['start']) in m06_units
        r['readme'] = r['path'] == 'README.mbt.md'
        own = bool(r['r1'] or r['r2'] or r['r4'] or r['readme'])
        if r['m06']:
            r['cls'] = 2; r['where'] = 'M-06'
        elif any('M-04 step (3)' in d for d in r4):
            r['cls'] = 2; r['where'] = 'M-04 (3)'  # unit adjudicated once, where the decision places it
        elif any('M-04 step (5)' in d for d in r4):
            r['cls'] = 2; r['where'] = 'M-04 (5)'
        elif own:
            r['cls'] = 2; r['where'] = 'M-05'
        else:
            r['cls'] = 1; r['where'] = '-'
        r['own'] = own
    with open(os.path.join(out, 'units.tsv'), 'w') as f:
        f.write('class\tadjudicated_in\tpath\tkind\tname\tlines_rev\tlines_base\tsites\treceivers\tR1\tR2\tR4\treadme\talso_m06\tfixture_catch\tenclosing_catch\n')
        for r in rows:
            r2s = ';'.join(f'{k}@{",".join(map(str, v))}' for k, v in r['r2'].items())
            f.write('\t'.join([str(r['cls']), r['where'], r['path'], r['kind'], r['name'],
                               f"{r['start']}-{r['end']}",
                               f"{r['bstart']}-{r['bend']}" if r['bstart'] else 'NEW',
                               str(len(r['sites'])), ','.join(sorted(r['recv'])),
                               ';'.join(r['r1']), r2s, ';'.join(r['r4']),
                               'yes' if r['readme'] else '', 'yes' if r['m06'] else '',
                               ';'.join(r['fixture_catch']), ';'.join(r['enc_catch'])]) + '\n')
    c = collections.Counter((r['cls'], r['where']) for r in rows)
    with open(os.path.join(out, 'summary.txt'), 'w') as f:
        p = lambda *a: print(*a, file=f)
        p(f'# rev {rev}; baseline {BASE}')
        p(f'M-05 call sites: {len(m05)}; files: {len({s[0] for s in m05})}; units: {len(rows)}')
        p(f"  by receiver type: {dict(collections.Counter(s[3] for s in m05))}")
        p(f"  units with both receiver types: {sum(1 for r in rows if len(r['recv']) > 1)}")
        p(f'M-06 call sites (for the overlap only): {len(m06)}; units: {len(m06_units)}')
        p(f'class 1: {c[(1, "-")]}')
        p(f'class 2 adjudicated in M-05: {c[(2, "M-05")]}')
        p(f'class 2 adjudicated in M-04 step (3) / step (5) (unit placed there by a decision): {c[(2, "M-04 (3)")]} / {c[(2, "M-04 (5)")]}')
        p(f'class 2 adjudicated in M-06 (unit also calls an M-06 symbol): {c[(2, "M-06")]}')
        p(f"  of which class 2 by M-05's own rules too: {sum(1 for r in rows if r['m06'] and r['own'])}")
        p(f'class 2 total: {sum(v for (k, w), v in c.items() if k == 2)}')
        p('rule hits among all units (a unit can hit several):')
        p(f"  R1: {sum(1 for r in rows if r['r1'])}")
        p(f"  R2: {sum(1 for r in rows if r['r2'])} (R2a {sum(1 for r in rows if any(k.startswith('R2a') for k in r['r2']))}, "
          f"R2b {sum(1 for r in rows if any(k.startswith('R2b') for k in r['r2']))}, R2c {sum(1 for r in rows if 'R2c' in r['r2'])})")
        p(f"  R3: 0 (every deleted symbol has a same-name, same-parameter TestWriter method)")
        p(f"  R4: {sum(1 for r in rows if r['r4'])}")
        p(f"  README units: {sum(1 for r in rows if r['readme'])}")
        p(f"  units with a postfix catch that only re-raises or has no assertion (fixture): {sum(1 for r in rows if r['fixture_catch'])}")
        p('diagnostic beyond the literal R2c: class-1 units with a call inside a group directly followed by `catch`')
        for r in rows:
            if r['cls'] == 1 and r['enc_catch']:
                p(f"  {r['path']} {r['name']}: {';'.join(r['enc_catch'])}")
        p(f"  class-1 units whose enclosing catch contains an assertion: {sum(1 for r in rows if r['cls'] == 1 and any(e.endswith(':assert') for e in r['enc_catch']))}")
        p(f"units without a baseline counterpart: {sum(1 for r in rows if r['bstart'] is None)}")
        p('by package (class 1 / class 2 in M-05 / class 2 in M-06 / class 2 in M-04):')
        pk = collections.defaultdict(lambda: [0, 0, 0, 0])
        for r in rows:
            g = 'README' if r['readme'] else (r['path'].split('/')[1] if r['path'].count('/') > 1 else 'root')
            pk[g][0 if r['cls'] == 1 else (1 if r['where'] == 'M-05' else (2 if r['where'] == 'M-06' else 3))] += 1
        for g in sorted(pk):
            p(f'  {g}: {pk[g][0]} / {pk[g][1]} / {pk[g][2]} / {pk[g][3]}')
        for n in notes:
            p('NOTE ' + n)
    print(open(os.path.join(out, 'summary.txt')).read())
    # markdown tables
    def lr(r):
        return f"{r['bstart']}–{r['bend']}" if r['bstart'] else '新增'

    with open(os.path.join(out, 'table-class2.md'), 'w') as f:
        f.write('| # | 文件 | 单元 | 基线行 | `%s` 行 | 调用处 | 命中的条目 | 裁定在 |\n|---|---|---|---|---|---|---|---|\n' % rev)
        k = 0
        for r in rows:
            if r['cls'] != 2:
                continue
            k += 1
            items = []
            items += [h.replace('R1:name:', 'R1 单元名含 ').replace('R1:file:', 'R1 文件名含 ') for h in r['r1']]

            def r2label(h):
                if h.startswith('R2a:'):
                    return f'R2 在断言 `{h[4:]}` 的实参里'
                if h.startswith('R2b:'):
                    kw = h[4:].split('{')[0].split('(')[0].split(' ')[0]
                    return f'R2 在 `{kw}` 之内'
                return 'R2 后接含断言的 `catch`'
            items += [f'{r2label(h)}（第 {",".join(map(str, sorted(set(v))))} 行）' for h, v in r['r2'].items()]
            r4cn = {'D-11 fixture (F-10)': 'R4 D-11 指名的夹具',
                    'R-07 unit (review c36; M-04 step (3))': 'R4 R-07 的单元（复评 c36）',
                    'D-13 (i) (M-04 step (5))': 'R4 D-13 (i)',
                    'D-14 (M-06)': 'R4 D-14'}
            items += [r4cn.get(d, 'R4 ' + d) for d in r['r4']]
            if r['readme']:
                items.append('可执行文档（四处读法第 4 条）')
            if r['m06']:
                items.append('同时调用 M-06 所删符号（四处读法第 2 条）')
            f.write(f"| C2-{k:02d} | `{r['path']}` | `{r['name']}` | {lr(r)} | {r['start']}–{r['end']} | {len(r['sites'])} | {'；'.join(items)} | {r['where'].replace('M-04 (3)', 'M-04 第 (3) 步').replace('M-04 (5)', 'M-04 第 (5) 步')} |\n")
    with open(os.path.join(out, 'table-class1.md'), 'w') as f:
        f.write('| # | 文件 | 单元 | 基线行 | `%s` 行 | 调用处 |\n|---|---|---|---|---|---|\n' % rev)
        k = 0
        for r in rows:
            if r['cls'] != 1:
                continue
            k += 1
            f.write(f"| C1-{k:03d} | `{r['path']}` | `{r['name']}` | {lr(r)} | {r['start']}–{r['end']} | {len(r['sites'])} |\n")


main()
