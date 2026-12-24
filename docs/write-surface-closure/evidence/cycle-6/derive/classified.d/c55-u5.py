# M-04 step (8), the gap of N-269 filled in one go (cycle 55, ledger N-269 (3)(4)(5)): every row a computation's writes pass through says which write
# declarations they reach (P1), whose binding the owner comes from, what P2 covers and which rows of appendix F follow. No basis gets a new position.
# The list and the rows left as they are, each with its reason: evidence/cycle-55/lane-d-u3/proposal.md.
_FW = '由声明驱动的框架写'
_P1 = '（`evidence/cycle-54/lane-a/p1/p1.txt`）'
_TSV = '每一种都有拒绝与接受的探针（`evidence/cycle-54/lane-a/b3/p2-probes.tsv`）。'
_F8 = 'SW-013、SW-015、SW-027、SW-036、SW-039、`insert_entity_row_in_tx`、`insert_relation_link_in_tx`、`upsert_entity_row_by_key_in_tx`'
_NINE = '生命周期后果：附录 F ' + _F8 + '、`ensure_entity_row_by_key_in_tx` 各行「由声明决定」的全部对象。'
_EIGHT = '生命周期后果：附录 F ' + _F8 + ' 各行「由声明决定」的全部对象。'
_SEVEN = ('P2 覆盖规则许可的七种请求（`EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer`），' + _TSV)
_SIX = ('P2 对这里许可的六种请求（`EntityRows`、`RelationLinks`、`RecordColumns`、`GlobalValue`、`InternalState`、`Timer`）各有拒绝与接受的探针，对 `GroupHost` 有拒绝的探针（`evidence/cycle-54/lane-a/b3/p2-probes.tsv`）；'
        '目标上要有异步计算的绑定，这样的绑定不能声明 `auto_create_host`，所以建宿主行总被拒绝。')
_CTX = '上下文的写方法 TR-145 至 TR-162'
_RUN = _CTX + '，与调度器按输出写目标的 `apply_computation_output`'
_BOTH = _RUN + '、迁移按输出写目标的 `write_computation_columns_in_tx` 与 `write_migration_scalar_value_in_tx`'
_HEAD = '计算族保留行的依据（D-19）：'


def _reach(what):
    return _HEAD + '到达的写声明是' + what + '，P1 都列为 GUARDED' + _P1 + '。'


# The rows a handle comes from, is chosen by, or runs through.
_ANY = _reach(_BOTH) + _SEVEN + _NINE                # the scheduler and a migration both run it
_SCHED = _reach(_RUN) + _SEVEN + _NINE               # only the scheduler runs it
_ASYNC = _reach(_RUN) + _SIX + _EIGHT                # an asynchronous binding is asked for; a migration does not run it

_LENT = _reach(_CTX) + _SEVEN + _NINE               # the row lends the context, what comes back is no write

# The rows an entry starts computations by: the writes of those computations.
_ENTRY = ('本行使计算运行，那些计算所做的写，依据同样照 D-19 写：到达的写声明是' + _RUN + '，P1 都列为 GUARDED' + _P1 + '；属主取自 schema 的绑定，handle 的来源归 SC-001 至 SC-003，上下文的属主归 %s。' + _SEVEN + _NINE)
_PROPAGATE = _ENTRY % 'SC-016 与 SC-017'
_INIT = _ENTRY % 'SC-015'
_SIM = ('模拟之内重算的计算所做的写，依据照 D-19 写：到达的写声明是' + _CTX + '，与 `rebuilt_computation_owner` 所定属主之下内核替计算写它的目标与内部键的各函数（TR-093 依据第 (4) 组），P1 都列为 GUARDED' + _P1
        + '；属主取自 schema 的绑定，上下文的归 SC-009。' + _SEVEN + '生命周期后果随事务一起回滚，附录 F 各行的对象一处不留，留下的是上面 (1)(2) 两样。')


def _vals(what, kinds, after):
    return _reach(what) + 'P2 覆盖 ' + kinds + '，' + (_TSV if '与' in kinds else _TSV.replace('每一种都', '')) + after


