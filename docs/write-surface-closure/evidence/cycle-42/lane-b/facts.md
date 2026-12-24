# 第 42 圈 B 路：M-04 第 (2b) 步的事实表

本文件是 M-04 第 (2b) 步（事件通道与异步引擎，14 行）的事实表，供验收者在步提交上读。

- **读的代码。** `src/` 与 `2ffeee0` 相同。探针在步提交 `7e574dd` 上重跑过，`probes/probes-output-native.txt` 首行 `git diff --quiet 2ffeee0 7e574dd -- src` 退出码 0。下文 `文件:行` 都指这份 `src/`。
- **路径简写。** 不带路径的文件名指本目录 `docs/write-surface-closure/evidence/cycle-42/lane-b/` 下的文件；`evidence/…` 指 `docs/write-surface-closure/evidence/…`。`engine.mbt`、`handle.mbt`、`ddl.mbt`、`outbox.mbt`、`scheduled_trigger.mbt`、`external_process.mbt` 在 `src/async_computations/`；`scheduler.mbt`、`controller.mbt`、`protocol.mbt`、`test_writer.mbt` 在 `src/runtime/`；`scoped_sequence.mbt`、`custom.mbt`、`count.mbt`、`summation.mbt`、`agg_common.mbt`、`keyed_projection.mbt`、`record_state_machine.mbt`、`transform.mbt`、`state_machine.mbt` 在 `src/computations/`；`filtered_views.mbt`、`er_storage.mbt` 在 `src/storage/`。
- **栏的含义同 `evidence/cycle-40/lane-b/facts.md` 第 2 节。** 「对照」按「钉住之后」的口径：落在绑定声明的目标之外、又不是生命周期后果的，标**越出**；设计未定的，标**待定**并写出事实；没有绑定可对照的（调用方直接调用的入口、引擎自己的建表），写「无绑定」并写出由谁选定。
- **「由谁选定」的写法。** 「handle」指该计算的代码（内建的或应用的回调）；「应用」指应用写的回调（Custom 的处理函数、异步定义的 `compute` 与 `async_return`）；「调用方」指不在计算上下文里的调用者；「引擎定义」指经 `AsyncComputationEngine::register`（`engine.mbt:33`，总体行 AD-002）登记的 `AsyncComputationDef`。
- **探针。** 都是读码之后执行的：
  - 源文件 `probes/probes.mbt.txt`，入口 `probes/run.sh`，输出 `probes/probes-output-native.txt`；
  - 探针 F（第 0 步基线，第 1–7 步，其中第 1、2、4b 步是对照）、N8（含对照）、N9；
  - `--target native`；每个探针在 SQLite 与隔离的 PostgreSQL（`127.0.0.1:55439`，`with_isolated_pg_db`）上各跑一次，去掉标签前缀后，每个探针在两库上的输出逐行相同（PostgreSQL 上几个测试的输出相互交错，按标签分开比较）；
  - 放在仓库外的副本里跑，不改 `src/`。

## 1. 门禁

- **P1 本步没有跑。** 验收记录第 41 圈 B 路把 P1 定为可选；本步 14 行的写入都经 trait 分派的钩子（`RuntimeHook`、`AsyncTaskLifecycleHook`）或公开入口到达，正是 N-55 所说 P1 看不见的边，事实表不以 P1 为依据。因此没有重新派生两张输入表，也没有跑 `stale_check.py`。

## 2. 事实表

### 2.1 事件进入下游的路径（OV-003、OV-010、OV-017 共用）

