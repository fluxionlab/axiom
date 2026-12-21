#!/usr/bin/env python3
# One-off: derive the handle-type set of population.md (ii) by closing the base handle types over public
# wrapper types (design contract 1, "人口的权威来源", run-time review c6). Not a gate, not maintained.
# Run from the repository root: python3 -B <this>            -> the fixpoint, one type per line
#                               python3 -B <this> --trace    -> also the member that adds each type, per round
# Rule: a public type (pub or pub(all) struct / enum, in a non-internal pkg.generated.mbti) joins the set when
# one of its readable members -- a struct field not marked priv, or an enum variant payload -- holds a type of
# the set in value position, i.e. outside every function type (Option, Array, Map, tuples and references are
# looked through). Controller is excluded (design D-05: its public methods are rows of 3.1 and
# Controller.storage is its own row). Iterate to a fixpoint.
import glob, re, sys

BASE = ['ERStorage', 'TransactionConn', 'DatabaseDriver', 'SqliteDriver', 'PostgresDriver', 'FaultInjectingDriver',
        'ComputationContext', 'ActionWriteContext', 'BusinessTransactionScope', 'StorageTransactionScope',
        'TransactionalAuditContext', 'PostCommitContext']
EXCLUDED = {'Controller': 'design D-05'}
FILES = ['src/pkg.generated.mbti'] + sorted(f for f in glob.glob('src/*/pkg.generated.mbti') if '/internal/' not in f)

TOK = re.compile(r'\s*(->|[()\[\],?&]|@?[A-Za-z_][A-Za-z0-9_.]*)')

def tokens(s):
    out, i = [], 0
    s = s.strip()
    while i < len(s):
        m = TOK.match(s, i)
        if not m:
            i += 1
            continue
        out.append(m.group(1))
        i = m.end()
    return out

def value_names(ty):
    """Type names that occur in value position (outside every function type) in a type expression."""
    toks = tokens(ty)
    pos = 0

    def peek():
        return toks[pos] if pos < len(toks) else None

    def take():
        nonlocal pos
        t = toks[pos]
        pos += 1
        return t

    def parse_list(close):
        items = []
        while peek() is not None and peek() != close:
            items.append(parse_type())
            if peek() == ',':
                take()
        if peek() == close:
            take()
        return items

    def parse_type():
        names = []
        if peek() == 'async':
            take()
        if peek() == '&':
            take()
        if peek() == '(':
            take()
            inner = parse_list(')')
            if peek() == '->':  # function type: nothing inside it is in value position
                take()
                parse_type()
                if peek() == 'raise':
                    take()
                    if peek() not in (None, ',', ')', ']'):
                        parse_type()
                return []
            for n in inner:
                names.extend(n)
        elif peek() is not None and re.match(r'@?[A-Za-z_]', peek()):
            name = take()
            names.append(name.split('.')[-1])
            if peek() == '[':
                take()
                for n in parse_list(']'):
                    names.extend(n)
        while peek() == '?':
            take()
        return names

    names = []
    while peek() is not None:
        before = pos
        names.extend(parse_type())
        if pos == before:
            take()
    return names

def members():
    """(file, line, owner type, member text, value-position names) for every readable member of a public type."""
    out = []
    for f in FILES:
        owner = None
        for n, line in enumerate(open(f, encoding='utf-8').read().split('\n'), 1):
            m = re.match(r'^pub(\((all|readonly)\))?\s+(struct|enum)\s+(\w+)', line)
            if m:
                owner = (m.group(4), m.group(3))
                continue
            if line.startswith('}'):
                owner = None
                continue
            if owner is None or not line.startswith('  '):
                continue
            body = line.strip()
            name, kind = owner
            if kind == 'struct':
                fm = re.match(r'^(priv\s+)?(mut\s+)?(\w+)\s*:\s*(.*)$', body)
                if not fm or fm.group(1):
                    continue
                out.append((f, n, name, body, value_names(fm.group(4))))
            else:
                vm = re.match(r'^(\w+)(\((.*)\))?$', body)
                if not vm or not vm.group(2):
                    continue
                payload = re.sub(r'\b\w+~?\s*:\s*', '', vm.group(3))  # labelled payload fields
                out.append((f, n, name, body, value_names(payload)))
    return out

def fixpoint(trace=None):
    s = list(BASE)
    mem = members()
    rnd = 0
    while True:
        rnd += 1
        added = []
        for f, n, owner, body, names in mem:
            if owner in s or owner in EXCLUDED or owner in [a[0] for a in added]:
                continue
            hit = [x for x in names if x in s]
            if hit:
                added.append((owner, f'{f}:{n}', body))
        if trace is not None:
            for a in added:
                trace.append((rnd, *a))
        if not added:
            return s
        s.extend(a[0] for a in added)

# ---------------------------------------------------------------- derived base (M-02 step 4, run-time review c10)
# Contract 1 "汇点集与句柄基础集按派生定义": the base is (1) the open traits that can change persisted data
# (population.md section 0, write-capability table) and their public implementations, plus (2) the receiver
# types of the rows that reach a write sink (3.1, the storage write methods of 3.6, and the blob-store sink
# closure). Controller stays excluded (design D-05). The old hand-listed BASE above stays the first pass of
# population.md (ii); this derived base is the second pass (x).
import os
# M-04 step (2a0) copy: the tables are read from DERIVE_DIR (the chain's derived tables), not from this directory.
_HERE = os.environ.get('DERIVE_DIR', os.path.dirname(os.path.abspath(__file__)))
sys.path.append(os.environ.get('ARCH_DERIVE', 'docs/write-surface-closure/evidence/cycle-6/derive'))
WRITE_CAPABLE_TRAITS = ['DatabaseDriver', 'TransactionConn', 'ExternalBlobStore']  # section 0 table, per trait
# Review c10 follow-up (answer to Q2): traits that can change persisted data only through a parameter of the
# handle base set join the base set (not the sink set); section 0 table, verdict 能（经参数）.
PARAM_WRITE_TRAITS = ['AsyncTaskLifecycleHook', 'ComputationHandle', 'PiiErasureHook', 'RuntimeHook', 'SetupAcceptanceHook']

