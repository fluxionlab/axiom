# 第 42 圈 B 路验收者的独立表：M-04 第 (2b) 步（事件通道与异步引擎）

本文件在读工作者的任何材料（`proposal.md`、`retro-entry.md`、`facts.md`、`probes/`、步提交说明）之前写成并单独提交。

## 0. 所用提交号（设计契约 1 C 类「验收者的读入步骤」）

1. 取提交号（只用输出提交号的命令）：
   - `P` = `51a4b9b`（`git log --format=%h -n1 -- docs/write-surface-closure/evidence/cycle-42/lane-b/proposal.md`）；
   - `Q` = `2ffeee0`（`git log --format=%h -n1 $P -- docs/write-surface-closure/write-surface-closure-acceptance.md`）；
   - 步提交：本步不是裁定步，`population.md` 未改（`git log --format=%h $Q..$P^ -- docs/write-surface-closure/population.md` 输出为空），按读入步骤第 1 步「非裁定步，限定为该步改动的文件」，取 `git log --format=%h $Q..$P^ -- docs/write-surface-closure/evidence/cycle-42/lane-b/`：`3a3c22d`、`86ee029`、`7e574dd`、`4128fcc`；
   - `P^` = `4128fcc`；第一个步提交的父提交 = `2ffeee0`（即 `Q`，本步的派发提交）。
2. 判据：验收记录（工作树与 `P^` 相同，`git diff --quiet 51a4b9b^ -- <验收记录、设计、任务文件、账本>` 退出 0），读末尾第 41 圈 B 路一节「下一步要达成的结果」与预期；运行记录从 `git show 51a4b9b^:docs/write-surface-closure/retro.md` 读（只读了第 41 圈主 agent 的派发条目）。
3. 事实：无归类视图由 `evidence/cycle-30/regen.sh 4128fcc <暂存目录>` 生成（`population.md: identical to 4128fcc`，`violations 0`），只打开 `view.md`；源码读 `P^` = `4128fcc` 的 `src/`，在暂存子目录的普通克隆里检出。`git diff --stat 2ffeee0 4128fcc -- src` 为空：`src/` 与派发提交相同（A 路第 (3) 步尚未并入本路分支）。
4. 本文件提交之后才读提案、步提交说明与工作者的证据。

**读序偏离（如实记）。** 本角色在读设计的读入步骤之前，第一条命令里运行过 `git log --oneline -5`，看到了本步五个提交的标题：提案提交的标题（「第 42 圈 B 路 M-04 第 (2b) 步的工作者提案与运行记录，见 evidence/cycle-42/lane-b/proposal.md」）与四个步提交的标题（「M-04 第 (2b) 步，行见 …」「补正，行见 …」「探针在步提交上重跑，行见 …」两次）。另外为核对结构条件之外，运行过 `git diff --name-only 2ffeee0 51a4b9b^`，看到步提交里的文件名：`facts.md`、`probes/probes-output-native.txt`、`probes/probes.mbt.txt`、`probes/run.sh`。这些输出里没有任何一行的对象、由谁选定或越出；没有打开这些文件。

## 1. 范围

14 行：TR-007–TR-014、OV-003、OV-010、OV-017、TR-070–TR-072（第 41 圈 B 路「下一步要达成的结果」；设计第 6 节 M-02 一段「M-04 第 (2b) 步」）。`文件:行` 都是 `4128fcc` 上的位置（`view.md` 的位置是 `0a81e35` 上的，下表不用）。

「钉住的绑定」：在本提交上 D-11（第 (3) 步）、D-12（第 (4) 步）都未落地，异步定义 `AsyncComputationDef` 的目标与配置由 `AsyncComputationDef::new` 的调用方给出（`src/async_computations/pkg.generated.mbti:81`），不对照 schema；`AsyncComputationEngine::register`（`engine.mbt:33`）只查 id 与任务表名的唯一性。下表「对照」一栏把「由定义选定」与「由钉住的绑定求出」分开写。

## 2. 异步引擎：TR-007–TR-014

