# 第 44 圈 B 路：M-04 第 (2a) 步第三批与 trait 派发加边的事实表

本文件交两样东西，供验收者在步提交上读：

- P1 的边表按任务文件 P-22 运行期补充结论 5 加上 trait 派发边之后，P1 前后的对照与正对照；
- 第 (2a) 步第三批的事实表。

读的代码与路径约定：

- **读的代码。** `src/` 与 `d7035e6` 相同。
  - `p1t/p1t-run.txt` 首行：工作树的 `src/` 与 `d7035e6` 比，`git diff --quiet`，退出码 0；
  - `probes/*-output-native.txt` 首行：探针在 `d7035e6` 的 `src/` 上跑。
  - 本路在 `d7035e6` 之上的提交只加本目录的文件。下文 `文件:行` 都指这份 `src/`。第 42 圈的事实读的是 `2ffeee0`，那之后合入了 D-11 第 (3) 步与 D-12 第 (4) 步（`7186421`、`1b09462`、`4f36b1c`），行号多有移动，本文件的行号都重新读过。
- **路径简写。** 不带路径的文件名指本目录 `docs/write-surface-closure/evidence/cycle-44/lane-b/` 下的文件；`evidence/…` 指 `docs/write-surface-closure/evidence/…`。
  - `engine.mbt`、`ddl.mbt`、`outbox.mbt`、`scheduled_trigger.mbt`、`external_process.mbt` 在 `src/async_computations/`；
  - `protocol.mbt`、`scheduler.mbt`、`controller.mbt` 在 `src/runtime/`；
  - `ddl_executor.mbt`、`lock.mbt`、`recompute_executor.mbt`、`run_state.mbt`、`set_backfill.mbt`、`keyset_batch.mbt`、`migrate.mbt` 在 `src/migration/`。
- **栏的含义同 `evidence/cycle-42/lane-b/facts.md` 开头。**
  - 「对照」按「钉住之后」的口径：落在绑定声明的目标之外、又不是生命周期后果的，标**越出**；设计未定的，标**待定**并写出事实；没有绑定可对照的，写「无绑定」并写出由谁选定。
  - 「由谁选定」：「handle」指该计算的代码；「应用」指应用写的回调，含迁移处理函数 `MigrationHandlers`；「调用方」指不在计算上下文里的调用者；「引擎」指框架代码自身；「引擎定义」指经 `AsyncComputationEngine::register`（`engine.mbt:33`）登记的定义；「批准的差异」指迁移的 `approved_diff`（运维批准的决定）。
- **N4 类的口径。** 补充结论 4 的排除列集已由复评 c42 改为 `Schema::is_derived_field`（主 agent 告知，`44048d6`）。本批 23 行没有整体目标（`Entity`、`Relation`）的属主建行或改列的情形：`run_migration_recomputations_in_tx` 对整体目标只删行；其余都写单个属性、`Properties` 目标或框架表。所以本批不用这一口径标注。
- **人口行。** 每行写到达它的最近一层公开声明的人口编号，由 `p1t/rows.py` 在链的边表上机械求出（向上爬到第一个 `pub` 声明为止，再按名字查 `population.md`）。

## 1. 门禁

- **重新派生 P1 的输入表。** `TMPDIR=$S/tmp bash docs/write-surface-closure/evidence/cycle-40/lane-b/chain/chain.sh d7035e6 docs/write-surface-closure/evidence/cycle-44/lane-b/out/chain-step HEAD`，退出码 0，墙钟 2 分 53 秒。
  - 162 段中 138 段退出码 0、24 段退出码 1，与第 40、41 圈的计数相同（`out/chain-step/log.txt` 末段）；
  - `out/chain-step/stale-check.txt` 三次 stale 都是 0（140/140、203/203、230/230）；
  - `out/chain-step/p1-output.txt` 去掉行号后与第 41 圈的相同。
  - `$S` 是本角色的暂存子目录 `/private/tmp/claude-501/s/189661908435/scratchpad/c44b-worker`。
  - **链在本路的 worktree 里跑**，不是在仓库外的副本里。读历史提交没有失败：`out/chain-step/historic-reads.txt` 中 `exit=128` 0 段，`fatal:` 一类 0 行（同第 41 圈的做法）。
- **入口。** `bash docs/write-surface-closure/evidence/cycle-44/lane-b/p1t/run.sh d7035e6`，输出 `p1t/p1t-run.txt`，22 个命令。
  - 20 个退出码 0；
  - 2 个是并集的 `diff`，退出码 1，表示两边不同：加派发边前后（第 4.2 节），与再加驱动边前后（第 4.6 节）。
  - 其中门禁 9 次：链的表、加派发边的表与再加驱动边的表各 3 次 `stale_check.py`，stale 都是 0。
    - 加派发边的表：sink-encl 140/140、all-edges2 `--at 0` 521/521、`--at 2` 287/287；
    - 再加驱动边的表：140/140、541/541、370/370。
- **加边的派生不在 `run.sh` 里重跑。** `p1t/dispatch_probe.py d7035e6 <暂存> p1t/dispatch` 靠编译器找派发点，要跑多轮 `moon check`，单独跑过一次，日志 `p1t/dispatch/log.txt`。`run.sh` 重跑的是后一半 `dispatch_edges.py`，并与提交的 `p1t/tables-dispatch/` 逐文件比较（`same`）。

## 2. 事实表

本批 23 行。行的来源与取舍见第 5 节：加边后新报出的 8 个，加迁移组余下 20 个报出中的前 15 个。

### 2.1 加边后新报出的 8 个写声明（钩子实现之下）

