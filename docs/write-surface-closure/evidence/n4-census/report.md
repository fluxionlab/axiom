# N4 的只读调查：整体属主的绑定与同一记录上的属性绑定并存

- **来源。** 主 agent 依任务文件 P-22 起的只读调查 sub agent（Claude Opus 5.5 high，2026-12-22，第 40 圈，账本 N-53 (1)）。执行环境拒绝它写报告文件，下面是它返回的报告原文，由主 agent 存入；探针源码与输出由主 agent 从它的暂存目录复制到本目录（两个 `.mbt` 加了 `.txt` 后缀，免得进入构建；两份全量日志的压缩包各约 600 KB，没有存入）。
- **基线。** 提交 `5031a92`。运行在两个暂存克隆里：一个插了桩（改动见 `instrumentation.diff`），一个 `src/` 未改、只加了 `n4c_probes_test.mbt`。全量命令 `moon test --target native -v`，PostgreSQL 用例跑在隔离容器 `127.0.0.1:55439`；探针只用 SQLite。
- **各条的性质。** 标 [运行] 的是实际运行得到的，标 [读码] 的只读了代码。

## 摘要

1. **并存普查 [运行]。** 当前树上有 15 处「`Entity`/`Relation` 绑定与同一记录上的属性绑定并存」，`Schema::compile` 全部接受。它们分布在 11 个测试文件、30 个测试里；非测试的 `src/` 和 `README.mbt.md` 里没有。方法是在 `Schema::compile` 处插桩后跑 native 全量（843 个测试全过），这能抓到经辅助函数或工厂构造的绑定。静态扫描做补查，它唯一的额外命中经核对是误报。漏查范围是 native 全量没有编译到的 schema。
2. **属主的写里带不带那一列 [运行 + 读码]。** 15 处的属主输出都不带另一条绑定的列，留在库里的都是属性计算算出的值，各处都有断言。KeyedProjection 一处还写明了「must NOT be clobbered」。在五个 `*_owned_*` 写入方法上插桩后跑全量：属主写派生列 0 次，正对照能命中。
3. **内核现状 [读码 + 运行探针]。** 属主写路径只比实体名或关系名，不看列；`DerivedFieldGuard` 不在这些路径上（`row_insert.mbt:31-33`）。宿主新建时初值的来源：
   - DataBased 计算由 Phase A 在同一事务里覆盖属主给的值；
   - 事件型计算只在列为空时初始化，属主的值留下；
   - RSM 保留属主给的非空值；
   - ScopedSequence 自带检查：`allow_manual_value=false` 时拒绝，为 `true` 时保留，但计数器不前进，会重号。

   属主改行之后：Count 以被改的列为基数累加，永久偏离（真值 2，实得 100）；Average 和 StateMachine 下一次事件按内部状态改回。
4. **参考实现 [读码]。** 写入层没有通用的列校验，Transform 的输出原样写入。处理分散在各计算的 `getInitialValue` 里：聚合类一律覆盖；StateMachine 在建行者设过该列时断言抛错；ScopedSequence 不允许人工值时抛错；Custom 由用户回调决定。没有查到专门的文档。
5. **若编译拒绝并存 [运行]。** 30 个测试失败，其中 16 个 insert-time RSM 测试正是为这种组合写的。`scheduler.mbt:417-431` 的结构所有权边会失去用途。若规则连视图一起拒，另有 29 种视图并存受影响。

与「排除是否是纯收紧」直接相关的事实：
- 现有测试里没有一次属主写派生列。
- 今天被接受、且属主的值会留在库里的写法有：建行时写事件型 Custom、StateMachine、RSM 列；在 `allow_manual_value=true` 下写 ScopedSequence 列；改行时写任何属性列。
- 声明层面明示允许写入者给值的，只有 `allow_manual_value=true`。现有测试经直接 storage 写入行使它，不经实体属主。

## 1. 并存普查

**结论：** 15 处绑定并存，全部在测试里，全部编译通过。

### 1.1 方法

- **(a) 动态 [运行]。** 在 `Schema::compile` 的两处插入 `n4c_report`：内联脱糖之后（`pre`），成功返回之前（`post`）。插桩源码见 `zz_n4_census.mbt.txt`。
  - 它对每个 `Entity(X)` 或 `Relation(X)` 绑定，以及过滤和合并视图，用 `binding_owned_property_pairs`（`compile.mbt:1996`，与定理 1 用的是同一个函数）列出 X 上属性绑定拥有的列，含 Lookup 与 RSM 的附带列；同一 X 上有 `ExternalProcess` 宿主时也列出。
  - 运行结果：`Total tests: 843, passed: 843`，见 `census-lines.txt`。
  - 能覆盖辅助函数和工厂间接构造的绑定、内联脱糖得到的绑定，以及 `README.mbt.md` 的测试块（4 个块都在日志里显示 `ok`）。