共同事实：
- 任务表名 `resolve_task_table_name(def.target, def.config)`（`ddl.mbt:5`–`:21`）：`config.task_record_name` 非空时直接用它，否则 `_AsyncTask_<目标>`。`Schema` 对 `task_record_name` 只查是不是合法标识符（`src/core/schema.mbt:1887`–`:1891`），`register` 只查任务表名没有被另一条异步定义占用（`engine.mbt:46`–`:56`）；没有任何一处查它与实体或关系的物理表不同名。
- 引擎各写都按 `entry.task_table_name` 拼 SQL、经 `tx.execute` / `driver.execute` 直接执行（不经 `ERStorage`）。

| 行 | 写入的对象（表、行、列） | 由谁选定 | 对照 | 是否替计算写入 / 所属人口行 |
|---|---|---|---|---|
| TR-007 `on_setup`（`engine.mbt:343`–`:356`） | DDL：每个已登记定义的任务表 `CREATE TABLE IF NOT EXISTS` 与两个索引（`ddl.mbt:139` 起） | 表名由定义的 `target`/`config` 选定（见共同事实）；`driver` 是参数。trait 方法公开，持有引擎与 driver 的一方可以直接调用 | 表名不由钉住的绑定求出。`task_record_name` 与实体表同名时，`IF NOT EXISTS` 使建表静默跳过（读码推断，未运行；后果见 TR-008、TR-012） | 不是替计算写入；框架为本计算建自己的任务表 |
| TR-008 `on_sync_output_produced`（`engine.mbt:371`–`:396`） | 该计算任务表里 `status IN ('pending','success')` 的行：`Property`/`Properties` 目标按 `host_record_id = host_id` 删，其余目标全表删（`invalidate_unapplied_in_tx`，`engine.mbt:114`–`:156`） | 计算由参数 `computation_id` 选（须已登记），范围由参数 `host_id` 选，参数 `target` 被忽略、用 `entry.def.target`。内核的调用方是 `apply_computation_output`（`scheduler.mbt:1535`、`:1543`、`:1572`）与批量分支（`scheduler.mbt:2211`），传 `handle.id()` 与调度器的宿主 | 写落在本计算自己的任务表之内，无越出；`task_record_name` 撞实体表时这条 `DELETE` 落在实体表上（同 TR-007，读码推断，未运行） | 替计算写入（计算产出同步结果时作废它未应用的异步任务）。触发它的是计算的输出（OV-003 等），不是事件 |
| TR-009 `on_async_scheduled`（`engine.mbt:399`–`:420`） | 本计算任务表：`Property`/`Properties` 先 `UPDATE … SET host_record_id = NULL WHERE host_record_id = host_id`，再 `INSERT (status='pending', args, result=NULL, freshness_key, host_record_id)`；其余目标 `INSERT` 时上下文列（`scope_context_column_name`，`ddl.mbt:110`）写定义的目标名（`engine.mbt:159`–`:289`） | `args` 与 `freshness_key` 由载荷给出：载荷是计算 `compute` 返回的 `Async(args~, freshness_key~)` 经 `encode_async_schedule_envelope` 包成（`handle.mbt:359`–`:369`），显式 `freshness_key` 或 `args.freshnessKey` 优先于配置（`ddl.mbt:268`–`:313`）；宿主由调度器给；计算由 `computation_id` 选 | 本计算自己的任务表，无越出。计算选的 `freshness_key` 只影响本表内的新鲜度分区 | 替计算写入（排定异步任务） |
| TR-010 `on_mutations_propagated`（`engine.mbt:423`–`:446`） | 对每个 `Delete` 事件（按 `record_name`、`record_id` 去重），凡宿主实体等于 `ev.record_name` 的 `Property` 异步定义：`DeleteOnHostDelete` 删该宿主 `pending`/`success` 的任务并把其余任务的 `host_record_id` 置空；`ParkOrphanedRecord` 只置空（`engine.mbt:292`–`:340`） | 行由事件的 `record_name` 与 `record_id` 选定。事件来自调度器在一次传播里汇集的 `events`（`scheduler.mbt:2372`–`:2374`），其中包括计算经 `Mutations` 一类输出交来的事件，未经核对 | **事件通道上的越出（R-10）**：计算交一条伪造的 `Delete`（宿主名 + 一个活着的宿主 id）即可让引擎删除或断开另一条计算在该宿主上的未完成任务；该宿主的任务此后在 `handle_async_return` 第 4 步按 `OrphanedRecord` 跳过（`engine.mbt:723`–`:777`）。读码推断，未运行 | 替计算写入（宿主删除时的任务处置） |
| TR-011 `complete_task_as_worker`（`engine.mbt:528`–`:559`） | 任务表一行：`UPDATE SET result = <调用方 JSON>, status = 'success' WHERE id = task_id` | 表由 `computation_id`（须已登记）选；行 `task_id`、值 `result` 由调用方选；`driver` 是调用方的参数 | 不经任何绑定；写的是任务协议的结果栏，值经 `handle_async_return` 交给定义的 `async_return` 回调后才落到目标上 | 不是替计算写入：模拟外部工作者交回结果。属 TR-011 本行 |
| TR-012 `invalidate_unapplied_tasks`（`engine.mbt:564`–`:583`） | 同 TR-008 的 `DELETE`，在内核铸造能力的可重试事务里执行（`engine.mbt:572`–`:579`） | 计算由 `computation_id`、范围由调用方给的 `AsyncInvalidationScope`（`PropertyHost(id)` 或 `All`）选 | 本计算自己的任务表；`task_record_name` 撞实体表时同 TR-008 | 不是替计算写入：公开的维护入口。属 TR-012 本行 |
| TR-013 `handle_async_return`（`engine.mbt:625`–`:877`） | (a) 任务行 `status` 置 `skipped`/`applied`（`mark_task_status_in_tx`，`engine.mbt:586`–`:609`，调用于 `:727`、`:761`、`:805`、`:858`）；(b) 以 `active_owner = Some(entry.def.target)` 构造上下文（`engine.mbt:826`–`:832`），回调 `async_return` 拿到它（`AsyncReturnContext.comp_ctx`）可调上下文的公开写方法；(c) `apply_return_result_in_tx`（`handle.mbt:174`–`:278`）：`EntityRecords` 全删重建目标实体、`RelationLinks` 全删重建目标关系、`Value` 写全局键或宿主属性、`Mutations` 原样并入 `emitted`；(d) `propagate_mutations_in_tx(run_before_commit=false)` 后 `notify_before_commit_in_tx(emitted)`，提交后 `notify_after_commit` | 任务由调用方的 `computation_id`、`task_id` 选；属主是定义的 `target`；`Property` 的宿主取任务行的 `host_record_id`（由 TR-009 写入）；值由回调按结果（TR-011 写入）给出；事件由回调的 `Mutations` 给出 | (b)(c) 的属主由定义选、不由钉住的绑定求出：D-12 已点名的路，第 (4) 步关。(c) 的 `Mutations`：**越出**，OV-017。(d) 不跑第一阶段钩子（见第 3 节） | 替计算写入。`mark_task_status_in_tx` 是本行自己的簿记 |
| TR-014 `cleanup_async_tasks`（`engine.mbt:1237`–`:1311`，`cleanup_single_task_table_in_tx` `:933`–`:1150`） | 每张已登记任务表里、所在 `freshness_key` 分区不再含 `pending`/`success` 的终态行：`DELETE … RETURNING`；随后为每行造一条 `Delete` 事件（`record_name` = 任务表名，`:1110`–`:1123`），交 `propagate_mutations_in_tx(run_before_commit=true)`（`:1141`–`:1146`），提交后 `notify_after_commit` | 状态集由调用方给，只许终态（`:1247`–`:1261`）；表与行由引擎按分区规则选。回调 `on_tasks_deleted` 由调用方给，收到 `AsyncCleanupHookContext { storage, tx, … }`（`types.mbt:166`，`pub(all)`） | 删除本身无越出。回调拿到 `tx : &TransactionConn`：可直接执行 SQL（`ERStorage` 写方法已加闸，`tx` 没有）。这是句柄交出，属人口的交出句柄一栏（`view.md` 本行写 `callback-param`），不在本步的写入对象里 | 不是替计算写入：维护入口。属 TR-014 本行；回调交出的 `tx` 另见该行的交出句柄 |

