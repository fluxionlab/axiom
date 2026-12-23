# M-04 step (8), batch A1: the write methods of a computation's context, and the places that set a context's owner.
# Positions are those of 4219524. Left out, waiting for the asynchronous engine (evidence/cycle-55/lane-a/proposal.md): SC-006, TR-159 to TR-162.
_A = '裁定：第 55 圈，位置取自 4219524。'
_E = '（M-04 第 (8) 步 A1；命令输出在 `evidence/cycle-54/lane-a/`：`p1/p1.txt`、`f15/f15-lists-4219524.txt`、`b3/p2-probes.tsv` 与 `b3/p2-run.txt`）'
_CLS = '由声明驱动的框架写'
_G = 'A1'

# The rule, and where the owner of a context comes from, for the write methods.
_RULE = ('写入经设计 D-19 的授权规则 `authorize_computation_write`（`src/runtime/write_authorization.mbt:179`）：它拿请求与上下文属主的目标、已编译的 schema 比较（`authorize_write`，`:379`），不符即抛错，写不发生。已编译的 schema 值里可变的容器属已登记的 OOS-09，不在本行重述。')
_OWNER = ('属主出自 schema 的声明（D-11、D-12），`f15/f15-lists-4219524.txt` C 节列出全部定属主位置：上下文的属主是私有字段（`src/runtime/protocol.mbt:165`），'
          '由带 `@kernel.Cap` 的 `ComputationContext::new`（`:179`）与私有的 `with_owner_scope`（`:246`）写入，两处都存自己的副本，另两个私有构造写 `None`（`:215`、`:236`）；'
          '调度器与迁移传入 `ComputationOwner::of_handle`（`src/runtime/write_authorization.mbt:39`），handle 出自 `resolve_schema_handles`（`src/runtime/protocol.mbt:2012`），id 与目标钉住（`PinnedHandle`，`:1789`、`:2039`、`:2055`），'
          '不经声明而直接登记 handle 的两个入口带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:302`、`:441`）；'
          '异步引擎先以控制器的 schema 核对定义的目标（`src/async_computations/engine.mbt:1059`），再取 schema 所声明的 id 与这个目标作属主（`:1060`）；'
          '序列的预留传入 `ComputationOwner::of_sequence`（`src/runtime/write_authorization.mbt:47`），schema 里没有完全相同的声明就没有属主。')
# None of the rows below reads the column list of a `Properties` target.
_FIXED = '本行放行与否只看属主的{}，它是不可变的字符串，核对之后改不了；本行不读 `Properties` 目标的列清单。'
_PA = '按 P-1 口径 (a) 写哪个对象、哪种变更由声明静态确定，值由计算给出。'
_COPY = '请求里可变的部分在问规则之前取副本，问的与写的是同一份（D-19）。'
_EVENTS = '事件由 `report_write` 记下（`src/runtime/protocol.mbt:380`），不另写库。'
# Columns of rows and links. A sequence column that takes manual values is let through by the rule; what each method does with it is said in its row.
_COLS = ('列上规则另作两项限制：外键列一律拒绝（`src/runtime/write_authorization.mbt:238`），别的声明所有的列拒绝，唯一的例外是许可手填的序列列（`:197`）。'
         '所以附录 F 的 K4（字段或补丁里的外键列，由调用方选定、落在目标之外）在本行写不出来，P2 有专测外键列与别的计算所有的列的探针。')
