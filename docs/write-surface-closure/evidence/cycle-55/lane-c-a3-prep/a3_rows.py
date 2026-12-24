#!/usr/bin/env python3
# Batch A3 on the target commit: which rows go with a group, which are left to be read one by one and why, and the generator input of the first.
# It runs b3/b3.py for its verdicts and its tables, and adds what those tables do not show: the callbacks a method lends its context to.
# Nothing is decided by row number. A row is left when
#   * b3.py does not give it the verdict B3, or it is no longer in the list of batches.py;
#   * a stop it reaches asks for `ProcessFence`, a write no computation owns;
#   * it is a method of an open trait (what is written there is the code of whoever implements it);
#   * it is given a controller, a storage, a driver or a transaction: whose they are has to be said, and it opens the transaction itself;
#   * it is a place where the id of an asynchronous definition is used (rows AD): what the id decides is another question;
#   * a stop it reaches has no wording here, or a declaration the wording paraphrases has changed since it was read (wording.tsv, owner-sites.txt).
# Every position is looked up on the target by the text of its line; a text that is not there exactly once stops the command.
# usage (repository root, src/ = target, tables of derive-m4.sh in place):
#   python3 -B a3_rows.py <target, 7 characters> <cycle> <tables dir> <work dir> <planned ids file> <out dir>
# writes c55-a3.py, a3-additions.tsv, a3-rows.txt, a3-left.txt, a3-appendix-f.tsv, a3-via.txt, a3-hosts.txt into <out dir>
import contextlib, io, os, re, sys
E = 'docs/write-surface-closure/evidence'
O = f'{E}/cycle-54/lane-a'
target, cycle, T, work, planned, out = sys.argv[1:7]
planned = open(planned).read().split()
os.makedirs(out, exist_ok=True)
batch = next(l for l in open(f'{O}/population/batches.tsv', encoding='utf-8') if l.startswith('A3 ')).rstrip('\n').split('\t')[6].split()
rows = sorted(set(planned) | set(batch))
idsf = os.path.join(work, 'a3-ids.txt')
open(idsf, 'w').write('\n'.join(rows) + '\n')
buf, argv = io.StringIO(), sys.argv
sys.argv = ['b3.py', target, T, work, idsf]
b3 = {'__file__': f'{O}/b3/b3.py', '__name__': 'b3'}
with contextlib.redirect_stdout(buf):
    exec(compile(open(b3['__file__'], encoding='utf-8').read(), b3['__file__'], 'exec'), b3)
sys.argv = argv
decls, by_key, walk, entry, pop, new, sinks = (b3[k] for k in ('decls', 'by_key', 'walk', 'entry', 'pop', 'new', 'sinks'))
verdict = {f[0]: f for f in (l.split('\t') for l in buf.getvalue().split('\n')) if re.match(r'^[A-Z]{2}-\d+$', f[0])}
for l in buf.getvalue().split('\n'):
    if l.startswith('# condition'):
        print(l)
RT, WA, AS, CP = 'src/runtime/protocol.mbt', 'src/runtime/write_authorization.mbt', 'src/async_computations/engine.mbt', 'src/computations'


# --- is the wording still about the same text? what uses a changed declaration -> the declaration
HERE = os.path.dirname(os.path.abspath(__file__))
carry, changed, norm = b3['c'], {}, {}
for l in open(f'{HERE}/wording.tsv', encoding='utf-8'):
    if l.strip() and l[0] != '#':
        p, k, rev, use = l.rstrip('\n').split('\t')
        for t in (rev, target):
            if t not in norm:
                norm[t] = carry.materialise(os.getcwd(), t, work, 'full', [])[2]
        (a, e1), (b, e2) = (carry.text_of(norm[t], ('mbt', p, k, False)) for t in (rev, target))
        assert not e1, (k, rev, e1)
        if e2 or a != b:
            changed.setdefault(use, []).append(k.split(' ', 1)[1])
part_c = lambda x: re.sub(r':\d+(-\d+)?', ':n', re.sub(r'(?m)^[0-9a-f]{7}:', '', re.search(r'^## C\. .*?(?=^## D\. |\Z)', x, re.S | re.M).group(0))).strip()
if part_c(open(f'{HERE}/owner-sites.txt', encoding='utf-8').read()) != part_c(open(f'{O}/f15/f15-lists-{target}.txt', encoding='utf-8').read()):
    changed.setdefault('all', []).append('owner-sites.txt')
print('declarations the wording rests on that have changed since it was read: ' + ('; '.join(f'{u}: {" ".join(v)}' for u, v in changed.items()) or 'none'))


def at(path, rx):
    hit = [n for n, l in enumerate(new.lines(path), 1) if re.search(rx, l)]
    assert len(hit) == 1, f'{path}: {rx!r} is there {len(hit)} times'
    return f'`{path}:{hit[0]}`'


def decl(pkg, key):
    k = by_key[(pkg, key)]
    assert len(k) == 1, (pkg, key, k)
    return f'`{k[0]}`'


