# M-04 step (8), first part of batch A5: the output variants the kernel applies without handing out the context, and the sources of the
# scheduler's handles. Positions are those of 8efac751.
_A = '裁定：第 55 圈，位置取自 8efac75。'
_E = '（M-04 第 (8) 步 A5 第一部分；命令输出 `evidence/cycle-55/lane-c-a5a/facts.txt` 取自 8efac751）'
_CLS = '由声明驱动的框架写'
_PIPE = '内核跨包管道'
_G = 'A5a'

_SCHEMA = '声明以内核读到的 schema 为准（D-11）；它编译之后仍可改，登记为 OOS-09。'
_PA = _SCHEMA + '写哪个对象、哪几列、哪种变更由声明与源码静态确定，按 P-1 口径 (a) 成立。不带前提。'

# Where the target of an output comes from.
_CAPS = '不经声明直接登记 handle 的两个入口带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:305`、`:445`）'
_RUN = '目标由声明定：handle 的目标在解析时对照 schema 的绑定固定下来（`src/runtime/protocol.mbt:1789`、`:2039`），' + _CAPS
_TARGET = _RUN + '；迁移用的属主取自 schema 的绑定（`src/migration/computation_writes.mbt:5`）。'
_RULE = '规则是 `authorize_computation_write`（`src/runtime/write_authorization.mbt:170`），它拿请求与属主的目标、已编译的 schema 比较，不符即抛错。'


def _notify(call):
    return ('这一分支通知登记的异步钩子（`src/runtime/scheduler.mbt:' + call + '`；`src/runtime/async_hook.mbt:88`）：异步引擎在这里删任务表的行，归 TR-008；'
            '应用自己的钩子收到内核的事务连接，归 HX-063。')


# The three outcomes the engine only renames.
def _renamed(decl, branch):
    return (_A + _E + '本行是异步定义的 `compute` 交回的结果的一个变体（`src/async_computations/pkg.generated.mbti:' + decl + '`），不带表名、列名与变更种类。'
            '内核处理它的位置有一处（facts.txt 第 8 节）：`execute_compute_outcome_in_tx` 的这一分支（`src/async_computations/handle.mbt:' + branch + '`），由 `AsyncComputationHandle` 的两个计算方法调用（`:519`、`:533`）。'
            '这一分支不发语句，把它换成 `ComputationOutput` 的一个变体交回，换成哪一种由 facts.txt 第 2 节给出；此后的应用归那一种的行，即 OV-001、OV-003、OV-004 之一。' + _RUN + '。' + _PA)


# The two outcomes that replace the rows of the target.
def _replaced(body):
    return (_A + _E + '本行是异步定义的 `compute` 交回的结果的一个变体。内核应用它的位置有一处（facts.txt 第 8 节）：`execute_compute_outcome_in_tx` 的这一分支' + body + _RUN + '。' + _PA)


# The places a handle passes on its way to the scheduler.
def _source(body):
    return _A + _E + body


_BY_HANDLE = '自己不写；归类按这些 handle 运行时放行的写。'
_OWNER = ('调度器运行一个 handle 时，上下文的属主取 handle 的 id 与目标（`src/runtime/scheduler.mbt:1686`、`:1914`、`:2039`；`src/runtime/write_authorization.mbt:30`），'
          '它经上下文的写方法做的写，与调度器按它的输出写目标的写，都先以这个属主问规则 `authorize_computation_write`（`src/runtime/write_authorization.mbt:170`），不符即抛错（facts.txt 第 7 节；`src/runtime/scheduler.mbt:1437`、`:1603`）。'
          '应用输出时另通知异步钩子（`src/runtime/async_hook.mbt:88`），那里的写归 TR-008 与 HX-063。')
_MIGRATION = '迁移也运行 `resolve_schema_handles` 交回的 handle，上下文的属主取法相同（`src/migration/keyset_batch.mbt:1586`、`:1682`，`src/migration/recompute_executor.mbt:4066`）；按输出写目标时，属主取自 schema 的绑定（`src/migration/computation_writes.mbt:5`）。'

GROUPS += [
    ('M-04 第 (8) 步 A5 第一部分', _G,
     '`evidence/cycle-55/lane-c-a5a/facts.txt`（逐行语义裁定，不按共用条件成组）',
     '无：逐行裁定。孪生行一组：OV-007、OV-010 与 OV-013',
     11),
]

