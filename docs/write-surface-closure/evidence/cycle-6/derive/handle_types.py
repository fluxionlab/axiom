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

if __name__ == '__main__':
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
