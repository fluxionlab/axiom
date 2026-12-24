"""Every place where the framework calls application code, with what happens to the value it gets back.

usage: python3 -B boundary.py <tree> [list]
Entries are derived from the interface files (src/**/pkg.generated.mbti): the methods of every
pub(open) trait, every function type that is named, held in a public field, or taken by a public
function. Call sites are derived from the product sources with the pattern given in boundary.tsv.
Exits 1 if an entry has no row in boundary.tsv, a row has no entry, or a row's call sites changed.
'list' prints the entries only.
"""
import re, sys, os, glob, collections
TREE = sys.argv[1]; LIST = sys.argv[2:] == ['list']
HERE = os.path.dirname(os.path.abspath(__file__))
def split_top(s, sep=','):
    out, d, cur = [], 0, ''
    i = 0
    while i < len(s):
        c = s[i]
        if s.startswith('->', i): cur += '->'; i += 2; continue
        if c in '([{': d += 1
        if c in ')]}': d -= 1
        if c == sep and d == 0: out.append(cur); cur = ''
        else: cur += c
        i += 1
    if cur.strip(): out.append(cur)
    return [x.strip() for x in out]
ISFN = re.compile(r'(?:async )?\((?:[^()]|\([^()]*\))*\) -> ')
def ret(t):
    m = ISFN.search(t); r = t[m.end():]
    d = 0
    for i, c in enumerate(r):
        if c in '([': d += 1
        if c in ')]':
            d -= 1
            if d < 0: return r[:i].split(' raise ')[0]
    return r.split(' raise ')[0]
entries = collections.OrderedDict()
for f in sorted(glob.glob(os.path.join(TREE, 'src/**/pkg.generated.mbti'), recursive=True)):
    pkg = os.path.relpath(os.path.dirname(f), os.path.join(TREE, 'src'))
    if pkg in ('test_support',): continue
    owner = None; kind = None
    for l in open(f):
        l = l.rstrip('\n')
        m = re.match(r'pub\(open\) trait (\w+)', l)
        if m: owner, kind = m.group(1), 'trait'; continue
        m = re.match(r'pub(?:\(all\))? (?:struct|enum|suberror) (\w+)', l)
        if m: owner, kind = m.group(1), 'data'; continue
        if l == '}': owner = None; continue
        if owner and kind == 'trait':
            m = re.match(r'  (async )?fn (\w+)(?:\[[^\]]*\])?\((.*)\) -> (.*?)(?: raise \S+)?(?: = _)?$', l)
            if m: entries[f'{pkg} {owner}::{m.group(2)}'] = m.group(4)
            continue
        if owner and kind == 'data':
            if ISFN.search(l):
                n = re.match(r'  (?:mut )?(\w+)', l).group(1)
                entries[f'{pkg} {owner}.{n}'] = ret(l)
            continue
        m = re.match(r'pub type (\w+) = (.*)', l)
        if m and ISFN.match(m.group(2)):
            entries[f'{pkg} type {m.group(1)}'] = ret(m.group(2)); continue
        m = re.match(r'pub (?:async )?fn (?:\[[^\]]*\])?([\w:]+)(?:\[[^\]]*\])?\((.*)\) -> ', l)
        if m:
            for i, p in enumerate(split_top(m.group(2))):
                if ISFN.search(p):
                    n = re.match(r'(\w+)[?~] : ', p)
                    entries[f'{pkg} {m.group(1)}({n.group(1) if n else "#%d" % i})'] = ret(p)
if LIST:
    for k, v in entries.items(): print(k + '\t' + v)
    sys.exit()

# A value of these types has no part that can be changed after it was returned (Bytes and SqlValue
# included; the structs and enums listed have immutable fields of such types only).
FIXED = {'Unit','Bool','Int','Int32','Int64','Double','String','Bytes','@driver.SqlValue','Dialect','DriverCapability',
         'ExecResult','ExternalBlobDescriptor','SetupAction','ComputationKind'}
def fixed(t):
    t = t.rstrip('?')
    if t.startswith('(') and t.endswith(')'): return all(fixed(x) for x in split_top(t[1:-1]))
    return t in FIXED
rows = []
for n, l in enumerate(open(os.path.join(HERE, 'boundary.tsv'))):
    if l.startswith('#') or not l.strip(): continue
    c = l.rstrip('\n').split('\t'); assert len(c) == 5, (n + 1, len(c)); rows.append(c)
srcs = {}
for f in sorted(glob.glob(os.path.join(TREE, 'src/**/*.mbt'), recursive=True)):
    r = os.path.relpath(f, TREE)
    if re.search(r'(_test|_wbtest)\.mbt$', r) or r.startswith('src/test_support/'): continue
    srcs[r] = open(f).read().split('\n')
def decl(lines, i):
    while i >= 0:
        m = re.match(r'(?:pub(?:\(\w+\))? )?(?:async )?fn (?:\[[^\]]*\])?([\w:]+)', lines[i])
        if m: return m.group(1)
        m = re.match(r'(?:pub )?impl (\S+) for (\w+) with fn (\w+)', lines[i])
        if m: return f'{m.group(2)}::{m.group(3)}'
        i -= 1
    return '?'
bad = 0; used = set(); n_fixed = n_mut = 0; alias = 0
covered = {}
for ent, pat, sites, verdict, why in rows:
    keys = [k for k in entries if any(re.fullmatch(e.strip(), k) for e in ent.split(' ; '))]
    if not keys: print('ROW WITHOUT ENTRY', ent); bad = 1
    for k in keys: covered[k] = (pat, sites, verdict, why)
    found = collections.Counter()
    pos = []
    if pat != '-':
        file, rx = pat.split(' ~ ')
        for r, ls in srcs.items():
            if not re.fullmatch(file, r): continue
            for i, l in enumerate(ls):
                if l.lstrip().startswith('//') or not re.search(rx, l): continue
                found[decl(ls, i)] += 1; pos.append(f'{r}:{i+1}')
    got = ', '.join(f'{k} {v}' for k, v in sorted(found.items())) or '-'
    if got != sites:
        print('CALL SITES CHANGED', ent, '\n   expected', sites, '\n   found   ', got); bad = 1
    print(f'[{verdict}] {ent}\n    returns: {", ".join(sorted({entries[k] for k in keys}))}\n    called:  {got}\n    at:      {" ".join(pos) or "-"}\n    {why}')
print()
for k, t in entries.items():
    if k.startswith('. '): alias += 1; continue   # the facade re-exports the types of the packages
    if fixed(t): n_fixed += 1; continue
    n_mut += 1
    if k not in covered: print('NO VERDICT', k, '->', t); bad = 1
print(f'entries {len(entries)}: facade aliases {alias}, return nothing changeable {n_fixed}, return something changeable {n_mut}; rows {len(rows)}; bad {bad}')
sys.exit(bad)