def span(k):
    f, n = k.rsplit(':', 1)
    return f'`{k}`–`:{int(n) + len(decls[k][1].rstrip().split(chr(10))) - 1}`'


# --- the callbacks a declaration lends its context to: calls followed by name inside its package
LEND = re.compile(r'\b(lend_to|lend_to_definition)\(')
methods = {}
for (p, key), v in by_key.items():
    m = re.match(r'^fn (\w+)::(\w+)$', key)
    if m:
        methods.setdefault((p, m.group(2)), []).extend(v)


def own(k):
    m = re.match(r'^(?:fn (\w+)::|impl \w+ for (\w+) )', decls[k][0])
    return m and (m.group(1) or m.group(2))


def callees(k):
    p, body = os.path.dirname(k.rsplit(':', 1)[0]), re.sub(r'//.*', '', decls[k][1].split('\n', 1)[-1])
    res = set()
    for m in re.finditer(r'(?:(\w+)::|(self\.|\.)|(?<![\w@.:]))([a-z_]\w*)\(', body):
        ty, dot, n = m.groups()
        if dot == 'self.' and by_key.get((p, f'fn {own(k)}::{n}')):
            ty = own(k)
        res |= set(by_key.get((p, f'fn {ty}::{n}'), ()) if ty else methods.get((p, n), ()) if dot else by_key.get((p, f'fn {n}'), ()))
    return res


def lends(entries):
    """declarations that lend the context on, reached from the entries -> the entry-to-there path"""
    path, st, res = {k: (k,) for k in entries}, list(entries), {}
    while st:
        k = st.pop(0)
        if LEND.search(decls[k][1].split('\n', 1)[-1]):
            res[k] = path[k]
        for x in sorted(callees(k)):
            if x not in path:
                path[x] = path[k] + (x,)
                st.append(x)
    return res


def outer(k):
    return decls[k][0].split(' ', 1)[1].replace(' for ', ' ').split(' :: ')[-1].strip('`')


# --- wording. {m}: the methods reached, with their positions
CC = 'fn ComputationContext::'
KIND = {
    'EntityRows': ('create_owned_entity update_owned_entity upsert_owned_entity_by_key delete_owned_entity', '目标实体的行', at(WA, r'^\s+\(EntityRows\(entity~, columns~\), Some\('),
                   '表是属主的目标；哪几行、哪几列与取值由计算的代码定，不属于这个实体的列、外键列、归别的声明的列不许可（许可手填的序列列除外，它的值随新行给）'),
    'RelationLinks': ('create_owned_relation update_owned_relation_by_id delete_owned_relation', '目标关系的连接', at(WA, r'^\s+RelationLinks\(relation~, columns~\),$'),
                      '关系是属主的目标；哪几条、两端、哪几列与取值由计算的代码定，不属于这条关系的列、归别的声明的列不许可（许可手填的序列列除外，它的值随新连接给）；外键存在实体上的关系，写的是那一行的外键列'),
    'RecordColumns': ('update_owned_property atomic_delta_owned compare_and_set_owned compare_and_set_relation_owned', '已有的行上属主目标的列', at(WA, r'^\s+\(RecordColumns\(record~, columns~\), target\)'),
                      '表与许可的列是属主的目标；哪一行、目标是几列时写其中哪几列、取值由计算的代码定'),
    'GlobalValue': ('set_owned_global_value', '`_RealDictionary_` 里目标字典项的一行', at(WA, r'^\s+\(GlobalValue\(key~\), Some\('), '键是属主的目标；值由计算的代码定'),
    'GroupHost': ('ensure_group_host_by_key', '宿主实体的行：没有给定键值的行时新建一行', at(WA, r'^\s+GroupHost\(entity~, key_columns~, columns~\),$'),
                  '绑定声明了 `auto_create_host` 才许可；表是属主的目标所在的实体，给出的列恰是绑定的 `KeyEquiJoin` 的宿主列；取值由计算的代码定'),
    'InternalState': ('set_internal_state lock_internal_state atomic_compare_and_set_internal_state atomic_increment_internal_state', '`_RealDictionary_` 里这个计算的内部状态',
                      at(WA, r'^\s+\(InternalState\(family~\), _\)'), '键的命名空间由 `state_namespace_owner`（' + decl('src/runtime', 'fn state_namespace_owner') + '）从属主得出；状态的种类、键的其余部分与值由计算的代码定'),
    'Timer': ('schedule_timer', '`_ScheduledTrigger_` 里这个计算的计时器', at(WA, r'^\s+\(Timer\(host_id=None\), Some'),
              '计算的 id 与记录名取自属主；名字、时间与载荷由计算的代码定，给不给宿主由规则按目标核对，哪一行由计算的代码定。请求连同这笔事务交给登记的每个钩子：内建的触发器引擎据它新建或更新表里的一行，或取消还在等的一行（`on_schedule_timer` ' + at('src/async_computations/scheduled_trigger.mbt', r'with fn on_schedule_timer\(') + '），应用登记的钩子也拿到这笔事务，它写什么由它的代码定'),
}
VERB = dict(create_owned_entity='新建', update_owned_entity='更新', upsert_owned_entity_by_key='按键新建或更新', delete_owned_entity='删除',
            create_owned_relation='新建', update_owned_relation_by_id='更新', delete_owned_relation='删除', update_owned_property='写一列', atomic_delta_owned='按增量更新',
            compare_and_set_owned='比较后更新实体的行', compare_and_set_relation_owned='比较后更新关系的行', set_owned_global_value='写入', ensure_group_host_by_key='新建',
            set_internal_state='写入', lock_internal_state='加锁，PostgreSQL 上没有这个键时先插入占位的一行', atomic_compare_and_set_internal_state='比较后写入', atomic_increment_internal_state='加上给定的数', schedule_timer='设定或取消')