- **(b) 静态补查 [运行]。** `static_scan.py` 扫字面量名字，输出在 `static-scan.txt`，命中 10 个文件。
  - 其中 9 个与动态结果一致。
  - `compiler_passes_test.mbt` 里的 `Document` 是误报：`:584` 与 `:608` 属于两次独立的 `compile_err` 调用。
  - 动态结果多出的 `Doc`、`NoteCard`、`Slot`、`DocTag` 由辅助函数构造，静态扫描把它们列在 `NONLIT` 里。
- **漏查范围。**
  - 动态方法漏掉没有被 native 全量编译到的 schema。只有 `src/driver` 有 js 专属文件，里面没有 schema。
  - `Schema` 只能经 `compile` 构造（字面量在 `compile.mbt:3844-3873`）。非测试代码里的 compile 调用只有 `schema.mbt:49` 和 `migration/recompute_executor.mbt:711`，都经过动态桩，没有命中。

### 1.2 15 处（`pre` 与 `post` 各 43 次编译，没有一次被拒）

| # | 记录 | 整体属主 | 属性绑定 | 位置 | 测试 |
|---|---|---|---|---|---|
| 1 | AuditLog | Entity Transform(Data) | SM `severity_badge` | `runtime/runtime_test.mbt:2619` | `:2602` |
| 2 | InvoiceLine | Entity Transform(Data) | SM `badge` | `computations/transform_contract_test.mbt:154` | `:1115`、`:1122` |
| 3 | MigMir | Entity Transform(Data) | Transform `_isDeleted_` | `migration/migration_destructive_fuzz_wbtest.mbt:415` | `:3114` |
| 4 | Mirror | Entity Transform(Data) | Transform `_isDeleted_` | `migration/state_machine_and_audit_contract_wbtest.mbt:2850` | `:6267` |
| 5 | R1TfEnt | Entity Transform(Event) | ScopedSequence `tf_seq` | `computations/scoped_sequence_host_boundary_test.mbt:380` | `:3381`、`:3388` |
| 6 | R1TfRel | Relation Transform(Event) | ScopedSequence `tf_rel_seq` | 同文件 `:409` | 同上 |
| 7 | Recommendation | Entity Custom（异步） | Custom `label` | `async_computations/async_lifecycle_test.mbt:1291` | `:1863` |
| 8 | UserItem | Relation Custom（异步） | Custom `display_score` | 同文件 `:1315` | 同上 |
| 9 | SmAlert | Entity StateMachine | SM `badge` | `computations/state_machine_contract_test.mbt:1465` | `:2073`、`:2080` |
| 10 | SqReceipt | Entity Transform(Event) | ScopedSequence `receipt_no` | `computations/scoped_sequence_contract_test.mbt:197` | `:1358`、`:1365` |
| 11 | Doc | Entity Transform(Event) | RSM `status`、`version` | `insert_time_rsm_initial_state_test.mbt:210` | `:312`、`:319`、`:326`、`:338` |
| 12 | NoteCard | Entity Transform(Data) | RSM | 同文件 `:395` | `:534`、`:541`、`:548`、`:560` |
| 13 | Slot | Entity KeyedProjection | RSM | `insert_time_rsm_initial_state_paths_test.mbt:293` | `:420`、`:425`、`:430`、`:435` |
| 14 | DocTag | Relation Transform(Event) | RSM | 同文件 `:497` | `:625`、`:630`、`:635`、`:640` |
| 15 | KpDerivedItem | Entity KeyedProjection | Lookup `vendor_name` | `computations/v2_keyed_projection_contract_test.mbt:1074` | `:1582`、`:1590` |

### 1.3 运行时把这种组合当作被支持的形态 [读码]

- `scheduler.mbt:417-431` 有「结构所有权边」：从 `Entity` 或 `Relation` 属主指向同一记录上的 `Property` 或 `Properties` 计算，注释说用途是让新建的行经过 Phase A。
- `insert_time_rsm_initial_state_test.mbt:1-12` 是专门测这种组合的。
- 编译期两者不冲突：属主的键是 `entity:X`，属性的键是 `property:X.p`（`compile.mbt:2045-2061`），定理 1 按键去重。