_OUT_BOTH = '调度器的 `apply_computation_output`，与迁移的 `write_computation_columns_in_tx`、`write_migration_scalar_value_in_tx`'
_VALUE_F = '生命周期后果：附录 F SW-027、SW-036、SW-039 三行「由声明决定」的全部对象；SW-034 除点名的记录外没有别的对象。'

_BEFORE = ('声明以内核读到的 schema 为准（D-11）', '声明编译之后仍可改，登记为 OOS-09。', '写哪张表、哪几列、哪种变更由声明与源码静态确定', '写哪个对象、哪几列、哪种变更由声明与源码静态确定', '不带前提。', '按 P-1 口径 (a) 保留。')


# Puts the text before the sentences every basis ends with.
def _tail(text):
    def new(basis):
        assert text not in basis
        for mark in _BEFORE:
            at = basis.rfind(mark)
            if at >= 0:
                return basis[:at] + text + basis[at:]
        raise AssertionError(basis[-200:])
    return new


def _swap(*pairs):
    def new(basis):
        for old, now in pairs:
            assert basis.count(old) == 1, old
            basis = basis.replace(old, now)
        return basis
    return new


def _after(old, text):
    return _swap((old, old + text))


AGAIN = {}
# Rows of population-additions.md, which no generator writes: evidence/cycle-55/lane-d-u3/additions.py puts them in.
ADDED = {}


def _put(ids, fn, cls=_FW, at=AGAIN):
    for r in ids.split():
        assert r not in at, r
        at[r] = (cls, fn)


_put('SC-003 SC-018 SC-019 SC-020 SC-021 SC-022 SC-023 SC-024 SC-025 SC-027 SC-028 SC-032 SC-033 SC-034 SC-035 SC-036 SC-039 SC-040 AD-010 OV-011', _tail(_ANY))
_put('AD-011 OV-012', _tail(_LENT))
_put('SC-001 SC-029 SC-030 SC-041 SC-042 OV-006', _tail(_SCHED))
_put('HX-167', _tail(_SCHED), at=ADDED)
_put('SC-004', _tail(_ASYNC))
_put('HX-140 HX-141', _tail(_ASYNC), at=ADDED)
_put('HX-145', _tail('属主取自 schema 的绑定（SC-004）。(2) 的 handle 所做的写，' + _ASYNC), at=ADDED)
_put('SC-007 SC-008 SC-009 SC-013 SC-014 SC-016 SC-017', _after('P2 对各种请求都有拒绝与接受的探针。', _NINE))
_put('SC-015', _after('P2 的八种请求都有拒绝与接受的探针。', _NINE))
# The rows of the step before that lend the context: they had P2 and appendix F, not the declarations.
_FIRST = 'P2 覆盖规则许可的这七种请求'
_put('HX-005 HX-084 HX-121', _swap((_FIRST, _reach(_BOTH) + _FIRST)))
_put('HX-123', _swap(('P2 覆盖这三样的请求', _reach(_RUN + '、迁移按输出写目标的 `write_migration_scalar_value_in_tx`') + 'P2 覆盖这三样的请求')))

_put('TR-014 TR-018 TR-019 TR-038 TR-112 TR-127 TR-132 TR-143 TR-164 AD-008', _tail(_PROPAGATE))
_put('TR-001 TR-096 TR-128 TR-129', _tail(_INIT))
_put('TR-086 TR-087', _tail(_SIM))
_put('TR-013', _tail('借给 `async_return` 的上下文能做的写，与按交回的变体做的写，都经' + _CTX + '，P1 都列为 GUARDED' + _P1 + '。' + _SIX + _EIGHT + _PROPAGATE.replace('本行使计算运行，那些计算', '传播使别的计算运行，它们')))
_put('TR-093', _after('没有调用方选定的列。', '第 (4) 组里内核替计算写属主的目标与内部键的各函数，与' + _CTX + '，P1 都列为 GUARDED' + _P1 + '。' + _SEVEN
     + '计算自己经上下文做的写，' + _NINE.replace('生命周期后果：', '后果是')))

