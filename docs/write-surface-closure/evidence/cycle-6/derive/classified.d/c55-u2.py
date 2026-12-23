# M-04 step (8), step U2: what the acceptance of step U1 asked for (ledger N-261), then the seventh step (N-259 (6), N-260).
# Positions are those of 3292a25a (M4).
_NEW = '裁定：第 55 圈，位置取自 3292a25。'
_MB = 'src/runtime/pkg.generated.mbti'
_PR = 'src/runtime/protocol.mbt'
_WA = 'src/runtime/write_authorization.mbt'
_SC = 'src/runtime/scheduler.mbt'
_CO = 'src/runtime/controller.mbt'

# Part 1: HX-121 (card 1) and the words the acceptor struck out (evidence/cycle-55/lane-d-u1-acceptor/acceptance.md).
_EDITS = {
    'HX-121': [
        ('写有两处：回调经借来的上下文做的，', '经它的写：(1) 回调经借来的上下文做的，'),
        ('；内核应用交回的输出时做的（', '。(2) 内核应用交回的输出时做的（'),
        ('，归 OV 各行，另通知的异步钩子的写归 TR-008、TR-009、HX-063 与 HX-064。两处都先以',
         '，归 OV 各行；应用输出时另通知异步钩子，那里的写归 TR-008、TR-009、HX-063 与 HX-064。'
         '(3) 输出是 `AsyncScheduled`，或应用的 `plan_incremental` 回调交回 `IncrementalPlan::Async` 时，内核把以本计算为属主的上下文借给每个 `RuntimeHook` 的 `on_async_scheduled`（HX-076；`tell_async_scheduled`，`' + _SC + ':1536`），再通知异步钩子；'
         '后一种不经任何输出（`Scheduler::propagate_with_async_hooks`，`:2220`、`:2223`；探针 `evidence/cycle-55/lane-d-u1-acceptor/probe.txt` 的 za1）。钩子经借来的上下文做的写同 (1)，异步钩子的写归 TR-009 与 HX-064。经上下文做的与按输出做的都先以'),
        ('由登记的工厂交回的，目标要与绑定声明的相同，不同即抛错（`ComputationRegistry::build_handle_from_binding`，`' + _PR + ':1933`、`:1943`；探针 zu3）；',
         '由登记的工厂交回的（`ComputationRegistry::build_handle_from_binding`），目标与绑定声明的相同时固定成声明的（`' + _PR + ':1928`、`:1943`）；绑定是 `RecordStateMachine` 时，'
         '交回的 handle 还可以报同一记录上的另一组列，每一列要是绑定的列，或它的 spec 声明的属主列（状态列、`owned_properties` 与 `version_property`），内核按报出的这一组固定，'
         '所以这时写声明的哪几列由应用的 handle 选定（`:1930`；`state_machine_target`，`:1980`；同一份 probe.txt 的 za2）；其余抛错（`:1933`；探针 zu3）。'),
    ],
    'HX-123': [('写有两处：', '写：')],
    'HX-082': [('加闸，即归类栏的前提各行', '加闸，归类栏的前提各行')],
    'HX-083': [('加闸，即归类栏的前提各行', '加闸，归类栏的前提各行')],
}


def _edit(rid):
    def new(basis):
        assert basis.startswith(_NEW) and basis.count('裁定：第') == 1, rid
        for old, now in _EDITS[rid]:
            assert basis.count(old) == 1, (rid, old)
            basis = basis.replace(old, now)
        return basis
    return new


_U1 = ('本项关闭（处置：保留；前提：TR-122–TR-126、TR-133–TR-141、HX-053–HX-055、HX-059、HX-060、HX-116、HX-125、HX-127、HX-203、SC-031 的关闭，D-05，M-04）')
AGAIN = {_r: (_c, _edit(_r)) for _r, _c in (('HX-121', '由声明驱动的框架写'), ('HX-123', '由声明驱动的框架写'), ('HX-082', _U1), ('HX-083', _U1))}

