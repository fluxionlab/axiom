# M-04 step (8), step U1: rows no earlier step had adjudicated.
# Positions are those of 3292a25a (M4).
_A = '裁定：第 55 圈，位置取自 3292a25。'
_D = '`evidence/cycle-55/lane-d-u1/'
_E = '（M-04 第 (8) 步 U1；命令输出 ' + _D + 'facts.txt`）'
_P = '（M-04 第 (8) 步 U1；命令输出 ' + _D + 'facts.txt`，探针 ' + _D + 'probe.txt`）'
_FW = '由声明驱动的框架写'
_G = 'U1'
_MB = 'src/runtime/pkg.generated.mbti'
_PR = 'src/runtime/protocol.mbt'
_WA = 'src/runtime/write_authorization.mbt'
_SC = 'src/runtime/scheduler.mbt'
_CO = 'src/runtime/controller.mbt'
_CB = 'src/computations/trace_and_callbacks.mbt'
_HA = 'src/async_computations/handle.mbt'

_END = '声明以内核读到的 schema 为准（D-11）；它编译之后仍可改，登记为 OOS-09。写哪个对象、哪几列、哪种变更由声明与源码静态确定，按 P-1 口径 (a) 成立。不带前提。'
_RULE = ('规则许可的是：目标实体的行（`' + _WA + ':216`）、目标关系的连接（`:228`）、目标的各列（`:239`；其中有硬删除属性时，输出把它置真即删去宿主的行）、目标的字典项（`:296`），'
         '绑定声明了 `auto_create_host` 时宿主实体的行（`:257`、`:263`；问它的 `ComputationContext::ensure_group_host_by_key` 带 `@kernel.Cap`，应用的回调调不到），'
         '以及这个计算自己的内部状态（`:298`）与计时器（`:302`）。')
_METHODS = 'TR-145、TR-146、TR-148 至 TR-157、TR-159 至 TR-162'

# How a handle the application made gets into the kernel, and what is fixed there.
_ROADS = ('应用把自己造的 handle 交给内核运行，不带能力的路有两条，目标与 id 都在解析时固定：由登记的工厂交回的，目标要与绑定声明的相同，不同即抛错'
          '（`ComputationRegistry::build_handle_from_binding`，`' + _PR + ':1933`、`:1943`；探针 zu3）；经 `ComputationRegistry::register_declared_handle` 登记的，要求 schema 在它报的目标上有异步计算的绑定'
          '（`ComputationRegistry::resolve_schema_handles`，`:2203`、`:2212`）。不经声明直接登记的两个入口 `ComputationRegistry::register_handle`、`Controller::register_computation` 带 `@kernel.Cap`（`' + _MB + ':302`、`:441`）。')

def _handle(own, handed, extra, probe):
    return (_A + _P + own + '自己不发语句；归类按经这个 handle 做的写。'
        'handle 自己不经上下文写（facts.txt 第 4 节）。' + handed +
        '写有两处：回调经借来的上下文做的，归上下文的各写方法 ' + _METHODS + '；内核应用交回的输出时做的（`apply_computation_output`，`' + _SC + ':1551`；问规则的是 `authorize_output_write`，`:1409`），归 OV 各行，另通知的异步钩子的写归 TR-008、TR-009、HX-063 与 HX-064。'
        '两处都先以上下文的属主问规则 `authorize_computation_write`（`' + _WA + ':163`），不符即抛错（' + probe + '）。属主取这个 handle 固定后的 id 与目标（`ComputationOwner::of_handle`，`:23`），借用的上下文与原来的同一个属主（`ComputationContext::lend`，`' + _PR + ':292`）。'
        + _RULE + extra + _ROADS + '应用拿回调里收到的上下文直接调 handle 的方法时，写仍以那个上下文自己的属主问规则。' + _END)

_SEC = '在计算回调里，'