CHECKS = {'get_internal_state', 'require_own_timer', 'own_timer'}        # stops that read or compare and write nothing
SEQ = {'atomic_compare_and_set_internal_state', 'atomic_increment_internal_state'}
ASK = '写之前以上下文的属主问规则 `authorize_computation_write`（' + decl('src/runtime', 'fn authorize_computation_write') + '，经 `authorize_write` ' + decl('src/runtime', 'fn ComputationContext::authorize_write') + '），不许可即抛错。'
OWNER = ('属主是上下文的私有字段（' + at(RT, r'^\s+priv active_owner : ComputationOwner\?') + '），取自 schema 的绑定：handle 的 id 与目标在解析时钉住（`PinnedHandle` ' + at(RT, r'^priv struct PinnedHandle\b') +
         '，`ComputationOwner::of_handle` ' + decl('src/runtime', 'fn ComputationOwner::of_handle') + '），异步定义先与 schema 核对（`admitted_entry` ' + decl('src/async_computations', 'fn AsyncComputationEngine::admitted_entry') +
         '），序列取声明它的绑定（`ComputationOwner::of_sequence` ' + decl('src/runtime', 'fn ComputationOwner::of_sequence') + '）；`ComputationContext::new` 与不对照声明就登记 handle 的两个入口带 `@kernel.Cap`（' + '、'.join(at('src/runtime/pkg.generated.mbti', x) for x in (
             r'^pub fn ComputationContext::new\(@kernel\.Cap', r'^pub fn ComputationRegistry::register_handle\(Self, @kernel\.Cap', r'^pub fn Controller::register_computation\(Self, @kernel\.Cap')) + '）。')
FOLLOWS = '行入口与存储随这笔写所做的改动由 schema 定，不在请求里，规则不核对，例如列的默认值，状态机的初始列，删除时连带的连接与依赖行（登记为 OOS-06）。'
FOLLOWED = {'create_owned_entity', 'upsert_owned_entity_by_key', 'delete_owned_entity', 'create_owned_relation', 'delete_owned_relation', 'ensure_group_host_by_key'}
CLASS = '能写哪张表、哪些列、作哪种变更由绑定与源码定，所以归「由声明驱动的框架写」（P-1 口径 (a)）。'
OUTPUT = ('调度器另把 handle 交回的输出写进目标，硬删除列为真时删除那一行，也先以同一个属主问规则（`apply_computation_output` ' + decl('src/runtime', 'fn apply_computation_output') + '，`hard_delete_host_in_tx` ' + decl('src/runtime', 'fn hard_delete_host_in_tx') +
          '）。应用输出时通知异步钩子：目标上有异步定义时，引擎在这个定义的任务表里新建一行，同一宿主的旧行先清掉宿主一列（`insert_pending_task_in_tx` ' + decl('src/async_computations', 'fn insert_pending_task_in_tx') +
          '），或删除还没有应用的行（`invalidate_unapplied_in_tx` ' + decl('src/async_computations', 'fn invalidate_unapplied_in_tx') + '），表由定义定，载荷由计算的代码定；宿主只在目标是一列或几列时有，取自 handle 的 `resolve_target_ids` 交回的，或是内核读到的行的 id。交回的是排入任务时，还把上下文借给登记的每个钩子（`tell_async_scheduled` ' + decl('src/runtime', 'fn tell_async_scheduled') + '）：应用的钩子能用它写这个计算能写的，属主与规则同一。')
# --- who gives the host id. `compute_incremental` and `apply_event` get only what `resolve_target_ids` of the handle gave, which is code of the computation. The host of
# `compute_full` the kernel takes from the rows it reads as well: at setup, for a new row and in a migration; and code of the application that hands its context on to a
# built-in handle gives it itself. So a row that stands for `compute_full` of a handle that keeps state by host does not say that the computation decides the host.
BY_CODE = {'InternalState': ('状态的种类、键的其余部分与值由计算的代码定',
                             '状态的种类与值由计算的代码定；键的其余部分也由它定，但其中的宿主，内核运行 handle 时取自 handle 的 `resolve_target_ids` 交回的，或是内核读到的行的 id，应用的代码自己把上下文转给 handle 时由那段代码给'),
           'Timer': ('给不给宿主由规则按目标核对，哪一行由计算的代码定', '给不给宿主由规则按目标核对；哪一行由名字与宿主定，宿主的来处同上')}