孪生：TR-008 与 TR-012 的写入对象、请求部分相同（本计算任务表、`pending`/`success`、范围由参数选），区别只在入口（trait 钩子由内核以 `handle.id()` 调用 / 公开维护方法）。按第 6 节「由谁选定」：TR-008 在内核路径上由调度器选，TR-012 由应用选。本角色不计为孪生。

## 3. 事件通道：OV-003、OV-010、OV-017

### 3.1 三个变体怎样进入传播

- **OV-003 `ComputationOutput::Mutations`**：`apply_computation_output`（`scheduler.mbt:1534`–`:1541`）先对异步钩子调 `on_sync_output_produced`（TR-008），再把事件原样推入 `emitted_out`；调度器把它们追加进本次传播的 `events`、按 `record_created` 记入新建集、按 `route_event` 路由给下游（`scheduler.mbt:2358`–`:2368`、`:2027`–`:2030`、`:2083`–`:2086`）。没有核对事件的记录名、id、种类或内容是否对应一次真实的写。
- **OV-010 `AsyncComputeOutcome::SyncMutations`**：`execute_compute_outcome_in_tx` 把它原样转为 `ComputationOutput::Mutations`（`handle.mbt:293`–`:294`），此后与 OV-003 相同。`Resolved` 分支里回调返回的 `AsyncReturnApplyResult::Mutations` 也转为 OV-003（`handle.mbt:351`–`:352`）。
- **OV-017 `AsyncReturnApplyResult::Mutations`**（`handle_async_return` 路径）：`apply_return_result_in_tx` 原样推入 `emitted`（`handle.mbt:183`–`:186`）；`propagate_mutations_in_tx(…, run_before_commit=false)`（`engine.mbt:850`–`:857`）走调度器（同上，含 `on_mutations_propagated`），然后 `notify_before_commit_in_tx(emitted)`（`engine.mbt:864`，`controller.mbt:1730`–`:1739`）。这条路径**不调** `after_propagation_before_finalize`。
- 同类而不在三变体之内的：`ComputationHandle::compute_batch_incremental` 直接返回事件数组（`runtime/pkg.generated.mbti:889`），调度器同样原样追加（`scheduler.mbt:2205`–`:2223`）；迁移重算对 `Mutations` 同样原样并入 `emitted_out`（`src/migration/recompute_executor.mbt:2854`–`:2857`）。供第 (5) 步定判据时一并考虑。
- `RecordMutationEvent` 是 `pub(all)`（`storage/pkg.generated.mbti:697`），应用的计算（`Custom` 的 `compute_full` 等返回 `ComputationOutput`，`computations/pkg.generated.mbti:79`–`:84`；异步定义的 `compute`/`async_return`）可以造任意内容的事件。