def _rd(name):
    return [l.rstrip('\n').split('\t') for l in open(os.path.join(_HERE, name), encoding='utf-8')
            if l.strip() and not l.startswith('#')]

def trait_impls():
    """(trait, implementing type, file:line) for every public impl of a write-capable trait in the .mbti."""
    out = []
    for f in FILES:
        for n, line in enumerate(open(f, encoding='utf-8').read().split('\n'), 1):
            m = re.match(r'^pub impl(\[[^\]]*\])? @?(?:[a-z_]+\.)?(\w+)(\[[^\]]*\])? for (\w+)', line)
            if m and (m.group(2) in WRITE_CAPABLE_TRAITS or m.group(2) in PARAM_WRITE_TRAITS):
                out.append((m.group(2), m.group(4), f'{f}:{n}'))
    return out

def receiver(name):
    m = re.match(r'^impl @?[\w.]+ for @?(?:[a-z_]+\.)?(\w+) :: ', name)
    if m:
        return m.group(1)
    if '::' in name:
        return name.split('::')[0]
    return None

def sink_receivers():
    """(receiver type, source file, declaration name) for every row-forming declaration that reaches a sink:
    public declarations and impl methods of the closures (3.1: all-edges2, sink-encl, trait-seeds; 3.6: storage
    edges and seeds; blob-store sinks: s5 edges and seeds). Seeds and edges files are the ones population.md
    section 1 derives; this only reads them."""
    import wsc_pop
    seen = {}
    def take(name, vis, kind, src):
        if kind == 'using' or not (vis == 'pub' or kind == 'impl-method'):
            return
        t = receiver(name)
        if t:
            seen.setdefault(t, (src, name))
    for e in _rd('all-edges2.tsv'):
        take(e[3], e[4], e[5], 'all-edges2.tsv')
    for e in _rd('sink-encl.tsv'):
        take(e[2], e[3], e[4], 'sink-encl.tsv')
    for e in _rd('storage-edges.tsv'):
        take(e[3], e[4], e[5], 'storage-edges.tsv')
    for e in _rd('s5-edges.tsv'):
        take(e[3], e[4], e[5], 's5-edges.tsv')
    for name in ('trait-seeds.tsv', 'storage-seeds.tsv', 's5-seeds.tsv'):
        for s in _rd(name):
            d = [x for x in wsc_pop.decls(s[0]) if x[0] == int(s[1])][0]
            take(d[1], d[2], d[3], name)
    return seen

def derived_base(trace=None):
    base = []
    for t in WRITE_CAPABLE_TRAITS:
        if t not in base:
            base.append(t)
            if trace is not None:
                trace.append(('trait', t, 'section 0 write-capability table'))
    for t in PARAM_WRITE_TRAITS:
        if t not in base:
            base.append(t)
            if trace is not None:
                trace.append(('trait', t, 'section 0 write-capability table, through a parameter'))
    for tr, ty, loc in trait_impls():
        if ty not in base:
            base.append(ty)
            if trace is not None:
                trace.append(('impl', ty, f'pub impl {tr} at {loc}'))
    for ty, (src, name) in sorted(sink_receivers().items()):
        if ty in EXCLUDED:
            if trace is not None:
                trace.append(('excluded', ty, f'{EXCLUDED[ty]} (receiver of {name}, {src})'))
            continue
        if ty not in base:
            base.append(ty)
            if trace is not None:
                trace.append(('receiver', ty, f'{name} ({src})'))
    return base

def fixpoint_from(base, trace=None):
    global BASE
    saved = BASE
    BASE = list(base)
    try:
        return fixpoint(trace)
    finally:
        BASE = saved

def derived_fixpoint(trace=None, base_trace=None):
    return fixpoint_from(derived_base(base_trace), trace)

if __name__ == '__main__':
    if '--derived' in sys.argv:
        bt, tr = [], []
        result = derived_fixpoint(tr, bt)
        for t in result:
            print(t)
        if '--trace' in sys.argv:
            for kind, ty, why in bt:
                print(f'# base {kind}: {ty}  <- {why}')
            for rnd, owner, loc, body in tr:
                print(f'# round {rnd}: {owner} joins via {loc}  {body}')
            for f, n, owner, body, names in members():
                if owner in EXCLUDED and any(x in result for x in names):
                    print(f'# excluded ({EXCLUDED[owner]}): {owner} at {f}:{n}  {body}')
        sys.exit(0)
    tr = []
    result = fixpoint(tr)
    for t in result:
        print(t)
    if '--trace' in sys.argv:
        for rnd, owner, loc, body in tr:
            print(f'# round {rnd}: {owner} joins via {loc}  {body}')
        for f, n, owner, body, names in members():
            if owner in EXCLUDED and any(x in result for x in names):
                print(f'# excluded ({EXCLUDED[owner]}): {owner} at {f}:{n}  {body}')
