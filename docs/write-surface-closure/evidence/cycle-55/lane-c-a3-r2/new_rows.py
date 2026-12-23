#!/usr/bin/env python3
# The rows of population-additions.md for the 54 public functions of no_write.txt, written in groups: HX-232 on, after HX-231. Every position is looked up.
# usage (repository root, src/ that of the target): python3 -B new_rows.py <target, 7 characters> [write]     without `write` the rows are printed;
# with it they are put after HX-231, in place of the rows of these numbers that are there
import collections, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import no_write as nw
M4, FIRST, ADD = sys.argv[1], 232, 'docs/write-surface-closure/population-additions.md'
up = nw.climbed()
pos = lambda k: f'{k.rsplit(":", 1)[0]}:{nw.D[k]["line"]}'


def one(pred, what):
    ks = [k for k in nw.D if pred(k)]
    assert len(ks) == 1, (what, ks)
    return f'`{pos(ks[0])}`'


def fn(n, pkg):
    return one(lambda k: nw.name(k) == n and nw.D[k]['pkg'] == 'src/' + pkg, n)


def sites(w, to):
    """「`f`（`path:n`、`:m`）」 of the mint sites that hand the capability to `to`"""
    res = collections.OrderedDict()
    for s in sorted(up[w], key=lambda s: (s.rsplit(':', 1)[0], int(s.rsplit(':', 1)[1]))):
        k = nw.around(s)
        off = int(s.rsplit(':', 1)[1]) - nw.D[k]['line']
        t = nw.D[k]['text']
        a = sum(len(x) + 1 for x in t.split('\n')[:off])
        for m in re.finditer(r'@kernel\.Cap::mint\(\)', t[a:].split('\n')[0]):
            if nw.handed(t, a + m.start()) == to:
                res.setdefault(k, []).append(s)
    return '、'.join(f'`{nw.name(k)}`（`{v[0]}`' + ''.join(f'、`:{x.rsplit(":", 1)[1]}`' for x in v[1:]) + '）' for k, v in res.items())


def last(k):
    raw = nw.D[k]['raw'].rstrip().split('\n')
    return nw.D[k]['line'] + len(raw) - 1


def place(k):
    d, f = nw.D[k], k.rsplit(':', 1)[0]
    where = f'`{f}:{d["line"]}`–`:{last(k)}`'
    if d['impl']:
        head = rf'^pub impl (@\w+\.)?{d["impl"]} for {d["ty"]}$'
    else:
        head = r'^pub (async )?fn(\[[^\]]*\])? ' + re.escape(nw.name(k)) + r'\('
    m = f'{d["pkg"]}/pkg.generated.mbti'
    hit = [i for i, l in enumerate(open(m, encoding='utf-8'), 1) if re.match(head, l)]
    if d['impl'] and not d['raw'].startswith('pub '):        # an implementation for a type of the package: called through the open trait
        assert not hit
        return f'{where}（类型是包内的，经公开的 trait 调用；位置取自 {M4}）'
    assert len(hit) == 1, (k, hit)
    return f'`{m}:{hit[0]}`（定义 {where}；位置取自 {M4}）'


RET = lambda k: nw.signature(k).split('->')[-1].split(' raise ')[0].strip().replace('|', '\\|')
HEAD = (f'裁定：第 55 圈，位置取自 {M4}。（M-04 第 (8) 步，上溯报出的函数补行；命令输出 `evidence/cycle-55/lane-c-a3-r2/no_write.txt`）'
        '成员资格：由铸造能力的地方上溯到的公开函数有本行（契约 1 B (7)），所以不按契约 1 B (5) 归「非人口成员」。')
TAIL = '写集是空的，由源码静态确定，按 P-1 口径 (a) 成立。不带前提。'
NOTHING = '本行没有写：往下到得了的声明里，能力只交给上面写到的方法，没有一个是写方法（存储的写都要能力）；也没有不经存储发出的语句（第 1、5 节）。'
# HX-208 mints once more itself, for `ERStorage::table_map`: not the only method the capability is given to
THROUGH = NOTHING.replace('能力只交给上面写到的方法', '能力交给上面写到的方法')
assert THROUGH != NOTHING
MAP = lambda w: ('取内核的映射（`table_map`）的地方：' + sites(w, 'table_map') + '。取来的映射只在这些函数里查，或作参数交给包内不公开的函数查，没有存下来（第 2、3、5b 节）。')
BACK = lambda k: '本行没有返回值。' if RET(k) == 'Unit' else f'返回的是 `{RET(k)}`，里面没有映射、存储或上下文。'
LEND = {'get_custom_handlers': 'ComputationCallbacks::get_custom_handlers', 'get_dictionary_compute': 'ComputationCallbacks::get_dictionary_compute',
        'get_dictionary_incremental': 'ComputationCallbacks::get_dictionary_incremental', 'get_state_target': 'ComputationCallbacks::get_state_target',
        'get_transform_event_target': 'ComputationCallbacks::get_transform_event_target'}