assert all(KIND[k][3].count(a) == 1 for k, (a, _) in BY_CODE.items())
slots = re.search(r'pub\(all\) enum InternalStateSlot \{(.*?)\n\}', '\n'.join(new.lines('src/storage/internal_state_key.mbt')), re.S)[1]
HOST_SLOT = re.compile(r'(?<!\w)(' + '|'.join(re.findall(r'(\w+)\([^)\n]*host_id~', slots)) + r')\((?:part=\w+, )?host_id~')


def host_by_kernel(ats):
    """the declarations `compute_full` reaches that keep state by host"""
    seen = {k for k in ats if decls[k][0].endswith(' :: compute_full')}
    st = list(seen)
    while st:
        for x in callees(st.pop()):
            if x not in seen and os.path.dirname(x.rsplit(':', 1)[0]) == CP:
                seen.add(x)
                st.append(x)
    return sorted(k for k in seen if HOST_SLOT.search(re.sub(r'//.*', '', decls[k][1].split('\n', 1)[-1])))


# --- P2: the request kinds of the writes the basis names, each with a refused and an accepted probe
ORDER = 'EntityRows RelationLinks RecordColumns GroupHost GlobalValue InternalState Timer'.split()      # as in the rule
assert set(ORDER) == set(KIND)
P2_AT = 'evidence/cycle-54/lane-a/b3/p2-probes.tsv'
sides = {}
for l in open(f'docs/write-surface-closure/{P2_AT}', encoding='utf-8'):
    if l[0] != '#':
        sides.setdefault(l.split('\t')[0], set()).add(l.split('\t')[1])
assert all(sides[k] == {'refused', 'accepted'} for k in KIND)


ONLY_COLUMN = re.compile(r'\bmatch target \{\s*(?:@runtime\.)?ComputationTarget::Property\([^)]*\) =>\s*\([^)]*\)\s*_ =>\s*raise\b')


def output_kinds(maker):
    """the kinds an output of the handle is asked as: a constructor that refuses every target but one column leaves no dictionary entry to write"""
    return ('RecordColumns',) if any(ONLY_COLUMN.search(decls[k][1]) for k in {maker} | callees(maker)) else ('RecordColumns', 'GlobalValue')


def p2(text, lent_on, output):
    """the kinds of the rule branches `text` cites; besides, for a write the text names without a branch: all of them for a context lent to a callback, `output`, those of an output"""
    kinds = [k for k in ORDER if '规则 ' + KIND[k][2] in text]
    rest = [k for k in ORDER if k not in kinds and (lent_on or k in output)]
    names = lambda ks: '、'.join(f'`{k}`' for k in ks)
    assert kinds
    return (f'P2 覆盖本行这些写的请求（{names(kinds)}），每一种都有拒绝与接受的探针（`{P2_AT}`）。' +
            ((f'借给回调的上下文另能写的（{names(rest)}）' if lent_on else f'调度器写输出时另问的（{names(rest)}）') + '也各有拒绝与接受的探针。' if rest else ''))


# --- appendix F of population.md: what each write method writes besides the record named. The row of a stop is read from the calls in its body.
F = {}
for l in open('docs/write-surface-closure/population.md', encoding='utf-8').read().split('\n## 附录 F.')[1].split('\n## 附录 G.')[0].split('\n'):
    x = b3['dp'].split_row(l) if l.startswith('| `') else []
    if len(x) == 8:
        F[x[0].strip('`').split('::')[-1]] = (x[1] if x[1].startswith('SW-') else f'`{x[0].strip("`")}`', not x[5].startswith('无'))
assert len(F) == 49 and F['delete_in_tx'][1] and not F['set_global_value_in_tx'][1], len(F)      # the column read is the one of the other objects
OUTSIDE_F = {'change_global_value_in_tx'}                                # HX-193: the row of the key and nothing else


def rows_f(*keys):
    """rows of appendix F the declarations write through -> {how it is cited: has it objects besides the record named}"""
    res = {}
    for k in keys:
        body, hit = re.sub(r'//.*', '', decls[k][1].split('\n', 1)[-1]), False
        for m in re.finditer(r'\b(?:self|ctx)\.storage\s*\.(\w+_in_tx)\(|(?<![\w.])((?:insert|upsert|ensure)_\w+_in_tx)\(', body):
            n = m[1] or m[2]
            if n in F:
                res[F[n][0]] = F[n][1]
            hit |= n in F or n in OUTSIDE_F
        assert hit or decls[k][0].endswith('::schedule_timer'), (decls[k][0], 'writes through nothing of appendix F')
    return res