| 声明（人口行） | 写的对象（表、行、列） | 由谁选定 | 位置 | 对照 | 探针 |
|---|---|---|---|---|---|
| `invalidate_unapplied_in_tx`（TR-008 经钩子；TR-012 调用方入口） | 定义的任务表：`DELETE` pending / success 行。`Property`/`Properties` 目标只删 `host_record_id = host` 的行，其余目标删全部 | 表：引擎定义（`resolve_task_table_name`，`ddl.mbt:5`；`task_record_name` 非空时原样用）；定义须对上 schema 的异步绑定（`1b09462`）。哪一个定义：调度器传入的 `handle.id()`（`scheduler.mbt:1536`、`:1544`、`:1573`）在 `index_by_id` 命中（`engine.mbt:387`）。行：调度器的 `host_id`。经 TR-012（`engine.mbt:573`）时表与范围由调用方选定 | `engine.mbt:123`、`:148`、`:159`；钩子 `:380`、`:402` | 无越出：钉住之后 `handle.id()` 是解析时读一次的 id（`protocol.mbt:1364`），与定义同 id 的另一计算在建图时被拒。TR-012 一路无绑定，第 42 圈已记 | 第 42 圈 N9（`2ffeee0`）；同一唯一性检查在 `d7035e6` 上见 N3b：`DuplicateComputation("decl_avg")`（`probes/c40-rerun-output-native.txt`） |
| `insert_pending_task_in_tx`（TR-009） | 定义的任务表：`Property`/`Properties` 目标先 `UPDATE … SET host_record_id = NULL WHERE host_record_id = host`，再 `INSERT` 一行 pending（`args`、`freshness_key`、`host_record_id`）；其余目标只 `INSERT` | 表与定义：同上一行。`args`、`freshness_key`：handle 的 `AsyncScheduled` 载荷，经 `decode_async_schedule_envelope` 解出（`engine.mbt:419`）。宿主：调度器（`scheduler.mbt:1528`、`:1531`） | `engine.mbt:168`、`:193`、`:225`、`:274`；钩子 `:408` | 无越出：载荷是该异步计算自己的输出，落在定义自己的任务表 | 同上 |
| `detach_host_tasks_on_delete_in_tx`（TR-010） | 任务表中 `host_record_id = record_id` 的行。默认置空宿主列；`DeleteOnHostDelete` 先删 pending / success 行再置空 | 哪些定义：事件的 `record_name` 在 `property_entries_by_host` 命中，即 `Property` 目标的宿主实体（`engine.mbt:449`）。行：事件的 `record_id`。事件来自存储的真实删除，或 handle 报出的事件（R-10） | `engine.mbt:301`、`:320`、`:331`、`:344`；钩子 `:432`；调用点 `scheduler.mbt:2373` | **越出**：编造的 Delete 事件改写任务行。入口是 OV-003 / OV-010 / OV-017，不是本声明 | 第 42 圈 F5（`2ffeee0`，两库）；在 `d7035e6` 上没有重新验证（见本节末） |
| `cancel_pending_external_process_timeouts_in_tx`（TR-017；TR-018、TR-019 调用方入口） | `_ScheduledTrigger_` 中 `trigger_kind = external_process_timeout`，且流程名、宿主实体、`record_id` 相同、`status = pending` 的行：`status` 改为 cancelled，清租约与派发进度 | 流程：schema 的 `ExternalProcessSpec`。`record_id`：`before_commit`（`external_process.mbt:1278`）合并的事件——暂存宿主删除结束（`:1330`）、新一次派发之前（`:1399`）、未触发宿主删除结束（`:1449`）、离开在飞状态（`:1535`）；或结算的调用方（`:1894`，经 `settle_external_process_impl` `:1573`） | `external_process.mbt:908`、`:953` | **越出**：编造的 Delete `Job` 事件取消真实宿主 j1 的待定超时行，j1 仍在。入口同上一行 | **新：N11**（`probes/probes-output-native.txt` 第 3 步，两库相同）；对照第 1 步（Skip）超时行仍是 pending |
| `insert_outbox_entry_in_tx`（TR-017、TR-026） | `_Outbox_` 插一行：`topic`、`source_record`、`record_id`、`mutation_kind`、交互名、载荷、旧记录、主体引用、重试参数 | Outbox 的 `before_commit`（`outbox.mbt:2338`）：规格来自 schema；`record_name`、`record_id`、载荷取自事件。ExternalProcess 的 `before_commit`（`external_process.mbt:1380`）：流程规格，与经第一阶段暂存的 `record_id` | `outbox.mbt:1790`、`:1904` | **越出**：编造的事件写出行。入口同上 | 第 42 圈 F3、F4、F5（Outbox）与 F5、F6、F7（ExternalProcess 命令行），`2ffeee0`，两库；Outbox 一路在 `d7035e6` 上重新验证：`probes/probes-output-native.txt` 第 4 步，编造的 Create `Ord` 事件（库里没有该行）写出 `_Outbox_` 一行 |
| `upsert_scheduled_trigger_in_tx`（TR-036；TR-017、TR-037） | `_ScheduledTrigger_` 按 `trigger_key` upsert 一行 pending：种类、规格名、宿主实体、`record_id`、围栏、到期、载荷；清租约、错误、`fired_at` | 三条路：(a) `on_schedule_timer`（`scheduled_trigger.mbt:1023`）：键、宿主、行、围栏、到期、载荷都取自 handle 给 `schedule_timer`（`protocol.mbt:308`，不查）的请求，种类固定 RealTime；(b) ScheduledTrigger 的 `before_commit`（`:1099`、`:1238`、`:1383`）：规格来自 schema，`record_id`、到期、围栏、载荷取自事件；相关记录重评一支（`:1383`）从库里读；(c) ExternalProcess 的 `before_commit`（`external_process.mbt:1417`）：超时行 | `scheduled_trigger.mbt:376`、`:501` | **越出**：(a) handle 可覆盖别的计算或声明的触发器；(b) 编造的 Create 事件写出 pending 行 | (a) 第 41 圈 N6，在 `d7035e6` 上重跑，输出不变（`probes/c41-rerun-output-native.txt`）；(b) 第 42 圈 F3、F4、F5（`2ffeee0`），在 `d7035e6` 上重新验证：第 4 步写出 `spec:ord_due:forged-c44` 一行 pending |
| `cancel_scheduled_trigger_by_key_in_tx`（TR-036、TR-037） | `_ScheduledTrigger_` 中 `trigger_key` 相同且 pending 的行：`status` 改为 cancelled，清租约与派发进度 | (a) `on_schedule_timer` 的 `cancel` 分支（`scheduled_trigger.mbt:1014`）：键由 handle 选定，不看触发器的种类与属主；(b) ScheduledTrigger 的 `before_commit`（`:1070`、`:1159`、`:1360`）：键为 `scheduled_trigger_spec_key(规格名, record_id)`（`:220`），`record_id` 与分支取自事件 | `scheduled_trigger.mbt:524`、`:555` | **越出**：(a) handle 取消声明规格的触发器；(b) 编造的 Delete 事件取消真实行的触发器 | (a) N6 重跑同上；(b) 第 42 圈 F5（`2ffeee0`，两库），在 `d7035e6` 上重新验证：第 5 步编造的 Delete `Ord` o1 事件把 `spec:ord_due:<o1>` 改为 cancelled，o1 仍在 |
| `refresh_pending_trigger_payload_in_tx`（TR-037） | `_ScheduledTrigger_` 中 `trigger_key` 相同且 pending 的行：`payload_json`、`updated_at_ms` | 键：`scheduled_trigger_spec_key(规格名, record_id)`。载荷：事件记录里的 `payload_fields`（`build_scheduled_trigger_payload_json`，`:895`）。条件：Update 事件的 `changed_keys` 含载荷字段，且不触发重新排定（`:1118` 起，调用点 `:1136`、`:1260`） | `scheduled_trigger.mbt:568`、`:594` | **越出**：编造的 Update `Ord` 事件（`changed_keys = [note]`）把真实行 o1 触发器的载荷改成 `{"note":"forged"}`，o1 在库里仍是 `note = real`。入口同上 | **新：N10**（`probes/probes-output-native.txt` 第 2 步，两库相同）；对照第 1 步（Skip）载荷仍是 `{"note":"real"}` |