_put('TR-145', _after('P2 覆盖请求种类 `Timer`，拒绝与接受各有探针。', '`_ScheduledTrigger_` 是框架表，附录 F 没有它的行。借给钩子的那一份上下文（HX-077）还能做这个计算的别的写：到达的写声明是'
     + _CTX + '，P1 都列为 GUARDED' + _P1 + '。' + _SEVEN + _NINE))
_TIMER = (_HEAD + '放行这两处写的 `ComputationContext::require_own_timer` 是 P1 的一个停点（`evidence/cycle-54/lane-a/b3/b3.txt`），两条语句所在的函数在它的排除表里' + _P1
          + '；P2 对 `Timer` 有拒绝与接受的探针（`evidence/cycle-54/lane-a/b3/p2-probes.tsv`）。生命周期后果：没有；写的是框架表，附录 F 没有它的行。')
_put('TR-036', _tail(_TIMER))
_put('HX-174', _tail(_TIMER), at=ADDED)

_put('OV-001 OV-007', _tail(_vals(_OUT_BOTH, '`RecordColumns` 与 `GlobalValue`', _VALUE_F)))
_put('OV-002', _swap(('P2 覆盖 `RecordColumns`', '两处的写声明 `apply_computation_output` 与 `write_computation_columns_in_tx`，P1 都列为 GUARDED。P2 覆盖 `RecordColumns`')))
_put('HX-122', _tail(_vals('调度器的 `apply_computation_output` 与迁移的 `write_computation_columns_in_tx`', '`RecordColumns`', '生命周期后果：附录 F SW-027、SW-036、SW-039 三行「由声明决定」的全部对象。')))
_put('OV-004 OV-013', _tail(_vals('迁移的 `write_computation_columns_in_tx` 与 `write_migration_scalar_value_in_tx`', '`RecordColumns`', '生命周期后果：附录 F SW-036、SW-039 两行「由声明决定」的全部对象。')))
_put('OV-014', _tail(_vals('上下文的 `ComputationContext::set_owned_global_value` 与 `ComputationContext::update_owned_property`，当场给出结果时是' + _OUT_BOTH, '`GlobalValue` 与 `RecordColumns`', '')))
_put('OV-008', _tail(_vals('上下文的 `ComputationContext::delete_owned_entity` 与 `ComputationContext::create_owned_entity`', '`EntityRows`', '生命周期后果：附录 F SW-027 与 `insert_entity_row_in_tx` 两行「由声明决定」的全部对象。')))
_put('OV-009', _tail(_vals('上下文的 `ComputationContext::delete_owned_relation` 与 `ComputationContext::create_owned_relation`', '`RelationLinks`', '生命周期后果：附录 F SW-029 与 `insert_relation_link_in_tx` 两行「由声明决定」的全部对象。')))
_put('OV-015', _tail(_vals('上下文的 `ComputationContext::delete_owned_entity` 与 `ComputationContext::create_owned_entity`', '`EntityRows`', '')))
_put('OV-016', _tail(_vals('上下文的 `ComputationContext::delete_owned_relation` 与 `ComputationContext::create_owned_relation`', '`RelationLinks`', '')))
_put('HX-230 HX-231', _tail('两处写所经的上下文写方法，P1 都列为 GUARDED' + _P1 + '；P2 对 `InternalState` 有拒绝与接受的探针（`evidence/cycle-54/lane-a/b3/p2-probes.tsv`）。'), at=ADDED)

# What takes an `ERStorage` without a capability and writes (counter-example zc1).
_put('HX-062 HX-073 HX-079', _swap(('别的公开函数里，参数收 `ERStorage` 而不带能力的有 TR-071 一个（`evidence/cycle-55/lane-c-a6a/consumers.txt`），归它自己的行。',
     '别的公开函数里，参数收 `ERStorage`、不带能力而会写的有 TR-071（`evidence/cycle-55/lane-c-a6a/consumers.txt`）；内核自己公开的 trait 实现里，这样的有 TR-015、TR-025、TR-035、TR-097，'
     '语句发在参数里的 driver 上，不经这个句柄（`evidence/cycle-55/lane-d-u2-acceptor/consumers-all.txt`，探针同处 `probe.txt` 的 zc1）；都归它们自己的行。')), '范围外并已登记')