def _graph(own):
    return (_A + _E + own + '两行都经 `build_source_map_impl`（`' + _SC + ':647`）由给的 handle 数组算一张新的依赖图：逐个问 handle 的 id、目标、种类与依赖，排出次序，id 重复或有环就抛错。'
        '不发语句，没有事务与上下文交给 handle，也不把 handle 放进图里：节点里是 id、目标、种类与依赖的名字（`ComputationNode`，`:16`）。'
        '归类按图里的计算由内核运行时放行的写，同 SC-041 的写法；图决定哪些计算运行、按什么次序，不决定写到哪里。'
        '内核用的图都由它自己算：调度器的一张在私有字段里（`Scheduler`，`:1169`），由带 `@kernel.Cap` 的 `Scheduler::new` 与 `Scheduler::new_with_schema` 各造一张（`:1181`、`:1197`；`' + _MB + ':734`、`:735`）；迁移另经 HX-197 算一张。'
        '应用算的图或改过的图进不了内核：九份 `.mbti` 里没有一个函数收 `ComputationSourceMap`，它自己的读方法除外（facts.txt 第 5 节）。'
        '调度器运行 handle 时，属主取它的 id 与目标（`Scheduler::initialize_all_with_async_hooks`，`' + _SC + ':1703`；`Scheduler::propagate_with_async_hooks`，`:1938`、`:2063`）；经上下文的写与按输出的写都先以这个属主问规则 `authorize_computation_write`（`' + _WA + ':163`），不符即抛错。handle 的来源归 SC-001 至 SC-003。' + _END)

_CTRL_CLS = ('本项关闭（处置：保留；前提：TR-122–TR-126、TR-133–TR-141、HX-053–HX-055、HX-059、HX-060、HX-116、HX-125、HX-127、HX-203、SC-031 的关闭，D-05，M-04）')
def _ctrl(own):
    return (_A + _E + own + '归类与处置由任务文件 P-4 (d)、补充结论四与设计 D-05 点名：字段保持公开，关闭的含义是 `Controller` 的公开方法里没有一个既不带能力参数、又能不经声明写基础事实。交出 `Controller` 的行不适用契约 1 C 类「剩下的写分属两类以上」一条（该条「不在本条之内」）。'
        '在 3292a25 上核对（facts.txt 第 7 节）。`Controller` 的公开方法 75 个。'
        '(1) 带 `@kernel.Cap` 或 `@test_support.TestCap` 的 15 个，模块之外不能调用。'
        '(2) 不带、有人口行的 22 个，各行都已归类，没有一行是未关闭的不透明写：交互之内的写 TR-111、TR-130、TR-131、HX-056；由声明驱动的框架写 TR-112、TR-127 至 TR-129、TR-132、TR-164、SC-032 至 SC-036、HX-140、HX-197；'
        '处置为保留 HX-058、HX-117；非人口成员 HX-057、HX-130；范围外并已登记 HX-124，它只改只读查询读哪里（OOS-13）。'
        '(3) 不带、没有人口行的 38 个不到达写汇点：`src/runtime` 的非测试源码里没有 `.execute(` 与 `.query(`，存储的写方法都要能力；从各铸造点上溯，到得了的只有 `effective_update_old_record_policy`、`hydrate_lookups`、`redact_mutation_events`、`rerun_create_mutation_side_effects`、`rerun_post_commit` 五个，那里铸造的能力都只用来取表映射（`ERStorage::table_map`，HX-207）。'
        '基线上不经声明写的 `Controller` 方法与带出存储、driver 的成员已删除、改为私有或加闸，即归类栏的前提各行，由契约 1 B (2)(3) 判定。'
        '其余公开字段是 `schema`、`derived_guard`、`config`（`Controller`，`' + _CO + ':1158`、`:1160`、`:1161`），类型都不在句柄基础集里；`schema` 编译之后仍可改，登记为 OOS-09。')

GROUPS += [('M-04 第 (8) 步 U1：还没有裁过的行（第一部分）', _G, _D + '`（逐行语义裁定，位置取自 3292a25a）', '无：都不改源码', 6)]

