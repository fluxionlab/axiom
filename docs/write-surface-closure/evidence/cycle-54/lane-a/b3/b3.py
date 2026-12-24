#!/usr/bin/env python3
# Branch B3 of the design (section 6): which rows of step (8) may be adjudicated as one group whose basis is
# 「写入经 D-19 的授权规则」. One-off evidence tool; it prints a list, it does not classify a row.
#
# Condition (1), P1 reports no write declaration that is not excluded, is read from p1/p1.txt (last union line).
# Condition (2), the P2 probes pass, is read from b3/p2-run.txt: every file of b3/p2-probes.tsv ran on native and js without a failure.
# Condition (3) is decided per row on the tables P1 ran on (all-edges2.tsv with the dispatch and driver edges, sink-encl.tsv):
#   * the declarations a row stands for are
#       fn       the function or trait method of the row itself (its 位置 on 0a81e35, found again on the target by name);
#       context  every public method of ComputationContext without a capability parameter, when the row's .mbti line hands a
#                ComputationContext to code of an application (callback, callback type or field, open-trait method parameter) and no
#                other handle type; with another handle type (a transaction connection, for one) the row is `another-handle`,
#                and when the code answers with events the row is `returns-events`: the rule does not see what is done with either;
#       handle   every ComputationHandle method of the type the row's .mbti line returns;
#   * from them the call edges are followed down as P1 does: a declaration that asks the rule is a stop and is not descended through;
#   * the row qualifies when it is no stop itself, at least one stop is reached, no excluded declaration and no other declaration
#     with a write sink is reached, and every request kind of the stops reached has a refused and an accepted probe in p2-probes.tsv.
# Rows that stand for no declaration (a type that is no callback, a position inside a function, an output variant) are printed as
# `no-declaration`: the command cannot decide them.
# usage (repository root, src/ = target): python3 -B b3.py <target> <tables dir> <work dir with raw trees> <ids file>
import collections, importlib.util, os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
E = 'docs/write-surface-closure/evidence'
spec = importlib.util.spec_from_file_location('carry', f'{E}/cycle-29/carry.py')
c = importlib.util.module_from_spec(spec)
spec.loader.exec_module(c)
sys.path.insert(0, f'{E}/cycle-6/derive')
import disposition as dp
target, T, work, idsf = sys.argv[1:5]
log = []
old = c.materialise(os.getcwd(), '0a81e35', work, 'full', log)[1]
new = c.materialise(os.getcwd(), target, work, 'full', log)[1]
RULE = ['authorize_computation_write(', 'authorize_write(', 'authorize_output_write(', 'own_state_key(', 'authorize_rebuild_write(']
KINDS = ['EntityRows', 'RelationLinks', 'RecordColumns', 'GroupHost', 'GlobalValue', 'InternalState', 'Timer', 'ProcessFence']
# renamed since 0a81e35 (population-additions.md HX-146: the implementation moved from the engine to a private type of its package)
RENAMED = {'impl AsyncTaskLifecycleHook for AsyncComputationEngine ::': 'impl AsyncTaskLifecycleHook for ControllerBoundHook ::'}

down, names = collections.defaultdict(set), {}
for l in open(f'{T}/all-edges2.tsv', encoding='utf-8'):
    f = l.rstrip('\n').split('\t')
    if len(f) >= 6:
        down[f[2]].add(f[0])
        names[f[0]], names[f[2]] = f[1], f[3]
sinks = {}
for l in open(f'{T}/sink-encl.tsv', encoding='utf-8'):
    f = l.rstrip('\n').split('\t')
    sinks[f'{f[0]}:{f[1]}'] = f[2]
excl = {l.split('\t')[0] for l in open(f'{E}/cycle-53/lane-a/p1/exclusion.tsv', encoding='utf-8') if l.strip() and l[0] != '#'}

decls = {}                                   # 'file:line' of the declaration line -> (key, text)
by_key = collections.defaultdict(list)
for p in new.all_packages():
    for f in new.package_files(p):
        if c.is_test(f) or p.startswith('src/internal') or p.endswith('write_model_prototype'):
            continue
        for a, b, key, text in new.mbt_blocks(f):
            if key and not key.startswith('AMBIGUOUS'):
                n = next(i for i, x in enumerate(text.split('\n')) if c.decl_key(x) == key)
                decls[f'{f}:{a + n}'] = (key, '\n'.join(text.split('\n')[n:]))
                by_key[(p, key)].append(f'{f}:{a + n}')