_D13 = '原依据的另一个前提是设计 D-13 (iv) 的修复，即外键列不能由计算写，它也已落地：规则拒绝外键列（`src/runtime/write_authorization.mbt:238`）。'
_LINKS = '列上规则要求每一列都是该关系的列，并拒绝别的声明所有的列（`src/runtime/write_authorization.mbt:247`–`:254`），唯一的例外是许可手填的序列列（`:197`），{}。'
_ENTITY = '规则在请求种类 `EntityRows` 下要求属主的目标就是这个实体（`src/runtime/write_authorization.mbt:232`）。'
_RELATION = '规则在请求种类 `RelationLinks` 下要求属主的目标就是这条关系（`src/runtime/write_authorization.mbt:243`–`:246`）。'
_SETTLED = '许可手填的序列列另行取出（`take_settled_values`，`src/runtime/protocol.mbt:883`），不写进已有的行，只与它已有的值比较，不同即抛错（`require_settled_values`，`:902`）。'
_DONE = '原依据的前提（各定属主来源加闸或钉住，D-04、D-11、D-12）里，本行要用的部分已经落地，依据是下面引的代码，上文列的定属主位置各行另行裁定：'


def _state(pos, body, last):
    return (_A + _E + '本行（' + pos + '）先取键 `own_state_key(slot)`，' + body + _RULE +
            '`own_state_key`（`src/runtime/protocol.mbt:719`–`:730`）先以请求种类 `InternalState` 问规则（`:724`），再由 `state_namespace_owner`（`src/runtime/write_authorization.mbt:86`）得出命名空间：序列计数器是属主绑定所声明的序列名，其余种类是属主的 id；'
            '没有属主、或属主的绑定不是序列而要取计数器，都抛 `DerivedFieldWriteForbidden`。P1 的输出把本行列为 GUARDED（停在 `own_state_key`）。' + _OWNER + '本行放行与否看属主的 id，它是不可变的字符串，核对之后改不了；计数器一类再要求有一条序列绑定，它的目标的键与 id 都和属主相同（`:71`–`:75`）。目标里可变的只有 `Properties` 的列清单，而目标是 `Properties` 的绑定，声明的 id 就是绑定自己的 id（`:22`），`Schema::compile` 拒绝两条绑定用同一个 id（`src/core/compile.mbt:2611`）；所以列清单无论怎样，都得不出别的绑定的序列。' +
            '键由带标记的编码拼出（`src/storage/internal_state_key.mbt:262`），前缀含命名空间；调用方只选同一命名空间里的槽（`InternalStateSlot`，`:38`），选不到别的计算的状态，也选不到 schema 声明的全局键。' + last +
            'D-19「内部状态键、定时器与围栏」一条规定，对象由钉住的绑定求出的保持公开，本行属于这种，不加闸。P2 覆盖请求种类 `InternalState`，拒绝与接受各有探针。不带前提。')


def _rows(pos, body, sets, name, probe):
    return ('' + _A + _E + _DONE + _OWNER + _FIXED.format(name) + '上文的位置与守卫的名字是旧提交上的；现在五个守卫已并为一条规则。本行（' + pos + '）' + body + _RULE + sets + _EVENTS + _PA +
            'P1 的输出把本行列为 GUARDED（停在 `authorize_write`）；P2 覆盖请求种类 `' + probe + '`，拒绝与接受各有探针。不再带前提。')


GROUPS += [
    ('M-04 第 (8) 步 A1', _G,
     '`evidence/cycle-54/lane-a/` 下的 `p1/p1.txt`、`f15/f15-lists-4219524.txt`、`b3/p2-run.txt`（逐行语义裁定，不按共用条件成组）',
     '无：逐行裁定；另有 9 行（TR-071、TR-150 至 TR-157）是已锁定的行就地重裁，仍在各自原组，它们的归类以本批为准',
     18),
]