CALLBACK = {   # (type, method) -> how the callback is found, the row that hands the context to it
    ('CustomHandle', 'resolve_target_ids'): ('get_custom_handlers', 'HX-023'), ('CustomHandle', 'compute_full'): ('get_custom_handlers', 'HX-020'),
    ('CustomHandle', 'compute_incremental'): ('get_custom_handlers', 'HX-021'), ('CustomHandle', 'apply_event'): ('get_custom_handlers', 'HX-022'),
    ('RealDictionaryHandle', 'compute_full'): ('get_dictionary_compute', 'HX-007'), ('RealDictionaryHandle', 'compute_incremental'): ('get_dictionary_incremental', 'HX-008'),
    ('TransformHandle', 'resolve_target_ids'): ('get_transform_event_target', 'HX-018'), ('RecordStateMachineHandle', 'resolve_target_ids'): ('get_state_target', 'HX-014'),
    ('StateMachineHandle', 'resolve_target_ids'): ('get_state_target', 'HX-014')}
TRAIT = {'resolve_target_ids': 'HX-066', 'compute_full': 'HX-067', 'compute_incremental': 'HX-068', 'compute_batch_incremental': 'HX-069', 'apply_event': 'HX-070'}
CLOSED = f'借出的一份与原来的同一个属主，用完即关闭（`ComputationContext::lend`，{fn("ComputationContext::lend", "runtime")}）'

# --- the four things of contract 1 C 「计算族保留行的依据（D-19）」, for the rows that lend the context they are given (cycle-55/lane-c-a3-r2-acceptor, card 2)
DOC, P1, P2 = 'docs/write-surface-closure/', 'evidence/cycle-54/lane-a/p1/p1.txt', 'evidence/cycle-54/lane-a/b3/p2-probes.tsv'
pop = open(DOC + 'population.md', encoding='utf-8').read()
WRITES = {m[2]: int(m[1]) for m in re.finditer(r'^\| TR-(\d+) \| [^|]* \| `ComputationContext::(\w+)` \|', pop, re.M) if 145 <= int(m[1]) <= 162}
assert sorted(WRITES.values()) == list(range(145, 163))
guarded = {m[1] for m in re.finditer(r'^GUARDED\t\S+\tComputationContext::(\w+)\t', open(DOC + P1, encoding='utf-8').read(), re.M)}
assert guarded - set(WRITES) == {'advance_external_process_fence'} and set(WRITES) <= guarded, guarded ^ set(WRITES)
public = [l for l in open('src/runtime/pkg.generated.mbti', encoding='utf-8') if l.startswith('pub ') and 'fn ComputationContext::' in l]
capped = sorted(WRITES[m[1]] for l in public if (m := re.search(r'ComputationContext::(\w+)\(', l)) and m[1] in WRITES and '@kernel.Cap' in l)
assert capped == [147, 158]
KINDS = ['EntityRows', 'RelationLinks', 'RecordColumns', 'GroupHost', 'GlobalValue', 'InternalState', 'Timer']
probes = {tuple(l.split('\t')[:2]) for l in open(DOC + P2, encoding='utf-8') if l[0] != '#'}
assert all((k, x) in probes for k in KINDS for x in ('refused', 'accepted'))
a3 = [l for l in pop.split('\n') if '步 A3；' in l]                         # where an owner comes from: the sentence of batch A3; appendix F: that of its rows that hand on the context
OWNER = {re.search(r'属主是上下文的私有字段（.*?两个入口带 `@kernel\.Cap`（[^）]*）。', l)[0] for l in a3}
NINE = {re.search(r'生命周期后果：[^。]*。', l)[0] for l in a3 if '把 `ComputationContext` 交给应用的代码' in l}
assert len(OWNER) == len(NINE) == 1 and len(re.findall(r'SW-\d+|`\w+_in_tx`', min(NINE))) == 9, (len(OWNER), NINE)
OWNER = min(OWNER)
assert OWNER.startswith('属主是上下文的私有字段')
FOUR = ('计算族保留行的依据（D-19），说的是经借出的上下文做的写：到达的写声明是上下文的写方法 TR-145 至 TR-162，P1 都列为 GUARDED（`' + P1 + '`）；其中 TR-147、TR-158 带能力，应用的代码不能直接调，把上下文转给自己造的内建 handle 才到得了。'
        '属主就是参数里的上下文的属主，' + OWNER[len('属主'):] + 'P2 覆盖规则许可的七种请求（' + '、'.join(f'`{k}`' for k in KINDS) + '），每一种都有拒绝与接受的探针（`' + P2 + '`）。' + min(NINE))