- **`ComputationOutput::Mutations`（OV-003）。** `apply_computation_output`（`scheduler.mbt:1513`）先调 `on_sync_output_produced(tx, handle.id(), …)`，再把 handle 给的事件原样推进已发出的事件（`scheduler.mbt:1534`–`:1540`），不查事件的 `record_name`、`record_id`、`kind`、`record`、`old_record` 与存储里的行是否对应（R-10）。这些事件随后路由给下游计算（`scheduler.mbt:2030`、`:2086`），传播末尾交给 `on_mutations_propagated(tx, events)`（`scheduler.mbt:2373`）。
- **`AsyncComputeOutcome::SyncMutations`（OV-010）。** `execute_compute_outcome_in_tx`（`handle.mbt:284`）把应用 `compute` 返回的事件原样包成 `ComputationOutput::Mutations`（`handle.mbt:293`–`:294`），之后同 OV-003，在调度器传播之内。
- **`AsyncReturnApplyResult::Mutations`（OV-017）有两条路径。**
  - **`Resolved` 路径。** 应用的 `compute` 返回 `Resolved` 时，`execute_compute_outcome_in_tx` 当场调 `async_return`，其 `Mutations` 原样包成 `ComputationOutput::Mutations`（`handle.mbt:351`–`:352`），之后同 OV-003，在调度器传播之内，第一阶段看得到（F6）。
  - **`handle_async_return` 路径。** `handle_async_return`（`engine.mbt:625`）里，`apply_return_result_in_tx`（`handle.mbt:174`）把事件原样推进 `emitted`（`handle.mbt:183`–`:186`）；`propagate_mutations_in_tx(…, emitted, run_before_commit=false)`（`engine.mbt:850`–`:857`；函数体 `controller.mbt:1585`，经 `propagate_with_async_hooks` 也调 `on_mutations_propagated`）；再 `notify_before_commit_in_tx(tx, emitted)`（`engine.mbt:864`）。**这条路径不跑第一阶段钩子**（`after_propagation_before_finalize`，F4）：第一阶段只在 `run_phase1_hooks_and_propagate_once`（`controller.mbt:2991`，调用点 `:3501`、`:4453`、`test_writer.mbt:58`/`:146`/`:235`）与 `propagate_mutations_with_phase1_in_tx`（`controller.mbt:1629`）里跑。
- **第四条事件通道（不在本步 14 行内，只记事实）。** `ComputationHandle::compute_batch_incremental`（`protocol.mbt:1067`）返回的事件由调度器原样推入并路由（`scheduler.mbt:2206`–`:2221`），并以 handle 给的事件的 `record_id` 作宿主调 `on_sync_output_produced`。内建实现只有 Count（`count.mbt:354`）与 Summation（`summation.mbt:960`），对应 TR-055、TR-079；trait 行 HX-069。
- **迁移路径（不在本步 14 行内，只记事实）。** 迁移重算对 `ComputationOutput::Mutations` 同样原样收下（`src/migration/recompute_executor.mbt:2854`–`:2857`），属第 (2a) 步的迁移组。

### 2.2 内建计算报出非目标记录事件的情形

- **内建计算自己不构造事件。** 它们 `Mutations` 里的事件都是存储的 owned 写返回的（例：`agg_common.mbt:819`、`:1031`–`:1035`，`keyed_projection.mbt:2674`/`:2856`/`:3190`，`record_state_machine.mbt:1286`，`transform.mbt:1042`/`:1088`/`:1174`/`:1209`/`:1290`/`:1325`，`state_machine.mbt:535`/`:695`）。
- **存储为一次 owned 写报出的非目标记录事件**（都对应真实发生的写，属生命周期后果）：
  - 过滤视图的成员进出：`record_name` 是视图名（`src/storage/filtered_views.mbt:1518`、`:1798`）；内联外键的关系视图迁移（`:2088`）；连接关系视图（`:1908`、`:2201`）。
  - 删除的级联：关系连线的删除（`src/storage/er_storage.mbt:3722`、`:4696`），视图行的删除（`:4039`、`:4069`），依赖实体的级联删除（`:4085`）。
