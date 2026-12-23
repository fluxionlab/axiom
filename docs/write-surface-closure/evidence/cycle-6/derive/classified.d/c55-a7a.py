# M-04 step (8), first part of batch A7: the public functions and types that make, keep or hand out computation handles, the two read
# counters of the scheduler, and the outbox engine of the managed runtime. Positions are those of 8efac751.
_A = '裁定：第 55 圈，位置取自 8efac75。'
_E = '（M-04 第 (8) 步 A7 第一部分；命令输出 `evidence/cycle-55/lane-c-a7a/facts.txt` 取自 8efac751）'
_CLS = '由声明驱动的框架写'
_G = 'A7a'

_PA = ('声明以内核读到的 schema 为准（D-11）；它编译之后仍可改，登记为 OOS-09。'
       '写哪个对象、哪几列、哪种变更由声明与源码静态确定，按 P-1 口径 (a) 成立。不带前提。')
_BY = '自己不写；归类按这样的 handle 运行时放行的写。'

# What the kernel lets a handle write while it runs one.
_RULED = ('调度器运行 handle 时，上下文的属主取它的 id 与目标（`src/runtime/scheduler.mbt:1686`、`:1914`、`:2039`；`src/runtime/write_authorization.mbt:30`）；'
          '它经上下文的写方法做的写，与调度器按它的输出写目标的写，都先以这个属主问规则 `authorize_computation_write`（`src/runtime/write_authorization.mbt:170`），不符即抛错（`evidence/cycle-55/lane-c-a5a/facts.txt` 第 7 节；`src/runtime/scheduler.mbt:1437`、`:1603`）。'
          '规则许可的是：目标实体的行（`src/runtime/write_authorization.mbt:223`）、目标关系的连接（`:235`）、目标的各列（`:246`）、目标的字典项（`:303`），绑定声明了 `auto_create_host` 时宿主实体的行（`:264`、`:270`），以及这个计算自己的内部状态（`:305`）与计时器（`:309`）。'
          '应用输出时另通知异步钩子（`src/runtime/async_hook.mbt:88`、`:65`），那里的写归 TR-008、TR-009、HX-063 与 HX-064。')
_MIG = ('迁移重算以绑定的 id 从 `resolve_schema_handles` 的结果里取 handle 运行（`src/migration/recompute_executor.mbt:3517`、`src/migration/keyset_batch.mbt:794`），上下文的属主取法相同（`src/migration/keyset_batch.mbt:1586`、`:1682`，`src/migration/recompute_executor.mbt:4066`）；'
        '按输出写目标时，属主取自 schema 的绑定（`src/migration/computation_writes.mbt:5`）。')

# How a handle the application holds gets to run, and who the owner is then.
_DOORS = ('应用把手里的 handle 交给内核运行，不带能力的路有两条，目标与 id 都在解析时固定：'
          '由登记的工厂交回的，目标要与绑定声明的相同，状态机的绑定还可以报声明的属主列里的一组，其余抛错（`src/runtime/protocol.mbt:1774`、`:1776`、`:1779`、`:1789`）；'
          '经 `register_declared_handle` 登记的（`src/runtime/pkg.generated.mbti:303`、`:451`），要求 schema 在它报的目标上有异步计算的绑定，固定成那条绑定的（`src/runtime/protocol.mbt:2030`、`:2039`）。'
          '不经声明直接登记的两个入口与造调度器的两个入口都带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:305`、`:445`、`:739`、`:740`）。所以属主由 schema 的绑定定。'
          '应用也可以拿回调里收到的上下文直接调 handle 的方法：它经这个上下文做的写，问规则时用的是上下文自己的属主，与 handle 报的目标无关；造上下文的两个公开入口带能力（`:243`、`:439`）。')