ASIDE = '应用的代码不能直接调，'
assert FOUR.count(ASIDE) == 1
groups = collections.OrderedDict((g, []) for g in ('lend', 'plan', 'map', 'rerun', 'hook'))


def basis(w):
    sym, at = w
    k, d = at, nw.D[at]
    to = {nw.handed(nw.D[x]['text'], m.start()) for x in {nw.around(s) for s in up[w]} for m in re.finditer(r'@kernel\.Cap::mint\(\)', nw.D[x]['text'])}
    if to == {'register_engine_hook'}:
        more = '它另以 `register_pii_erasure_hook` 登记同一份，这一句不带能力。' if d['ty'] == 'OutboxEngine' else ''
        return 'hook', '不到达汇点，不交出句柄：把引擎自己的一份副本登记到参数里的控制器。方法体里有一处铸造能力。签名不含 `@kernel.Cap`', (
            f'能力交给 `Controller::register_engine_hook`（HX-209，{fn("Controller::register_engine_hook", "runtime")}）：' + sites(w, 'register_engine_hook') + '。登记的是引擎自己的一份副本，schema 换成与这个控制器的 schema 核对过的（`EngineSchema::attached_to`，' + fn("EngineSchema::attached_to", "async_computations") + '）。'
            + more + '控制器由调用方给，能力不交给它。引擎此后在钩子方法里做的写归各钩子方法的行，本行不做。' + NOTHING + BACK(k))
    if d['n'] == 'plan_incremental':
        get = {'CustomHandle': 'get_custom_handlers', 'RealDictionaryHandle': 'get_dictionary_incremental'}[d['ty']]
        assert 'Context' not in nw.signature(k)
        return 'plan', '不到达汇点，不交出句柄，也不收句柄：只由事件算出增量计划。上溯到它是因为它取的回调已包着 `lend`。签名不含 `@kernel.Cap`', (
            f'本行的参数里没有上下文，也没有存储与事务（`{nw.signature(k)}`）。上溯经过它，是因为它用 `ComputationCallbacks::{get}`（{fn("ComputationCallbacks::" + get, "computations")}）取登记的回调，那里把收上下文的回调各包一层，层里才铸造能力交给 `lend`（'
            + sites(w, 'lend') + '）。' + ('本行只调其中的 `plan_incremental` 一个，它不收上下文，取出时也没有包' if d['ty'] == 'CustomHandle' else '本行只看有没有登记增量的回调，不调它；调的计划回调（`ComputationCallbacks::get_dictionary_plan`，' + fn('ComputationCallbacks::get_dictionary_plan', 'computations') + '）不收上下文')
            + '；所以本行运行时不铸造能力，也没有把什么借出去。' + NOTHING + BACK(k))
    if 'lend' in to:
        both = 'table_map' in to
        reach = '不到达汇点：把参数里的上下文借给' + ('被包的 handle 的同名方法' if d['ty'] == 'PinnedHandle' else '应用登记的回调') + ('，另取内核的映射来查' if both else '') + '。签名不含 `@kernel.Cap`'
        if d['ty'] == 'PinnedHandle':
            t = ('能力交给 `ComputationContext::lend`（HX-205）：' + sites(w, 'lend') + f'。上下文是参数里的，只借给它所包的 handle 的同名方法；{CLOSED}。那个方法经上下文做的写归它自己的行：应用实现的归 {TRAIT[d["n"]]}，内建的归各 handle 的行。')
        else:
            get, row = CALLBACK[d['ty'], d['n']]
            t = ('能力交给 `ComputationContext::lend`（HX-205）：' + sites(w, 'lend') + f'，在 `ComputationCallbacks::{get}`（{fn("ComputationCallbacks::" + get, "computations")}）给回调包的一层里。上下文是参数里的，只借给按名字登记的那个回调；{CLOSED}。回调经它做的写归 {row}。')
            if both:
                t += '能力另交给 `ComputationContext::table_map`（HX-208），' + MAP(w)
        return 'lend', reach, t + (FOUR.replace(ASIDE, '被包的是内建 handle 时由它自己调；' + ASIDE) if d['ty'] == 'PinnedHandle' else FOUR) + (THROUGH if both else NOTHING) + BACK(k)
    assert to == {'table_map'}, (w, to)
    via = 'ERStorage::table_map`（HX-207）' if d['pkg'] in ('src/runtime', 'src/migration') else 'ComputationContext::table_map`（HX-208）'
    t = f'能力交给 `{via}，' + MAP(w)
    reach = '不到达汇点，不交出句柄：只读，取内核的映射来查。签名不含 `@kernel.Cap`'
    if sym == 'Controller::rerun_post_commit':
        reach = '不到达汇点：取内核的映射来查，再把 `PostCommitContext` 交给应用登记的回调。签名不含 `@kernel.Cap`'
        body = nw.D[next(x for x in nw.D if nw.name(x) == 'Controller::run_post_commit_handlers')]
        call = body['line'] + body['text'][:body['text'].index('(entry.handler)(pc_ctx)')].count('\n')
        t += (f'它另运行登记的提交后回调（`Controller::run_post_commit_handlers`，{fn("Controller::run_post_commit_handlers", "runtime")}），把 `PostCommitContext` 交给它们（`src/runtime/post_commit.mbt:{call}`）。这个上下文的存储、driver 与控制器是私有字段；'
              '它能写的公开方法是 `dispatch`、`dispatch_event_source` 与 `erase_subject`，回调调它们所做的写归 TR-142、TR-143、TR-144，登记回调的是 HX-057。它们都不收能力，也不把能力交给回调。')
        return 'rerun', reach, t + NOTHING.replace('本行没有写', '本行自己没有写') + BACK(k)
    if sym == 'Controller::rerun_create_mutation_side_effects':
        reach = '不到达汇点：取内核的映射来查，再把只能读的 `SideEffectContext` 交给应用登记的副作用函数。签名不含 `@kernel.Cap`'
        t += f'它另运行登记的副作用函数（`Controller::run_record_mutation_side_effects`，{fn("Controller::run_record_mutation_side_effects", "runtime")}），交给它们的 `SideEffectContext` 只有读方法，存储与 driver 是私有字段。'
    if d['n'] == 'lock_records':
        t += '它给选中的行加锁，用的是带行锁的查询（`ERStorage::find_in_tx`），不改行。'
    if d['ty'] == 'RealTimeHandle':
        t += f'读自己的内部状态之前另问一次规则（`ComputationContext::authorize_write`，{fn("ComputationContext::authorize_write", "runtime")}），能力在那里交给 `authorize_computation_write`（' + fn('authorize_computation_write', 'runtime') + '），它只比较；问过之后只读。'
    if d['n'] == 'before_setup':
        t += ('不经存储发出的语句都是查询：读清单表（`load_migration_manifest`，' + fn('load_migration_manifest', 'migration') + '）与库的目录（`introspect_database_catalog`，' + fn('introspect_database_catalog', 'migration') + '；`resolve_pg_regtype`，' + fn('resolve_pg_regtype', 'migration') +
              '），用的 driver 是参数里的。它只在内存里记下自己的结果（`last_error`、`last_mode`）。')
        return 'map', reach, t + NOTHING.replace('也没有不经存储发出的语句', '不经存储发出的语句都不写') + BACK(k)
    if d['n'] == 'effective_update_old_record_policy':
        t += '它另问登记的 handle 与钩子各自声明了什么（`target`、依赖的来源、`requires_full_old_record`），不交给它们上下文、存储或映射。'
    return 'map', reach, t + (THROUGH if 'HX-208' in via else NOTHING) + BACK(k)