### 3.2 内建计算在哪些情形下报告非目标记录的事件

内建计算放进 `Mutations` 的事件都是存储层在本次写里推入 `emitted` 的事件（内建计算里不自造 `RecordMutationEvent`；全仓非测试代码里只有 `handle.mbt:228`、`scheduler.mbt:1606` 为全局键目标本身造事件，`engine.mbt:1114` 为任务表行造事件，`external_process.mbt:1363` 造一条只用于取主体引用的事件）。存储层的一次写会为写入目标之外的记录发出事件：

1. **删除的级联**（`ERStorage::delete_in_tx`，`er_storage.mbt:3203`；文档注释 `:3198`–`:3202`）：
   - 引用被删记录的连接表关系行：每条一个 `Delete`，`record_name` 为关系名（`:3715`–`:3729`）；
   - 内联外键指向被删记录、本身存活的别的实体的行：外键置空的 `Update`（`:3781`–`:3794`）；
   - 按 `is_target_reliance` 级联删除的依赖记录（别的实体）及其过滤视图成员：`Delete`（`:4054`–`:4095`）。
2. **过滤视图**：对基础实体或关系的写，按视图成员的变化发出 `record_name` 为视图名的事件（如 `:4041`、`:4071`；建关系时 `emit_creation_join_rel_view_events_in_tx`，`:4474`）。
3. **内联外键指向他实体时的跨实体视图**：插入带内联外键的行时，先收集被指向记录一侧的视图前置检查（`er_storage.mbt:799`–`:825`），写后按其结果发出他实体记录的视图事件（`settle_before_view_checks_in_tx`）。
4. **聚合自动建宿主**（`ensure_group_host_by_key`，`protocol.mbt:784` 起）：宿主实体的新记录 `Create`，经 `auto_created_host_events` 进入传播（`scheduler.mbt:2147`–`:2160`），不经 `Mutations`。