- **框架合成的事件**（与实际写对应）：`Global` 目标值的事件，`record_name` 是字典表名（`scheduler.mbt:1606`、`handle.mbt:207`–`:237`）；`cleanup_async_tasks` 删任务行后合成的 Delete 事件，`record_name` 是任务表名（`engine.mbt:1113`–`:1122`）。
- **报出编造事件的只有应用的代码**：Custom 的处理函数（OV-003，`custom.mbt:429`–`:436` 原样返回）、异步定义的 `compute` 返回 `SyncMutations`（OV-010）、`async_return` 返回 `Mutations`（OV-017）。
- **OV-010 与 OV-017 没有内建的产生者。** 引擎不自带异步定义；`src/` 的非测试代码里，`SyncMutations` 与 `AsyncReturnApplyResult::Mutations` 只在 `handle.mbt` 被消费（`:183`、`:293`、`:351`），没有被构造。因此这两种的事件全部由应用给出，上面「存储报出的非目标记录事件」只经 OV-003 的内建产生者出现。

### 2.3 事件种类 × 钩子行（OV-003、OV-010、OV-017）

「写」栏写钩子从一个事件写到哪张框架表、哪一行、哪几列，以及其中由事件选定的部分。F*n* 指探针 F 的第 *n* 步（`probes-output-native.txt` 中 `[n …]` 的行）；「读码」表示没有用探针跑。OV-017 按 2.1 的两条路径分两栏：「OV-017 R」是 `Resolved` 路径，「OV-017 H」是 `handle_async_return` 路径。

| 钩子行 | 事件种类 | 写 | 由事件选定 | OV-003 | OV-010 | OV-017 R | OV-017 H |
|---|---|---|---|---|---|---|---|
| Outbox `before_commit`（TR-026，`outbox.mbt:1983`；匹配 `:2049`，插入 `:2338`） | 规格 `mutation_types` 所含的种类（Create / Update / Delete） | `_Outbox_` 插一行：`topic`、`source_record`、`record_id`、`mutation_kind`、载荷 | `record_name` 选规格；`record_id`；载荷取自 `record`/`old_record`；`match_exp` 在事件记录上求值 | F5：`forged-ov003` 出一行 | F3：`forged-ov010` 出一行 | 读码（同 OV-003 的路径） | F4：`forged-ov017` 出一行 |
| Outbox `after_propagation_before_finalize`（`outbox.mbt:1960`） | 任意 | 不写（只记时间） | — | — | — | — | 不调用 |
| ScheduledTrigger `before_commit`（TR-037，`scheduled_trigger.mbt:1042`） | Create | `_ScheduledTrigger_` upsert 一行 pending，键 `scheduled_trigger_spec_key(规格名, record_id)`（`:1066`；Create 分支 `:1072` 起），`due_at`/围栏取自 `ev.record` | `record_name` 选规格（`:1063`）；`record_id` 选键；`record` 选到期时刻 | F5：`spec:ord_due:forged-ov003` pending | F3：`spec:ord_due:forged-ov010` pending | 读码 | F4：`spec:ord_due:forged-ov017` pending |
| 同上 | Delete | 按键取消（`:1069`–`:1070`） | `record_id` 选键 | F5：真实行 o1 的触发器 cancelled，o1 行仍在 | 读码（同一函数） | 读码 | 读码（同一函数） |
| 同上 | Update | 按 `changed_keys`、`record`、`old_record` 取消或 upsert（`:1118` 起） | 同 Create，外加 `changed_keys` | 读码 | 读码 | 读码 | 读码 |
| 同上，相关记录重评（`:1291`–`:1294`） | 任意，`record_name` 属规格的相关记录 | 从库里读宿主行再 upsert / 取消 | 只有 `record_name` 触发重评，值取自库 | 读码 | 读码 | 读码 | 读码 |
| ScheduledTrigger `after_propagation_before_finalize`（`scheduled_trigger.mbt:994`） | 任意 | 不写（只记时间） | — | — | — | — | 不调用 |
| ExternalProcess 第一阶段（TR-016，`external_process.mbt:1057`；合并 `:1074`） | Create / Update（宿主实体） | 宿主行的 `attempt_fence_property` 列：`advance_external_process_fence`（`:1220`）写成「事件记录里的围栏 + 1」（`:1215`–`:1219`）；并暂存命令（`:1237`） | `record_name` 选流程；`record_id` 选宿主行；`record` 里的状态列决定是否触发、围栏列决定写入的值 | F5：真实行 j1 的围栏从 1 变 501（事件给 500） | F7：围栏变 1201（事件给 1200） | F6：围栏变 901（事件给 900） | 不调用：F4 伪造 j1 围栏 700，围栏仍为 1 |
| ExternalProcess `before_commit`（TR-017，`external_process.mbt:1278`） | 有暂存命令的宿主 | `_Outbox_` 插命令行（`:1380`）；配了超时则 `_ScheduledTrigger_` 先取消再 upsert 超时行（`:1399`、`:1417`） | 经第一阶段暂存的 `record_id`、事件记录中的字段 | F5：多一行 `job.ep` / `external_process_dispatch` | F7：再多一行 | F6：再多一行 | 不触发：F4 无新的 `job.ep` 行 |
| 同上，取消路径（`:1434`–`:1540`） | Delete 或不在飞行中的宿主事件 | `_ScheduledTrigger_` 取消该宿主的超时行（`:1449`、`:1535`） | `record_id` 选宿主；`kind` 选分支 | 读码（探针未配超时） | 读码 | 读码 | 读码（`before_commit` 会调用） |
| AsyncComputationEngine `on_mutations_propagated`（TR-010，`engine.mbt:423`） | Delete（`record_name` 等于某 `Property` 目标定义的宿主实体） | 该定义任务表中 `host_record_id = record_id` 的行：默认 `ParkOrphanedRecord` 置空宿主列（`:326`–`:337`），`DeleteOnHostDelete` 删 pending/success 行再置空（`:301`–`:324`） | `record_name` 选定义（`:438`）；`record_id` 选行 | F5：伪造删除 a1（行仍在）后，a1 的任务 `host_linked=false` | 读码（同一调用点） | 读码 | 读码（`propagate_with_async_hooks` 同样调用） |
| 下游计算重算 | 任意 | 下游计算各自的 owned 写 | 依下游的实现，有的只取 `record_id` 回库重读（如 `transform.mbt:1146`–`:1165`） | 不作为保留理由（P-4 补充结论八） | 同左 | 同左 | 同左 |