def follows_f(stops, output, lent):
    ks = [k for k in (set(stops) | (set(ctx_stops) | set(via_stops) if lent else set())) if decls[k][0].split('::')[-1] not in CHECKS]
    if output:
        ks += [k for n in ('apply_record_patch_in_tx', 'hard_delete_host_in_tx') for k in by_key[('src/runtime', f'fn {n}')]]
    res = rows_f(*ks)
    more = sorted((r for r in res if res[r]), key=lambda r: r.replace('`', 'x'))
    named = more or sorted(res)
    assert named
    cite = '附录 F ' + '、'.join(named) + (' 各行' if len(named) > 1 else ' 行')
    return bool(more), named, '生命周期后果：' + (cite + '「由声明决定」的全部对象。' if more else '没有；' + cite + '除点名的记录外没有别的对象。')


# --- one branch the edges cannot see: they are by declaration. The definitions of src/async_computations write a value of their target
# themselves only when an answer comes back later; inside a dispatch a value is handed back and the scheduler writes it.
VALUE_ONLY = {'set_owned_global_value', 'update_owned_property'}


def not_taken(k_at, names):
    if not (VALUE_ONLY <= names and all(k.startswith('src/async_computations/') for k in k_at)):
        return set()
    seen, st = set(k_at), list(k_at)
    while st:
        for x in callees(st.pop()):
            if x not in seen:
                seen.add(x)
                st.append(x)
    apply, outcome = (by_key[('src/async_computations', f'fn {n}')][0] for n in ('apply_return_result_in_tx', 'execute_compute_outcome_in_tx'))
    using = {k for k in seen if k.startswith('src/async_computations/') and re.search(r'\.(' + '|'.join(VALUE_ONLY) + r')\(', decls[k][1])}
    calling = {k for k in seen if re.search(r'(?<![\w.])apply_return_result_in_tx\(', re.sub(r'//.*', '', decls[k][1].split('\n', 1)[-1]))}
    before, value = decls[apply][1].split('AsyncReturnApplyResult::Value(new_val) =>')
    assert using == {apply} and calling == {outcome} and not re.search('|'.join(VALUE_ONLY), before), (using, calling)
    t = decls[outcome][1]
    assert t.count('apply_return_result_in_tx(') == 3 and t.count('AsyncReturnApplyResult::Value(v) => @runtime.ComputationOutput::Value(v)') == 1 and t.count('AsyncReturnApplyResult::Value(') == 1
    return VALUE_ONLY


GONE = {'StateMutationFn', 'ComputationCallbacks::register_state_mutation'}   # design section 6 M-04 (5b), 「对人口行的作用」


def phrases(stops):
    """None when a stop has no wording."""
    names = {decls[k][0].split('::')[-1] for k in stops} - CHECKS
    known = {n for v in KIND.values() for n in v[0].split()}
    if not names or not names <= known:
        return None
    if names == SEQ:
        spec = at(f'{CP}/scoped_sequence.mbt', r'^\s+guard declared is Some\(spec\) && declared == Some\(given\)')
        return ('`_RealDictionary_` 里一条序列在一个范围内的计数器（' + '、'.join(f'`{n}` {decl("src/runtime", CC + n)} {VERB[n]}' for n in sorted(names)) + '；规则 ' + KIND['InternalState'][2] +
                '）：序列名、起点、步长与播种的来处取自属主的绑定所声明的序列，handle 的规格与它不同即抛错（' + spec + '）；范围由宿主行或调用方给的范围键定，个数是一个，预留区间时由调用方定。')
    res = []
    for ms, what, rule, who in KIND.values():
        hit = [n for n in ms.split() if n in names]
        if hit:
            res.append(f'{what}（' + '、'.join(f'`{n}` {decl("src/runtime", CC + n)} {VERB[n]}' for n in hit) + f'；规则 {rule}）：{who}')
    return ''.join(f'({n}) {p}。' for n, p in enumerate(res, 1)) if len(res) > 1 else res[0] + '。'


ctx_stops, _, _ = walk(b3['CTX'])
CTX_TEXT = phrases(ctx_stops)
CTX_KINDS = '、'.join(v[1].split('：')[0] for v in KIND.values() if {decls[k][0].split('::')[-1] for k in ctx_stops} & set(v[0].split()))

# --- what the code that is given a context reaches besides: it can make a built-in handle and hand the context on to it, and the methods of the handle
# mint the capability. Every type with a public constructor without a capability whose methods are those of a handle: the stops they reach and the context
# alone does not.
via, via_stops = [], {}
for t, ats in sorted(b3['HANDLES'].items()):
    made = [(f, l) for f in sorted(b3['mbti']) for l in b3['mbti'][f] if re.match(r'^pub (?:async )?fn ' + t + r'::\w+\(.*-> (Self|' + t + r')\b', l)]
    if not made or all('@kernel.Cap' in l for _, l in made):
        via.append((t, 'the application cannot make one', '-', '-'))
        continue
    s, x, o = walk(ats)
    assert not o and not x, (t, x, o)
    beyond = {k: v for k, v in s.items() if k not in ctx_stops}
    via_stops.update(beyond)
    via.append((t, ' '.join(sorted(re.match(r'^pub (?:async )?fn ([\w:]+)', l)[1] for _, l in made)), ' '.join(sorted(decls[k][0].split('::')[-1] for k in s if k in ctx_stops)) or '-',
                ' '.join(sorted(decls[k][0].split('::')[-1] for k in beyond)) or '-'))