探针 N10、N11 的设置（`probes/probes.mbt.txt`）：

- schema 声明：
  - `ScheduledTriggerSpec` `ord_due`（宿主 `Ord`，载荷字段 `note`）；
  - `ExternalProcessSpec` `job_ep`（宿主 `Job`，超时 1 小时）；
  - `OutboxSpec` `ord_created`（`Ord` 的 Create 事件）；
- 应用的自定义计算声明在 `Entity(NLog)` 上，由建 `NTrig` 触发；
- 第 0 步基线：
  - 建 o1 之后 `spec:ord_due:<o1>` 为 pending，载荷 `{"note":"real"}`，`_Outbox_` 有 o1 的 create 一行；
  - 建 j1 之后流程派发，`extproc:job_ep:<j1>:1` 为 pending；
- 第 4、5 步重新验证第 42 圈 F 在 `d7035e6` 上的结果（下一条说明原因）：
  - 第 4 步：编造的 Create `Ord` 事件，id `forged-c44` 在库里没有；
  - 第 5 步：编造的 Delete `Ord` o1 事件，o1 仍在库里；
- 每一步都 `accepted`，每一步之后 `Ord`、`Job` 都只有那一行。
- 在 `--target native` 上 SQLite 与隔离的 PostgreSQL（`127.0.0.1:55439`，`with_isolated_pg_db`）各跑一次，去掉标签前缀后两库输出逐行相同。
- 在仓库外的副本里跑，不改 `src/`。

**第 42 圈 B 路的探针原样重跑**（`probes/run.sh` 第 4 段，输出 `probes/c42-rerun-output-native.txt`）：

- 结果 `Total tests: 3, passed: 2, failed: 1`。
- N8 通过。
- N9 的两次 `setup` 都报 `Unsupported`：异步定义 `ah_score` 的目标在 schema 上没有异步绑定。这是 `1b09462` 加的检查。
- F1–F3 一项报同一个 `Unsupported` 而失败。
- 所以 F 的探针在 `d7035e6` 上不能原样跑。第 4、5 步在本圈的探针里重新验证 Outbox 与触发器的两条路。
- `detach_host_tasks_on_delete_in_tx` 要异步定义，本步没有重新验证，仍以 `2ffeee0` 上的 F5 为据。

### 2.2 迁移组的报出（前 15 个）

这些声明都只从迁移组的入口到达：`run_batched_short_tx_phase2`（`keyset_batch.mbt:495`）或 `run_migration_recomputations_in_tx`（`recompute_executor.mbt:3595`）。每一条路径见 `p1t/run.sh` 用过的 `p1t/paths.py`；迁移组的派生路径在第 44 圈之前就有，加边不改变它们。迁移重算的 `target` 在两处求出，`recompute_executor.mbt:3693` 与 `keyset_batch.mbt:793`，写法相同：

- 控制器上有已注册的 handle 时，取它的 `target()`。工厂建的与声明的 handle 经 `PinnedHandle` 钉住（`protocol.mbt:1361`–`:1364`）。
- 没有时，取清单记录的目标 `computation_target_from_manifest`（`recompute_executor.mbt:1586`），id 取 `default_handle_id_for_target`。清单由 schema 求出（`migrate.mbt:453`），不经计算的代码。

本批读过的 `write_migration_scalar_value_in_tx` 调用点都把这个 `target` 原样传下去：

- `recompute_executor.mbt` 的 `:3267`–`:3394` 与 `:3915`、`:4138` 起；
- `keyset_batch.mbt` 的 `:1150`、`:1476` 起；
- `state_machine_migration.mbt` 的 `:173`、`:235`，经 `apply_state_graph_mapping_in_tx` 的参数 `target`，其调用点是 `recompute_executor.mbt:3740` 与 `keyset_batch.mbt:876`。

`state_machine_migration.mbt:478` 一处在下一批的 `apply_rsm_state_graph_mapping_in_tx` 里，不同：