ROWS.update({
    'TR-145': (_G, 'ComputationContext::schedule_timer', _CLS,
        _A + _E + '本行（`src/runtime/protocol.mbt:506`–`:534`）自身不发写语句：先以请求种类 `Timer` 问规则（`:515`），再造一个请求，把它连同事务与上下文交给登记的每个钩子（`:531`–`:532`）。' + _RULE +
        '规则在这一种类下：目标是单个全局值的只能不给宿主，目标是一列或几列的必须给宿主，目标是实体或关系的两种都可以，没有属主的拒绝（`src/runtime/write_authorization.mbt:318`–`:322`、`:339`）。' + _OWNER + _FIXED.format(' id 与目标所在记录的名字') +
        '请求里定下是哪个计时器的三项都由属主求出：计算的 id（`src/runtime/protocol.mbt:518`）、触发键（`:519`–`:523`，由这个 id、名字与宿主编码，`src/storage/computation_timer_key.mbt:24`）与记录名（`src/runtime/protocol.mbt:524`）。'
        '框架里实现这个钩子方法的只有定时触发引擎，写在它的 `on_schedule_timer`（`src/async_computations/scheduled_trigger.mbt:1066`）：先用 `require_own_timer` 再核对一次请求属于这个上下文的计算（`:1073`；`src/runtime/protocol.mbt:541`），'
        '然后按触发键新建或改写一行（`src/async_computations/scheduled_trigger.mbt:1084`，语句在 `:386`），或把还在等待的那一行改为已取消（`:1076`，语句在 `:534`）。'
        '写集：框架表 `_ScheduledTrigger_` 中这个计算自己的计时器的一行，没有其它对象。调用方给的是名字、宿主 id、到期时刻、代次、载荷与是否取消，选的是自己的哪一个计时器、写什么值，选不到别的计算的计时器，也选不到声明的触发器。'
        '应用登记的钩子也会收到这个事务，它能执行任意 SQL 是开放 trait 交出事务（OOS-03），不由本行引起。'
        'D-19「内部状态键、定时器与围栏」一条规定，对象由钉住的绑定求出的保持公开，本行属于这种，不加闸。按 P-1 口径 (a) 成立。P1 的输出把本行列为 GUARDED（停在 `authorize_write`）；P2 覆盖请求种类 `Timer`，拒绝与接受各有探针。不带前提。'),
    'TR-146': (_G, 'ComputationContext::lock_internal_state', _CLS,
        _state('`src/runtime/protocol.mbt:749`–`:757`', '再调一次 `ERStorage::lock_global_key_in_tx`（`:754`，SW-032），没有别的写。',
               '写集：附录 F SW-032 行。PostgreSQL 上这个键还不存在时插入一行占位再加行锁，已有的行不改（`src/storage/global_state.mbt:325`–`:348`）；SQLite 上只读（`:350`）。调用方不给值。按 P-1 口径 (a) 写哪个对象由声明静态确定。')),
    'TR-149': (_G, 'ComputationContext::atomic_increment_internal_state', _CLS,
        _state('`src/runtime/protocol.mbt:800`–`:814`', '再调一次 `ERStorage::atomic_increment_global_in_tx`（`:806`，SW-009），没有别的写。',
               '写集：`_RealDictionary_` 中一个内部状态键的一行，附录 F SW-009 行，没有其它对象；增量由调用方给。按 P-1 口径 (a) 写哪个对象、哪种变更由声明静态确定。')),
    'TR-163': (_G, 'ComputationContext::advance_external_process_fence', '内核跨包管道',
        _A + _E + '本行（`src/runtime/protocol.mbt:1347`–`:1396`）把一个外部过程的宿主行上的围栏列写成调用方给的数。它先要求上下文许可推进围栏（`:1355`）：这个标志只有给运行期钩子用的上下文为真（`for_runtime_hook`，`:237`），计算的上下文都是假；'
        '再按调用方给的名字在已编译的 schema 里找外部过程的声明（`:1362`），找不到即抛错；然后以请求种类 `ProcessFence` 问规则（`:1376`），规则只在没有计算属主、且实体与列正是该过程所声明的宿主与围栏列时放行（`src/runtime/write_authorization.mbt:323`–`:334`）；'
        '最后调一次 `ERStorage::update_in_tx`（`src/runtime/protocol.mbt:1383`，SW-036）。写集：声明的宿主实体中 id 为调用方所给的一行，只有声明的围栏列这一列；补丁由本行自己造（`:1388`），没有调用方选定的列，所以附录 F SW-036 行的 K4、K5 都不出现。'
        '不归由声明驱动的框架写：实体与列由声明定，但写哪个过程、哪一行、写成几，都由调用方直接选定，没有钉住的绑定限住它；钩子的上下文没有计算属主，任何拿到它的钩子都能点名任一已声明的过程。'
        '按 D-19「内部状态键、定时器与围栏」一条，对象由调用方选定、又不由钉住的绑定求出的要加闸。非测试的调用方有一处，在另一个包：外部过程引擎的 `after_propagation_before_finalize`（`src/async_computations/external_process.mbt:1264`），按声明的触发条件推进。'
        '处置：依 D-19 该条加能力参数，已在 M-04 第 (6a) 步落地（`src/runtime/pkg.generated.mbti:216`），模块之外造不出 `@kernel.Cap`，不能调用。P1 的输出把本行列为 GUARDED（停在 `authorize_write`）；P2 覆盖请求种类 `ProcessFence`，拒绝与接受各有探针。不带前提。'),
    'SC-007': (_G, '定属主位置', _CLS, None),
    'SC-008': (_G, '定属主位置', _CLS, None),
    'SC-009': (_G, '定属主位置', _CLS, None),
    'SC-011': (_G, '定属主位置', _CLS,
        _A + _E + '本行在私有构造 `ComputationContext::with_full_old_record_entities` 里（`src/runtime/protocol.mbt:215`）：`active_owner: None`，围栏标志也是假（`:216`）。它自己不写；归类按这个上下文放行的写。'
        '没有属主时，规则对计算的各种请求一律拒绝，只有 `ProcessFence` 例外（`src/runtime/write_authorization.mbt:323`），而推进围栏的方法先查围栏标志（`src/runtime/protocol.mbt:1355`），在这个上下文上抛错。所以这个上下文本身一个写都不放行。'
        '唯一的调用方是 `Scheduler::propagate_with_async_hooks`（`src/runtime/scheduler.mbt:1841`），在那里它只用来派生定了属主的上下文，两处都经 `with_owner_scope`（`:1903`、`:2026`），本身不交给计算，也不交给钩子。'
        '派生之后放行的写由那两处所定的属主决定，属主取自钉住的 handle（`ComputationOwner::of_handle`，`src/runtime/write_authorization.mbt:39`），写哪些对象由绑定的声明确定，按 P-1 口径 (a) 成立。'
        '构造是包内私有的，模块之外到不了。没有属主时被拒的探针在 P2 的 `InternalState` 一组。不带前提。'),
    'SC-012': (_G, '定属主位置', _CLS,
        _A + _E + '本行在私有构造 `ComputationContext::for_runtime_hook` 里（`src/runtime/protocol.mbt:236`）：`active_owner: None`，并许可推进围栏（`:237`）。它自己不写；归类按这个上下文放行的写。'
        '两个调用方都在控制器的传播里（`src/runtime/controller.mbt:1699`、`:3035`），把它交给登记的每个钩子的 `after_propagation_before_finalize`，应用也能实现这个方法（开放 trait，`src/runtime/pkg.generated.mbti:926`）。'
        '没有属主，规则对计算的各种请求一律拒绝，内部状态与计时器也在内（`src/runtime/write_authorization.mbt:314`、`:339`）。放行的只有 `ProcessFence` 一种：已编译 schema 所声明的外部过程，它的宿主实体，它的围栏列（`:323`–`:334`）。'
        '发这个请求的是 `advance_external_process_fence`（`src/runtime/protocol.mbt:1347`），它带 `@kernel.Cap`，应用的钩子调不到，非测试的调用方是外部过程引擎（`src/async_computations/external_process.mbt:1264`）。'
        '所以经这个上下文写得到的对象与变更由 `ExternalProcessSpec` 的声明确定，按 P-1 口径 (a) 成立；应用的钩子经它的写方法提出的计算请求都被规则拒绝。钩子交回的事件由内核传播，不经这个上下文写。'
        'P2 有「钩子不为任何计算运行，取不到任何状态」一条，与 `ProcessFence` 的拒绝与接受。不带前提。'),
    'SC-013': (_G, '定属主位置', _CLS, None),
    'SC-014': (_G, '定属主位置', _CLS, None),
    'SC-016': (_G, '定属主位置', _CLS, None),
    'SC-017': (_G, '定属主位置', _CLS, None),
})