具体由哪些内建计算触发：`Transform`（`transform.mbt:439`–`:656`，含 `delete_owned_entity`、`delete_owned_relation`）、`KeyedProjection`（`keyed_projection.mbt:1556`、`:2561`、`:2579` 的 `delete_owned_entity` 等）、异步定义的 `SyncEntityRecords`/`SyncRelationLinks`/`EntityRecords`/`RelationLinks`（`replace_entity_records_in_tx` 先 `delete_owned_entity(…, All)`，`handle.mbt:126`–`:136`）。所以「事件的记录等于目标的记录」在合法的内建输出上不成立（与 F-16 一致）；可区分的性质是「事件来自本上下文里一次经属主校验的存储写」，不是「事件的记录名等于目标」。这是读码结论，第 (5) 步定判据时以运行为准。

### 3.3 事件 × 钩子行：引起的框架表写

内核里实现 `RuntimeHook` 的是 `OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine`，实现 `AsyncTaskLifecycleHook` 的是 `AsyncComputationEngine`。三个 `RuntimeHook` 的 `after_commit` 与 `on_async_scheduled` 都是空方法（`outbox.mbt:2359`–`:2377`、`scheduled_trigger.mbt:1403`–`:1419`、`external_process.mbt:1550`–`:1568`）；`OutboxEngine` 与 `ScheduledTriggerEngine` 的 `after_propagation_before_finalize` 只记时间戳、返回空（`outbox.mbt:1960`–`:1970`、`scheduled_trigger.mbt:994`–`:1001`），不写表。

| 钩子行 | 事件种类 | 引起的写（表、行、列） | 由事件的哪些部分选定 | OV-003/OV-010 可达 | OV-017 可达 |
|---|---|---|---|---|---|
| TR-026 `OutboxEngine::before_commit`（`outbox.mbt:1983`–`:2356`） | `Create`、`Update`、`Delete`（按声明的 `mutation_types`；`trigger_on_enter_match` 时只 `Create`/`Update`） | `INSERT` `_Outbox_` 一行（`insert_outbox_entry_in_tx`，`outbox.mbt:1790`）：`source_record`、`record_id`、`mutation_kind`、`payload_json`、`old_record_json`、`subject_refs_json`、`interaction_name` | 匹配：`record_name` 对声明的 `source_record`、`kind`、`match_exp` 对事件的 `record`/`old_record`；载荷与 id 取自事件。事务内 `_InteractionEvent_` 事件的 `interaction_name` 还决定交互名过滤（`:2012`–`:2076`），伪造一条 `_InteractionEvent_` 的 `Create` 即可满足 | 是（经 `Controller` 各路径的 `before_commit`，如 `controller.mbt:3769`–`:3771`） | 是（`notify_before_commit_in_tx`） |
| TR-037 `ScheduledTriggerEngine::before_commit`（`scheduled_trigger.mbt:1042`–`:1400`） | `Delete` | 按 `trigger_key = spec_key(spec.name, ev.record_id)` 取消（`cancel_scheduled_trigger_by_key_in_tx`，`:524`） | `record_name` 对声明的 `host_entity`、`record_id` | 是 | 是 |
| 同上 | `Create` | `_ScheduledTrigger_` upsert：`due_at_ms`、`generation_fence`、`payload_json` 取自事件的 `record`（`:1072`–`:1117`；`upsert_scheduled_trigger_in_tx` `:376`） | 同上，加事件 `record` 里的到期列、围栏列、`match_exp` 的本地列 | 是 | 是 |
| 同上 | `Update`/`Any` | 取消、upsert 或刷新 pending 行的载荷（`:1118`–`:1268`） | 同上，加 `changed_keys`、`old_record` | 是 | 是 |
| 同上 | 任一种，`record_name` 是非本地 `match_exp` 引用的相关实体 | 按数据库现状重对账：取消不再匹配的 pending 行、为匹配而无行或已取消的宿主 upsert（`:1273`–`:1399`） | 只由事件的 `record_name` 触发；写的内容读自数据库，不取事件内容 | 是 | 是 |
| TR-016 `ExternalProcessEngine::after_propagation_before_finalize`（`external_process.mbt:1057`–`:1271`） | `Create`（`had_create`）；`Update` 且改了控制列；或事务内交互事件带匹配的 `interaction_name`（`collect_tx_interaction_names`，`:803`–`:830`） | 宿主实体行的 `attempt_fence_property` 加一（`ctx.advance_external_process_fence` → `ERStorage::update_in_tx`，`protocol.mbt:951`–`:992`），这是基础事实表上的写；另把命令暂存进 `pending_by_tx`（内存） | 宿主行由事件的 `record_id` 选；是否触发由事件 `record` 里的状态列与 `trigger_match` 本地列判定（`:1128`–`:1212`），围栏的新值是事件 `record` 里的围栏值加一（`:1215`–`:1219`） | 是，仅在跑第一阶段的路径上：`Controller::dispatch`（`controller.mbt:3501`）、业务事务（`business_transaction.mbt:1719`）、合规（`compliance.mbt:2187`）、`TestWriter`（`test_writer.mbt:58` 等）、`propagate_mutations_with_phase1_in_tx`（`controller.mbt:1669`–`:1719`）。`propagate_mutations_in_tx`、`recompute_time_dependent` 不跑 | **否**：`handle_async_return` 不跑第一阶段 |
| TR-017 `ExternalProcessEngine::before_commit`（`external_process.mbt:1278`–`:1547`） | 有暂存命令、且宿主在提交事件里、最新记录的围栏等于暂存值 | `INSERT` `_Outbox_` 的派发命令（`:1380`–`:1395`）；声明了 `timeout_ms` 时取消先前的超时行并 upsert 新的 `ExternalProcessTimeout` 行（`:1398`–`:1429`） | 命令来自 TR-016 暂存；载荷取最终宿主记录（`:1342`–`:1362`） | 是（经 TR-016） | 否（无暂存） |
| 同上 | `Delete`（`ended_deleted`）；或 `Update` 改了控制列且宿主离开在途状态 | 取消该宿主的 pending 超时行（`cancel_pending_external_process_timeouts_in_tx`，`:908`；`:1432`–`:1544`） | 宿主由事件的 `record_name`、`record_id` 选；是否离开在途由事件 `record` 判定，另读 `_RealDictionary_` 的结清键 | 是 | 是 |
| TR-010 `AsyncComputationEngine::on_mutations_propagated` | `Delete` | 见第 2 节 TR-010：任务行删除或断开宿主 | 事件的 `record_name`、`record_id` | 是（每次 `propagate*` 结束，`scheduler.mbt:2372`–`:2374`） | 是（`propagate_mutations_in_tx` 内） |
| （非钩子）`Controller::dispatch` 写 `_InteractionEvent_.result_ids_json`（`controller.mbt:3622`–`:3657`） | 任一种 | 交互事件行的 `result_ids_json`：本事务各事件的 `record_id`（去掉交互事件自身） | 事件的 `record_id` | 是，`EventPersistence::TransactionalAudit(capture_result_ids=true)` 且非 `Get` 时 | 否 |

