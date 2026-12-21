#!/usr/bin/env python3
# M-04 step (2a0): the trace-up command of design contract 1 B (7). One-off evidence tool, not a gate, not maintained.
# Run from the root of a git tree whose HEAD is the tree to check (trace.sh builds one), with ARCH_DERIVE set to the
# archived derivation directory (closure.py, sinkprobe.sh, wsc_pop.py are used unchanged).
# usage: python3 -B trace.py <out-dir>
# Writes:
#   mint-sites.tsv   one row per line of the raw grep (path:line, enclosing declaration, its line, visibility, kind,
#                    whether the declaration has a capability parameter); the row count equals the raw grep count
#   cap-forms.txt    every `@kernel.Cap` occurrence in non-test, non-internal source by form: a call argument
#                    `@kernel.Cap::mint()`, a parameter declaration in a function signature, or other (must be 0)
#   climb-edges.tsv  the caller edges of the private enclosing declarations (closure.py private mode: it climbs through
#                    non-public declarations and stops at the first public one)
#   trace.tsv        per mint site: where the climb ends -- `cap-param <decl>` (the enclosing declaration, or a private
#                    caller on the way, has a capability parameter: the stop rule of B (7)), `public <decl>` (nearest
#                    public function or trait-impl method without one), `no-caller <decl>` (a private declaration no
#                    non-test code references)
#   functions.tsv    the distinct public functions reached, each with whether it is a row of population.md or
#                    population-additions.md (matched by package and declaration name, never by line)
#   summary.txt      the counts and the functions that are rows of neither document
import collections, os, re, subprocess, sys

ARCH = os.environ.get('ARCH_DERIVE', 'docs/write-surface-closure/evidence/cycle-6/derive')
sys.path.insert(0, ARCH)
import wsc_pop  # noqa: E402

OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
SPEC = ['src/**/*.mbt', 'src/*.mbt', ':!*_test.mbt', ':!*_wbtest.mbt', ':!src/internal/**']


def gg(args):
    return subprocess.run(['git', 'grep'] + args + ['HEAD', '--'] + SPEC, capture_output=True, text=True).stdout


raw = [l for l in gg(['-n', '-F', 'Cap::mint()']).split('\n') if l]
raw_count = sum(int(l.rsplit(':', 1)[1]) for l in gg(['-c', '-F', 'Cap::mint()']).split('\n') if l)

_lines, _decls = {}, {}


def lines(p):
    if p not in _lines:
        _lines[p] = open(p, encoding='utf-8').read().split('\n')
    return _lines[p]


def decls(p):
    if p not in _decls:
        _decls[p] = wsc_pop.decls(p)
    return _decls[p]


def enclosing(p, ln):
    best = None
    for d in decls(p):
        if d[0] <= ln:
            best = d
        else:
            break
    return best


def signature_range(p, dl):
    """Lines of the signature of the declaration starting at dl: up to the line whose text ends the header with `{`."""
    L = lines(p)
    i = dl
    while i <= len(L):
        t = re.sub(r'//.*$', '', L[i - 1]).rstrip()
        if t.endswith('{') or t.endswith('{}') or (i > dl and L[i - 1] and L[i - 1][0] not in ' \t)'):
            return dl, i
        i += 1
    return dl, dl


PARAM = re.compile(r'\b_?[a-z_][A-Za-z0-9_]*\s*:\s*@kernel\.Cap\b(?!::)')
MINT = re.compile(r'@kernel\.Cap::mint\(\)')


def has_cap_param(p, dl):
    a, b = signature_range(p, dl)
    return any(PARAM.search(lines(p)[j - 1]) for j in range(a, b + 1))


# ---- the mint-site table
sites = []
for l in raw:
    _, p, n, _ = l.split(':', 3)
    n = int(n)
    d = enclosing(p, n)
    sites.append((p, n, d, has_cap_param(p, d[0]) if d else False))
with open(os.path.join(OUT, 'mint-sites.tsv'), 'w', encoding='utf-8') as f:
    f.write('# site\tenclosing declaration\tdeclaration line\tvisibility\tkind\tcapability parameter\n')
    for p, n, d, cp in sites:
        f.write(f'{p}:{n}\t{d[1]}\t{d[0]}\t{d[2]}\t{d[3]}\t{"yes" if cp else "no"}\n')