ROWS.update({
    'TR-147': (_G, 'ComputationContext::set_internal_state', '本项关闭（处置：加闸）',
        _A + _E + '设计 D-04，「立项时已知的成员」一句点名 `ComputationContext::set_internal_state`。加闸由契约 1 B (3) 判定（facts.txt 第 1 节）：签名带 `@kernel.Cap`（`' + _MB + ':245`）。'),
    'TR-158': (_G, 'ComputationContext::ensure_group_host_by_key', '内核跨包管道',
        _A + _E + '归类与处置由设计 D-11 (iv) 点名：归本类，按 D-04 加闸。处置：加能力参数，签名带 `@kernel.Cap`（`' + _MB + ':229`；facts.txt 第 1 节）。'
        '它公开只因为 `src/computations` 要调用它：非测试的调用处两个，都在 `src/computations/agg_common.mbt`（facts.txt 第 1 节）。'
        '该款的不变量也成立：本行（`' + _PR + ':1319`–`:1351`）先以请求种类 `GroupHost` 问规则（`:1334`），再建行；规则从 schema 的绑定里找目标与属主相同、声明了 `auto_create_host` 的一条，要求键列与所写的列都恰是它的宿主列，找不到或不相等即抛错（`authorize_computation_write`，`' + _WA + ':257`、`:263`、`:280`）。不带前提。'),
    'TR-167': (_G, 'Scheduler::propagate_with_async_hooks', '本项关闭（处置：改为私有）',
        _A + _E + '设计 D-04，「立项时已知的成员」一句点名 `Scheduler` 的 `propagate*` 与 `initialize_all*`；处置照账本 N-253 (2)。它现在是包内私有的（`' + _SC + ':1856`，HX-211），模块之外调不到，由契约 1 B (2) 判定：各份 `.mbti` 里没有它（facts.txt 第 1 节）。'),
    'HX-121': (_G, 'CustomHandle::new', _FW, _handle(
        '本行（`src/computations/custom.mbt:51`–`:70`）由 id、目标、`CustomComputationSpec` 与应用登记的回调造一个计算 handle，把它交出。',
        '它把上下文借给应用的四个回调（`compute_full`、`compute_incremental`、`apply_event`、`resolve_target_ids`；`ComputationCallbacks::get_custom_handlers`，`' + _CB + ':924`；`lend_to`，`:755`），输出由前三个给。',
        '', '探针 zu1、zu2')),
    'HX-123': (_G, 'RealDictionaryHandle::new', _FW, _handle(
        '本行（`src/computations/real_dictionary.mbt:45`–`:64`）由 id、目标、`DictionaryComputationSpec` 与应用登记的回调造一个计算 handle，把它交出；目标不是全局字典项的，构造时抛错（`RealDictionaryHandle::from_table_map`，`:39`）。',
        '它把上下文借给应用的两个回调（`ComputationCallbacks::get_dictionary_compute`、`ComputationCallbacks::get_dictionary_incremental`，`' + _CB + ':892`、`:902`；`lend_to`，`:755`），输出由它们给。',
        '本行的目标只能是全局字典项，所以剩下的是这一项的值、内部状态与计时器。', '探针 zu1、zu2')),
    'HX-005': (_G, 'AsyncComputationDef::new', _FW,
        _A + _P + '本行（`src/async_computations/types.mbt:230`–`:266`）把应用给的目标、配置与三个回调收成一个定义，自己不发语句。三个回调都会收到计算上下文：`resolve_target_ids` 与 `compute` 直接收，`async_return` 收的 `AsyncReturnContext` 里有一个；归类按经它们做的写。'
        '内核在五处调用回调，都先把上下文借出（`lend_to_definition`，`' + _HA + ':295`）：handle 的 `resolve_target_ids`、`compute_full`、`compute_incremental`（`:498`、`:538`、`:552`）、`execute_compute_outcome_in_tx`（`:345`），与 `AsyncComputationEngine::handle_async_return`（`src/async_computations/engine.mbt:1278`）。'
        '写有两处：回调经借来的上下文做的，归上下文的各写方法 ' + _METHODS + '；内核按回调交回的结果做的，归 OV-007 至 OV-009、OV-011 至 OV-016 与 OV-018 各行。两处都先以上下文的属主问规则 `authorize_computation_write`（`' + _WA + ':163`），不符即抛错（探针 zu4；`async_return` 在 `AsyncComputationEngine::handle_async_return` 里的一处见 `evidence/cycle-55/lane-d-a11/probe.txt` 的 za2）。'
        '属主由 schema 定，与定义自报的 id 无关：调度器运行时取 `ComputationRegistry::resolve_schema_handles` 固定的 id 与目标，schema 在定义的目标上没有异步计算的绑定即抛错（`' + _PR + ':2203`、`:2212`）；`AsyncComputationEngine::handle_async_return` 里的见 SC-006。'
        + _RULE + '任务表的写归 TR-007 至 TR-014。' + _END),
    'SC-029': (_G, 'ComputationSourceMap::build', _FW, _graph('本行（`' + _SC + ':803`–`:807`）不看 schema 里的视图。')),
    'SC-030': (_G, 'ComputationSourceMap::build_with_schema', _FW, _graph('本行（`' + _SC + ':815`–`:821`）先由 schema 算一份自己的表映射，用来展开视图的依赖。')),
    'HX-117': (_G, 'Controller::initialize_scheduler_only', '本项关闭（处置：保留；前提：TR-165、TR-167 改为私有，TR-166、TR-168 加闸，D-04，M-04）',
        _A + _E + '本行（`' + _CO + ':1667`–`:1672`）经 `Controller::ensure_scheduler` 取得控制器自己的调度器，必要时照注册表与 schema 新造一个，把它交出；自己不发语句，造它时不给工厂事务或上下文。'
        '经交出的 `Scheduler` 不剩写。它的字段都是私有的（`Scheduler`，`' + _MB + ':728`）。公开方法中，造它的 `Scheduler::new`、`Scheduler::new_with_schema` 与运行 handle 的 `Scheduler::initialize_all`、`Scheduler::propagate` 都带 `@kernel.Cap`（`:734`、`:735`、`:731`、`:736`）；不带的只有两个读方法 `Scheduler::last_routed_candidate_count` 与 `Scheduler::last_routed_computation_ids`（`:732`、`:733`），交回一个数与一份新的数组。'
        '另两个运行 handle 的方法 TR-165、TR-167 已收为包内。九份 `.mbti` 里没有别的函数收 `Scheduler`（facts.txt 第 6 节）。'
        '写由前提四行的关闭消除（设计 D-04）；本行没有决定要关，照设计契约 1 C 类「只交出句柄」一条保留。能力在 `Controller::ensure_scheduler` 里铸造，只交给 `Scheduler::new_with_schema`（`' + _CO + ':1970`）。'),
    'HX-082': (_G, 'ManagedRuntime.controller', _CTRL_CLS, _ctrl('本行是公开字段（`ManagedRuntime`，`src/facade.mbt:635`；`src/pkg.generated.mbti:222`），交出这个运行时的控制器。')),
    'HX-083': (_G, 'MigrationHandlerContext.controller', _CTRL_CLS, _ctrl('本行是公开字段（`MigrationHandlerContext`，`src/migration/diff.mbt:634`；`src/migration/pkg.generated.mbti:590`），把迁移所用的控制器交给应用的迁移处理函数。')),
    'HX-087': (_G, 'new_managed_controller', '非人口成员',
        _A + _E + '按设计契约 1 C 类「交出对象剩下的写分属两类以上」裁定。本行（`src/facade.mbt:645`–`:696`）造一个控制器，照 schema 的声明造并挂接三个引擎，把 `ManagedRuntime` 交出，自己不发语句。剩下的写分属两类：TR-004、TR-005 是交互之内的写，TR-001、TR-006、HX-131 是由声明驱动的框架写。三条理由（facts.txt 第 8 节）：'
        '(1) 九份 `.mbti` 里交出 `ManagedRuntime` 的只有本行的返回值（`src/pkg.generated.mbti:148`）；没有公开字段、回调参数或 trait 方法参数用到它。它是 `pub struct`，模块之外造不出；仓内的构造处只有本行一处（`src/facade.mbt:695`）。'
        '(2) 公开方法 19 个。有人口行的 7 个：TR-001、TR-004 至 TR-006、HX-091、HX-131、HX-196。其余 12 个（`aggregate`、`count`、`decode_entity_patch_json`、`decode_interaction_payload_json`、`encode_record_json`、`find_one`、`find_page`、`find_records`、`find_relations`、`get_global_value`、`hydrate_lookups`、`now_ms`）都只转给控制器的同名方法，那些方法不到达写汇点，见 HX-082 依据 (3)。'
        '公开字段四个，都是句柄，各自成行：HX-082、HX-088 至 HX-090；没有别的数据字段（`ManagedRuntime`，`src/pkg.generated.mbti:221`、`src/facade.mbt:634`）。'
        '(3) 上列各行都已裁定；它们的依据写的就是这里造的控制器与引擎。'
        '三条都成立，`ManagedRuntime` 从句柄基础集排除，本行只因交出它而成行。处置：不适用。'),
})