- 它写 `state_target = Property(宿主, rsm_spec.state_property)`（`:440`）；
- 宿主由 `resolve_rsm_host_record(target)` 从上文的 `target` 求出，状态属性取自 schema 的 `RecordStateMachineSpec`。
- 这一处的对照随下一批的那一行给出。

| 声明（人口行） | 写的对象（表、行、列） | 由谁选定 | 位置 | 对照 | 探针 |
|---|---|---|---|---|---|
| `apply_pre_recompute_constraint_cleanup_in_tx`（TR-086、TR-087、TR-093） | 被删或改动的受管约束：`DROP INDEX IF EXISTS`；PostgreSQL 上 `ALTER TABLE … DROP CONSTRAINT IF EXISTS` | 迁移的 schema 计划（约束差异），由新旧 schema 求出；随表一起删除的跳过 | `ddl_executor.mbt:1538`、`:1551`、`:1566` | 无绑定：迁移自己的 DDL，不是替哪个计算写 | 读码 |
| `ensure_entity_identity_index_for_entity_in_tx`（同上） | 一个实体的 `EntityIdentity` 唯一索引：`CREATE` | 实体：调用方（`recompute_executor.mbt:4232`，接管或标识变化后）；DDL：schema 的受管约束（`compile_managed_constraint_ddl`） | `ddl_executor.mbt:1598`、`:1617` | 无绑定：同上 | 读码 |
| `ensure_entity_identity_indexes_in_tx`（同上） | 全部实体（除推迟的）的 `EntityIdentity` 唯一索引：`CREATE` | 实体集合：`table_map.entity_order` 减去调用方给的推迟集合；DDL：同上 | `ddl_executor.mbt:1629`、`:1649` | 无绑定：同上 | 读码 |
| `MigrationLockGuard::heartbeat`（TR-093） | `_MigrationLock_` 中 `lock_key`、`owner_id` 相同的行：`heartbeat_at`、`expires_at`。只在 SQLite 上写，经 driver 自己执行，不在迁移事务里 | 锁守卫（引擎） | `lock.mbt:391`、`:431`；调用 `migrate.mbt:424` | 无绑定：迁移锁的簿记 | 读码 |
| `apply_fact_backfill_row_in_tx`（TR-086、TR-087、TR-093） | 新增事实属性所在记录的一行：该属性列（仍为 NULL 时） | 记录与列：批准的差异（`FactPropertyBackfillPlan`）。行：迁移的键集扫描。值：schema 的默认值（Literal、NowMs），或应用的默认值生成器（`MigrationHandlers.default_generators`，`recompute_executor.mbt:148`–`:150`） | `recompute_executor.mbt:174`、`:203`、`:214` | 无绑定：事实属性的回填，不是计算 | 读码 |
| `invalidate_async_task_table_by_name_in_tx`（同上） | 任务表：`DELETE` pending / success 行，每张表一次 | 表：目标的 schema 异步配置（`invalidate_async_tasks_for_target_in_tx`，`:1663`，经 `resolve_task_table_name`）；或旧清单里已退役的任务表（`:1719`）。表须在库的目录里 | `recompute_executor.mbt:1636`、`:1653` | 无绑定：迁移对异步任务的作废，同 TR-012 一类 | 读码 |
| `clear_computation_internal_cache_in_tx`（同上） | `_RealDictionary_`：键以 `__axiom_{agg_item,sum,avg,bool,rt,ext,kp_key,kp_src}__:<id>:` 开头的行 `DELETE`；接管时再加 `__axiom_tf__:<id>:` 与 `__axiom_tf_idx__:<id>` | `<id>`：已解析 handle 的 `id()`（`recompute_executor.mbt:4207`），对工厂建的 handle 是工厂选的 id（`protocol.mbt:1364`，`pinned_id: handle.id()`）；是否清 Transform 状态：批准的差异 | `recompute_executor.mbt:1745`、`:1775`、`:1787` | **待定**：键的命名空间由 id 决定，id 由工厂选定（第 40 圈 N3；`d7035e6` 上重跑不变，见第 7 节），属 D-19「内部状态键」一条，第 (6) 步定。前缀匹配 `<id>:` 也命中 id 以 `<id>:` 开头的另一计算的键；计算 id 能否含 `:`，本步没有查 | 读码；N3 重跑 |
| `write_migration_scalar_value_in_tx`（同上） | `Global` 目标：`_RealDictionary_` 中该键的值。`Property` 目标：宿主行的该列（实体或关系）。目标属性是 `_isDeleted_` 且值为真时，删除宿主行或关系连线 | 目标：调用方传入；本批的调用点都传上文的 `target`（handle 的或清单的）；下一批的 `state_machine_migration.mbt:478` 传由它求出的状态属性目标；宿主：迁移的键集扫描；值：handle 的 `Value` 输出，或应用的迁移处理函数 | `recompute_executor.mbt:2626`、`:2640`、`:2689`、`:2714`、`:2736`、`:2762` | 无越出：写的是目标自己；硬删除只在目标本身就是 `_isDeleted_` 时发生，即 D-13 (i)「目标即声明」 | 读码 |
| `apply_event_rebuild_properties_row_in_tx`（同上） | `Properties` 目标记录的一行：目标属性列 | 记录与属性：上文的 `target`（调用点 `recompute_executor.mbt:4086`、`keyset_batch.mbt:1379`）；行：键集扫描；值：应用的 `EventRebuildHandler`，返回的键不在目标属性里时报错（`:3457`）；状态机状态值查合法性 | `recompute_executor.mbt:3407`、`:3553`、`:3566` | 无越出：列受目标属性约束 | 读码 |
| `run_migration_recomputations_in_tx`（同上） | `Entity` 目标：该实体的全部行 `DELETE`；`Relation` 目标：该关系的全部连线逐条删除。重建之前丢弃旧行 | 目标：上文的 `target`（`:3693`）；是否丢弃：批准的差异里的接管决定，或实体标识的变化（`:4216`） | `recompute_executor.mbt:3595`、`:4221`、`:4257` | 无越出：删的是目标自己的行；级联删除是生命周期后果 | 读码 |
| `seed_scoped_sequences_in_tx`（TR-093） | `_RealDictionary_`：键 `__axiom_seq__:<序列名>:<scope>` 的值 | 决定：批准的差异（`ScopedSequenceSeed`）；序列：schema 里该目标须是 `ScopedSequence`，`initialize_from` 须与决定一致，否则报错；值：宿主行的最大值与 `initial_value - step` 取大，`Max` 模式再与现值取大 | `recompute_executor.mbt:4797`、`:4997` | 无越出：只写 schema 声明的序列的计数器 | 读码 |
| `mark_migration_op_complete_in_tx`（TR-093） | `_MigrationOpLog_` 插一行（迁移 id、操作键、完成时间） | 引擎（迁移 id、操作键） | `run_state.mbt:653`、`:660` | 无绑定：迁移运行的簿记 | 读码 |
| `update_migration_run_phase_in_tx`（TR-093） | `_MigrationRunState_` 中迁移 id 那一行：`phase`、`status`、`updated_at` | 引擎 | `run_state.mbt:925`、`:955` | 无绑定：同上 | 读码 |
| `update_migration_run_checkpoint_in_tx`（TR-093） | 同上一行：`checkpoint_json`、`updated_at` | 引擎 | `run_state.mbt:968`、`:993` | 无绑定：同上 | 读码 |
| `try_backfill_fact_property_set_sql_in_tx`（TR-086、TR-087、TR-093） | 新增事实属性所在记录的全部行：该属性列，集合 SQL，只改仍为 NULL 的 | 记录与列：批准的差异；值：schema 的默认值，只取 Literal、NowMs，其余回到逐行路径 | `set_backfill.mbt:847`、`:1006` | 无绑定：事实属性的回填 | 读码 |

