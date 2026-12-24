#!/usr/bin/env python3
# One-off (cycle 44 lane B), design D-19 P1 "经 trait 方法的调用" second point (review c42): list the closures in
# non-test src/ whose body holds a write sink, the declaration that writes the closure, and whether the D-19 P1 entries
# reach that declaration (union of the five groups, over the table with dispatch edges, P1's stop rule). Not a gate,
# not maintained.
# usage (repository root): python3 -I closures.py <chain-tables-dir> <dispatch-tables-dir> <check-name>...
# Sinks: the chain's sites-s12.tsv, sites-s3.tsv and the DML rows of sites-s4.tsv (the sites sink-encl.tsv encloses).
# Closure detection is lexical, inside the enclosing declaration's text (declaration line up to the sink line, strings
# and comments blanked): an anonymous `fn` (`fn(`, `async fn(`, `fn [..](`) or a local named `fn name(` opens a closure
# whose body is the next `{ … }`; an arrow `=>` at a parenthesis depth deeper than the enclosing statement's opens an
# arrow closure that ends at the `,` or `)` closing that depth. Match arms (`=>` at the parenthesis depth of their
# `match`) are not closures. A sink is inside a closure when such a body is still open at the sink's column.
import collections, re, subprocess, sys

T, TD, checks = sys.argv[1], sys.argv[2], sys.argv[3:]
sites = []
for f in ('sites-s12.tsv', 'sites-s3.tsv', 'sites-s4.tsv'):
    for l in open(f'{T}/{f}', encoding='utf-8'):
        at, kind = l.rstrip('\n').split('\t')[:2]
        if kind == 'S4:query-read': continue
        sites.append((at, kind))
enc = subprocess.run(['python3', '-B', 'docs/write-surface-closure/evidence/cycle-6/derive/wsc_pop.py', 'enclose', '.'],
                     input='\n'.join(a for a, _ in sites) + '\n', capture_output=True, text=True, check=True).stdout.split('\n')
enc = [e.split('\t') for e in enc if e]
assert len(enc) == len(sites), (len(enc), len(sites))

def blank(s):
    # blank string literals and line comments, keep columns
    out, i, n = [], 0, len(s)
    while i < n:
        c = s[i]
        if c == '/' and s[i:i + 2] == '//':
            j = s.find('\n', i); j = n if j < 0 else j
            out.append(' ' * (j - i)); i = j; continue
        if c == '"':
            j = i + 1
            while j < n and s[j] != '"' and s[j] != '\n':
                j += 2 if s[j] == '\\' else 1
            out.append('"' + ' ' * (min(j, n) - i - 1) + ('"' if j < n and s[j] == '"' else '')); i = j + 1 if j < n and s[j] == '"' else j; continue
        if c == "'" and i + 2 < n and (s[i + 2] == "'" or s[i + 1] == '\\'):
            j = s.find("'", i + 2 if s[i + 1] == '\\' else i + 1)
            if 0 < j - i <= 6:
                out.append(' ' * (j - i + 1)); i = j + 1; continue
        out.append(c); i += 1
    return ''.join(out)

def closures_open_at(path, decl_line, sink_line, token):
    L = open(path, encoding='utf-8').read().split('\n')
    body = L[decl_line - 1:sink_line]
    col = blank(body[-1]).find(token)
    if col < 0: col = len(body[-1])
    text = blank('\n'.join(body))
    stop = len(text) - len(body[-1]) + col
    stack, pending_fn, line, i = [], None, decl_line, 0
    header = True
    while i < stop:
        c = text[i]
        if c == '\n': line += 1
        m = re.match(r'(?:async\s+)?fn\b\s*(?:\[[^\]]*\])?\s*([A-Za-z_]\w*)?\s*\(', text[i:i + 200])
        if m and (i == 0 or not (text[i - 1].isalnum() or text[i - 1] in '_:.')) and not header:
            pending_fn = line; i += m.end() - 1; continue
        if c == '{':
            if header: header = False; stack.append(('brace', False, line))
            else: stack.append(('brace', pending_fn is not None, pending_fn or line)); pending_fn = None
        elif c in '})':
            while stack and stack[-1][0] == 'arrow': stack.pop()
            if stack: stack.pop()
        elif c == '(':
            stack.append(('paren', False, line))
        elif c == ',':
            while stack and stack[-1][0] == 'arrow': stack.pop()
        elif c == '=' and text[i:i + 2] == '=>':
            if stack and stack[-1][0] == 'paren':
                stack.append(('arrow', True, line))
            i += 2; continue
        i += 1
    return [(k, s) for k, isc, s in stack if isc]

down = collections.defaultdict(set); names = {}
for l in open(f'{TD}/all-edges2.tsv', encoding='utf-8'):
    f = l.rstrip('\n').split('\t'); down[f[2]].add(f[0]); names[f[0]] = f[1]; names[f[2]] = f[3]
# P1's entries: reuse p1t.py by running it with --focus on nothing is not enough; recompute the reached set here.
import importlib.util, io, contextlib, os
def reached_set():
    src = open('docs/write-surface-closure/evidence/cycle-44/lane-b/p1t/p1t.py', encoding='utf-8').read()
    cut = src.index("status = collections.defaultdict(dict)")
    g = {'__name__': 'p1t_lib'}
    sys_argv = sys.argv
    sys.argv = ['p1t.py', TD, 'all'] + checks
    try:
        exec(compile(src[:cut], 'p1t.py', 'exec'), g)
    finally:
        sys.argv = sys_argv
    union = []
    for grp in ['base', 'async', 'migration', 'fence', 'app']:
        union += g['entries_of'](grp)
    seen, rep, grd = g['run'](union)
    return seen
reached = reached_set()
rows = collections.OrderedDict()
for (at, kind), e in zip(sites, enc):
    path, ln = at.rsplit(':', 1)[0].split(':')[0], int(at.split(':')[1])
    decl_at, decl, declline = e[0], e[1], int(e[4])
    tok = {'S3:execute': '.execute(', 'S4:query-DML': '.query('}.get(kind, kind.split('::')[-1] + '(')
    op = closures_open_at(path, declline, ln, tok)
    if not op: continue
    key = f'{path}:{declline}'
    rows.setdefault(key, []).append((at, kind, op))
print('sink sites inside a closure:', sum(len(v) for v in rows.values()), 'in', len(rows), 'declarations')
for key, v in rows.items():
    st = 'reached' if key in reached else 'NOT-REACHED'
    print(f'DECL\t{key}\t{names.get(key, "?")}\t{st}')
    for at, kind, op in v:
        print(f'  SINK\t{at}\t{kind}\tclosure opened at line(s) {",".join(str(s) for _, s in op)}')
    # where each closure goes: the opening line and the one before it (the call or binding that receives it)
    L = open(key.rsplit(':', 1)[0], encoding='utf-8').read().split('\n')
    for s in sorted({s for _, _, op in v for _, s in op}):
        print(f'  OPENS\t{s}\t' + ' '.join((L[s - 2] + ' ' + L[s - 1]).split())[:160])
print('declarations not reached:', sum(1 for k in rows if k not in reached))
print('declarations reached:', sum(1 for k in rows if k in reached))
