# M-04 step (8), the rows batch A3 left (ledger N-256, N-262): HX-066 to HX-070, HX-076, TR-072, AD-009. None had been adjudicated. Positions are
# those of 3292a25a. The texts rest on none of the shared conditions of section 1 (viii).
_A = '裁定：第 55 圈，位置取自 3292a25。'
_D = '`evidence/cycle-55/lane-b-t3/'
_E = '（M-04 第 (8) 步，批次 A3 留下的 8 行；命令输出 ' + _D + 'premises.txt`，探针 ' + _D + 'probe.txt`）'
_CLS = '由声明驱动的框架写'
_G = 'T7'
_PR, _SC, _WA, _MB = 'src/runtime/protocol.mbt', 'src/runtime/scheduler.mbt', 'src/runtime/write_authorization.mbt', 'src/runtime/pkg.generated.mbti'
_HD, _SQ = 'src/async_computations/handle.mbt', 'src/computations/scoped_sequence.mbt'

_P1 = '`evidence/cycle-54/lane-a/p1/p1.txt`'
_P2 = '`evidence/cycle-54/lane-a/b3/p2-probes.tsv`'
_BYCTX = '按设计契约 1 C 类「只交出句柄、自身不到达写汇点的行」一条，照被交出的上下文还剩的写归类。'

# What the holder of a lent context can write, by which declarations, under which rule.
_WRITES = (
    f'上下文不带能力的写方法有十六个（premises.txt 第 3 节），归 TR-145、TR-146、TR-148 至 TR-157、TR-159 至 TR-162；P1 把它们都列为 GUARDED（{_P1}，位置见 premises.txt 第 5 节）：'
    f'写之前以上下文的属主问规则 `authorize_computation_write`（`{_WA}:163`），不符即抛错。'
    f'规则许可的是：目标实体的行（`:216`），其中外键列与归别的声明的列不许可（`:222`）；目标关系的连接（`:228`），其中归别的声明的列不许可（`:235`），外键存在实体上的关系，写的是那一行的外键列；两处都除开许可手填的序列列（`:181`）；目标的各列（`:239`）；目标的字典项（`:296`）；'
    f'这个计算自己的内部状态（`:298`）与计时器（`:302`）；绑定声明了 `auto_create_host` 时宿主实体的行（`:257`、`:263`）。'
    f'最后一种要经 `ensure_group_host_by_key`（`{_MB}:229`），写内部状态另有 `set_internal_state`（`:245`），两个都带 `@kernel.Cap`，应用不能直接调；应用把收到的上下文转给内建的 handle 时，由后者调用（`src/computations/agg_common.mbt:2268`、`:2328`、`:2928`），同样先问规则。宿主实体的行，'
    '规则查的仍是属主的绑定有没有这条声明（探针 tv5：有则建行，没有则拒绝）。'
    f'`schedule_timer` 问过规则（`{_PR}:609`）之后把事务与上下文交给登记的每个 `RuntimeHook::on_schedule_timer`，钩子在那里做的写归 HX-077。')
_OWNER = (
    f'属主是上下文的私有字段（`{_PR}:169`），借出的与原来的同一个属主（`ComputationContext::lend`，`:292`）；%s取自 handle 的 id 与目标（`ComputationOwner::of_handle`，`{_WA}:23`；%s）。'
    f'这两样在解析 handle 时对照 schema 的绑定固定下来：工厂交回的 handle，目标要与绑定声明的相同，绑定是 `RecordStateMachine` 时还可以报声明的属主列里的一组（`ComputationRegistry::build_handle_from_binding`，`{_PR}:1928`、`:1930`、`:1933`、`:1943`）；'
    f'经 `register_declared_handle` 登记的，要求 schema 在它报的目标上有异步计算的绑定（`:2203`、`:2212`）；不经声明直接登记 handle 的两个入口、造调度器的两个入口与 `ComputationContext::new` 都带 `@kernel.Cap`（`{_MB}:302`、`:441`、`:734`、`:735`、`:240`）。')
_AT_S = f'`{_SC}:1703`、`:1938`、`:2063`'
_AT_M = '`src/migration/recompute_executor.mbt:4085`，`src/migration/keyset_batch.mbt:1593`、`:1690`'
_KINDS = f'P2 覆盖规则许可的这七种请求，每一种都有拒绝与接受的探针（{_P2}）。'
_AFTER = ('生命周期后果：附录 F SW-013、SW-015、SW-027、SW-036、SW-039、`insert_entity_row_in_tx`、`insert_relation_link_in_tx`、`upsert_entity_row_by_key_in_tx`、`ensure_entity_row_by_key_in_tx` '
          '各行「由声明决定」的全部对象。')
_PA = ('声明以内核读到的 schema 为准（D-11）；它编译之后仍可改，登记为 OOS-09。'
       '写哪个对象、哪几列、哪种变更由声明与源码静态确定，按 P-1 口径 (a) 成立。不带前提。')
_INNER = '内建的三种极值 handle 另把收到的上下文原样转给内层的 handle（`src/computations/extremum.mbt:%s`、`:%s`、`:%s`）。'
_KEEP = 'P-4 补充结论二定：有属主校验的写方法保留并归本类。'