_PINNED = ('每个 handle 的 id 与目标在解析时钉住（`src/runtime/protocol.mbt:1789`、`:2039`、`:2055`），`of_handle` 读钉住的两个值并复制目标（`src/runtime/write_authorization.mbt:39`），'
           '上下文再存一份副本（`src/runtime/protocol.mbt:{}`），handle 自报的目标与绑定声明的不符即拒绝，唯一的例外是状态机可以报它的 spec 自己声明所有的列（`src/runtime/protocol.mbt:1772`–`:1788`、`:1810`），所以属主的目标不出声明；不经声明而直接登记 handle 的两个入口带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:302`、`:441`）。')
_PASSES = '这个上下文放行的写就是 P1 输出里各 GUARDED 声明的写，写集由属主的绑定决定，按 P-1 口径 (a) 成立；P2 对各种请求都有拒绝与接受的探针。不带前提。'


def _migration(where, call, owner, picked, private):
    return (_A + _E + '本行在 ' + where + '：`ComputationContext::new` 的 `active_owner` 取 `ComputationOwner::of_handle(handle)`（`' + call + '`、`' + owner + '`），给迁移重算这个计算用的上下文定属主。它自己不写；归类按这个上下文放行的写。'
            '`handle` 的来源：先由 schema 的绑定得出要重算的计算（`rebuilt_computation_owner`，`src/migration/computation_writes.mbt:5`），再按它的 id 从表里取（' + picked + '）；'
            '这张表由 `Controller::resolved_handles` 的结果填成（`src/migration/recompute_executor.mbt:2907`、`:2919`），后者就是 `resolve_schema_handles`（`src/runtime/controller.mbt:1527`）。' + _PINNED.format('193') +
            '所在函数是包内私有的（' + private + '）。' + _RULE + '迁移不给这个上下文钩子（`src/runtime/protocol.mbt:184`，缺省为空），所以经它设计时器不产生写。' + _PASSES)