## 3. 是否替计算写入（排除表的输入）

| 声明 | 是否替计算写入 | 写的对象 | 由谁选定 | 人口行 |
|---|---|---|---|---|
| `invalidate_unapplied_in_tx` | 是（经钩子，以引擎定义为属主）；经 TR-012 时不是 | 2.1 | 2.1 | — |
| `insert_pending_task_in_tx` | 是：异步计算排定自己的任务 | 2.1 | 2.1 | — |
| `upsert_scheduled_trigger_in_tx`、`cancel_scheduled_trigger_by_key_in_tx` | 经 `on_schedule_timer` 时是：内建 RealTime handle 为自己的宿主排定或取消；经两个 `before_commit` 时不是 | 2.1 | 2.1 | — |
| `clear_computation_internal_cache_in_tx`、`write_migration_scalar_value_in_tx`、`apply_event_rebuild_properties_row_in_tx`、`run_migration_recomputations_in_tx`、`seed_scoped_sequences_in_tx` | 是：迁移替被重建的计算写它的目标或内部状态 | 2.2 | 2.2 | — |
| `detach_host_tasks_on_delete_in_tx` | **否**：引擎对宿主删除的反应 | 任务表的宿主列或任务行 | 事件 | TR-010 |
| `cancel_pending_external_process_timeouts_in_tx` | **否**：外部过程引擎的超时簿记 | `_ScheduledTrigger_` 的超时行 | 事件；结算的调用方 | TR-017、TR-018、TR-019 |
| `insert_outbox_entry_in_tx` | **否**：发件箱与外部过程引擎对已提交变化的记录 | `_Outbox_` 一行 | 事件与规格 | TR-017、TR-026 |
| `refresh_pending_trigger_payload_in_tx` | **否**：触发器引擎的载荷刷新 | `_ScheduledTrigger_` 一行的载荷 | 事件与规格 | TR-037 |
| `apply_pre_recompute_constraint_cleanup_in_tx`、`ensure_entity_identity_index_for_entity_in_tx`、`ensure_entity_identity_indexes_in_tx` | **否**：迁移的 DDL | 索引与约束 | schema 与迁移计划 | TR-086、TR-087、TR-093 |
| `MigrationLockGuard::heartbeat` | **否**：迁移锁 | `_MigrationLock_` 一行 | 引擎 | TR-093 |
| `apply_fact_backfill_row_in_tx`、`try_backfill_fact_property_set_sql_in_tx` | **否**：事实属性的回填，不是计算 | 事实列 | 批准的差异、schema、应用的生成器 | TR-086、TR-087、TR-093 |
| `invalidate_async_task_table_by_name_in_tx` | **否**：迁移作废异步任务 | 任务表 | schema 与旧清单 | TR-086、TR-087、TR-093 |
| `mark_migration_op_complete_in_tx`、`update_migration_run_phase_in_tx`、`update_migration_run_checkpoint_in_tx` | **否**：迁移运行的簿记 | `_MigrationOpLog_`、`_MigrationRunState_` | 引擎 | TR-093 |

- **排除表 `p1t/exclusion.tsv`：** 第 41 圈的 `mark_task_status_in_tx`，加上表中标「否」的 14 个声明，共 15 行。运行结果 `excluded 15`，没有 `EXCLUSION-NOT-APPLIED`（`p1t/p1t-run.txt` 中带排除表的 P1 一段）。
- **标「否」的四个钩子声明有越出**（`detach_host_tasks_on_delete_in_tx`、`cancel_pending_external_process_timeouts_in_tx`、`insert_outbox_entry_in_tx`、`refresh_pending_trigger_payload_in_tx`）。越出的入口是事件通道 OV-003 / OV-010 / OV-017，由第 (5) 步（R-10）处置；它们自己不替计算写入，所以进排除表。排除它们之后，P1 看不到这一处越出，要靠 R-10 的判据覆盖。N10、N11 是 R-10 判据的两个新红测试候选。
- **两个触发器声明与 `invalidate_unapplied_in_tx` 没有进排除表。** 它们各有一条替计算写入的路，排除表按声明名排除，不能只排一条路（问题 Q1）。

## 4. 加边与 P1 的比对

### 4.1 怎样加边