OUTPUT = next(t for k, t in decls.values() if k.endswith('authorize_output_write'))


def stop_kinds(k):
    """None when the declaration does not ask the rule, else the request kinds it names."""
    body = decls[k][1] if k in decls else ''
    head = decls[k][0].split('::')[-1].split()[-1] if k in decls else ''
    calls = [r for r in RULE if r in body and not r.startswith(head + '(')]
    if not calls:
        return None
    out = {x for x in KINDS if re.search(r'\b' + x + r'\(', body)}
    if 'own_state_key(' in calls:
        out.add('InternalState')
    if 'authorize_output_write(' in calls:
        out |= {x for x in KINDS if re.search(r'\b' + x + r'\(', OUTPUT)}
    return out or {'?'}


def walk(entries):
    seen, st, stops, exc, other = set(), list(entries), {}, set(), set()
    while st:
        x = st.pop()
        if x in seen:
            continue
        seen.add(x)
        k = stop_kinds(x)
        if k is not None:
            stops[x] = k
            continue
        if x in sinks:
            (exc if sinks[x] in excl else other).add(x)
        st.extend(down.get(x, ()))
    return stops, exc, other


mbti = {f: new.lines(f) for f in ['src/pkg.generated.mbti'] + [f'{p}/pkg.generated.mbti' for p in new.all_packages()] if new.lines(f)}
CTX = []
for l in mbti['src/runtime/pkg.generated.mbti']:
    m = re.match(r'^pub (?:async )?fn (ComputationContext::\w+)\(', l)
    if m and '@kernel.Cap' not in l:
        CTX += by_key[('src/runtime', 'fn ' + m.group(1))]
HANDLES = collections.defaultdict(list)
for (p, key), at in by_key.items():
    m = re.match(r'^impl ComputationHandle for (\w+) :: ', key)
    if m:
        HANDLES[m.group(1)] += at
probes = collections.defaultdict(lambda: collections.defaultdict(list))
for l in open(f'{HERE}/p2-probes.tsv', encoding='utf-8'):
    if l.strip() and l[0] != '#':
        kind, side, file, block = l.rstrip('\n').split('\t')
        assert new.lines(file) and sum(f'"{block}"' in x for x in new.lines(file)) == 1, (file, block)
        probes[kind][side].append((file, block))
covered = {k for k in probes if probes[k]['refused'] and probes[k]['accepted']}
last = [l for l in open(f'{HERE}/../p1/p1.txt', encoding='utf-8') if l.startswith('entries ')][-1].strip()
one = ' unguarded write declarations 0 ' in last
ran = {}
for l in open(f'{HERE}/p2-run.txt', encoding='utf-8'):
    m = re.match(r'^(native|js) (\S+) Total tests: (\d+), passed: (\d+), failed: 0\.$', l.strip())
    if m and m.group(3) == m.group(4) != '0':
        ran[(m.group(1), m.group(2))] = 1
files = sorted({f for k in probes for s in probes[k] for f, _ in probes[k][s]})
two = all((t, f) in ran for t in ('native', 'js') for f in files)
print(f'# condition (1): {last} -> {one}')
print(f'# condition (2): {len(files)} probe files on native and js, all passed -> {two}')
print('# request kinds covered by P2:', ' '.join(k for k in KINDS if k in covered), '| not covered:', ' '.join(k for k in KINDS if k not in covered) or 'none')
print(f'# public ComputationContext methods without a capability parameter: {len(CTX)}')

pop = {r['id']: r for r in dp.parse_population('docs/write-surface-closure/population.md')}
for l in open('docs/write-surface-closure/population-additions.md', encoding='utf-8'):
    if re.match(r'^\| HX-\d+ \|', l):
        x = dp.split_row(l.rstrip('\n'))
        pop[x[0]] = dict(id=x[0], sym=x[2].strip('`'), loc=re.search(r'`(src/[^`]+:\d+)`', x[3]).group(1) if re.search(r'`(src/[^`]+:\d+)`', x[3]) else '', src='附加', cls=x[5])