def _method(name, line, lent, calls, after, probe, migration=False):
    owner = _OWNER % (('调度器与迁移运行它时，属主', _AT_S + '；' + _AT_M) if migration else ('调度器运行它时，属主', _AT_S))
    return (_A + _E + f'本行是开放 trait `ComputationHandle` 的方法（`{_MB}:{line}`），由应用实现，声明自己没有语句。参数里的句柄只有计算上下文 `ComputationContext`，没有事务连接、driver 与存储。'
            + _BYCTX + f'内核经 `PinnedHandle` 的同名方法把上下文借给它（`{_PR}:{lent}`），方法返回后借出的上下文不能再用（探针 {probe}）。' + calls + after
            + '经参数能做的写都走这个上下文。' + _WRITES + owner + _KINDS + _AFTER + _KEEP + _PA)


_OUT = '交回的 `ComputationOutput` 由内核应用，归 OV-001 至 OV-006 各行。'
GROUPS += [('M-04 第 (8) 步：批次 A3 随组裁定留下的 8 行', _G, _D + '`（逐行语义裁定，位置取自 3292a25a）', '无：都不改源码', 4)]

ROWS.update({
    'HX-066': (_G, 'trait ComputationHandle::resolve_target_ids', _CLS, _method('resolve_target_ids', 899, 2057,
        f'内核运行 handle 时的调用处有一处，在调度器的 `resolve_target_hosts`（`{_SC}:1312`），目标是一列或几列时才调。' + _INNER % ('2327', '2474', '2624'),
        '它交回一批宿主 id，内核去掉空串与重复的，再逐个处理这些宿主：id 选定行，不选定表与列；没有这个 id 的行时，按输出写目标的一步不写，也不建行（探针 tv2）。它们也作宿主 id 交给钩子：计划交回 `IncrementalPlan::Async` 时（`src/runtime/scheduler.mbt:2223`、`:2230`），与应用输出时；异步引擎以它定任务行属于哪个宿主，那里的写归 TR-008、TR-009，应用的钩子的写归 HX-063、HX-064、HX-076。', 'tv1a、tv1b、tv1d')),
    'HX-067': (_G, 'trait ComputationHandle::compute_full', _CLS, _method('compute_full', 900, 2064,
        f'内核运行 handle 时的调用处，在调度器有十处（`{_SC}:1715`、`:1744`、`:1790`、`:1810`、`:1969`、`:2026`、`:2246`、`:2267`、`:2299`、`:2323`），在迁移有四处（`src/migration/recompute_executor.mbt:4108`、`:4154`，`src/migration/keyset_batch.mbt:1595`、`:1698`）；宿主 id 由内核给。' + _INNER % ('2336', '2483', '2633'),
        _OUT, 'tv1b', migration=True)),
    'HX-068': (_G, 'trait ComputationHandle::compute_incremental', _CLS, _method('compute_incremental', 901, 2077,
        f'内核运行 handle 时的调用处有一处，在调度器（`{_SC}:2294`）；宿主 id 取自 HX-066 交回的，目标不是列时没有。' + _INNER % ('2347', '2494', '2644'), _OUT, 'tv1a、tv1e')),
    'HX-069': (_G, 'trait ComputationHandle::compute_batch_incremental', _CLS, _method('compute_batch_incremental', 902, 2089,
        f'调用处有一处，在调度器（`{_SC}:2185`）。',
        f'它交回一个布尔值，不带行、列与值：为真时，内核以它这次写下的各个事件的记录 id 通知异步钩子（`{_SC}:2192`），不再逐个事件处理，通知里的写归 TR-008 与 HX-063；为假时照常逐个事件处理。缺省实现交回假（`{_PR}:1665`）。'
        '它原来还返回事件，那一半已随 M-04 第 (5b) 步删去，只剩交出上下文。', 'tv1c')),
    'HX-070': (_G, 'trait ComputationHandle::apply_event', _CLS, _method('apply_event', 903, 2102,
        f'调用处有一处，在调度器（`{_SC}:2318`），handle 是按事件计算的一种时才调；宿主 id 取自 HX-066 交回的，目标不是列时没有。', _OUT, 'tv1d')),
    'HX-076': (_G, 'trait RuntimeHook::on_async_scheduled', _CLS,
        _A + _E + f'本行是开放 trait `RuntimeHook` 的方法（`{_MB}:929`），由钩子实现，声明自己没有语句。参数里的句柄只有计算上下文 `ComputationContext`；HX-063 至 HX-065、HX-071、HX-072、HX-075 交出的是事务连接，本行没有，也没有 driver 与存储。' + _BYCTX +
        f'应用用不带能力的 `register_hook`（`:449`）登记钩子；带 `@kernel.Cap` 的 `register_engine_hook`（`:448`）由内核自己的三个引擎用，它们的这个方法都是空的（`src/async_computations/outbox.mbt:2395`、`src/async_computations/external_process.mbt:1611`、`src/async_computations/scheduled_trigger.mbt:1486`）。'
        f'内核在 `tell_async_scheduled` 里把正在运行的那个计算的上下文借给每个钩子（`{_SC}:1535`），到这里的途径有两条：计算交回 `ComputationOutput::AsyncScheduled`（`:1566`），与计划交回 `IncrementalPlan::Async`（`:2220`、`:2223`）；探针 tv3 两条都走过，许可与拒绝的相同。'
        '计算的 id、目标、宿主 id 与载荷是给钩子看的值，目标与载荷各是一份副本；钩子没有返回值，返回后借出的上下文不能再用（探针 tv3）。'
        f'它写下的事件在全部钩子返回之后由内核收下（`:1567`、`:2227`）。钩子的写归本行，不归 OV-005（账本 N-256 (3)）；经参数能做的写都走这个上下文。'
        + _WRITES + _OWNER % ('调度器运行这个计算时，属主', _AT_S) + _KINDS + _AFTER + _KEEP + _PA),
    'TR-072': (_G, 'reserve_sequence_range', _CLS,
        _A + _E + f'本行（`{_SQ}:2387`；根门面重导出 `src/facade.mbt:423`）为一条序列预留一段号。设计契约 1「区间预留」一条与账本 N-46 点名它：给的规格须等于 schema 里声明的那一条，否则在写之前失败关闭，写入以那条声明为属主。'
        '规格有两种来源。(1) 调用方给的：用来归一化范围键、核对个数，并与声明的比较。'
        f'(2) schema 里声明的：`owner_of_declared_sequence`（`{_SQ}:2405`）在控制器自己的 schema 里找规格与给的完全相等的绑定（`ComputationOwner::of_sequence`，`{_WA}:31`），找不到即在开事务之前抛错（探针 tv6：步长不同、名字没有声明的都被拒，计数器不变）；找到的绑定就是属主。'
        f'`allocate_steps_in_tx_for_spec` 在读写之前再比一次（`{_SQ}:2110`、`:2111`），此后写入所用的起点、步长与播种的来处只取声明的一份。'
        f'写有两处，都在这个函数里：给新范围播种（`atomic_compare_and_set_internal_state`，`:2161`，TR-148）与加上这一段（`atomic_increment_internal_state`，`:2174`，TR-149）；P1 把这两个方法列为 GUARDED（{_P1}）。'
        f'两处都先以这个属主问规则 `authorize_computation_write`（`{_WA}:163`），请求种类是 `InternalState`（`:298`），键的命名空间是声明的序列名（`:77`）；P2 对它有拒绝与接受的探针（{_P2}）。'
        '写集：`_RealDictionary_` 里这条序列在一个范围的计数器一行，附录 F SW-003、SW-009 两行，没有由声明决定的别的对象。调用方定的是哪个范围与预留几个。'
        f'存储与事务都取自给的控制器（`{_SQ}:2404`、`:2406`）；TR-071 另收调用方的存储与 driver。' + _PA),
    'AD-009': (_G, 'execute_compute_outcome_in_tx', _CLS,
        _A + _E + f'本行（`{_HD}:314`–`:379`）是包内私有函数，把异步定义的 `compute` 交回的结果换成 `ComputationOutput`；调用处有两处，在 `AsyncComputationHandle` 的 `compute_full` 与 `compute_incremental` 里（`:541`、`:555`）。'
        f'它用到定义自报的 id 四次（`:326`、`:336`、`:345`、`:358`），id 都只进报错的文字：三次作 `apply_return_result_in_tx` 的 `computation`，到 `output_write_error`（`{_WA}:340`）；一次作借出上下文时的名字。所以 id 不定写到哪里（探针 tv4a：定义的 id 与绑定的不同，写的仍是声明的目标）；内部状态、计时器与任务行用的是解析 handle 时固定的 id（`{_PR}:2212`），即绑定的 id（同一探针：状态的键在绑定的 id 之下）。'
        f'写到哪里由两样定。(1) 定义的目标 `def.target`：整批替换实体的行时是删全部行、再逐行新建（`{_HD}:139`、`:141`，归 TR-154、TR-151），替换关系的连接时是逐对删、再逐条建（`:161`、`:168`，归 TR-157、TR-155）。'
        f'(2) 上下文的属主：这四个方法写之前以它问规则 `authorize_computation_write`（`{_WA}:163`），定义的目标不是属主的目标即拒绝（`:216`、`:228`；探针 tv4b）；P1 把四个都列为 GUARDED（{_P1}）。'
        f'`async_return` 收到借出的上下文（`{_HD}:345`），它经上下文做的写归上下文的各写方法，问的是同一个属主。其余的分支不写，只换成输出交回，归 OV-001 与 OV-003 至 OV-005；异步一支另定下新鲜度键（`{_HD}:368`），它是值。'
        + _OWNER % ('运行这个 handle 时，属主', _AT_S + '；' + _AT_M) +
        f'P2 覆盖请求种类 `EntityRows` 与 `RelationLinks`，各有拒绝与接受的探针（{_P2}）。生命周期后果：附录 F SW-027、`insert_entity_row_in_tx`、`insert_relation_link_in_tx` 各行「由声明决定」的全部对象。' + _PA),
})