# Part 2: the seventh step.
_D2 = '`evidence/cycle-55/lane-d-u2/'
_E2 = '（M-04 第 (8) 步 U2；命令输出 ' + _D2 + 'facts.txt`）'
_P2 = '（M-04 第 (8) 步 U2；命令输出 ' + _D2 + 'facts.txt`，探针 ' + _D2 + 'probe.txt`）'
_FW = '由声明驱动的框架写'
_OUT = '范围外并已登记'
_ST = 'src/storage/pkg.generated.mbti'
_ER = 'src/storage/er_storage.mbt'
_AM = 'src/async_computations/pkg.generated.mbti'
_HA = 'src/async_computations/handle.mbt'
_EN = 'src/async_computations/engine.mbt'
_BT = 'src/runtime/business_transaction.mbt'
_METHODS = 'TR-145、TR-146、TR-148 至 TR-157、TR-159 至 TR-162'
_END = '声明以内核读到的 schema 为准（D-11）；它编译之后仍可改，登记为 OOS-09。写哪个对象、哪几列、哪种变更由声明与源码静态确定，按 P-1 口径 (a) 成立。不带前提。'
_RULE = ('规则许可的是：目标实体的行（`' + _WA + ':216`）、目标关系的连接（`:228`）、目标的各列（`:239`；其中有硬删除属性时，输出把它置真即删去宿主的行）、目标的字典项（`:296`），'
         '绑定声明了 `auto_create_host` 时宿主实体的行（`:257`、`:263`），'
         '以及这个计算自己的内部状态（`:298`）与计时器（`:302`）。带 `@kernel.Cap` 的写方法 TR-147、TR-158，应用的代码不能直接调；把收到的上下文转给内建的 handle，由它调就到得了，写不写得成仍由这条规则管（`evidence/cycle-55/lane-d-u2/probe.txt` 的 vu7）。')
# How a handle of an asynchronous definition gets into the kernel (HX-084 here, HX-005 in c55-u3.py says the same).
_ASYNC_ROADS = ('经 `ComputationRegistry::register_declared_handle` 登记的（引擎挂接时走这一条），schema 在定义的目标上没有异步计算的绑定即抛错（`ComputationRegistry::resolve_schema_handles`，`' + _PR + ':2203`、`:2212`）；'
                '应用登记的工厂交回 `AsyncComputationHandle` 的，目标要与绑定声明的相同，绑定是 `RecordStateMachine` 时还可以报声明的属主列里的一组，其余抛错'
                '（`ComputationRegistry::build_handle_from_binding`，`:1928`、`:1930`、`:1933`、`:1943`），这一条不要求绑定是异步的（探针 vu3）。')

GROUPS += [('M-04 第 (8) 步 U2：还没有裁过的行（第二部分）', 'U2', '`evidence/cycle-55/lane-d-u2/`（逐行语义裁定，位置取自 3292a25a）', '无：都不改源码', 3)]
_G = 'U2'

_HOOK_END = '归类由参数里的 driver 定。原始 SQL 不因别的行关闭而改变，不带前提。'
_STORAGE_LEFT = ('`ERStorage` 的写方法、大对象存储的访问器都带 `@kernel.Cap`；不带能力而发非读语句的只有按 schema 建表的 `ERStorage::setup`（SN-007）与六个读方法的事务级会话设置（SN-001 至 SN-006；设计 D-18、OOS-14，不属于写面）（facts.txt 第 3 节）。'
                 '参数收 `ERStorage`、不带能力而会写的公开函数只有 TR-071 `ScopedSequenceHandle::reserve_sequence_range`（facts.txt 第 4 节），它写的是句柄的 schema 所声明的序列的计数器，没有声明的序列被拒绝（探针 vu4）。')