for f in sorted(b3['mbti']):                                            # and the public functions that take a context themselves
    for l in b3['mbti'][f]:
        m = re.match(r'^pub (?:async )?fn (?!ComputationContext::)((?:\w+::)?\w+)\((.*)', l)
        if m and '@kernel.Cap' not in l and re.search(r'(?:^|, )(?:\w+~ : )?(?:@runtime\.)?ComputationContext(?:, |\) ->)', re.sub(r'async \([^()]*\)', '', m[2])):
            s, x, o = walk(by_key[(os.path.dirname(f), 'fn ' + m[1])])
            assert s and not x and not o and not set(s) - set(ctx_stops) - set(via_stops), (m[1], s, x, o)
            via.append((m[1], 'public function', ' '.join(sorted(decls[k][0].split('::')[-1] for k in s if k in ctx_stops)) or '-', '-'))
VIA = {decls[k][0].split('::')[-1] for k in via_stops}
assert VIA == {'ensure_group_host_by_key', 'set_internal_state'}, VIA
assert all('_cap : @kernel.Cap' in decls[k][1] for k in via_stops)
via_text = lambda who: (f'带能力的方法{who}不能直接调；{who}还可以造一个内建的 handle（构造函数不带能力），把上下文转给它的方法，由内建的 handle 调到的另有两个：`ensure_group_host_by_key`（' + decl('src/runtime', CC + 'ensure_group_host_by_key') +
                        '）写' + KIND['GroupHost'][1] + '（规则 ' + KIND['GroupHost'][2] + '；' + KIND['GroupHost'][3].split('；')[0] + '，表与列也由绑定定），`set_internal_state`（' + decl('src/runtime', CC + 'set_internal_state') + '）写' + KIND['InternalState'][1] +
                        '（规则 ' + KIND['InternalState'][2] + '）；属主还是原来的那一个，问的是同一条规则。')


def lent(res):
    if not res:
        return ''
    names = sorted({(outer(k), k) for k in res})
    given = lambda k: '、'.join(f'定义的 `{x}`' for x in sorted(set(re.findall(r'lend_to_definition\([^"]*"(\w+)"', decls[k][1]))))
    return ('途中把上下文借给应用的回调，借出的地方是 ' + '、'.join(f'`{n}`（`{k}`' + (f'，借给{given(k)}' if given(k) else '') + '）' for n, k in names) + '：回调能用上下文不带能力的写方法写' + CTX_KINDS + '，写哪些由回调定，属主与规则同一。' + via_text('回调'))


HEAD = f'裁定：第 {cycle} 圈，位置取自 {target}。（M-04 第 (8) 步 A3；命令输出 `evidence/cycle-54/lane-a/b3/b3.txt`、`evidence/cycle-55/lane-c-a3-prep/m4/a3-rows.txt`）'
HANDED = re.compile(r'\b(Controller|ERStorage|DatabaseDriver|TransactionConn)\b')
WHY = {'fence': '到达 `ProcessFence`：这处写没有计算属主，声明是外部过程，不是计算绑定（acceptance.md「口径」2）',
       'trait': '开放 trait 的方法：写什么由实现它的代码定，归类要单独说明（acceptance.md「口径」2）',
       'handed': '签名收控制器、存储、driver 或事务：两种来源都要说明（acceptance.md「口径」1），属主由它自己从给的规格找出',
       'id': '列入人口是因为用到异步定义的 id：id 在这里定不定写到哪里，要另外说明',
       'done': '已在第 (8) 步的别的批裁过',
       'wording': '到达的停止点里有一个没有写好的说法', 'batch': '不在 batches.py 的 A3 里：判为 B3，但归别的批'}