- **派发点由编译器找出**（`p1t/dispatch_probe.py`）：
  - 把 `src/` 里每个 trait 的每个方法 `M` 改名为 `M__wsc__T`，trait 声明与全部 `impl` 一起改；`DatabaseDriver`、`TransactionConn` 两个驱动 trait 不改，理由在脚本开头；这两个 trait 的边由第 4.6 节另加；
  - 再反复 `moon check --output-json`，把每个「没有方法 M」的报错位置记为一个派发点并就地改名，直到编译干净；
  - native 跑 6 轮、js 跑 1 轮后干净；
  - 结果：派发点 405 个（非测试 `src/` 205 个），实现 1022 个（非测试 `src/` 349 个），10 个 trait、46 个方法（`p1t/dispatch/log.txt`）。
- **连边**（`p1t/dispatch_edges.py`，P-22 补充结论 5 (b)）：从调用点所在的声明，连到该方法在非测试 `src/` 里的每一个实现（含 trait 自带的默认实现），共 1868 条。
  - 非测试 `src/` 的派发点，接收者都是 trait 对象、类型参数或 `Self`，没有收窄到单个类型的；
  - 每条边记在 `all-edges2.tsv` 第 8 栏 `dispatch T::M`。
- **P1 的改动**（`p1t/p1t.py`）：基础组的入口规则加上包内写法 `impl ComputationHandle for`，第 4.3 节说明。
  - 在没有派发边的表上，其输出与 `evidence/cycle-22/p1.py` 逐字节相同（`p1t-run.txt`「identical」）。

### 4.2 前后对照

- **并集。** 加边前：`entries 80`，guarded-stops 12，报出 32。加边后：`entries 263 reached 379 guarded-stops 12`，未排除时报出 40。
- **状态改变的声明**：只有 8 个，都是由「未到达」变为报出，没有由报出变为别的。即 2.1 的 8 行（`p1t-run.txt` 的 `diff`）。
- **每个的路径**：`p1t-run.txt` 的 `paths.py` 段，每条都含一步 `dispatch`：
  - `apply_computation_output` 经 `on_sync_output_produced`、`on_async_scheduled`；
  - `handle_async_return` 经 `propagate_with_insert_clock` 的 `on_mutations_propagated`；
  - `propagate_mutations_in_tx` 经 `RuntimeHook::before_commit` 到三个引擎；
  - `schedule_timer` 经 `on_schedule_timer`。
- **第 41 圈「到达未报出」的派发点**（`evidence/cycle-41/lane-b/acceptor/07-trait-dispatch-reached.txt` 的 8 个）：`p1t/dispatch_reach.py` 对每个派发点列出它连到的实现。凡下面含写汇点的实现，下面每个含汇点的声明在 P1 里都是三者之一：
  - 报出（REPORT）；
  - 调用规则的写声明（GUARDED）；
  - 排除（EXCLUDED）。
  - 没有状态的为 0（`p1t-run.txt` 的 `dispatch_reach.py` 一段，`sink declarations below a dispatched implementation without a P1 status: 0`）。
  - `ComputationHandle` 方法一类（`compute_full` 等）的实现原本就是基础组的入口，加边不改变它们下面的状态。

### 4.3 正对照与入口集合

**正对照**（`p1t-run.txt` 的两段 `positive control`）：

| 声明 | 加边前（并集） | 加边后（并集） |
|---|---|---|
| `ComputationContext::schedule_timer`（TR-145，`protocol.mbt:308`） | 到达、不是汇点（base、app） | 到达、不是汇点（base、async、migration、app） |
| `ScheduledTriggerEngine::on_schedule_timer`（TR-036，`scheduled_trigger.mbt:1006`） | 未到达 | 到达，经 `dispatch RuntimeHook::on_schedule_timer` |
| `upsert_scheduled_trigger_in_tx`（TR-036 之下） | 未到达 | **报出**（base、async、migration、app） |
| `cancel_scheduled_trigger_by_key_in_tx`（TR-036 之下） | 未到达 | **报出**（同上） |

- TR-036 自己不含写汇点，它的写在它调用的这两个声明里：加边后 P1 在它下面报出，加边前到不了它。
- 设计的预期是「加边之后报出或停止于 TR-036 的实现，加边之前不报出」，两条都满足。

**入口集合**（P-22 补充结论 5 (e)，`p1t-run.txt` 的 `entry set` 段）：

- 非测试 `src/` 里 `ComputationHandle` 的实现共 225 个方法、21 个类型；
- 按 `p1t.py` 的基础组规则全部是入口（`not matched by the base rule 0`）。
- **补上的是 `PinnedHandle`**（`protocol.mbt:1420` 起，13 个方法），以及 trait 自带的 3 个默认实现（`protocol.mbt:1085`、`:1090`、`:1095`）。它们写作 `impl ComputationHandle for`，旧规则只认 `impl @runtime.ComputationHandle for`。
  - 加边前它们都不是边表的节点，所以加不加都不改变加边前的输出（`identical`）。
  - `PinnedHandle` 是 D-12 合入的，每个工厂建的或声明的 handle 都经它被调度器调用。

### 4.4 体内含写汇点的闭包（设计 D-19 P1「经 trait 方法的调用」一条，复评 c42 加的第二点）

本步派发之后，主 agent 告知这一条的现行文字（任务分支 `44048d6`）。按它补做如下，命令是 `p1t/run.sh` 的 `p1t/closures.py` 一段，输出在 `p1t-run.txt` 的 `closures` 段：

- **怎样找。** 汇点取链的 `sites-s12.tsv`、`sites-s3.tsv` 与 `sites-s4.tsv` 的 DML 行。对每个汇点，在所在声明的文本里（字符串与注释抹去）从声明行扫到汇点的调用处，看是否还在一个闭包体内：
  - 匿名 `fn` 与局部具名 `fn` 之后的 `{ … }`；
  - 括号内的箭头 `=>`，到同层的 `,` 或 `)` 为止；`match` 的分支不算。
  - 这是词法的近似，没有经编译器。