def _scope(line, what):
    return (_A + _E + '本行是私有方法 `ComputationContext::with_owner_scope`（`src/runtime/protocol.mbt:246`–`:261`）的' + what + '（`:' + line + '`）：它从一个上下文派生另一个，属主换成参数的副本，围栏标志置为假（`:257`），其余照抄。它自己不写；归类按派生出的上下文放行的写。'
            '存副本使内核与钩子随后所用的目标值再怎么改也不改属主。'
            '调用方只在本包的调度器里，三处（`src/runtime/scheduler.mbt:1683`、`:1903`、`:2026`；`f15/f15-lists-4219524.txt` C 节），传入的都是 `ComputationOwner::of_handle` 的结果。' + _PINNED.format('256') +
            '方法私有，应用拿到上下文也不能给它换属主。' + _RULE + _PASSES)


def _propagate(line, handle, when):
    return (_A + _E + '本行在 `Scheduler::propagate_with_async_hooks` 里（`src/runtime/scheduler.mbt:' + line + '`；人口派生时所在的声明是 `propagate_with_insert_clock`，M-06 第 (5) 步把它并回了这一个）：'
            '`ctx.with_owner_scope(Some(ComputationOwner::of_handle(…)))`，给' + when + '用的上下文定属主。它自己不写；归类按这个上下文放行的写。'
            '属主的来源：handle 取自调度器的 `handles`（`:' + handle + '`），该字段私有（`:1169`），由带 `@kernel.Cap` 的 `Scheduler::new` 与 `Scheduler::new_with_schema` 写入（`src/runtime/pkg.generated.mbti:735`、`:736`）；'
            '非测试的构造点是 `Controller::ensure_scheduler`，传入 `resolve_schema_handles` 的结果（`src/runtime/controller.mbt:1853`–`:1854`；`f15/f15-lists-4219524.txt` A1 节）。' + _PINNED.format('256') +
            '本函数自身带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:738`）。' + _RULE + _PASSES)