group, basis, left, facts, cites, hosts = {}, {}, {}, [], {}, []
for rid in rows:
    r, v = pop[rid], verdict[rid]
    sym = r['sym'].split('（')[0]
    kind, k_at, line = entry(r)
    stops, _, _ = walk(k_at)
    res = {} if kind == 'context' else lends(k_at)
    facts.append((rid, sym, v[1], kind, ','.join(sorted({decls[k][0].split('::')[-1] for k in stops})), ' | '.join(' > '.join(outer(x) for x in p) for p in sorted(res.values())) or '-'))
    head = decls[k_at[0]][1].split('{')[0] if kind == 'fn' and k_at else line
    never = not_taken(k_at, {decls[k][0].split('::')[-1] for k in stops}) if kind != 'context' else set()
    text = CTX_TEXT if kind == 'context' else phrases({k for k in stops if decls[k][0].split('::')[-1] not in never})
    if rid not in batch and r.get('cls', '未归类') != '未归类':
        left[rid] = WHY['done']
    elif v[1] != 'B3':
        left[rid] = 'b3.py：' + v[1] + ('，到达 ' + ' '.join(x for x in v[6:8] if x != '-') if v[1] == 'other-writes' else '')
    elif rid not in batch:
        left[rid] = WHY['batch']
    elif 'ProcessFence' in v[5].split(','):
        left[rid] = WHY['fence']
    elif sym.startswith('trait '):
        left[rid] = WHY['trait']
    elif HANDED.search(head):
        left[rid] = WHY['handed']
    elif rid.startswith('AD-'):
        left[rid] = WHY['id']
    elif text is None:
        left[rid] = WHY['wording']
    else:
        names = {decls[k][0].split('::')[-1] for k in stops} - CHECKS
        use = {'all'} | names | {k for k, v in KIND.items() if names & set(v[0].split())} | ({'handle'} if kind == 'handle' else set()) | ({'sequence'} if names == SEQ else set()) | ({'outcome'} if never else set())
        by_kernel = host_by_kernel(k_at) if kind != 'context' else []
        if by_kernel or kind == 'handle':
            use |= {'host'}
        if res or kind == 'context':
            use |= VIA | {'GroupHost', 'InternalState', 'via'}
        if res:                                          # the callback reaches every write method
            use |= {'lent'} | {decls[k][0].split('::')[-1] for k in ctx_stops} | {k for k, v in KIND.items() if {decls[x][0].split('::')[-1] for x in ctx_stops} & set(v[0].split())}
        moved = sorted({d for u in use for d in changed.get(u, ())})
        if moved:
            left[rid] = '说法所依据的声明变了，要重读：' + ' '.join(moved)
    if rid in left:
        continue
    names = {decls[k][0].split('::')[-1] for k in stops} - CHECKS
    more, cites[rid], LIFE = follows_f(stops, kind == 'handle', bool(res) or kind == 'context')
    cites[rid] = ('declared' if more else 'none', cites[rid])
    if by_kernel:
        assert BY_CODE['InternalState'][0] in text, rid
        for a, b in BY_CODE.values():
            text = text.replace(a, b)
    if by_kernel or kind == 'handle':
        hosts.append((rid, 'A' if kind == 'handle' else '-', 'B' if by_kernel else '-', 'C' if by_kernel and BY_CODE['Timer'][1] in text else '-', ' '.join(sorted({outer(k) for k in by_kernel})) or '-'))
    if kind == 'handle':
        src = b3['c'].mbti_source(new, r['loc'].rsplit(':', 1)[0], 'fn ' + sym) or []
        mk = [k for i in src if i[0] == 'mbt' for k in by_key[(i[1], i[2])]]
        assert len(mk) == 1, (rid, mk)
    LIFE = p2(text + (via_text('') if kind == 'context' else lent(res)), bool(res), output_kinds(mk[0]) if kind == 'handle' else ()) + LIFE
    if kind == 'context':
        g = 'A3 交出上下文'
        f, n = r['loc'].rsplit(':', 1)
        hit = [i for i, l in enumerate(b3['mbti'][f], 1) if l == line]
        if len(hit) != 1:                               # a field: the line inside its struct
            s = sym.split('.')[0]
            a = next(i for i, l in enumerate(b3['mbti'][f], 1) if re.match(r'^pub(\(all\))? struct ' + s + r'\b', l))
            hit = [next(i for i in hit if i > a)]
        body = (f'本行（`{f}:{hit[0]}`）自己不写，把 `ComputationContext` 交给应用的代码；归类按这段代码经它能做的写。它不带能力的写方法写这些：' + CTX_TEXT.replace('计算的代码', '这段代码') + via_text('这段代码') + ASK + FOLLOWS + LIFE + OWNER)
        if sym.replace('type ', '') in GONE:
            assert 'RecordMutationEvent]' not in line.split('->')[-1], (rid, line)
            body += '返回事件这一半已随 (5b) 删除。'
    elif kind == 'handle':
        g = 'A3 造 handle'
        s, x, o = walk(mk)
        assert not (s or x or o), (rid, 'the constructor reaches a write', s, x, o)
        body = f'本行（{span(mk[0])}）造一个 handle 交回，自己不写；归类按它运行时的写。它的方法经上下文写：' + text + lent(res) + ASK + OUTPUT + FOLLOWS + LIFE + OWNER
    else:
        g = ('A3 异步定义' if k_at[0].startswith('src/async_computations/') else 'A3 序列' if names == SEQ else 'A3 宿主行' if names == {'ensure_group_host_by_key'} else
             'A3 产出行与连接' if names & {'create_owned_entity', 'create_owned_relation', 'delete_owned_entity'} else 'A3 状态机与实时' if res else 'A3 聚合的状态与增量')
        given_ctx = '' if decls[k_at[0]][0].startswith('impl ') else ('上下文由调用方给。应用的代码手里的上下文是内核借给它的，属主是正在运行的那个计算；上下文没有属主，或属主的绑定没有声明这条序列，都在读写之前抛错。' if names == SEQ else None)
        assert given_ctx is not None, (rid, 'a public function that is given a context, without wording')
        body = f'本行（{span(k_at[0])}）经上下文写：' + text + lent(res) + ASK + (FOLLOWS if res or names & FOLLOWED else '') + LIFE + given_ctx + OWNER
    group[rid], basis[rid] = g, (sym, HEAD + body.replace('。。', '。') + CLASS)