### 1.4 视图并存 [运行]

过滤和合并视图与属性绑定或外部过程宿主的并存另有 29 种，共 61 次编译成功，清单见 `census-lines.txt`。它们不是绑定，行也不经 `create_owned_entity` 写入。

## 2. 属主的写里带不带那一列

**结论：** 都不带，留下的都是属性计算算出的值，各处都有断言。

- **动态核对 [运行]。** 在 `create_owned_entity`、`update_owned_entity`、`upsert_owned_entity_by_key`、`create_owned_relation`、`update_owned_relation_by_id` 上插桩，对写请求的每个键调 `schema.is_derived_field`（`schema.mbt:720-733`）。
  - 正对照（`positive-control.txt`）：第 40 圈的 N4 探针打印 `N4OWNED|create_owned_entity|rec=Der|col=score…`。
  - 全量运行：843 个测试全过，`N4OWNED` 为 0 行（`owned-lines.txt`）。
- **逐处读码，属主写出的列 → 断言 [读码]：**
  - 1：`note`（`runtime_test.mbt:2182-2186`）→ `:2757` 断言 HIGH。
  - 2：`src_id`、`label`、`line_amount`（`:384-401`）→ `:540` 断言 READY。
  - 3：`label`、`score`（`:245-256`）→ `:1730-1745` 断言行被硬删。
  - 4：`label`（`:2875-2882`）→ `:2950`。
  - 5：`tenant`、`src_id`（`:706-723`）→ `:1054`。
  - 6：只有端点（`:725-745`）→ `:1095`。
  - 7：`product_id`、`score` → `:1645`、`:1647`、`:1701`、`:1719`。
  - 8：属性 `score` → `:1790`、`:1794`、`:1826`、`:1845`、`:1857`。
  - 9：`level`（`:1710-1714`）→ `:1875`。
  - 10：`tenant`（`:260-277`）→ `:585`。
  - 11–14：回调注释原文为「The callback supplies neither `status` nor `version`」（`insert_time_rsm_initial_state_test.mbt:236-247`、`:420-429`，`_paths_test.mbt:319-336`、`:523-540`）→ `itrs_shape` 断言。
  - 15：`org_id`、`item_code`、`vendor_id`、`effective_price`、`score`（`:1222-1230`）→ `:1339`、`:1389`（「must NOT be clobbered」）、`:1429`、`:1459`。
- **内建计算写出的列来自哪里 [读码]。** 全部来自应用回调：`transform.mbt:431-458`、`keyed_projection.mbt:1404-1409`、`async_computations/handle.mbt:125-135`。内核不追加、也不过滤列。

## 3. 内核现在怎么处理

### 写路径的核对 [读码]

- **属主路径只比名字。** `create_owned_entity`（`protocol.mbt:623-636`）、`update_owned_entity`（`:643-663`）、`upsert_owned_entity_by_key`（`:668-686`）只调 `require_entity_owner`（`:454-466`），只比实体名。`create_owned_relation`（`:711-730`）、`update_owned_relation_by_id`（`:735-752`）只调 `require_relation_owner`（`:469-481`），只比关系名。这几条路径都不看列。
- **行插入入口不带守卫。** `row_insert.mbt:31-33` 原文是「Write guards (`DerivedFieldGuard`) are not part of the entry」。
- **属性属主的路径按列核对**：`protocol.mbt:498-531`。
- **应用守卫不在属主路径上。** `DerivedFieldGuard::check_write`（`protocol.mbt:1993-2019`）只由应用和测试写入器调用（`controller.mbt`、`business_transaction.mbt`、`audit.mbt`、`test_writer.mbt`）。应用写 RSM 列会被拒，见 `insert_time_rsm_initial_state_test.mbt:666-684`。
- **storage 层只用派生标记放宽非空要求**，不拦写：`table_map.mbt:296`、`schema_codec.mbt:1733`。

### 宿主新建时的初值 [读码]

- **Phase A**（`scheduler.mbt:1975-2138`）：
  - DataBased 计算总是 `compute_full`，事件型计算只在列为 `NULL` 时初始化（`:2006-2012`、`:2058-2068`）；
  - 写回 `Value` 时只在值不同时才 update（`:1636`、`:1662`）。