# ---- every @kernel.Cap occurrence by form
forms = collections.Counter()
other, not_arg = [], []
cap_lines = [l for l in gg(['-n', '-F', 'kernel.Cap']).split('\n') if l]
for l in cap_lines:
    _, p, n, text = l.split(':', 3)
    n = int(n)
    code = re.sub(r'//.*$', '', text)
    rest = code
    for m in MINT.finditer(code):
        before = code[:m.start()].rstrip()
        after = code[m.end():].lstrip()
        if (before.endswith('(') or before.endswith(',') or before == '') and (after[:1] in (',', ')', '')):
            forms['call argument @kernel.Cap::mint()'] += 1
        else:
            forms['mint not directly a call argument'] += 1
            not_arg.append(f'{p}:{n}: {text.strip()}')
    rest = MINT.sub('', rest)
    d = enclosing(p, n)
    in_sig = False
    if d:
        a, b = signature_range(p, d[0])
        in_sig = a <= n <= b
    for m in PARAM.finditer(rest):
        if in_sig and d[3] in ('fn', 'impl-method'):
            forms['parameter declaration (in a function signature)'] += 1
        else:
            forms['other'] += 1
            other.append(f'{p}:{n}: {text.strip()}')
    rest = PARAM.sub('', rest)
    for m in re.finditer(r'kernel\.Cap', rest):
        forms['other'] += 1
        other.append(f'{p}:{n}: {text.strip()}')
with open(os.path.join(OUT, 'cap-forms.txt'), 'w', encoding='utf-8') as f:
    f.write("# git grep -n -F 'kernel.Cap' HEAD -- " + ' '.join(SPEC) + '\n')
    f.write(f'lines {len(cap_lines)}\n')
    for k in ('call argument @kernel.Cap::mint()', 'parameter declaration (in a function signature)', 'other',
              'mint not directly a call argument'):
        f.write(f'{k}: {forms[k]}\n')
    for x in other:
        f.write('other ' + x + '\n')
    for x in not_arg:
        f.write('not-an-argument ' + x + '\n')

# ---- the climb
def public(d):
    return d[2] == 'pub' or d[3] == 'impl-method'


seeds = sorted({(p, d[0], d[1]) for p, n, d, cp in sites if not cp and not public(d)})
edges = collections.defaultdict(set)
if seeds:
    sp = os.path.join(OUT, 'climb-seeds.tsv')
    with open(sp, 'w', encoding='utf-8') as f:
        for s in seeds:
            f.write(f'{s[0]}\t{s[1]}\t{s[2]}\n')
    r = subprocess.run(['python3', '-B', os.path.join(ARCH, 'closure.py'), 'HEAD', sp, 'private'],
                       capture_output=True, text=True)
    open(os.path.join(OUT, 'climb-edges.tsv'), 'w', encoding='utf-8').write(r.stdout)
    open(os.path.join(OUT, 'climb.log'), 'w', encoding='utf-8').write(r.stderr)
    if r.returncode != 0 or '#ERROR' in r.stderr:
        sys.exit('closure.py failed, see climb.log')
    for e in r.stdout.split('\n'):
        if e:
            c = e.split('\t')
            cp_, cl = c[0].rsplit(':', 1)
            pp, pl = c[2].rsplit(':', 1)
            edges[(cp_, int(cl))].add((pp, int(pl), c[3], c[4], c[5]))


def climb(p, dl):
    """Ends of the climb from the private declaration at p:dl."""
    ends, seen, todo = set(), {(p, dl)}, [(p, dl)]
    while todo:
        k = todo.pop()
        callers = edges.get(k, set())
        if not callers:
            ends.add(('no-caller', k[0], k[1], enclosing(*k)[1]))
        for (cp_, cl, name, vis, kind) in callers:
            if (cp_, cl) == k:
                continue
            if has_cap_param(cp_, cl):
                ends.add(('cap-param', cp_, cl, name))
            elif vis == 'pub' or kind == 'impl-method':
                ends.add(('public', cp_, cl, name))
            elif (cp_, cl) not in seen:
                seen.add((cp_, cl))
                todo.append((cp_, cl))
    return ends