ROWS = {
    'HX-074': (_G, 'trait RuntimeHook::after_propagation_before_finalize', _OUT,
        _NEW + _P2 + '本行是开放 trait `RuntimeHook` 的方法（`' + _MB + ':926`），收一个 `ComputationContext` 与这一波的事件，交回事件的数组。应用用不带能力的 `Controller::register_hook`（`:449`）登记自己的实现；内核在传播的第一阶段调用它（`Controller::ask_phase1_hooks`，`' + _CO + ':3168`），上下文借到它返回为止（`:3163`）。'
        '不带能力的写方法经它写不出东西：这个上下文没有计算的属主（`ComputationContext::for_runtime_hook`，`' + _PR + ':257`），规则对没有属主的请求只许可推进外部过程的围栏（`authorize_computation_write`，`' + _WA + ':307`），这些方法逐个试过，都被拒绝（探针 vu1）。'
        '推进围栏的方法 TR-163 带 `@kernel.Cap`，应用不能直接调；把上下文连同自己造的事件转给外部过程引擎的公开钩子（TR-016），由它调就到得了：写的仍是声明的围栏列，哪一行、写成几随给的事件定（探针 vu6）。'
        '交回的事件由内核各复制一份（`detached_event`，`' + _CO + ':3172`），当作真的变更并入传播：交回一条没有对应行的 `Create`，下游的派生值就照它改变（探针 vu1）。这一情形登记为 OOS-23，它点了本方法的名；设计 D-13 (iii) 写明钩子不在那一条里。同一个钩子的 `before_commit`（HX-075）在同一个事务里拿到事务连接，本来就能执行任意 SQL，所以两样都不改变归类。不带前提。'),
    'HX-077': (_G, 'trait RuntimeHook::on_schedule_timer', _OUT,
        _NEW + _P2 + '本行是开放 trait `RuntimeHook` 的方法（`' + _MB + ':930`），参数里有内核的事务连接与一个 `ComputationContext`，不带能力。应用用 `Controller::register_hook`（`:449`）登记自己的实现；计算排计时器时，内核先问规则（`ComputationContext::schedule_timer`，`' + _PR + ':609`），再逐个调用登记的钩子（`:640`）。'
        '在这个事务连接上能执行任意 SQL，写哪张表、哪几列由应用选定，不经任何声明（探针 vu2）；这一情形登记为 OOS-03。'
        '上下文是从排计时器的那个计算借来的，属主相同（`ComputationContext::lend`，`:292`；`:637`），经它的写归 ' + _METHODS + '，都由规则管在那个计算的声明之内（探针 vu2）；带 `@kernel.Cap` 的写方法 TR-147、TR-158，应用的代码不能直接调；把收到的上下文转给内建的 handle，由它调就到得了，写不写得成仍由这条规则管（探针 vu7）。这些不改变归类。归类由参数里的事务连接定。原始 SQL 不因别的行关闭而改变，不带前提。'),
    'HX-084': (_G, 'AsyncComputationDef.async_return', _FW,
        _NEW + _P2 + '本行是异步定义里的一个回调（`AsyncComputationDef`，`src/async_computations/types.mbt:224`；`' + _AM + ':86`），由应用给，收一个 `AsyncReturnContext`（里面有计算上下文），交回 `AsyncReturnApplyResult`。归类按内核调用它时经它做的写。'
        '内核在两处调用它，都先把上下文借出（`lend_to_definition`，`' + _HA + ':295`）：`compute` 当场交回 `Resolved` 时，在运行 handle 的事务里（`execute_compute_outcome_in_tx`，`:345`）；应用一个异步任务的结果时（`AsyncComputationEngine::handle_async_return`，`' + _EN + ':1278`）。'
        '经它的写：(1) 它经借来的上下文做的，归上下文的各写方法 ' + _METHODS + '；(2) 内核按它交回的结果做的，归 OV-014 至 OV-016 与 OV-018。都先以上下文的属主问规则 `authorize_computation_write`（`' + _WA + ':163`），不符即抛错（探针 vu3；第二处见 `evidence/cycle-55/lane-d-a11/probe.txt` 的 za2）。'
        '属主的 id 与目标出自 schema 的绑定，与定义自报的 id 无关。第一处取运行的 handle 固定后的 id 与目标（`ComputationOwner::of_handle`，`:23`）：' + _ASYNC_ROADS + '第二处见 SC-006。'
        + _RULE + _END),
}

# Rows adjudicated before, whose premise had not landed then.
_SEQ = '剩下的写是建表与声明的序列的计数器，都由声明静态确定（P-1 口径 (a)）。'
_OWN = '调用方自己的 driver 上的原始 SQL 不经这个句柄（OOS-05）。'