def of_line(line, key, f):
    """what a line of an interface file stands for"""
    if re.search(r'\((@runtime\.)?ComputationContext\b|, (@runtime\.)?ComputationContext\b|^\s+comp_ctx : (@runtime\.)?ComputationContext', line):
        if re.search(r'\b(TransactionConn|DatabaseDriver|ERStorage|Controller|AsyncReturnContext|AsyncCleanupHookContext)\b', line):
            return 'context and another handle', [], line
        if re.search(r'-> Array\[@storage\.RecordMutationEvent\]', line):
            return 'context and returned events', [], line
        return 'context', CTX, line
    m = re.search(r'-> (?:Self|(?:@\w+\.)?(\w+))', line)
    ty = key.split(' ')[-1].split('::')[0]
    if m and line.startswith('pub') and (m.group(1) or ty) in HANDLES:
        return 'handle', HANDLES[m.group(1) or ty], line
    if key.startswith('fn '):
        src = c.mbti_source(new, f, key) or []
        return 'fn', [k for i in src if i[0] == 'mbt' for k in by_key[(i[1], i[2])]], line
    return 'no-declaration', [], line


def entry(r):
    """(what the row stands for, its declarations on the target)"""
    sym = r['sym'].split('（')[0]
    if r['src'] == '附加':
        n = 'fn ' + sym
        at = [k for (p, key), v in by_key.items() if key == n for k in v]
        line = next((l for f in mbti for l in mbti[f] if re.match(r'^pub (async )?fn(\[[^\]]*\])? ' + re.escape(sym) + r'\(', l)), '')
        f = r['loc'].split(':')[0]
        items = [] if at or f not in mbti else new.find_item(f, 'type ' + sym)
        if items:                                           # a type that is not in population.md
            return of_line(items[0][3].split('\n')[0], items[0][2], f)
        return ('fn', at, line) if at else ('no-declaration', [], '')
    f, n = r['loc'].rsplit(':', 1)
    if re.search(r'定属主位置|个来源|构造点|内的注册调用', r['sym']) or r['id'].startswith('OV-'):
        return 'no-declaration', [], ''
    if f.endswith('.mbti'):
        it = next(x for x in old.mbti_items(f) if x[0] <= int(n) <= x[1])
        oldline = old.lines(f)[int(n) - 1].strip()
        head = re.match(r'^(async )?(fn )?(\w+)', oldline)
        items = new.find_item(f, it[2]) if it[2] else []
        if not items:
            return 'no-declaration', [], ''
        text = items[0][3].split('\n')
        line = text[0] if int(n) == it[0] else next((x for x in text if re.match(r'^\s+(async )?(fn )?' + head.group(3) + r'\b', x)), '')
        return of_line(line, it[2], f)
    ids, err = c.resolve(old, f, int(n), int(n))
    if err:
        return 'no-declaration', [], ''
    key = ids[0][2]
    for a, b in RENAMED.items():
        key = key.replace(a, b)
    at = by_key[(ids[0][1], key)]
    return ('fn', at, '') if at else ('no-declaration', [], '')


count = collections.Counter()
listed = []
print('id\tverdict\tstands for\ton ' + target + '\tstops reached\trequest kinds\texcluded reached\tother write declarations reached')
for rid in open(idsf, encoding='utf-8').read().split():
    r = pop[rid]
    kind, at, line = entry(r)
    stops, exc, other = walk(at)
    kinds = sorted(set().union(*stops.values())) if stops else []
    nm = lambda xs: ','.join(sorted(sinks.get(x) or decls[x][0].split(' ', 1)[1] for x in xs)) or '-'
    if kind == 'context and another handle':
        v = 'another-handle'
    elif kind == 'context and returned events':
        v = 'returns-events'
    elif kind == 'no-declaration' or not at:
        v = 'no-declaration'
    elif kind == 'fn' and any(k in stops for k in at):
        v = 'is-a-stop'
    elif exc or other:
        v = 'other-writes'
    elif not stops:
        v = 'none-reached'
    elif not set(kinds) <= covered:
        v = 'kind-not-covered'
    else:
        v = 'B3' if one and two else 'conditions (1)(2) not met'
    count[v] += 1
    if v == 'B3':
        listed.append(rid)
    print('\t'.join([rid, v, kind, ','.join(at) if kind == 'fn' else f'{len(at)} methods', nm(stops), ','.join(kinds) or '-', nm(exc), nm(other)]))
print('#', dict(count))
print(f'# B3 {len(listed)}: {" ".join(listed)}')
