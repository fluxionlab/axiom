# M-04 step (8), first step: the calibration rows. Positions are those of the commit named at the start of each basis.
_A = '裁定：第 54 圈，位置取自 39cf46a。'
_E = '（M-04 第 (8) 步首步，校准；命令输出在 `evidence/cycle-54/lane-a/`：`p1/p1.txt`、`f15/f15-lists-39cf46a.txt`、`b3/p2-probes.tsv` 与 `b3/p2-run.txt`、`b3/b3.txt`）'
# TR-071 was adjudicated again on a71651b: a declaration its basis cites changed (population/carry-calibration.txt).
_A2, _E2 = _A.replace('39cf46a', 'a71651b'), _E.replace('39cf46a', 'a71651b')
_CLS = '由声明驱动的框架写'
# The rule and the owners: shared by the rows whose writes ask authorize_computation_write.
_RULE = ('写入经设计 D-19 的授权规则 `authorize_computation_write`（`src/runtime/write_authorization.mbt:179`）：它拿请求与属主的目标、已编译 schema 比较，不符即抛错，写不发生。')
_OWNER = ('属主只能来自 schema 声明（D-11、D-12），`f15` 清单 C 节列出全部定属主位置：上下文的属主是私有字段（`src/runtime/protocol.mbt:170`），'
          '只由带 `@kernel.Cap` 的 `ComputationContext::new`（`:184`）与私有的 `with_owner_scope`（`:256`）写入，两处都存自己的副本；'
          '调度器与迁移传入 `ComputationOwner::of_handle`（`src/runtime/write_authorization.mbt:39`），handle 出自 `resolve_schema_handles`（`src/runtime/protocol.mbt:1971`），id 与目标钉在绑定上（`PinnedHandle`，`:1998`、`:2014`），'
          '其中不经声明而直接注册的入口带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:311`、`:450`）；'
          '异步引擎传入经 `admitted_entry` 与 schema 核对过的定义的目标（`src/async_computations/engine.mbt:1059`）；序列的预留传入 `ComputationOwner::of_sequence`（`src/runtime/write_authorization.mbt:47`），在 schema 里找不到完全相同的声明就没有属主。')

GROUPS += [
    ('M-04 第 (8) 步首步', '校准',
     '`evidence/cycle-54/lane-a/` 下的 `p1/p1.txt`、`f15/f15-lists-39cf46a.txt`、`b3/b3.txt`、`b3/p2-run.txt`（逐行语义裁定，不按共用条件成组）',
     '无：校准批逐行裁定（设计第 6 节「派发的补充」）',
     6),
]