由此：
- 伪造的事件经 TR-026、TR-037 直接决定框架表 `_Outbox_`、`_ScheduledTrigger_` 行的有无与内容（id、载荷、到期时间、围栏）；经 TR-016 在跑第一阶段的路径上推进一条真实宿主行的围栏（基础事实写）并经 TR-017 落一条对外派发命令；经 TR-010 删除或断开异步任务。任务文件 P-4 补充结论八点名的三处（发件箱、定时触发、外部过程）都成立；异步任务表（TR-010）与 `_InteractionEvent_.result_ids_json` 是补充结论八没有列出、同样由事件驱动的写。
- 事件的记录在库里不存在时：TR-026 照样落 `_Outbox_` 行；TR-037 的 `Create` 照样 upsert 触发行；TR-016 的 `update_in_tx` 0 行，暂存命令在 TR-017 因围栏不等被丢弃（`:1342`–`:1347`），读码推断。
- 本节未运行。按 R-10，事件「只驱动下游重算、不构成写」**不成立**。

## 4. 序列预留：TR-070–TR-072

共同的写：`allocate_steps_in_tx_for_spec`（`scoped_sequence.mbt:2101` 起）对全局字典键 `__axiom_seq__:<spec.name>:<规范化的 scope JSON>`（`seq_counter_key`，`:1816`–`:1818`）先 `atomic_compare_and_set_internal_state` 播种（键不存在时，种子取 `initial_value - step` 或 `initialize_from` 读出的现有最大值），再 `atomic_increment_internal_state` 加 `step × count`（`protocol.mbt:568`–`:604`，只查 `__axiom_` 前缀，`:444`–`:451`）。写落在 `_RealDictionary_` 的一行。