ROWS.update({
    'OV-001': (_G, 'ComputationOutput::Value(@driver.SqlValue)', _CLS,
        _A + _E + '本行是计算交给内核应用的输出变体，带一个值（`src/runtime/protocol.mbt:104`，`src/runtime/pkg.generated.mbti:276`）。内核应用它的位置有两处（facts.txt 第 8 节）。'
        '(1) 运行期：`apply_computation_output` 的这一分支（`src/runtime/scheduler.mbt:1590`）按目标写。目标是字典项时，写 `_RealDictionary_` 里这个键的一行（`:1604`），写之前以这个键问规则（`:1603`，请求种类 `GlobalValue`）；'
        '目标是一列，或是只有一列的一组列时，经 `apply_record_patch_in_tx` 写这一列（`:1617`、`:1627`），它以这一列问规则（`:1437`，请求种类 `RecordColumns`）；目标是几列时抛错（`:1636`），是实体或关系时不写（`:1641`）。'
        + _notify('1594') +
        '(2) 迁移：`apply_migration_computation_output_in_tx` 的这一分支（`src/migration/recompute_executor.mbt:2712`）调 `write_migration_scalar_value_in_tx`（`:2600`）。'
        '目标是字典项时先问规则再写（`:2611`、`:2612`）；是一列时经 `write_computation_columns_in_tx`（`:2626`），它第一句就问规则（`src/migration/computation_writes.mbt:61`）；是别的目标时不写（`src/migration/recompute_executor.mbt:2636`）。'
        + _TARGET + _RULE +
        '写集：字典项的一行，列是 `key`、`value_type` 与四个存值的列，都是源码里的常量（SW-034；`src/storage/global_state.mbt:255`–`:260`）；或目标所在记录的一行里目标的那一列（实体 SW-036，关系 SW-039），行是内核运行这个计算的那一行；那一列是 `_isDeleted_` 而值为真时，改为删这一行（SW-027、SW-029；`src/runtime/scheduler.mbt:1444`、`src/migration/computation_writes.mbt:79`）。'
        '生命周期后果是附录 F SW-027 行「由声明决定」的全部对象。SW-036 的 K4（外键列）只在目标自己就是那一列时写得到；那一列声明为 `ExternalBlobRef` 时，载荷写进大对象存储（K5），是列取值的一部分。值由计算给。' + _PA),
    'OV-003': (_G, 'ComputationOutput::Mutations(Array[@storage.RecordMutationEvent])', _CLS,
        _A + _E + '本行是计算交给内核应用的输出变体，在 8efac751 上没有载荷（`src/runtime/protocol.mbt:106`，`src/runtime/pkg.generated.mbti:278`），给不出表、列、行与值。内核应用它的位置有两处（facts.txt 第 8 节）。'
        '(1) 运行期：`apply_computation_output` 的这一分支（`src/runtime/scheduler.mbt:1556`）自己不发语句。' + _notify('1557') +
        '交给钩子的目标与宿主 id 是内核运行这个计算时用的（`src/runtime/scheduler.mbt:1531`、`:1562`），不取自输出。'
        '(2) 迁移：`apply_migration_computation_output_in_tx` 的这一分支什么都不做（`src/migration/recompute_executor.mbt:2699`）。'
        '计算自己经上下文做的写归上下文的各个写方法，内核收下它们的事件不看变体（`src/runtime/scheduler.mbt:1532`、`src/migration/recompute_executor.mbt:2658`）。' + _RUN + '。' + _PA),
    'OV-004': (_G, 'ComputationOutput::Skip', _CLS,
        _A + _E + '本行是计算交给内核应用的输出变体，没有载荷（`src/runtime/protocol.mbt:107`，`src/runtime/pkg.generated.mbti:279`）。内核应用它的位置有两处（facts.txt 第 8 节）。'
        '(1) 运行期：`apply_computation_output` 的这一分支什么都不做（`src/runtime/scheduler.mbt:1534`）。'
        '(2) 迁移：`apply_migration_computation_output_in_tx` 的这一分支（`src/migration/recompute_executor.mbt:2660`）在参数 `skip_as_null` 为真时，把目标的各列置空：目标是一组列时写全部的列（`:2670`），是一列时写这一列（`:2677`、`:2626`）。'
        '四个调用处里，两处给假（`:4100`，`src/migration/keyset_batch.mbt:1600`）；另两处在属主的目标是一列或一组列的一支里（分支按属主的目标选，`src/migration/recompute_executor.mbt:3516`、`src/migration/keyset_batch.mbt:793`），迁移以重算接管已有的列、且计算不是 Lookup 时给真（`src/migration/recompute_executor.mbt:4145`，`src/migration/keyset_batch.mbt:1701`）。'
        '写经 `write_computation_columns_in_tx`，它第一句就以这些列问规则（`src/migration/computation_writes.mbt:61`，请求种类 `RecordColumns`）。' + _RULE +
        '目标由声明定：迁移用的属主取自 schema 的绑定（`src/migration/computation_writes.mbt:5`）。'
        '写集：目标所在记录的一行里目标的各列（实体 SW-036，关系 SW-039），行是迁移重算的那一行，值是源码里的空值；空值不算删除（`src/runtime/scheduler.mbt:1333`），所以不删行。SW-036 的 K4（外键列）只在它是目标自己的列时写得到。' + _PA),
    'OV-007': (_G, 'AsyncComputeOutcome::SyncValue(@driver.SqlValue)', _CLS, _renamed('110', '302')),
    'OV-010': (_G, 'AsyncComputeOutcome::SyncMutations(Array[@storage.RecordMutationEvent])', _CLS, _renamed('113', '303')),
    'OV-013': (_G, 'AsyncComputeOutcome::Skip', _CLS, _renamed('116', '301')),
    'OV-008': (_G, 'AsyncComputeOutcome::SyncEntityRecords(Array[Map[String, @driver.SqlValue]])', _CLS, _replaced(
        '（`src/async_computations/handle.mbt:304`），它带的是一批行（`src/async_computations/pkg.generated.mbti:111`）。'
        '这一分支调 `apply_return_result_in_tx`（`src/async_computations/handle.mbt:305`）：定义的目标是实体时由 `replace_entity_records_in_tx`（`:133`）写，不是实体时抛错（`:222`）。'
        '写有两种，都经上下文的写方法：删这个实体的全部行（`:139`），归 TR-154；按给的各行建行（`:141`），归 TR-151。然后交回 `ComputationOutput::Mutations`（`:312`），归 OV-003。'
        '实体名取自定义的目标，行的列与值由计算给。两个方法写之前以这个实体名与所给的列问规则（`src/runtime/protocol.mbt:1048`、`:863`）：实体不是属主的目标，或有一列是外键或归别的声明拥有，即拒绝（`src/runtime/write_authorization.mbt:223`、`:229`）。')),
    'OV-009': (_G, 'AsyncComputeOutcome::SyncRelationLinks(Array[AsyncRelationLink])', _CLS, _replaced(
        '（`src/async_computations/handle.mbt:314`），它带的是一批连接（`src/async_computations/pkg.generated.mbti:112`）。'
        '这一分支调 `apply_return_result_in_tx`（`src/async_computations/handle.mbt:315`）：定义的目标是关系时由 `replace_relation_links_in_tx`（`:147`）写，不是关系时抛错（`:232`）。'
        '写有两种，都经上下文的写方法：读出这个关系现有的连接，按两端逐对删（`:153`、`:161`），归 TR-157；按给的各条建连接（`:168`），归 TR-155。然后交回 `ComputationOutput::Mutations`（`:322`），归 OV-003。'
        '关系名取自定义的目标，连接的两端、附带属性与值由计算给。两个方法写之前以这个关系名与所给的属性问规则（`src/runtime/protocol.mbt:1141`、`:1075`）：关系不是属主的目标，或有一个属性归别的声明拥有，即拒绝（`src/runtime/write_authorization.mbt:237`、`:242`）。')),
    'SC-001': (_G, '调度器构造点', _CLS, _source(
        '本行在私有函数 `Controller::ensure_scheduler` 里（`src/runtime/controller.mbt:1882`）：用 `resolve_schema_handles` 的结果（`:1881`）造控制器的调度器。' + _BY_HANDLE + _OWNER +
        '调度器存的是这个数组的副本，字段私有（`src/runtime/scheduler.mbt:1169`、`:1199`）；公开字段 `source_map`（`:1168`）应用能改，登记为 OOS-11，它定哪个 handle 因哪个事件运行，属主仍取自运行的那个 handle。每个 handle 的 id 与目标在解析时固定：按声明登记的与工厂造的，固定成 schema 的绑定所定的（`src/runtime/protocol.mbt:2039`、`:1789`），来源归 SC-002 与 SC-003；'
        + _CAPS + '。' + _PA)),
    'SC-002': (_G, 'resolve_schema_handles 第 1 个来源', _CLS, _source(
        '本行是 `resolve_schema_handles` 遍历注册表里直接交来的 handle 的一段（`src/runtime/protocol.mbt:2026`）。' + _BY_HANDLE + _OWNER + _MIGRATION +
        '这些 handle 在私有数组里（`src/runtime/protocol.mbt:1559`），来自两个入口，由平行的私有数组区分（`:1563`）。'
        '(1) `register_declared_handle`（`:1673`），不带能力，应用可以交来自己造的 handle。这里读一次它报的目标，要求 schema 在这个目标上有异步计算的绑定，没有即抛错（`:2030`）；有就把目标与 id 固定成那条绑定的（`:2039`）。'
        '(2) `register_handle`（`:1632`），带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:305`），模块之外的代码调不到。这里把目标固定成它报的（`src/runtime/protocol.mbt:2055`），不要求有绑定；这个入口归 SC-026，经 `Controller::register_computation` 到它的一处归 SC-005。'
        '所以应用交来的 handle 的属主由 schema 的绑定定。' + _PA)),
    'SC-003': (_G, 'resolve_schema_handles 第 2 个来源', _CLS, _source(
        '本行是 `resolve_schema_handles` 遍历 schema 的绑定、由工厂造 handle 的一段（`src/runtime/protocol.mbt:2070`、`:2078`）。' + _BY_HANDLE + _OWNER + _MIGRATION +
        '工厂可以由应用登记，造出的 handle 报什么目标都可以。`build_handle_from_binding`（`src/runtime/protocol.mbt:1755`）在调工厂之前留下声明的目标的副本（`:1761`），再读一次 handle 报的目标（`:1772`）：'
        '与声明的相同就固定成声明的（`:1774`）；状态机的绑定还可以报同一记录上的另一组列，每一列要在绑定的目标里，或是它的 spec 声明自己拥有的（`:1776`、`:1810`）；其余即抛错（`:1779`）。id 固定成由绑定得出的（`:1789`、`:2080`）。'
        '所以属主由 schema 的绑定定。' + _PA)),
    'SC-004': (_G, 'AsyncComputationEngine::attach 内的注册调用', _CLS, _source(
        '本行在 `AsyncComputationEngine::attach` 里（`src/async_computations/engine.mbt:165`；人口派生时调的是 `register_computation`）：为引擎里的每个异步定义造一个 handle，交给控制器。' + _BY_HANDLE + _OWNER + _MIGRATION +
        '定义由应用给，目标与 `compute` 都由它选。这个入口登记的 handle 在解析时要与声明对照（`src/runtime/controller.mbt:1273`、`src/runtime/protocol.mbt:1674`）：schema 在它报的目标上没有异步计算的绑定即抛错（`:2030`），有就把目标与 id 固定成那条绑定的（`:2039`）。'
        '所以属主由 schema 的绑定定。' + _PA)),
    'SC-005': (_G, 'Controller::register_computation 内的注册调用', _PIPE, _source(
        '本行在 `Controller::register_computation` 里（`src/runtime/controller.mbt:1260`）：把调用方给的 handle 交给 `ComputationRegistry::register_handle`，后者把它记为不对照声明（`src/runtime/protocol.mbt:1633`）。自己不写；归类按这个 handle 运行时放行的写。'
        '解析时它的目标固定成它自己报的，schema 里没有这个目标的绑定也接受，条件是 id 不与某条绑定的相同（`:2049`、`:2055`），所以写哪个对象由交 handle 的一方选定，不由声明定。'
        '所在函数与它调的 `register_handle` 都带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:445`、`:305`）；这个类型在模块的 `internal/` 包里，别的模块导入不了，也造不出它的值（`src/internal/kernel/kernel.mbt:6`、`:13`）。非测试源码里没有 `register_computation` 的调用处（facts.txt 第 4 节）。不带前提。')),
})
