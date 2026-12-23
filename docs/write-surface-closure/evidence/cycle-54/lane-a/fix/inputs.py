"""Every value an application can hand to a public function and change while the function runs, with a verdict for each.

usage: python3 -B inputs.py [tree] [list]
Derived from the .mbti files: the parameters whose type has a part that can be changed (Map, Array, Json, Record, or a type that holds
one), of every public function that is async, or that is a method of (or returns) a type with private fields, which can keep the value.
Left out, and counted: functions that ask for a capability (no application can call them), kernel objects handed over as such (types with
private fields), and the other synchronous functions (nothing runs until they return, and what they return is again the application's).
inputs.tsv has a row for each: function (regex), parameter (regex), verdict, the texts that must be in the declarations named, reason.
Exit 1 when a parameter has no verdict, a row matches nothing, or a text is not there.
The texts say that a copy is taken, not that it is taken before the first statement: that is what the tests and their variants show.
"""
import re, glob, os, collections, sys
HERE = os.path.dirname(os.path.abspath(__file__))
args = [a for a in sys.argv[1:] if a != 'list']; LIST = 'list' in sys.argv
TREE = args[0] if args else '.'
def split_top(s):
    out, d, cur = [], 0, ''
    for ch in s:
        d += (ch in '([{') - (ch in ')]}')
        if ch == ',' and d == 0: out.append(cur.strip()); cur = ''
        else: cur += ch
    return out + [cur.strip()] if cur.strip() else out
ISFN = re.compile(r'^\(*(?:async )?\(.*\) -> |: \(*(?:async )?\(.*\) -> ')
types, fns = {}, []
for f in sorted(glob.glob(os.path.join(TREE, 'src/**/pkg.generated.mbti'), recursive=True)):
    pkg = os.path.relpath(os.path.dirname(f), os.path.join(TREE, 'src'))
    if pkg.startswith('test_support') or 'internal' in pkg: continue
    cur = None
    for l in open(f):
        l = l.rstrip('\n')
        m = re.match(r'pub(?:\(\w+\))? (struct|enum|suberror|trait) (\w+)(.*)', l)
        if m:
            cur = m[2]; types[cur] = (m[1], [m[3]] if m[3].startswith('(') else [])
            if not l.endswith('{'): cur = None
        elif l == '}': cur = None
        elif cur: types[cur][1].append(l.strip())
        else:
            m = re.match(r'pub (async )?fn (?:\[[^\]]*\])?([\w:]+)(?:\[[^\]]*\])?\((.*)\) -> (.*)$', l)
            if m: fns.append((pkg, bool(m[1]), m[2], split_top(m[3]), m[4]))
names = lambda t: set(re.findall(r'\b[A-Z]\w*', t))
mut = {'Map', 'Array', 'Json', 'Record', 'Ref'}
while True:
    more = {k for k, (kind, body) in types.items() if k not in mut and kind != 'trait'
            and any(not ISFN.search(b) and (b.startswith('mut ') or names(b) & mut) for b in body)}
    if not more: break
    mut |= more
closed = {k for k, (_, body) in types.items() if any('private fields' in b for b in body)}
params, n_cap, n_handle, n_sync = [], 0, 0, 0
for pkg, is_async, name, ps, r in fns:
    owner = name.split('::')[0] if '::' in name else ''
    cap = any('kernel.Cap' in p or 'TestCap' in p for p in ps)
    for p in ps:
        if p == 'Self' or ISFN.search(p): continue
        t = names(re.sub(r'\bSelf\b', owner, p.split(' : ', 1)[-1])) & mut
        if not t: continue
        if cap: n_cap += 1; continue
        if not t - closed: n_handle += 1; continue
        if not is_async and owner not in closed and not names(r.split(' raise ')[0].replace('Self', owner)) & closed: n_sync += 1; continue
        params.append((f'{pkg} {name}', p))
if LIST:
    for k, p in params: print(k, p, sep='\t')
    sys.exit()
bodies = collections.defaultdict(str)
for f in glob.glob(os.path.join(TREE, 'src/**/*.mbt'), recursive=True):
    if re.search(r'_(wb)?test\.mbt$', f) or 'test_support' in f: continue
    for b in open(f).read().split('\n///|\n'):
        m = re.search(r'(?m)^(?:pub )?(?:async )?fn (?:\[[^\]]*\])?([\w:]+)', b)
        if m: bodies[m[1]] += '\n'.join(l for l in b.split('\n') if not l.lstrip().startswith('//'))
rows = [l.rstrip('\n').split('\t') for l in open(os.path.join(HERE, 'inputs.tsv')) if l.strip() and not l.startswith('#')]
bad, hit, count = 0, collections.defaultdict(list), collections.Counter()
for r in rows: assert len(r) == 5, r
for k, p in params:
    i = next((i for i, r in enumerate(rows) if re.fullmatch(r[0], k) and re.fullmatch(r[1], p)), None)
    if i is None: print('NO VERDICT', k, p, sep='\t'); bad = 1; continue
    hit[i].append((k, p)); count[rows[i][2]] += 1
for i, (fn, par, verdict, texts, why) in enumerate(rows):
    if not hit[i]: print('ROW WITHOUT PARAMETER', fn, par); bad = 1
    for t in [] if texts == '-' else texts.split(' ; '):
        d, text = t.split(' = ', 1)
        for d in [k.split(' ')[1] for k, _ in hit[i]] if d == '*' else [d]:
            if text not in bodies[d]: print('TEXT NOT THERE', d, text); bad = 1
    print(f'[{verdict}] {len(hit[i])}: {why}')
    for k, p in hit[i]: print(f'    {k}({p})')
print(f'\npublic functions {len(fns)}; parameters with a verdict {len(params)}: ' + ', '.join(f'{k} {v}' for k, v in count.most_common()))
print(f'left out: with a capability {n_cap}, kernel objects {n_handle}, synchronous and not kept {n_sync}; rows {len(rows)}; bad {bad}')
sys.exit(bad)