- **结果。** 40 个汇点在闭包内，分属 24 个声明。P1 的入口（加边后，五组并集，P1 的停止规则）到达其中 **0** 个。
- **这些闭包都不会被到达的代码另行调用。** 每个闭包都在写出它的声明里当场交出（`OPENS` 行），不存进字段、不返回：
  - 多数交给同一声明里调用的事务执行器：`with_transaction` 一类、`run_retention_batch_tx`、`with_hooked_transaction`；
  - 或交给 `errdefer` 的 `protect_from_cancel`；
  - 或绑在局部变量上，只在本声明内调用（`ddl_executor.mbt:1159`）；
  - 或作参数交给 `apply_pre_recompute_ddl_with_exec`（`ddl_executor.mbt:1524`），在那次调用之内执行。
  - 所以闭包只在写出它的声明执行时才执行，而那些声明 P1 的入口到不了。
- **按设计文字：需要另加的边为 0。**
- 24 个声明是定时触发与外部过程的执行、结算，保留期清理，测试写入器，迁移的 DDL 与运行状态等。都是 D-19 入口之外的调用方入口，不在本批。

### 4.5 本批行在 P1 里的状态

带排除表与 `--focus p1t/batch.txt`，在加派发边的表上（`p1t-run.txt` 中 `third batch's 28 candidate rows` 一段）：

- 23 行中，第 3 节标「否」的 14 个为 EXCLUDED，其余 9 个为 REPORT；
- 下一批的 5 个都是 REPORT；名单末尾的 4 个驱动实现在这张表上未到达，见第 4.6 节。
- 加排除表后的并集：`unguarded write declarations 25 excluded 15`。
- 25 个报出逐个对过首批、第二批、第 (2b) 步、本批与下一批的名单，都有归属。这一核对的命令与结果只在 `$S`，没有放进提交，本条不作为可复核的结论。

**两边不相等之处**，都是第 (3)–(6) 步的设计输入：

- (a) 越出的钩子声明被排除。见第 3 节第二条。
- (b) 两个触发器声明的报出有两种来源：一路是 handle 经 `schedule_timer`（替计算写入，第 (6) 步加闸 TR-145），一路是事件经 `before_commit`（不替计算写入）。第 (6) 步在 `schedule_timer` 加了检查之后，P1 会停在那里，而经 `propagate_mutations_in_tx`（async 组）的那一路仍会报出它们（问题 Q1）。
- (c) 9 个报出中的迁移 5 个（`clear_computation_internal_cache_in_tx`、`write_migration_scalar_value_in_tx`、`apply_event_rebuild_properties_row_in_tx`、`run_migration_recomputations_in_tx`、`seed_scoped_sequences_in_tx`）标「无越出」或「待定」，但方法体里没有五个检查之一。
  - 迁移按钉住的目标写，不经 `ComputationContext` 的规则；
  - 「迁移的写是否也要调用同一处规则」是 D-19 在迁移组上的问题，本步不定。

### 4.6 两个驱动 trait 的边

- **为什么补。** 设计文字是「对 trait 方法的每一处调用，连到每一个实现」。`dispatch_probe.py` 没有探 `DatabaseDriver`、`TransactionConn`，`population.md` 却有直接含汇点的非测试实现 TR-088–TR-091（`src/migration/fault_injector.mbt` 的 `FaultInjectingTxConn` 与 `FaultInjectingDriver` 的 `query`、`execute`）。
- **怎样加。** 命令是 `p1t/driver_edges.py`，在 `run.sh` 末尾三段里运行。
  - 链的每个 S3 汇点（`.execute(`）与每个 S4 点（`.query(`）都当作驱动 trait 的调用，共 183 处；
  - 每处连到两个 trait 中同名方法的每一个非测试 `src/` 实现，共 1830 条。
  - 接收者的 trait 没有解析，所以是过近似。
  - 新表的 stale 是 0（140/140、541/541、370/370）。
- **结果**（`p1t-run.txt` 的第二个 `diff`）：
  - 状态改变的只有这 4 个实现，由「未到达」变为报出；
  - SQLite 与 PostgreSQL 驱动的实现不含链的汇点，不报出。
  - 带排除表的并集：`unguarded write declarations 29 excluded 15`，即上节的 25 个加这 4 个。
- **它们落在哪一批。** 4 个都加在 `p1t/batch.txt` 末尾，属下一批。读码所见：
  - 它们把调用方的 SQL 与参数原样转给内层驱动，只在注入的故障点改为报错；
  - 写什么由调用方决定；
  - 公开的构造只有 `FaultInjectingDriver::wrap`（HX-051），用于迁移的故障注入测试。
- **对其余结论的影响。**
  - 第 4.2 节的 8 个新报出，是在没有驱动边的表上得出的；加驱动边不改变它们。
  - 第 4.4 节闭包的结论不变：闭包所在的声明在驱动边的表上同样未到达，因为驱动边只从汇点所在的声明往下连。

## 5. 孪生与判断数

按设计第 6 节：一个写声明计 1 个判断；孪生行（请求部分的种类与「由谁选定」都相同）合计 1 个。

| 组 | 声明 | 相同之处 | 判断数 |
|---|---|---|---|
| T1 | `ensure_entity_identity_index_for_entity_in_tx`、`ensure_entity_identity_indexes_in_tx` | 都只建 schema 受管约束里的 `EntityIdentity` 唯一索引；实体由调用方给出（一个，或全部减推迟的），DDL 由 schema 求出 | 1 |
| T2 | `mark_migration_op_complete_in_tx`、`update_migration_run_phase_in_tx`、`update_migration_run_checkpoint_in_tx` | 都写迁移运行的簿记表中以迁移 id 定的行，列与值都由引擎定 | 1 |
| 其余 | 18 个声明，请求种类或「由谁选定」两两不同 | 例如：`apply_fact_backfill_row_in_tx` 的值可来自应用的生成器，集合 SQL 版只取 schema 默认值；两个触发器声明一个写全部字段、一个按键改状态；`invalidate_unapplied_in_tx` 与 `invalidate_async_task_table_by_name_in_tx` 都删 pending/success，但表分别由引擎定义与 schema/旧清单选定 | 18 |