# The last segment of the rows of the five guards, by itself.
_FIVE = ('TR-150', 'TR-152', 'TR-153', 'TR-154', 'TR-155', 'TR-156', 'TR-157')
_DROP = ('原依据的前提（各定属主来源加闸或钉住，D-04、D-11、D-12）里，本行要用的部分已经落地，依据是下面引的代码，上文列的定属主位置各行另行裁定：',
         '上文的位置与守卫的名字是旧提交上的；现在五个守卫已并为一条规则。')
_FK = '原依据的另一个前提是设计 D-13 (iv) 的修复，即外键列不能由计算写，它也已落地：规则拒绝外键列（`' + _WA + ':222`）。'


def _last(rid):
    def new(basis):
        _, mark, seg = basis.rpartition('裁定：第 55 圈，位置取自 ')
        assert mark and seg[:9] in ('87702f6。（', '3292a25。（'), rid
        seg = _NEW + seg[8:]
        for old in _DROP:
            assert seg.count(old) == 1, (rid, old)
            seg = seg.replace(old, '')
        i, tail = seg.index('属主出自 schema 的声明（D-11、D-12）'), 'schema 里没有完全相同的声明就没有属主。'
        assert seg.count(tail) == 1, rid
        seg = seg[:i] + _OWNER + seg[seg.index(tail) + len(tail):]
        for short, full in (('`authorize_write`，`:363`', '`ComputationContext::authorize_write`，`:363`'), ('由 `report_write` 记下', '由 `ComputationContext::report_write` 记下'), ('（`take_settled_values`，', '（`ComputationContext::take_settled_values`，')):
            seg = seg.replace(short, full)
        assert seg.count(_FK) == (rid in ('TR-152', 'TR-153')), rid
        seg = seg.replace(_FK, '')
        assert seg.endswith('不再带前提。'), rid
        seg = seg[:-len('不再带前提。')] + '不带前提。'
        assert not any(w in seg for w in ('上文', '原依据', '守卫')), rid
        return seg
    return new


_OWNER = ('属主出自 schema 的声明（D-11、D-12），全部定属主位置见 `evidence/cycle-55/lane-d-r4/owner-sites.txt`：上下文的属主是私有字段（`ComputationContext`，`' + _PR + ':169`），由带 `@kernel.Cap` 的 `ComputationContext::new`（`:192`）与私有的 `ComputationContext::with_owner_scope`（`:270`）写入，两处都存自己的副本，另两个私有构造写 `None`（`ComputationContext::with_full_old_record_entities`，`:232`；`ComputationContext::for_runtime_hook`，`:257`）；'
          '从一个上下文派生出借用的一个的 `ComputationContext::lend`（`:292`）也带能力，借用的与原来的同一个属主；调度器与迁移传入 `ComputationOwner::of_handle`（`' + _WA + ':23`），handle 出自 `ComputationRegistry::resolve_schema_handles`（`' + _PR + ':2185`），id 与目标钉住（`ComputationRegistry::build_handle_from_binding`，`:1943`；`:2212`、`:2228`），不经声明而直接登记 handle 的两个入口 `ComputationRegistry::register_handle`、`Controller::register_computation` 带 `@kernel.Cap`（`' + _MB + ':302`、`:441`）；'
          '异步引擎（`AsyncComputationEngine::handle_async_return`）先以控制器的 schema 核对定义的目标（`' + _EN + ':1073`），再取 schema 所声明的 id 与这个目标作属主（`:1074`）；序列的预留传入 `ComputationOwner::of_sequence`（`' + _WA + ':31`），schema 里没有完全相同的声明就没有属主。')