ROWS.update({
    'TR-148': ('校准', 'ComputationContext::atomic_compare_and_set_internal_state', _CLS,
        _A + _E + '本行（`src/runtime/protocol.mbt:738`–`:756`）先取键 `own_state_key(slot)`（`:745`），再调一次 `ERStorage::atomic_compare_and_set_global_in_tx`（`:746`，SW-003），没有别的写。' + _RULE +
        '`own_state_key`（`src/runtime/protocol.mbt:680`–`:691`）先以请求种类 `InternalState` 问规则（`:685`），再由 `state_namespace_owner`（`src/runtime/write_authorization.mbt:86`）得出命名空间：序列计数器是属主绑定所声明的序列名，其余种类是属主的 id；'
        '没有属主、或属主的绑定不是序列而要写计数器，都抛 `DerivedFieldWriteForbidden`。P1 的输出把本行列为 GUARDED（停在 `own_state_key`）。' + _OWNER +
        '写集：`_RealDictionary_` 中一个内部状态键的一行，附录 F SW-003 行，没有其它对象。键由带标记的编码拼出（`src/storage/internal_state_key.mbt:262`），前缀含属主，调用方只选同一命名空间里的槽（`InternalStateSlot`，`:38`）与新旧值；'
        '选不到别的计算的状态，也选不到 schema 声明的全局键。按 P-1 口径 (a) 写哪个对象、哪种变更由声明静态确定。P2 覆盖请求种类 `InternalState`：拒绝与接受各有探针，两库、native 与 js 通过。'
        '暂定类别是内核跨包管道（规则 C6），暂定处置是加闸；D-19「内部状态键、定时器与围栏」一条规定对象由钉住的绑定求出的保持公开，本行属于这种，所以不加闸、保持公开。不带前提。'),
    'TR-054': ('校准', 'impl @runtime.ComputationHandle for CountHandle :: compute_incremental', _CLS,
        _A + _E + '本行（`src/computations/count.mbt:240`–`:349`）自身不发写语句。`b3/b3.txt` 本行：沿 P1 的调用边往下，只停在问规则的两个声明 `ComputationContext::atomic_delta_owned` 与 `ComputationContext::set_internal_state`，不到达被排除的声明，也不到达别的含写汇点的声明。' + _RULE + _OWNER +
        '两处写：(1) 计数增量，`apply_sql_atomic_delta_in_tx`（`src/computations/count.mbt:282`；`src/computations/agg_common.mbt:799`）调 `atomic_delta_owned`（`:809`），请求种类 `RecordColumns`，只放行属主目标上的那一列；到 SW-006，附录 F 该行没有调用方选定的其它对象。'
        '(2) 连接项状态，`write_agg_join_item_state`（`:3136`）经 `set_internal_state_in_tx`（`:2921`）写槽 `JoinItem`，请求种类 `InternalState`，键的前缀是属主的 id；到 SW-034。'
        '其余分支返回 `Value`、`Skip` 或 `FullRecomputeFallback`，由调度器应用，属于 OV 各行。调用方可以自己拿 `CountHandle` 调本方法，但上下文只有内核给得出，写到哪里由上下文的属主定，不由 handle 自带的 `target_scope` 定；两者不同则被规则拒绝。'
        '按 P-1 口径 (a) 成立。P2 覆盖 `RecordColumns` 与 `InternalState`，拒绝与接受各有探针。不带前提。'),
    'TR-071': ('校准', 'ScopedSequenceHandle::reserve_sequence_range', _CLS,
        _A2 + _E2 + '本行（`src/computations/scoped_sequence.mbt:2318`–`:2414`）自己开事务，写只有两处，都在 `allocate_steps_in_tx_for_spec`（`:2103`）里：给新范围播种（`atomic_compare_and_set_internal_state`，`:2161`）与加步长（`atomic_increment_internal_state`，`:2174`），到 SW-003 与 SW-009。`b3/b3.txt` 本行只停在这两个声明。' + _RULE +
        '属主：`owner_of_declared_sequence`（`src/computations/scoped_sequence.mbt:2298`）用调用方所给存储的 schema 调 `ComputationOwner::of_sequence`（`src/runtime/write_authorization.mbt:47`），要求 schema 里有一条绑定声明的序列与本 handle 的 spec 完全相等，否则在开事务之前抛错（`src/computations/scoped_sequence.mbt:2338`）；'
        '`allocate_steps_in_tx_for_spec` 在读写之前再比一次 `ctx.declared_sequence()` 与 spec（`:2110`–`:2111`），不同即抛错；相同之后只读 schema 里声明的那一份：起点、步长与播种都取自它，调用方留着的 spec 之后再改不影响读写（探针在 `src/given_values_changed_later_test.mbt`）。范围键是在这次比较之前、开事务之前按 handle 的 spec 归一化成的字符串，中途改了 spec 则比较不同，抛错。`own_state_key` 又按属主得出命名空间。'
        '写集：`_RealDictionary_` 中这个序列名下、一个范围的计数器一行，附录 F SW-003、SW-009 两行，没有其它对象；不写任何实体或关系的行。调用方给范围键与个数，决定的是哪个范围、加多少，个数须为正，步长取自声明。按 P-1 口径 (a) 成立。'
        '调用方还给存储与 driver，两者的来源都有两种，都不改变归类。一是应用自己的：自己构造的存储、自己打开的 driver，那个 driver 上它本来就能执行任意 SQL（OOS-05）。'
        '二是内核的：取用它们的 `Controller::storage`、`Controller::driver` 带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:476`、`:417`），但开放 trait 的四个建库钩子方法把两者一起交给应用（`:906`、`:951`、`:962`、`:963`），`AsyncCleanupHookContext` 也交出存储（`src/async_computations/pkg.generated.mbti:58`），都不带能力，应用可以留下来再传给本行；'
        '用内核的存储时，核对属主用的就是内核编译过的 schema，仍只写得到它声明的序列的计数器；用内核的 driver 时，不论配哪一种存储，那个 driver 上本来就能执行任意 SQL（OOS-03）。所以两种来源下写哪张表、哪一族键都仍由所给 schema 的声明定死，本行不增加能力。'
        'P2 覆盖请求种类 `InternalState`，拒绝与接受各有探针。不带前提。'),
    'TR-032': ('校准', 'OutboxEngine::reclaim_expired_leases', _CLS,
        _A + _E + '本行（`src/async_computations/outbox.mbt:3562`–`:3619`）只发一条 `UPDATE`（`:3615`），不经存储写方法，也不经 D-19 的规则：它不是替计算写。'
        '写集：框架表 `_Outbox_`，表名是常量 `outbox_table_name`（`src/async_computations/managed_effects_ddl.mbt:3`），列固定为 `status`、`lease_owner`、`lease_expires_at_ms`、`available_at_ms`、`updated_at_ms`（`src/async_computations/outbox.mbt:3589`–`:3603`），'
        '行固定为 `status` 是 `Leased` 而租约已到期的（`:3604`–`:3614`），写成 `Pending`，租约两列写空，两个时间列写给定的时刻。语句里的标识符都是源码里的字面量，调用方的值全部作参数绑定。'
        '调用方给三样：driver、主题过滤（`:3569`，只缩小行的范围）与当前时刻（`:3575`）。给一个偏大的时刻，会把还没到期的租约收回，后果是条目被再投递一次，不改载荷、不新增也不删除条目；这是「值来自调用方」，按 P-1 口径 (a) 写哪张表、哪几列、哪种变更由声明静态确定。'
        '声明：表随 schema 的 `OutboxSpec`（`src/core/ports.mbt:46`）与框架的建表语句（`src/async_computations/managed_effects_ddl.mbt:36`）而有，条目由声明的订阅写入。框架表算作写面（P-4 补充结论八），所以本行留在人口里而不是非成员。'
        '调用方给的 driver 有两种来源，都不改变归类：一是应用自己打开的（OOS-05）；二是内核持有的，取用它的 `Controller::driver` 带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:417`），但开放 trait 的四个建库钩子方法不带能力就把它交给应用（`:906`、`:951`、`:962`、`:963`，OOS-03），应用可以留下来再传给本行。'
        '两种 driver 上应用本来就能执行任意 SQL，而本行在哪一种上都只发上面这一条语句，表、列与变更种类不随 driver 变，所以不增加能力。应用的实体与框架表同名是 OOS-24，不改变本行。不带前提。'),
    'OV-002': ('校准', 'ComputationOutput::RecordPatch(Map[String, @driver.SqlValue])', _CLS,
        _A + _E + '本行是计算交给内核应用的输出变体（`src/runtime/protocol.mbt:105`，`src/runtime/pkg.generated.mbti:283`）。内核应用它的位置有两处。'
        '(1) 运行期：`apply_computation_output`（`src/runtime/scheduler.mbt:1520`）的这一分支（`:1562`）只在目标是 `Property` 或 `Properties` 时调 `apply_record_patch_in_tx`（`:1416`），记录取自目标，行是调度器运行它的那一行；它以补丁的全部列（含 `_isDeleted_`）问规则（`:1435`，请求种类 `RecordColumns`），然后写。'
        '(2) 迁移：`apply_migration_computation_output_in_tx` 的这一分支（`src/migration/recompute_executor.mbt:2699`）调 `write_computation_columns_in_tx`（`src/migration/computation_writes.mbt:61`），第一句就以补丁的全部列问规则（`:70`）。' + _RULE + _OWNER +
        '规则问过之后内核用的是自己的补丁：`PinnedHandle` 在收下输出时取副本（`ComputationOutput::settled`，`src/runtime/protocol.mbt:317`；四个入口 `:1843`、`:1857`、`:1868`、`:1889`），计算交回之后再改自己手里的 Map，不影响问的与写的（台账 `docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md`；探针在 `src/migration/returned_output_changed_later_wbtest.mbt`）。'
        '写集：目标那一条记录里属主声明的列，到 SW-036（实体）与 SW-039（关系）；补丁里的 `_isDeleted_` 为真时删这一行，到 SW-027 与 SW-029，只有目标声明了这一属性的计算能给。'
        '生命周期后果是附录 F SW-027 行「由声明决定」的全部对象，由行与 schema 决定，不由补丁决定。SW-036 的 K4（补丁里的外键列）是调用方选定、落在目标之外的对象：规则对不属于目标的列一律拒绝，P2 有一格专测补丁带外键列。'
        '按 P-1 口径 (a) 写哪条记录的哪些列由声明静态确定，值由计算给出。P2 覆盖 `RecordColumns`，运行期与迁移两侧都有拒绝与接受的探针。不带前提。'),
    'SC-015': ('校准', '定属主位置', _CLS,
        _A + _E + '本行在 `Scheduler::initialize_all_with_async_hooks` 里（`src/runtime/scheduler.mbt:1681`）：`ctx.with_owner_scope(Some(ComputationOwner::of_handle(handle)))`，给初始化每个计算用的上下文定属主。它自己不写；归类按这个上下文放行的写。'
        '属主的来源：`handle` 取自调度器的 `handles`（`:1679`），该字段私有，只由带 `@kernel.Cap` 的 `Scheduler::new` 与 `Scheduler::new_with_schema` 写入（`src/runtime/pkg.generated.mbti:745`、`:746`）；非测试的构造点只有 `Controller::ensure_scheduler`，传入 `resolve_schema_handles` 的结果（`src/runtime/controller.mbt:1846`–`:1851`），`f15` 清单 A1 节。'
        '每个 handle 的 id 与目标钉在绑定上（`src/runtime/protocol.mbt:1998`、`:2014`），`of_handle` 读钉住的两个值并复制目标（`src/runtime/write_authorization.mbt:39`），`with_owner_scope` 再存一份副本（`src/runtime/protocol.mbt:267`）。'
        '所以应用自报的目标与 id 都进不到属主里，写不出 schema 没有声明的属主。本函数自身带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:742`）。' + _RULE +
        '这个上下文放行的写就是 P1 输出里各 GUARDED 声明的写，写集由属主的绑定决定，按 P-1 口径 (a) 成立；P2 的八种请求都有拒绝与接受的探针。不带前提。'),
})