trace, reached = [], collections.OrderedDict()
for p, n, d, cp in sites:
    if cp:
        ends = {('cap-param', p, d[0], d[1])}
    elif public(d):
        ends = {('public', p, d[0], d[1])}
    else:
        ends = climb(p, d[0])
    for e in sorted(ends):
        trace.append((f'{p}:{n}', e))
        if e[0] == 'public':
            reached.setdefault((e[1], e[3]), []).append(f'{p}:{n}')
with open(os.path.join(OUT, 'trace.tsv'), 'w', encoding='utf-8') as f:
    f.write('# mint site\tend of the climb\tdeclaration\tdeclaration name\n')
    for s, e in trace:
        f.write(f'{s}\t{e[0]}\t{e[1]}:{e[2]}\t{e[3]}\n')

# ---- membership: rows of population.md and population-additions.md, by (package, declaration name)
ROW = re.compile(r'^\| ([A-Z]{2}-[0-9]{3}) \|')
members = collections.defaultdict(list)
for doc in ('docs/write-surface-closure/population.md', 'docs/write-surface-closure/population-additions.md'):
    for l in open(doc, encoding='utf-8'):
        m = ROW.match(l)
        if not m:
            continue
        c = [x.strip() for x in l.split('|')]
        sym = re.sub(r'（.*$', '', c[3]).strip().strip('`')
        loc = re.search(r'`(src/[^`:]+)(?::[0-9]+)?`', c[4])
        if loc:
            members[(os.path.dirname(loc.group(1)), sym)].append(m.group(1))
            members[('*', sym)].append(m.group(1))
missing = []
with open(os.path.join(OUT, 'functions.tsv'), 'w', encoding='utf-8') as f:
    f.write('# public function reached\tdeclaration\tmint sites\trows (same package and name)\trows (same name, any package)\n')
    for (p, name), ss in reached.items():
        dl = next(d[0] for d in decls(p) if d[1] == name)
        rows = members.get((os.path.dirname(p), name), [])
        anyrows = members.get(('*', name), [])
        f.write(f'{name}\t{p}:{dl}\t{len(ss)}\t{",".join(rows) or "-"}\t{",".join(anyrows) or "-"}\n')
        if not rows:
            missing.append((name, f'{p}:{dl}', len(ss), anyrows))

kinds = collections.Counter(e[0] for s, e in trace)
with open(os.path.join(OUT, 'summary.txt'), 'w', encoding='utf-8') as f:
    f.write(f"raw grep count (git grep -c -F 'Cap::mint()' HEAD -- {' '.join(SPEC)}): {raw_count}\n")
    f.write(f'mint-site table rows: {len(sites)}\n')
    f.write(f'equal: {"yes" if raw_count == len(sites) else "NO"}\n')
    f.write(f'enclosing declaration has a capability parameter: {sum(1 for s in sites if s[3])}\n')
    f.write(f'enclosing declaration public (pub or trait-impl method) without one: '
            f'{sum(1 for s in sites if not s[3] and public(s[2]))}\n')
    f.write(f'enclosing declaration private without one (climbed): {sum(1 for s in sites if not s[3] and not public(s[2]))}'
            f' in {len(seeds)} declarations\n')
    f.write(f'ends of the climb by kind (site, end pairs): {dict(sorted(kinds.items()))}\n')
    f.write(f'distinct public functions reached: {len(reached)}\n')
    f.write(f'of them a row of neither population.md nor population-additions.md (same package and name): {len(missing)}\n')
    for name, loc, k, anyrows in missing:
        f.write(f'  not-a-row\t{name}\t{loc}\tmint sites {k}\t' +
                (f'same name in another package: {",".join(anyrows)}' if anyrows else '-') + '\n')
    nc = sorted({(e[1], e[2], e[3]) for s, e in trace if e[0] == 'no-caller'})
    f.write(f'private declarations with no non-test caller: {len(nc)}\n')
    for x in nc:
        f.write(f'  no-caller\t{x[2]}\t{x[0]}:{x[1]}\n')
    f.write(open(os.path.join(OUT, 'cap-forms.txt'), encoding='utf-8').read())
print(open(os.path.join(OUT, 'summary.txt'), encoding='utf-8').read())