三个对照：F1（应用计算返回 `Skip`）与 F2（异步定义返回 `SyncValue`）之后，`_Outbox_`、`_ScheduledTrigger_`、围栏、任务行与 F0 基线相同；F4b（`handle_async_return` 应用 `AsyncReturnApplyResult::Value`）之后，`_Outbox_`、`_ScheduledTrigger_`、围栏与 F4 相同，只有 a1 的 `score` 变了。编造的事件没有在存储里留下行：每一步之后 `Ord` 都只有 1 行（o1）。

### 2.4 十四行

| 行 | 写的对象（表、行、列） | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|---|
| TR-007 `on_setup` | 每个已登记定义的任务表：`CREATE TABLE IF NOT EXISTS` 与索引 | 表名：`resolve_task_table_name(def.target, def.config)`（`engine.mbt:45`；`ddl.mbt:5`–`:19`，`task_record_name` 非空时原样用）——引擎定义；定义由调用方经 `register` 给出 | `engine.mbt:343`；`ddl.mbt:139`、`:156` | 无绑定：不是替哪个计算的输出写，属 AD-002（`register` 登记的定义）。D-12（定义须对上绑定）在本树没有落地：`attach` 仍直接 `register_computation`（`engine.mbt:75`–`:83`） | 读码 |
| TR-008 `on_sync_output_produced` | 定义的任务表：删 pending / success 行；`Property` 目标只删 `host_record_id = host_id` 的行，其余目标删全部（`invalidate_unapplied_in_tx`，`engine.mbt:114`、`:130`–`:150`） | 表：调度器传入的 `handle.id()`（`scheduler.mbt:1536`）对应的定义（`engine.mbt:378`）；行：定义的目标与调度器的 `host_id` | `engine.mbt:371`、`:393` | 替计算写入（该异步计算同步出值时作废未应用的任务）。钉住之后落在定义自己的任务表内；`handle.id()` 与别的计算撞名在建调度图时被拒（`scheduler.mbt:674`，N9） | N9：声明一个 id 等于异步定义 id 的 Custom 绑定，`setup` 报 `DuplicateComputation("ah_score")`（两库） |
| TR-009 `on_async_scheduled` | 定义的任务表：插 pending 行（`args`、`freshness_key`、`host_record_id`）；`Property` 目标先把同宿主旧行的 `host_record_id` 置空（`insert_pending_task_in_tx`，`engine.mbt:159`、`:176`–`:220`） | 表：`handle.id()`（`scheduler.mbt:1526`–`:1532`，`engine.mbt:407`）；`args`、`freshness_key`：handle 的 `AsyncScheduled` 载荷（`ddl.mbt:325`–`:344`，有 `args`/`freshnessKey` 时取之）；宿主：调度器 | `engine.mbt:399`、`:411`、`:417` | 替计算写入。钉住之后在定义自己的任务表内；载荷由该计算自选，属其输出。撞名同 TR-008（N9） | N9 同上；F0 基线 a1 有一行 pending |
| TR-010 `on_mutations_propagated` | 见 2.3 末行：任务表中宿主行的 `host_record_id`（置空）或 pending/success 行（删） | 事件的 `record_name`、`record_id`——真实写时由存储报出，handle 报出的事件由 handle 选定（R-10） | `engine.mbt:423`、`:430`、`:438`、`:441`；`engine.mbt:292`–`:337` | 真实宿主删除时是生命周期后果；**越出**：另一个计算报出的编造 Delete 事件改写该定义的任务行，入口是 OV-003 / OV-010 / OV-017 | F5（两库）：a1 行仍在，任务 `host_linked=false` |
| TR-011 `complete_task_as_worker` | 定义的任务表：`UPDATE … SET result, status='success' WHERE id = task_id`，只按 id 过滤，不看现状态 | 表：调用方给的 computation id；行：调用方给的 `task_id`；`result`：调用方。走调用方的 driver，不在框架事务内，不要 Cap | `engine.mbt:528`、`:537`–`:557` | 无绑定：调用方入口，本行自身。已 applied 的任务可被改回 success 并换结果，`handle_async_return` 再应用一次——**待定**（设计没有规定 worker 回写能否改终态行） | F4b（两库）：对已 Applied 的任务再写 `"again"`，`rows=1`、状态回到 Success；再调 `handle_async_return` 得 `Applied`，a1 的 `score` 由空变成 `"returned"` |
| TR-012 `invalidate_unapplied_tasks` | 定义的任务表：删 pending / success 行，范围由 `AsyncInvalidationScope` 定 | 表：调用方给的 id；行：调用方给的范围。框架事务 `run_in_retryable_framework_transaction(Cap::mint(), …)` | `engine.mbt:564`、`:572`–`:578` | 无绑定：调用方入口，本行自身 | 读码 |
| TR-013 `handle_async_return` | ① 任务行状态（applied / skipped，`engine.mbt:727`、`:761`、`:805`、`:858`）；② `async_return` 的结果：`Value`、`EntityRecords`、`RelationLinks` 经 owned 方法写（`handle.mbt:187`–`:269`），`Mutations` 原样传播（OV-017）；③ 传播触发的 `before_commit` 钩子（2.3） | ①：调用方的 `task_id`；②的属主：`ComputationContext::new(…, active_owner=Some(entry.def.target))`（`engine.mbt:826`–`:832`）——引擎定义；②的内容：应用的 `async_return` | `engine.mbt:625`、`:639`、`:839`、`:843`、`:850`–`:864` | 替计算写入。owned 写守卫按定义目标查，钉住（D-12）之后在绑定内；`Mutations` 分支**越出**，计在 OV-017 | F4、F4b（两库） |
| TR-014 `cleanup_async_tasks` | 各任务表：删终态行（`DELETE … RETURNING`，`engine.mbt:1069`–`:1103`）；合成 Delete 事件（`record_name` = 任务表名）传播并跑 `before_commit`（`:1141`）；应用回调 `on_tasks_deleted` 拿到 `storage` 与 `tx`（`:1126`–`:1137`，即 HX-001、HX-002） | 状态：调用方（须为终态，`:1247`–`:1261`）；表：已登记的全部定义；事件名：`task_record_name`（定义的配置，`register` 时不与实体名比对；`Schema::compile` 只查标识符合法，`src/core/schema.mbt:1887`） | `engine.mbt:1237`、`:1274`、`:933` | 无绑定：调用方入口，本行自身。回调拿到的句柄按 HX-001/HX-002 已有的处置；合成事件的名字若与实体名相同会被钩子当作该实体的删除——本树是否允许这样的表名并能建成，没有用探针验证（问题 Q2） | 读码 |
| TR-070 `ScopedSequenceHandle::reserve_sequence_range_in_tx` | `_RealDictionary_` 的一行：键 `seq_counter_key(spec.name, scope_key)` = `"__axiom_seq__:" + 名 + ":" + scope`（`scoped_sequence.mbt:1816`），先 CAS 播种（`initial_value - step` 或初始化器）再原子加 `step × count`（`allocate_steps_in_tx_for_spec`，`:2101`） | spec（名、`step`、`initial_value`）：构造 handle 的人——`ScopedSequenceHandle::new` 公开（`:231`），不查 schema；`scope_key`、`count`、`ctx`：调用方 | `scoped_sequence.mbt:2256` | **越出**：计数器只靠 spec 的名字与声明的序列相认；在任一计算上下文里用自造的 handle 即可推进声明序列的计数器（内部状态写只查键前缀） | N8（两库）：应用计算 `n8_app` 内用 step 7000 的 handle 保留得 `[8051]`，之后声明序列给出 8052 |
| TR-071 `ScopedSequenceHandle::reserve_sequence_range` | 同 TR-070 的计数器行 | 同 TR-070；另有调用方给的 `ERStorage` 与 driver，自开 ReadCommitted 事务（`:2311`），`ComputationContext::new(Cap::mint(), storage, tx, now_ms)` 不带属主（`:2323`） | `scoped_sequence.mbt:2286` | **越出**，同 TR-070；且库由调用方选定 | N8（两库）：`ERStorage::new` + 同一 driver，step 50 得 `[1051]` |
| TR-072 `reserve_sequence_range`（根包再导出 `src/facade.mbt:422`） | 同 TR-070 的计数器行 | spec：调用方（不在 schema 里查）；`scope_key`、`count`：调用方；事务：`run_in_retryable_framework_transaction(Cap::mint(), …)`，`ComputationContext::new(Cap, controller.storage(Cap), tx, now_ms)` 不带属主（`:2398`–`:2410`） | `scoped_sequence.mbt:2381` | **越出**：同名的伪造 spec 改步长、为尚无计数器的 scope 播种任意初值；名字未声明时写任意 `__axiom_seq__:` 键 | N8 对照（两库）：声明的 spec 得 `[3]`，下一张 4。N8：step 1000 得 `[1001]`，下一张 1002；新 scope 用 `initial_value=900` 得 `[900]`，该 scope 的第一张声明值为 901 |
| OV-003 `ComputationOutput::Mutations` | 2.3 各行 | 事件的全部字段：handle（应用的 Custom 处理函数） | `scheduler.mbt:1534`–`:1540` | **越出**：编造的事件驱动 Outbox、ScheduledTrigger、ExternalProcess（第一阶段与 `before_commit`）、异步引擎写框架表与真实宿主行的围栏列 | F5（两库）；对照 F1 |
| OV-010 `AsyncComputeOutcome::SyncMutations` | 同 OV-003 | 应用的 `compute` | `handle.mbt:293`–`:294` | **越出**，钩子行同 OV-003（含第一阶段） | F3、F7（两库）；对照 F2 |
| OV-017 `AsyncReturnApplyResult::Mutations` | `Resolved` 路径：2.3 全部钩子行；`handle_async_return` 路径：除第一阶段之外的各行 | 应用的 `async_return` | `handle.mbt:351`–`:352`（`Resolved`）；`handle.mbt:183`–`:186`、`engine.mbt:850`–`:864`（`handle_async_return`） | **越出**：`Resolved` 路径同 OV-003；`handle_async_return` 路径经 `before_commit` 与 `on_mutations_propagated`，不到第一阶段 | F4、F6（两库）；对照 F4b |