order = ['A3 宿主行', 'A3 聚合的状态与增量', 'A3 状态机与实时', 'A3 产出行与连接', 'A3 序列', 'A3 异步定义', 'A3 造 handle', 'A3 交出上下文']
assert set(group.values()) <= set(order)
key = lambda i: (i.split('-')[0], int(i.split('-')[1]))
used = [g for g in order if g in group.values()]
with open(f'{out}/c55-a3.py', 'w', encoding='utf-8') as h:
    h.write(f'# M-04 step (8), batch A3: written by evidence/cycle-55/lane-c-a3-prep/a3_rows.py on {target}; not to be edited by hand.\n')
    h.write('GROUPS += [\n')
    for g in used:
        h.write('    ' + repr(('M-04 第 (8) 步 A3', g, '`evidence/cycle-54/lane-a/b3/b3.txt`（设计第 6 节分支 B3 的三个条件；`p1/p1.txt`、`b3/p2-run.txt`）',
                               '不随组的行与缘由见 `evidence/cycle-55/lane-c-a3-prep/m4/a3-left.txt`', 1)) + ',\n')
    h.write(']\nROWS.update({\n')
    for i in sorted((i for i in group if pop[i]['src'] != '附加'), key=key):
        h.write(f'    {i!r}: ({group[i]!r}, {basis[i][0]!r}, \'由声明驱动的框架写\',\n        {basis[i][1]!r}),\n')
    h.write('})\n')
# rows of population-additions.md: id TAB class TAB basis; a3.sh puts them into the row there
with open(f'{out}/a3-additions.tsv', 'w', encoding='utf-8') as h:
    for i in sorted((i for i in group if pop[i]['src'] == '附加'), key=key):
        h.write(f'{i}\t由声明驱动的框架写\t{basis[i][1]}\n')
with open(f'{out}/a3-rows.txt', 'w', encoding='utf-8') as h:
    h.write(f'# batch A3 on {target}: id, symbol, verdict of b3.py, what it stands for, stops reached (methods of ComputationContext), callbacks its context is lent to (path), group\n')
    for f in sorted(facts, key=lambda f: key(f[0])):
        h.write('\t'.join(f + (group.get(f[0], 'left'),)) + '\n')
with open(f'{out}/a3-appendix-f.tsv', 'w', encoding='utf-8') as h:
    for i in sorted(cites):
        h.write(f'{i}\t{cites[i][0]}\t{" ".join(cites[i][1]).replace("`", "")}\n')
with open(f'{out}/a3-via.txt', 'w', encoding='utf-8') as h:
    h.write(f'# built-in handles on {target}: type, public constructors without a capability, write methods of the context it reaches that need none, those that need one\n')
    for f in via:
        h.write('\t'.join(f) + '\n')
    h.write('# rows whose context comes to code of the application: ' + ' '.join(sorted((i for i, sym, v, kind, st, ln in facts if kind == 'context' or ln != '-'), key=key)) + '\n')
    h.write('# of the rows without an object besides the record named: ' + (' '.join(sorted(i for i, sym, v, kind, st, ln in facts if (kind == 'context' or ln != '-') and cites.get(i, ('',))[0] == 'none')) or 'none') + '\n')
with open(f'{out}/a3-hosts.txt', 'w', encoding='utf-8') as h:
    h.write(f'# rows on {target} that say where a host id comes from: id, A the task table, B internal state, C the timer, the declarations `compute_full` reaches that keep state by host\n')
    for f in sorted(hosts, key=lambda f: key(f[0])):
        h.write('\t'.join(f) + '\n')
with open(f'{out}/a3-left.txt', 'w', encoding='utf-8') as h:
    h.write(f'# rows of batch A3 left to be read one by one, on {target}\n')
    for i in sorted(left, key=key):
        h.write(f'{i}\t{pop[i]["sym"].split("（")[0]}\t{left[i]}\n')
print(f'planned {len(planned)}, in batches.py now {len(batch)}; with a group {len(group)} in {len(used)} groups, left {len(left)}')
for g in used:
    m = sorted((i for i in group if group[i] == g), key=key)
    print(f'  {g} {len(m)}: {" ".join(m)}')
print('  left: ' + ' '.join(sorted(left, key=key)))
gone = [i for i in planned if verdict[i][1] != 'B3']
print(f'planned rows that are not B3 any more: {len(gone)} {" ".join(gone)}')
sys.exit(0 if group else 1)