# The parameters of D-11 (iv) that build_computation_handle and build_computation_handle_from_binding share.
_SHARED = ('KeyedProjection 的 `key_properties`：按这几列找目标的行，并随行写入（关系的两端除外；`src/computations/keyed_projection.mbt:829`、`:1227`）；规则不拿它与绑定的 `key_properties` 比较，对照的是目标：记录要是属主的目标，每一列要是目标的列、不归别的声明拥有（`src/runtime/write_authorization.mbt:223`、`:235`；许可手填的序列列除外，`:188`），所以写不出声明的目标。',
           'RecordStateMachine 的 `state_property`、`version_property` 与各转移的 `patch_fields`，Lookup 的 `projections`：定所写的列（`src/computations/record_state_machine.mbt:1174`、`:1193`、`:1248`、`:809`，`src/computations/lookup.mbt:955`、`:969`）；规则要求每一列都在属主的目标里（`src/runtime/write_authorization.mbt:246`）。',
           'ScopedSequence 的 spec：定写哪条序列的计数器；发号的函数要求它与属主的绑定所声明的相等，不等即抛错（`src/computations/scoped_sequence.mbt:2111`），计数器的键取声明的序列名（`src/runtime/protocol.mbt:719`、`src/runtime/write_authorization.mbt:84`）。',
           '点名回调的参数（facts.txt 第 8 节）：Count、Summation、WeightedSummation、Average、Every、Any、Transform、RealTime、RealDictionary 与 KeyedProjection 的 `callback_name`，RealTime 的 `next_recompute_name`，StateMachine 与 RecordStateMachine 各状态的 `compute_value_name`、各转移的 `compute_target_name`，RecordStateMachine 各转移的 `compute_patch_name`，Custom 的 `name`。'
           '它们连同造 handle 时给的 `callbacks` 选定运行应用的哪一段代码，写什么随这段代码定；内核不拿名字与绑定的比较。这段代码交回的内容写进目标时，以及它自己经上下文写时，都以属主问规则（`src/runtime/write_authorization.mbt:170`），所以这类参数只在属主的目标与这个计算自己的内部状态、计时器之内，决定写哪一列、给什么值。')
_REST = '其余的参数不进写请求的记录名与列名（请求的各字段见 `src/runtime/write_authorization.mbt:112`）。`target` 与 `id` 由调用方另给，不是这里取用的参数，内核怎样对照见下一句。'


def _numbered(*parts):
    return ''.join(f'({i}) {p}' for i, p in enumerate(parts, 1))


# Four registrations that differ only in the table: the text is the same but for the positions.
def _table(fn, field, put):
    return (_A + _E + f'本行（`src/runtime/protocol.mbt:{fn}`）把调用方给的工厂以调用方给的键存进注册表的一张私有表（`:{field}`、`:{put}`）。' + _BY +
            '工厂的类型里没有上下文、事务、driver 与存储（`src/runtime/pkg.generated.mbti:878`、`:880`）。'
            '取用工厂的公开函数有两个（facts.txt 第 3 节）：`build_handle_from_binding` 查四张表（`src/runtime/protocol.mbt:1767`、`:1934`），解析 schema 的绑定时用的是它（`:2070`、`:2074`），归 SC-021；'
            '`build_handle` 只查按 spec 造 handle 的两张（`:1707`、`:1710`、`:1724`），把 handle 交回调用方，归 SC-020。' + _DOORS + _RULED + _PA)


# Four forwarders to the registrations above.
def _forward(fn, call):
    return (_A + _E + f'本行（`src/runtime/controller.mbt:{fn}`）把键与工厂原样转给控制器的注册表的登记方法（`:{call}`），并把调度器标为要重造；没有自己的写。'
            '被转发的四个方法是 SC-022 至 SC-025，同归本类；本行照它们归类。'
            '工厂所造的 handle 在解析时对照控制器的 schema 固定目标与 id（`src/runtime/controller.mbt:1881`；`src/runtime/protocol.mbt:1789`），所以属主由 schema 的绑定定。' + _PA)


def _alias(own, root):
    return (_A + _E + f'本行是工厂的类型别名（`src/runtime/protocol.mbt:{own}`；根门面重导出 `src/pkg.generated.mbti:{root}`），自己不写，也没有方法。'
            '归类按这个类型的工厂所造的 handle 运行时放行的写。工厂收到 id、目标与声明的计算，交回 handle；参数里没有上下文、事务、driver 与存储。'
            '这样的工厂经 SC-022 至 SC-025 或 SC-032 至 SC-035 登记。' + _DOORS + _RULED + _PA)


_COUNTERS = (_A + _E + '本行是调度器的两个读方法之一（`src/runtime/scheduler.mbt:1208`、`:1214`）：一个交回调度器记下的、按事件选出的候选的个数，一个交回这些候选的计算 id，是一份新的数组。'
             '两者读的是调度器的两个私有字段（`:1170`、`:1171`），由调度器选候选时写入，传播开始时清空（`:1251`、`:1255`、`:1861`、`:1862`）。它不发语句，不交出句柄；归类按被选出的计算运行时放行的写，同 AD-004 的写法。'
             '非测试源码里调用它的是控制器的同名方法（`src/runtime/controller.mbt:1910`、`:1922`），那里也只是交回。'
             '调度器里的 handle 都由 `resolve_schema_handles` 交来（`src/runtime/controller.mbt:1881`、`:1882`），造调度器的两个公开入口带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:739`、`:740`）；来源归 SC-001 至 SC-003。' + _RULED + _PA)