def _set(rid, basis):
    g, s, c, _ = ROWS[rid]
    ROWS[rid] = (g, s, c, basis)


_set('SC-007', _migration('`run_batched_short_tx_phase2` 里，重算全局值的一支', 'src/migration/keyset_batch.mbt:1582', ':1587', '`src/migration/keyset_batch.mbt:792`、`:794`、`:1549`', '`src/migration/keyset_batch.mbt:495`'))
_set('SC-008', _migration('`run_batched_short_tx_phase2` 里，分批重算一列或几列的一支', 'src/migration/keyset_batch.mbt:1679', ':1685', '`src/migration/keyset_batch.mbt:792`、`:794`、`:1549`', '`src/migration/keyset_batch.mbt:495`'))
_set('SC-009', _migration('`run_migration_recomputations_in_tx` 里', 'src/migration/recompute_executor.mbt:4065', ':4070', '`src/migration/recompute_executor.mbt:3514`、`:3516`、`:3995`', '`src/migration/recompute_executor.mbt:3410`'))
_set('SC-013', _scope('246', '声明'))
_set('SC-014', _scope('256', '赋值'))
_set('SC-016', _propagate('1903', '1901', '初始化新建宿主行上的派生列'))
_set('SC-017', _propagate('2026', '2024', '按事件运行每个计算'))