for w in nw.rows():
    g, reach, b = basis(w)
    groups[g].append((w, reach, HEAD + b + TAIL))
n, out = FIRST, []
for g, rs in groups.items():
    for (sym, at), reach, b in rs:
        cells = [f'HX-{n}', '契约 1 B (7) 上溯报出、两个人口文件里都没有的公开函数（账本 N-256 (4)），M-04 第 (8) 步补行', f'`{sym}`', place(at), reach, '由声明驱动的框架写', b]
        assert not any(re.search(r'(?<!\\)\|', c) for c in cells), cells
        out.append('| ' + ' | '.join(cells) + ' |')
        n += 1
assert len(out) == 54
NAMES = dict(lend='把上下文借出（`lend`）', plan='只算计划，借出的一层不运行', map='只取内核的映射来查（`table_map`）', rerun='取映射，另把 `PostCommitContext` 交给应用的回调', hook='把引擎登记到控制器（`register_engine_hook`）')
i = FIRST
for g, rs in groups.items():
    print(f'{NAMES[g]}: {len(rs)} rows, HX-{i} to HX-{i + len(rs) - 1}, one judgement')
    i += len(rs)
if sys.argv[2:] == ['write']:
    t = open(ADD, encoding='utf-8').read().split('\n')
    t = [l for l in t if not re.match(r'\| HX-(\d+) ', l) or not FIRST <= int(re.match(r'\| HX-(\d+) ', l)[1]) < FIRST + len(out)]
    j = next(x for x, l in enumerate(t) if l.startswith(f'| HX-{FIRST - 1} '))
    open(ADD, 'w', encoding='utf-8').write('\n'.join(t[:j + 1] + out + t[j + 1:]))
else:
    print('\n'.join(out))