## 3. 是否替计算写入

- **替计算写入**：TR-008、TR-009、TR-013（以引擎定义为属主）；TR-070 在某个计算的上下文里写，但写的是另一个（声明的）计算的计数器。
- **不替计算写入**：TR-007（建表，属 AD-002 登记的定义）；TR-010（引擎对宿主删除的反应，事件来源见 2.3，入口是三条 OV 行）；TR-011、TR-012、TR-014、TR-071、TR-072（调用方入口，本行自身）。
- **三条 OV 行**：写的是事件，本身不落库；落库的是钩子行（2.3），属 TR-010、TR-016、TR-017、TR-026、TR-037。

## 4. 孪生与判断数

按设计第 6 节：一行计 1 个判断；孪生行（请求部分的种类与「由谁选定」都相同）合计 1 个。

| 组 | 行 | 相同之处 | 判断数 |
|---|---|---|---|
| S2 | OV-003、OV-010 | 事件全部字段由应用代码选定；都在调度器传播内，到达的钩子行相同（含第一阶段，F5、F7） | 1 |
| 其余 | TR-007、TR-008、TR-009、TR-010、TR-011、TR-012、TR-013、TR-014、TR-070、TR-071、TR-072、OV-017 | 各自的写对象或「由谁选定」两两不同。例：三条序列行写同一个计数器，但 TR-070 在某个计算的上下文里写（第 3 节归「替计算写入」），TR-071、TR-072 是调用方入口，TR-071 还由调用方选定库（`ERStorage` 与 driver）；OV-017 的 `handle_async_return` 路径不到第一阶段；TR-008 与 TR-012 都删 pending/success 行，但范围分别由调度器与调用方选定 | 12 |

合计 14 行，13 个判断。

## 5. B1 重算

- **第 (2b) 步的剩余行数：0。** 本步做完了 (2b) 的 14 行（第 41 圈 B 路验收记录「下一步要达成的结果」所列）。
- **与上一轮 B1 的比较。** 第 41 圈估 (2b) 1 步，实际 1 步，相符。

## 6. 给主 agent 的问题

- **Q1。** TR-011：worker 回写只按 `task_id` 过滤，可把已 applied 的任务改回 success 并换结果，`handle_async_return` 会再应用一次（F4）。这是 worker 协议允许的重放，还是应只写 pending 行？设计里没有找到规定。
- **Q2。** TR-014 合成的 Delete 事件以任务表名为 `record_name`，任务表名可由 `AsyncConfig.task_record_name` 原样给出，`register` 不把它与实体名比对。若它与某个实体名相同（且两张表能共存），钩子会把清理当作该实体的删除。本步没有用探针验证这一组合能否建成；是否需要在下一步补探针？
- **Q3。** 第四条事件通道 `compute_batch_incremental`（2.1 末条，TR-055、TR-079、HX-069）不在本步 14 行内；R-10 落地时是否一并覆盖？