def _columns(at, first, ask, call, sw, method, written, extra=''):
    return (_NEW + '（M-04 第 (8) 步 U2；命令输出 ' + _D2 + 'facts.txt`；`evidence/cycle-54/lane-a/` 的 `p1/p1.txt` 与 `b3/p2-probes.tsv` 取自较早的提交）' + _OWNER
        + '本行（' + at + '）先' + first + '，以请求种类 `RecordColumns` 问规则（`:' + ask + '`），再调' + call + '。'
        '写入经设计 D-19 的授权规则 `authorize_computation_write`（`' + _WA + ':163`）：它拿请求与上下文属主的目标比较（`ComputationContext::authorize_write`，`:363`），不符即抛错，写不发生。规则在这一请求种类下要求每一列都是属主的目标在这个记录上的一列（`:239`、`:250`），空的列清单也被拒绝（`:247`）。'
        '属主的目标是 `Properties` 时，核对读它的列清单；这份清单是属主自己的一份（`ComputationTarget::owned_copy`，`' + _PR + ':1948`），应用手里的数组改了也不影响它。绑定是 `RecordStateMachine` 时，handle 可以报声明的属主列里的一组，属主的列就是这一组（`state_machine_target`，`:1980`）。'
        '目标的列要是记录上声明的标量属性，状态机的 spec 声明的属主列也一样，编译时核对（`find_declared_property_on_record`，`src/core/compile.mbt:66`；`validate_all_computation_bindings`，`:694`、`:728`、`:1096`、`:1106`、`:1142`），关系的外键列不在其中，所以附录 F 的 K4 在本行写不出来；P2 有以关系的外键列作补丁的一条，被拒绝。'
        '写集：' + written + '，附录 F ' + sw + ' 行；写哪一行、什么值由计算给出。' + extra +
        '事件由 `ComputationContext::report_write` 记下（`' + _PR + ':453`），不另写库。按 P-1 口径 (a) 写哪个对象、哪几列、哪种变更由声明静态确定。P1 的输出把本行列为 GUARDED（停在 `authorize_write`）；P2 覆盖请求种类 `RecordColumns`，拒绝与接受各有探针。已编译的 schema 值里可变的容器登记为 OOS-09。不带前提。')


_COND = '`expected_state`、`expected_version`、`expected_fence` 只作更新条件，不写列。'

# A text given as it is would be added to the old basis; these rows get a new one.
def _whole(text):
    return lambda _basis: text