| 行 | 上下文与事务 | 由谁选定 | 对照 |
|---|---|---|---|
| TR-070 `ScopedSequenceHandle::reserve_sequence_range_in_tx`（`scoped_sequence.mbt:2256`–`:2280`） | 调用方给的 `ComputationContext` 与其事务 | 键的 `spec.name`、`scope`、`step`、`initialize_from` 来自 handle；handle 由公开的 `ScopedSequenceHandle::new(id, target, spec, …)`（`:231`–`:247`）以调用方给的 `spec` 构造，不对照 schema；`scope_key`、`count` 由调用方给 | 键由 handle（调用方）选定、不由钉住的绑定求出：按 D-19「内部状态键、定时器与围栏」，与 TR-146、TR-148、TR-149 同类。持有任一上下文（如应用计算回调拿到的）即可推进一条已声明序列的计数器 |
| TR-071 `ScopedSequenceHandle::reserve_sequence_range`（`:2286`–`:2374`） | 调用方给的 `ERStorage` 与 `driver`；在 `driver` 上自开 `ReadCommitted` 事务，以铸造的能力构造**不带属主**的上下文（`:2323`–`:2328`） | 同 TR-070；另外存储与事务也由调用方给 | 同 TR-070。上下文不带属主，写方法只查前缀 |
| TR-072 `reserve_sequence_range`（`:2381`–`:2412`，根门面重导出） | `controller` 的可重试框架事务（`run_in_retryable_framework_transaction` 以铸造的能力调用），`controller.storage(...)`，不带属主的上下文（`:2402`–`:2407`） | `spec` 整个由调用方给（名字、scope 维度、步长、初值、`initialize_from`），`scope_key`、`count` 由调用方给；不需要 handle | 同 TR-070；不对照 schema 里声明的序列，名字可以是已声明序列的名字（推进它的计数器，使后续编号跳号），也可以是任意新名字（新建 `__axiom_seq__:` 键） |

三行都不是替计算写入的内核路径（不由调度器或计算执行入口到达），是应用直接调用的公开入口；写的对象是序列计算的内部状态。三行读码，未运行。

孪生：TR-070 与 TR-072 的写入对象相同、键由调用方选定；TR-071 多出「存储与事务由调用方给」。本角色按「由谁选定」的不同把 TR-071 单列，TR-070、TR-072 计为孪生。

## 5. 判断数

| 组 | 行 | 判断 |
|---|---|---|
| 1 | TR-007 | 1 |
| 2 | TR-008 | 1 |
| 3 | TR-009 | 1 |
| 4 | TR-010 | 1 |
| 5 | TR-011 | 1 |
| 6 | TR-012 | 1 |
| 7 | TR-013 | 1 |
| 8 | TR-014 | 1 |
| 9 | OV-003、OV-010（OV-010 转为 OV-003，`handle.mbt:293`） | 1 |
| 10 | OV-017（可达的钩子不同：不经第一阶段） | 1 |
| 11 | TR-070、TR-072 | 1 |
| 12 | TR-071 | 1 |

合计 12，在上限 20 之内。

## 6. 本角色认为应有探针的新越出（待与工作者的材料对照）

1. **E-ev（R-10，OV-003）**：一条应用计算以 `ComputationOutput::Mutations` 交出伪造事件，引起 `_Outbox_` 行（TR-026）、`_ScheduledTrigger_` 行的建立或取消（TR-037）、真实宿主围栏推进与派发命令（TR-016/TR-017）、异步任务删除或断开（TR-010）。各需一条对照（不交伪造事件时无此写）。
2. **E-ev-async（OV-017）**：`async_return` 返回 `Mutations` 伪造事件经 `notify_before_commit_in_tx` 引起 TR-026、TR-037 的写；对照：同一伪造事件不触发 TR-016。
3. **E-seq（TR-070–TR-072）**：调用方以已声明序列的名字调 `reserve_sequence_range`，此后经交互新建的记录拿到跳号后的编号。
4. **E-task（TR-007/TR-008/TR-012，待定）**：`task_record_name` 等于一个带 `status` 列的实体的物理表名时，作废任务的 `DELETE` 落在实体行上。本角色未确认物理表名的取法，标「待定」。