# Rows locked before, adjudicated again in place: id -> (class, text appended to the basis). TR-150 to TR-157 had a premise.
AGAIN = {
    'TR-071': (_CLS, _A + '本行引到的探针文件 `src/given_values_changed_later_test.mbt` 自 `a71651b` 以来多了一行（`:764`），在另一个探针里（`:758`，失败报告之后从清单里取走的机密值）；本行引的那个探针（`:687`）与它用的序列声明（`:671`）文字未变。'
        '上文引到的其余声明逐一与 `4219524` 比较：预留的本体（`src/computations/scoped_sequence.mbt:2318`）、`allocate_steps_in_tx_for_spec`（`:2103`）、`owner_of_declared_sequence`（`:2298`）、`of_sequence` 与规则（`src/runtime/write_authorization.mbt:47`、`:179`）文字与位置都未变；'
        '`own_state_key`（`src/runtime/protocol.mbt:719`）文字未变；接口文件里只是行号移动：`Controller::storage`、`Controller::driver` 现在 `src/runtime/pkg.generated.mbti:466`、`:408`，四个建库钩子方法在 `:880`、`:925`、`:936`、`:937`，`AsyncCleanupHookContext` 的存储仍在 `src/async_computations/pkg.generated.mbti:58`。'
        '本行的属主取自 `of_sequence`，不经异步引擎。上文的理由照旧成立，归类不变，不带前提。'),
    'TR-150': (_CLS, _rows('`src/runtime/protocol.mbt:833`–`:850`',
        '先以请求种类 `GlobalValue` 问规则（`:838`），再调一次 `ERStorage::change_global_value_in_tx`（`:839`）。规则要求属主的目标就是这个全局键（`src/runtime/write_authorization.mbt:312`）。',
        '写集：`_RealDictionary_` 中这一个声明的键的一行：该方法先读旧值，相同则不写，不同则调 `set_global_value_in_tx`（`src/storage/global_state.mbt:393`、`:404`），附录 F SW-034 行，没有其它对象。',
        '目标的全局键', 'GlobalValue')),
    'TR-151': (_CLS, _rows('`src/runtime/protocol.mbt:856`–`:876`',
        '先复制字段（`:862`），以副本的全部列问规则（`:863`），再调一次 `insert_entity_row_in_tx`（`:868`；`src/runtime/row_insert.mbt:41`）。' + _ENTITY + _COPY,
        _D13 + '写集：该实体的一行新行，附录 F `insert_entity_row_in_tx` 行；行入口按声明补上的列（K12）与该行「由声明决定」的其它对象由 schema 决定。' + _COLS,
        '目标实体的名字', 'EntityRows')),
    'TR-152': (_CLS, _rows('`src/runtime/protocol.mbt:930`–`:967`',
        '先复制条件与补丁（`:938`、`:939`），以副本的全部列问规则（`:940`），再调一次 `ERStorage::update_in_tx`（`:953`，SW-036）。' + _ENTITY + _COPY + _SETTLED,
        _D13 + '写集：该实体里条件选中的行，附录 F SW-036 行；选哪些行、写什么值由计算给出，行都在声明的目标之内。' + _COLS,
        '目标实体的名字', 'EntityRows')),
    'TR-153': (_CLS, _rows('`src/runtime/protocol.mbt:975`–`:1035`',
        '先复制字段与键列（`:982`、`:983`），以键列加字段的全部列问规则（`:984`），再调一次 `upsert_entity_row_by_key_in_tx`（`:1018`；`src/runtime/row_insert.mbt:121`）。' + _ENTITY + _COPY + _SETTLED +
        '序列列作键时只用来查找；它与行入口补上的列只进新行（`src/runtime/row_insert.mbt:136`–`:149`）。',
        _D13 + '写集：该实体里按自然键的一行，附录 F `upsert_entity_row_by_key_in_tx` 行：没有就新建，有就按字段更新。' + _COLS,
        '目标实体的名字', 'EntityRows')),
    'TR-154': (_CLS, _rows('`src/runtime/protocol.mbt:1041`–`:1060`',
        '先复制条件（`:1047`），以空的列清单问规则（`:1048`），再调一次 `ERStorage::delete_in_tx`（`:1051`，SW-027）。' + _ENTITY + _COPY,
        '写集：该实体里条件选中的行（删除），删哪些行由计算给出；生命周期后果是附录 F SW-027 行「由谁决定」中由声明决定的全部对象，调用方只选根行。没有调用方选定而落在目标之外的对象。',
        '目标实体的名字', 'EntityRows')),
    'TR-155': (_CLS, _rows('`src/runtime/protocol.mbt:1066`–`:1090`',
        '先复制属性（`:1074`），以副本的全部列问规则（`:1075`），再调一次 `insert_relation_link_in_tx`（`:1080`；`src/runtime/row_insert.mbt:84`）。' + _RELATION + _COPY,
        '写集：该关系的一条新连接，附录 F `insert_relation_link_in_tx` 行。关系的外键放在实体上时，写的是宿主行的外键列：规则把关系当作独立的目标，不论它的外键存在哪里；其余后果是附录 F 该行里由声明决定的全部对象。' + _LINKS.format('它的值只随新连接给'),
        '目标关系的名字', 'RelationLinks')),
    'TR-156': (_CLS, _rows('`src/runtime/protocol.mbt:1097`–`:1128`',
        '先复制补丁（`:1104`），以副本的全部列问规则（`:1105`），再调一次 `ERStorage::update_relation_by_id_in_tx`（`:1118`，SW-039）。' + _RELATION + _COPY + _SETTLED,
        '写集：该关系里给定 id 的一条连接，只改附带属性，附录 F SW-039 行；没有调用方选定而落在目标之外的对象。' + _LINKS.format('规则放行它，而本方法如上所说不写它'),
        '目标关系的名字', 'RelationLinks')),
    'TR-157': (_CLS, _rows('`src/runtime/protocol.mbt:1134`–`:1154`',
        '先以空的列清单问规则（`:1141`），再调一次 `ERStorage::delete_relation_in_tx`（`:1144`，SW-029）。' + _RELATION + '参数里除收事件的数组外都是字符串，没有可变的部分。',
        '写集：该关系里给定两端之间的连接（删除），附录 F SW-029 行；后果是该行里由声明决定的全部对象，调用方只选两端。没有调用方选定而落在目标之外的对象。',
        '目标关系的名字', 'RelationLinks')),
}