- **RSM** 保留属主给的非空 state 和 version（`rsm_init.mbt:629`、`:643-651`、`:664-675`）。
- **ScopedSequence**（`scoped_sequence.mbt:2634-2668`）：`allow_manual_value=false` 时拒绝，为 `true` 时保留且不消耗计数器。
- **StateMachine** 以内部状态为准，没有内部状态时才看列（`state_machine.mbt:612-633`）。
- **Count** 以列为基数累加：`COALESCE(col,0)+delta`（`agg_common.mbt:796-821`）。
- **Average** 以内部状态 `{sum,count}` 为准（`:3170-3190`）。

### 探针 [运行]

源码 `n4c_probes_test.mbt.txt`，输出 `n4c-probes-output-native.txt`。

**A：** 属主 Custom；属性绑定为 Count、Average，以及返回 Skip 的事件型 Custom。

| 步骤 | 列值 | 内部状态 |
|---|---|---|
| 建行，属主给 99 / 123.0 / owner | `item_count=Int(1) avg_amount=Float(10) tag="owner"` | `avg {"sum":10,"count":1}` |
| 属主经 update 写 99 / 123.0 / owner-upd | `99 / 123 / owner-upd` | 不变 |
| 加一个 Item（真值 count=2，avg=15） | `item_count=Int(100) avg_amount=Float(15) tag="owner-upd"` | `{"sum":30,"count":2}` |
| 对照：属主只给 code | `item_count=1 avg=7 tag=Null` | — |

**B1：** StateMachine、`ScopedSequence(allow_manual_value=false)`、RSM。
- 属主建行带 `sm=s1 seq=2 status=sealed version=5`，被拒：`ComputationFailed(computation="box_seq", … cannot be set manually (allow_manual_value=false))`。

**B2：** 同 B1，但 `allow_manual_value=true`。
- 属主那一行 `sm=s1 seq=2 status=sealed version=5` 全部保留。
- 下一行不带值的建行得到 `seq=2`，与人工值重号；计数器为 2。
- 属主那一行没有 `__axiom_sm__` 内部状态键。Ping 之后它按列值从 s1 走到 s2。

**C：** 属主先建行（内部状态写为 s0），再经 update 写 `sm=s2`。
- 改后列为 s2，内部状态仍是 s0。
- Ping 之后列为 s1：按内部状态 s0→s1，覆盖了属主的值。

## 4. 参考实现（v4.13.0，`daf420a`，只读）[读码]

- **写入层不校验列。**
  - `Transform.ts:88-105`、`:127-238` 把回调结果展开进补丁；
  - `Controller.ts:1351-1406`（`applyResultPatch`）的 insert 直接 `storage.create`，update 只去掉 `id`（`:1389-1398`）；
  - `applyResult` 同样如此（`:1263-1299`）。
- **建行后的初值监听。** `Scheduler.ts:359-385` 对宿主的每个 `create` 事件调 `getInitialValue(record)`；返回值不是 `undefined` 时，经 `applyInitialValue`（`Controller.ts:1334-1349`）覆盖写入。
- **各计算的处理：**
  - `Count.ts:24`、`:78` 返回 0；Summation、Average、Every、Any 同类，都覆盖。
  - `StateMachine.ts:218-228` 断言建行者没有设过该列，除非初始态有 `computeValue`；`assert` 会抛错（`util.ts:1-6`）。
  - `ScopedSequence.ts:44-66` 在不允许人工值时抛 `cannot be set manually`，允许时保留。
  - `Custom.ts:232-235` 由用户回调决定，没有回调时返回 `undefined`，即保留建行者的值。
- **测试与文档。** `tests/runtime/scopedSequence.spec.ts:381`、`:439` 断言了人工值被拒。没有查到 StateMachine 断言的测试，也没有查到描述这一情形的文档。

## 5. 若编译拒绝并存 [运行]

- **影响范围。** 1.2 表的 15 处、11 个测试文件、30 个测试会失败；`README.mbt.md` 和非测试 `src/` 不受影响。
- **专门为这种组合写的测试：**
  - 11–14 号的 16 个 insert-time RSM 测试；
  - 1 号测 Phase A 与结构依赖边的测试；
  - 15 号的「不被覆盖」断言（`:1387-1391`）。
- **失去用途的代码。** `scheduler.mbt:417-431` 的结构所有权边，以及 `rsm_init.mbt` 对属主插入路径的物化。
- **若连视图一起拒。** 再加 29 种视图并存（61 次编译成功）。