_AGAIN = {
    'HX-001': (_FW, _NEW + _P2 + '本行是 `AsyncCleanupHookContext` 的公开字段（`' + _AM + ':61`）。`AsyncComputationEngine::cleanup_async_tasks`（TR-014）把这个上下文交给调用方传入的回调，字段里是控制器的 `ERStorage`（`cleanup_single_task_table_in_tx`，`' + _EN + ':1575`、`:1583`）；回调返回之后应用仍可留着它（探针 vu4）。它自己不写，归类按经这个句柄剩下的写。'
        + _STORAGE_LEFT + _SEQ + '同一上下文里的事务连接是 HX-002，它带来的原始 SQL 不经这个句柄。不带前提。'),
    'HX-080': (_FW, _NEW + _P2 + '本行（`' + _ER + ':27`；`' + _ST + ':323`）按调用方给的 schema 与方言新建一个 `ERStorage`，自己不发语句；句柄里没有 driver，用时由调用方给。归类按经这个句柄剩下的写。'
        + _STORAGE_LEFT + _SEQ + _OWN + '不带前提。'),
    'HX-081': (_FW, _NEW + _P2 + '本行（`' + _ER + ':73`；`' + _ST + ':339`）只转调 `ERStorage::new`（HX-080），另绑上调用方给的大对象存储，自己不发语句；句柄里没有 driver，用时由调用方给。归类按经这个句柄剩下的写。'
        + _STORAGE_LEFT + _SEQ + '调用方给的大对象存储，它自己本来就能写（OOS-12）。' + _OWN + '不带前提。'),
    'HX-078': (_OUT, _NEW + _E2 + '本行是开放 trait 的方法（`SetupAcceptanceHook`，`' + _MB + ':936`），参数里有内核自己的 `ERStorage` 与 `&DatabaseDriver`，不带能力；内核在建库时把两者交给应用的实现（`Controller::setup_with_mode`，`' + _CO + ':2262`）。'
        '应用在这个 driver 上能执行任意 SQL，写哪张表、哪几列由应用选定，不经任何声明；这一情形登记为 OOS-03，它点了本方法的名。'
        '经参数里的 `ERStorage` 剩下的写不改变归类：' + _STORAGE_LEFT.replace('（探针 vu4）', '（`evidence/cycle-55/lane-d-u2/probe.txt` 的 vu4）') + _HOOK_END),
    'TR-159': (_FW, _columns('`' + _PR + ':1356`–`:1396`', '把给的一列与值放进一个新的补丁', '1368',
        '一次写方法：记录是关系时按连接 id 调 `ERStorage::update_relation_by_id_in_tx`（`:1372`，SW-039），否则按 id 调 `ERStorage::update_in_tx`（`:1383`，SW-036）', 'SW-036 与 SW-039', '', '该记录按 id 的一行里声明的这一列', '这一列是硬删除属性时，置真也只写这一列，不删行（OOS-60）。')),
    'TR-160': (_FW, _columns('`' + _PR + ':1400`–`:1426`', '复制增量（`:1408`）', '1411',
        '一次 `ERStorage::atomic_delta_in_tx`（`:1414`，SW-006）', 'SW-006', '', '该实体按 id 的一行里声明的列，按给的增量相加，列取自 `deltas` 的键')),
    'TR-161': (_FW, _columns('`' + _PR + ':1431`–`:1463`', '复制补丁（`:1442`）', '1445',
        '一次 `ERStorage::compare_and_set_record_in_tx`（`:1448`，SW-013）', 'SW-013', '', '该实体按 id 的一行里声明的列，列取自补丁的键', _COND)),
    'TR-162': (_FW, _columns('`' + _PR + ':1468`–`:1498`', '复制补丁（`:1478`）', '1481',
        '一次 `ERStorage::compare_and_set_relation_in_tx`（`:1484`，SW-015）', 'SW-015', '', '该关系按连接 id 的一条连接里声明的列，列取自补丁的键', _COND)),
    'HX-052': ('内核跨包管道', _NEW + _E2 + '本行（`' + _PR + ':192`）按调用方给的存储、事务、时刻、钩子与属主造一个上下文交回，自己不写，也不拿属主对照任何声明。上下文的写方法都以这个属主问规则（`authorize_computation_write`，`' + _WA + ':163`），所以经它能写调用方选定的对象，写集不由声明定。'
        '它因包边界而公开：非测试的调用点在别的包里有三处，同包里有两处（facts.txt 第 5 节）。处置：依设计 D-04 加能力参数。签名带 `@kernel.Cap`（`' + _MB + ':240`）。作为定属主位置另成 SC-010 一行。'),
    'HX-085': ('交互之内的写（属第 2、3 项）', _NEW + _E2 + '本行（`' + _BT + ':349`–`:361`）只抛 `BusinessTransactionBoundary` 的 `Reentrant`（`:355`），从不调用回调 `_f`（`:352`），运行时什么也不交出；归类按签名上交出的类型 `BusinessTransactionScope` 剩下的写。'
        '它的控制器与事务是私有字段（`:140`、`:141`），模块之外造不出作用域，也取不出事务。公开方法 20 个，各调控制器与存储的什么见 facts.txt 第 6 节，到达写汇点的只有 `BusinessTransactionScope::dispatch`（`' + _MB + ':193`，TR-101）与转调它的 `BusinessTransactionScope::dispatch_internal`（`:194`，TR-100），两者按名字派发 schema 声明的交互；`with_savepoint` 见 HX-086。剩下的写是交互派发。不带前提。'),
    'HX-086': ('交互之内的写（属第 2、3 项）', _NEW + _E2 + '本行（`' + _BT + ':824`–`:885`）占用接收者（`:828`），在同一个事务里开一个保存点（`:836`），把一个新的 `BusinessTransactionScope` 交给回调（`:848`、`:862`）；失败或被取消时回滚到保存点（`:841`），再抛出。方法体没有写汇点的调用。'
        '交出的作用域与接收者是同一个事务、同一个控制器，公开方法相同，回调一结束就关闭（`:857`）。归类按它剩下的写：到达写汇点的公开方法（facts.txt 第 6 节）只有 `BusinessTransactionScope::dispatch`（`' + _MB + ':193`，TR-101）与转调它的 `BusinessTransactionScope::dispatch_internal`（`:194`，TR-100），两者按名字派发 schema 声明的交互。剩下的写是交互派发。不带前提。'),
}
AGAIN.update({_r: (_c, _whole(_t)) for _r, (_c, _t) in _AGAIN.items()})
AGAIN.update({_r: (_FW, _last(_r)) for _r in _FIVE})