合计 23 行，20 个判断，在本批上限之内（20 个判断或 30 行）。

这个数要两组孪生都成立：

- 若 T1 不算孪生，是 21 个判断；
- 若 T2 不算孪生，是 22 个判断。T2 中 `mark_migration_op_complete_in_tx` 是 `INSERT` 一行，另两个是 `UPDATE` 同一行；
- 两组都不成立，是 23 个判断。

超出 20 时，按候选名单的顺序把末尾的行移到下一批。

**移到下一批的 5 行**（`p1t/batch.txt` 中 `# next batch` 之后的前 5 行）：`try_recompute_lookup_set_sql_in_tx`、`try_recompute_abelian_agg_set_sql_in_tx`、`try_recompute_extremum_set_sql_in_tx`、`write_persisted_sm_state_in_tx`、`apply_rsm_state_graph_mapping_in_tx`。

- 取舍按候选名单的顺序：先加边后新报出的 8 个，再按迁移组报出的文件与行排序，到 20 个判断为止。
- 读码时这 5 行已看过，事实未写进表。
- 其中 `write_persisted_sm_state_in_tx` 的键 `__axiom_sm__` 也以 handle 的 id 为命名空间，与 2.2 的 `clear_computation_internal_cache_in_tx` 同属 D-19「内部状态键」一条。
- **下一批另有 4 行**：第 4.6 节的驱动实现。下一批共 9 行。

## 6. B1 重算

- **比例。** 首批 6 行 6 个判断，第二批 19 行 14 个，本批 23 行 20 个，合计 48 行 40 个判断。
- **第 (2a) 步的剩余行数：9**（第 5 节的 5 行，加第 4.6 节的 4 行）。⌈9 × 40 ÷ 48 ÷ 20⌉ = ⌈0.375⌉ = **1 步**。
- **第 (2b) 步的剩余行数：0**（第 42 圈）。
- **与上一轮的比较。** 第 41 圈估 (2a) 余 1 步，那时还没有加边。加边带来 8 个新报出，(2a) 由此多出 1 步，原因写在第 5 节。

## 7. 第 40 圈 N3 的重跑（账本 N-53 (6)）

- **命令。** `bash docs/write-surface-closure/evidence/cycle-44/lane-b/probes/run.sh <rev> $S/probe`，第 2 段。第 40 圈 B 路的 `probes/probes.mbt.txt` 原样复制（`cmp: same`），在 `d7035e6` 的 `src/` 上跑，输出 `probes/c40-rerun-output-native.txt`。
- **结果。** `Total tests: 5, passed: 5, failed: 0`。N1–N4 与 B-F16 都在内。
  - 去掉前两行（`src/` 与探针来源）之后，与第 40 圈输出（`evidence/cycle-40/lane-b/probes/probes-output-native.txt`，`8fa5caf` 的 `src/`）的首行之后、空行之前的探针段逐行相同（`diff` 退出码 0）。
  - 第 40 圈输出空行之后的回测段（backtest）没有重跑。
  - N3：工厂答声明的 Custom 绑定 `decl_id` 时用了自选 id `self_chosen` 的内建 Average handle，`setup` 通过；内部状态写在 `__axiom_avg__:self_chosen:rec_1` 之下。
  - N3b：工厂选另一个声明绑定的 id `decl_avg`，`setup` 报 `DuplicateComputation("decl_avg")`。
- **结论（按 N-53 (6) 的两种结局）：** 输出没有变，D-11 第 (iii) 项没有关闭 N3。内部状态键的命名空间仍由工厂选定的 id 决定，应在第 (6) 步按 D-19「内部状态键」一条处理。
- **同一入口第 3 段**重跑第 41 圈 B 路的探针（含 N6），输出 `probes/c41-rerun-output-native.txt`。去掉前两行之后，与第 41 圈输出的首行之后逐行相同（`diff` 退出码 0）。
- **第 4 段**重跑第 42 圈 B 路的探针，结果见第 2.1 节末。

## 8. 给主 agent 的问题

- **Q1。** 排除表按声明名排除，不能按路径排除。`upsert_scheduled_trigger_in_tx`、`cancel_scheduled_trigger_by_key_in_tx`、`invalidate_unapplied_in_tx` 各有一条替计算写入的路，与一条不替计算写入的路（事件经 `before_commit`；调用方经 TR-012）。
  - 第 (6) 步在 `schedule_timer` 加检查之后，前两者经 async 组的 `before_commit` 一路仍会被报出。
  - 那时是把它们加进排除表（条件是替计算写入的那一路已经停在检查上），还是另立按路径的排除？本步没有排除它们。
- **Q2。** 迁移组的 5 个替计算写入的报出（第 4.5 节 (c)），按钉住的目标写，不经 `ComputationContext` 的规则。D-19 的「报出 0」在迁移组上是要它们也调用同一处规则，还是承认「迁移按钉住目标写」为另一类停止点？这影响第 (6) 步的范围。
- **Q3。** `clear_computation_internal_cache_in_tx` 以 `<id>:` 为前缀删除内部状态。计算 id（绑定 id 与工厂选的 id）能否含 `:`，本步没有查。这一点与 N3 一起交第 (6) 步，还是需要先补一个探针？
- **Q4。** 第 3 节标「否」、进了排除表的四个钩子声明有越出。排除之后，P1 在这四处看不到越出，要靠 R-10 的判据覆盖。这与 Q1 是同一个「按名排除还是按路径排除」的问题。第 41 圈对有争议的行是不放进排除表、先问。本步放进了排除表，请主 agent 定：保留，还是撤出、等 R-10 合入之后再排？
- **Q5。** 第 4.6 节的驱动边按方法名连到全部实现，没有解析接收者的 trait。4 个故障注入实现因此报出。下一批是逐行给出它们的事实，还是认定驱动层不属 D-19 P1 的范围、写进排除表？