GROUPS += [
    ('M-04 第 (8) 步 A7 第一部分', _G,
     '`evidence/cycle-55/lane-c-a7a/facts.txt`（逐行语义裁定，不按共用条件成组）',
     '无：逐行裁定。孪生行四组：SC-022 至 SC-025；SC-032 至 SC-035；SC-039 与 SC-040；SC-041 与 SC-042',
     12),
]

ROWS.update({
    'SC-018': (_G, 'build_computation_handle', _CLS,
        _A + _E + '本行（`src/computations/computations.mbt:212`；根门面重导出 `src/pkg.generated.mbti:24`）由调用方给的 id、目标与 spec 造一个内建 handle 交回。' + _BY +
        '内建 handle 从 spec 里取用、并参与决定写入对象的参数（D-11 (iv)）：' + _numbered(*_SHARED) +
        'spec 里没有 `auto_create_host`，这里也不传，取缺省的假（`src/computations/computations.mbt:11`、`:224`），所以不建宿主行（`src/computations/agg_common.mbt:2351`）。' + _REST + _DOORS + _RULED + _MIG + _PA),
    'SC-019': (_G, 'build_computation_handle_from_binding', _CLS,
        _A + _E + '本行（`src/computations/computations.mbt:185`；根门面重导出 `src/pkg.generated.mbti:26`）由调用方给的 id、目标与绑定造一个内建 handle 交回；绑定可以是调用方自己编的。' + _BY +
        '内建 handle 从绑定里取用、并参与决定写入对象的参数（D-11 (iv)）：' + _numbered(
            '`auto_create_host` 与 `join_key`（`src/computations/computations.mbt:204`、`:206`；Min、Max、LatestBy 的 spec 另有自己的 `join_key`）：定建不建宿主行、键列与所写的列（`src/computations/agg_common.mbt:2266`、`:2326`）；'
            '规则对照 schema 的绑定：属主的目标上要有一条绑定声明了 `auto_create_host`，键列与所写的列要恰好是它的宿主列（`src/runtime/write_authorization.mbt:270`、`:283`、`:292`、`:296`）。', *_SHARED) +
        _REST + _DOORS + _RULED + _MIG + _PA),
    'SC-020': (_G, 'ComputationRegistry::build_handle', _CLS,
        _A + _E + '本行（`src/runtime/protocol.mbt:1699`）以调用方给的 id、目标与 spec 调一个登记的工厂（`:1707`、`:1710`、`:1724`），把它造的 handle 原样交回，不与声明对照。' + _BY +
        '内核的非测试源码里没有对它的调用（facts.txt 第 2 节），所以它交回的 handle 在应用手里。' + _DOORS + _RULED + _PA),
    'SC-021': (_G, 'ComputationRegistry::build_handle_from_binding', _CLS,
        _A + _E + '本行（`src/runtime/protocol.mbt:1755`）以给的 id、目标与绑定调一个登记的工厂，把它造的 handle 包一层交回。' + _BY +
        '包装的目标与 id 是固定的：调工厂之前留下目标的副本（`:1761`），再读一次 handle 报的目标（`:1772`）；与给的相同就固定成给的（`:1774`），状态机的绑定还可以报同一记录上的另一组列，每一列要在给的目标里，或是它的 spec 声明自己拥有的（`:1776`、`:1810`），其余抛错（`:1779`）；id 固定成给的（`:1789`）。'
        '内核里调用它的是 `resolve_schema_handles`（`:2070`、`:2074`），给的目标、id 与绑定都取自 schema，归 SC-003；应用自己调用时三样都由应用给，交回的 handle 在应用手里。' + _DOORS + _RULED + _MIG + _PA),
    'SC-022': (_G, 'ComputationRegistry::register_binding_factory', _CLS, _table(1593, 1557, 1598)),
    'SC-023': (_G, 'ComputationRegistry::register_custom_binding_factory', _CLS, _table(1614, 1558, 1619)),
    'SC-024': (_G, 'ComputationRegistry::register_custom_factory', _CLS, _table(1603, 1556, 1608)),
    'SC-025': (_G, 'ComputationRegistry::register_factory', _CLS, _table(1581, 1555, 1586)),
    'SC-027': (_G, 'ComputationRegistry::registered_handles', _CLS,
        _A + _E + '本行（`src/runtime/protocol.mbt:1988`）交回直接登记的 handle 的数组。数组是私有数组的副本（`:1991`、`:1559`），改它不改注册表；里面是登记时交来的 handle 本身，没有固定目标。' + _BY +
        '它们来自两个入口：`register_declared_handle`（`:1673`）与带能力的 `register_handle`（`:1632`）。'
        '内核在四处取这个数组（`src/runtime/controller.mbt:1397`、`:1868`、`:3572`、`:4521`）；运行的是 `resolve_schema_handles` 从私有数组读出、固定了目标与 id 的（`src/runtime/protocol.mbt:2026`），归 SC-002。' + _DOORS + _RULED + _PA),
    'SC-028': (_G, 'ComputationRegistry::resolve_schema_handles', _CLS,
        _A + _E + '本行（`src/runtime/protocol.mbt:2012`）按给的 schema 把注册表里的 handle 与工厂所造的合成一个数组交回。' + _BY +
        '每个 handle 都包了一层，目标与 id 固定：登记来的归 SC-002（`:2039`、`:2055`），工厂造的归 SC-003（`:2070`）。'
        '控制器给的是自己的 schema（`src/runtime/controller.mbt:1555`、`:1867`、`:1881`）。应用自己调用时可以给别的 schema，经声明登记的与工厂造的 handle 就固定在那份 schema 的绑定上，交回之后在应用手里；控制器的调度器不取它，自己另解析一次（`:1881`）。' + _DOORS + _RULED + _MIG + _PA),
    'SC-032': (_G, 'Controller::register_computation_binding_factory', _CLS, _forward(1290, 1295)),
    'SC-033': (_G, 'Controller::register_computation_factory', _CLS, _forward(1278, 1283)),
    'SC-034': (_G, 'Controller::register_custom_computation_binding_factory', _CLS, _forward(1311, 1316)),
    'SC-035': (_G, 'Controller::register_custom_computation_factory', _CLS, _forward(1300, 1305)),
    'SC-036': (_G, 'Controller::resolved_handles', _CLS,
        _A + _E + '本行（`src/runtime/controller.mbt:1551`）以控制器自己的 schema 调 `resolve_schema_handles`，把结果原样交回（`:1555`）；没有自己的写，照被转发的 SC-028 归类。'
        '非测试源码里调用它的是迁移（`src/migration/recompute_executor.mbt:2908`）。' + _MIG + _DOORS + _RULED + _PA),
    'SC-039': (_G, 'type ComputationBindingBuilder', _CLS, _alias(1519, 385)),
    'SC-040': (_G, 'type ComputationBuilder', _CLS, _alias(1512, 387)),
    'SC-041': (_G, 'Scheduler::last_routed_candidate_count', _CLS, _COUNTERS),
    'SC-042': (_G, 'Scheduler::last_routed_computation_ids', _CLS, _COUNTERS),
    'HX-088': (_G, 'ManagedRuntime.outbox', _CLS,
        _A + _E + '本行是公开字段（`src/facade.mbt:636`；`src/pkg.generated.mbti:223`），交出这个运行时造好并挂接到它的控制器的发件箱引擎（`src/facade.mbt:675`），schema 没有要用它的声明时是空的（`:667`）。自己不写；归类按经这个引擎还能做的写。'
        '引擎的字段都是私有的（`src/async_computations/outbox.mbt:101`–`:104`），能用的是它的公开方法与两个钩子 trait 的实现（facts.txt 第 7 节）。'
        '发写语句的有十个，即 TR-025 至 TR-034：`on_setup`、`before_commit`、`on_erase_subject`、`claim_outbox_batch_in_tx`、`claim_outbox_batch`、`ack_outbox`、`fail_outbox`、`reclaim_expired_leases`、`replay_dead_letter`、`cleanup_terminal_entries`，都已裁为本类，不带前提。'
        '另有 `on_erase_subject_with_context` 取缺省实现，转给 `on_erase_subject`（`src/runtime/protocol.mbt:2262`）；`attach` 把引擎登记为一个控制器的钩子（`src/async_computations/outbox.mbt:136`），此后的写仍是上面三个钩子方法的。'
        '其余的不写：`new` 只造引擎，`find_entry` 与 `list_entries` 发的是 `SELECT`（`:3811`、`:3840`），别的钩子方法不发语句（`:1971`、`:1989`、`:2005`、`:2386`、`:2395`、`:2408`；`src/runtime/protocol.mbt:2153`、`:2160`）。'
        '写集是这十行的：框架表 `_Outbox_`，表名是常量（`src/async_computations/managed_effects_ddl.mbt:3`），表与列由框架的建表语句定死（`:32`），写哪几列、哪种变更由各方法的源码定；哪些变更写成条目，由引擎持有的 schema 里的发件箱声明定，它与控制器的 schema 的对照归 TR-026；'
        'schema 编译之后仍可改，登记为 OOS-09。剩下的写属同一类，所以本行归这一类。按 P-1 口径 (a) 成立。不带前提。'),
})
