# 第 44 圈 B 路验收者的独立表：M-04 第 (2a) 步第三批与 trait 加边

## 0. 所用提交号与读法（设计契约 1 C 类「验收者的读入步骤」）

- 提案提交 `P` = `efc0808`；起点 `Q` = `d7035e6`（派发提交）；步提交 `2ec737e`、`2a530f7`、`61d7a87`（非裁定步，路径限定为本路证据目录）；`P^` = `61d7a87`；第一个步提交的父提交 = `d7035e6`。`git diff --name-only P^ P` 恰为 `proposal.md` 与 `retro-entry.md`。
- `src/` 在 `d7035e6`、`61d7a87`、`7ea5d9c` 三处相同（`git diff --quiet` 退出码 0）。
- 判据：设计（D-19 现行文字，含复评 c42 加的「经 trait 方法的调用」两点）、任务文件、第 40–42 圈 B 路验收结论与第 42 圈 B 路的独立表（已接受的材料）。
- 事实：源码读 `61d7a87` 的干净克隆（`/private/tmp/claude-501/s/189661908435/scratchpad/c44b-acceptor/clone`）。P1 的输入表由本角色用 `evidence/cycle-40/lane-b/chain/chain.sh 61d7a87 <out> d7035e6` 在干净克隆上重新派生（docs 取派发提交，不取工作者的脚本），链退出码 0，用时 2:55。无归类视图只用链生成的 `view.md`。
- 独立提交之前没有打开：`proposal.md`、`retro-entry.md`、工作者的 `facts.md`、`p1t/`、`probes/`、`out/`。看到过的是提交标题、`git diff --name-only d7035e6 efc0808` 的文件名与三个步提交的 `--stat`，按复评 c42 改写后的第 1 步不算偏离。
- 本表用到的一次性命令与输出在同目录：`tools/`（脚本）、`02-*`–`07-*`（输出）。加边后的边表（约 1.2 MB）、调用点表与派发边全集没有入库，用 `tools/traits.py`、`tools/dispatch_fix.py`、`tools/p1-after.sh` 在 `61d7a87` 上重新生成；入库的是种子、不动点日志、实现表与 P1 前后两份输出。
- P1 本身（入口的取法、下降、停止）用第 40 圈的 `p1x.py`，没有改；`tools/path.py`、`tools/below.py` 只导入它的函数来查路径。

## 1. 加边（D-19 P1「经 trait 方法的调用」）

**定义与做法**（`tools/traits.py`、`tools/dispatch_fix.py`）：
- trait：`src/` 非测试代码里 12 个（`TransactionConn`、`AdvisoryLockHandle`、`DatabaseDriver`、`AsyncTaskLifecycleHook`、`Clock`、`ComputationHandle`、`RuntimeHook`、`PiiErasureHook`、`RecordReader`、`SetupAcceptanceHook`、`TelemetrySink`、`ExternalBlobStore`）。
- 实现：每个 trait 方法在非测试代码里的全部实现，含 trait 自带的默认实现 9 处（`impl RuntimeHook with fn on_schedule_timer`、`impl ComputationHandle with fn compute_batch_incremental` 等），共 430 行（`02-impls.tsv`）。
- 调用点：每个 trait 方法名在非测试代码里的 `.m(` 与 `::m(`，去掉定义行与 trait 体，共 2771 处。按名字连，是过近似：同名的非 trait 调用也连上边，只会多报。
- 边：调用点所在声明 → 该方法名的每个实现。
- **上溯的补全。** 边表 `all-edges2.tsv` 只记从汇点（与 15 个旧 trait 种子）向上闭包里的声明的调用方，实现方法内部的派发调用与其余 trait 方法的调用点不在其中。所以按不动点补：凡某个实现能到达汇点的方法，它的调用点所在声明（`fn`/`let`/`const`、尚未上溯过的）作为新种子，用 `evidence/cycle-6/derive/closure.py`（编译器探针）向上求闭包。第 1 轮 87 个新种子，第 2 轮 6 个，第 3 轮 0（`03-fixpoint-log.txt`）。写能力的方法 25 个。其中 `execute`、`query` 是因为 `FaultInjectingTxConn`、`FaultInjectingDriver` 的实现直接含 S3/S4 汇点（TR-088–TR-091）；`find_*`、`count`、`aggregate`、`get_global_value` 是经它们的实现里的 `.query(` 再派发到同一组实现，属过近似。
- 输入表门禁：`stale_check.py` 对 chain 的两张表与加边后的表都是 0 stale（加边后 `--at 0` 627 个声明、`--at 2` 739 个，`04-p1-runlog.txt`）。

**结果**（五个属主检查作检查名，同第 40–42 圈；`04-p1-before.txt`、`04-p1-after.txt`）：

| | 入口 | 到达 | 停止点 | 报出 |
|---|---|---|---|---|
| 加边前（chain 的表） | 80 | 171 | 12 | 32 |
| 加边后 | 94 | 466 | 12 | 44 |

- 入口多了 14 个：`base` 组按名字取 `impl @runtime.ComputationHandle for` 的节点，加边后边表里多了未曾成节点的内建 handle 方法实现（43 → 57）。这符合 D-19 的入口定义（内建 handle 的实现）。
- 停止点不变（同一组 12 个）。报出加了 12 个，原 32 个不变：
  - 经钩子派发：`invalidate_unapplied_in_tx`（`engine.mbt:123`）、`insert_pending_task_in_tx`（`:168`）、`detach_host_tasks_on_delete_in_tx`（`:301`）、`cancel_pending_external_process_timeouts_in_tx`（`external_process.mbt:908`）、`insert_outbox_entry_in_tx`（`outbox.mbt:1790`）、`upsert_scheduled_trigger_in_tx`（`scheduled_trigger.mbt:376`）、`cancel_scheduled_trigger_by_key_in_tx`（`:524`）、`refresh_pending_trigger_payload_in_tx`（`:568`）；
  - 经 `.execute(`/`.query(` 派发到故障注入驱动：`fault_injector.mbt:490`、`:502`、`:550`、`:565` 四个实现（TR-088–TR-091）。
  - 每个的一条到达路径见 `05-paths.txt`。

**正对照**：`ComputationContext::schedule_timer`（app 组入口，`protocol.mbt:308`）→ `ScheduledTriggerEngine::on_schedule_timer`（TR-036，`scheduled_trigger.mbt:1006`）→ `upsert_scheduled_trigger_in_tx`、`cancel_scheduled_trigger_by_key_in_tx`，两者都报出。加边前 TR-036 与 `:376` 都是 not reached。

**第 41 圈记为「到达未报出」的派发点**（第 41 圈 `acceptor/07-trait-dispatch-reached.txt`）：七个钩子实现加边后都被入口到达，下面各有报出（`05-paths.txt` 第 2 节）：TR-008 → `invalidate_unapplied_in_tx`；TR-009 → `insert_pending_task_in_tx`；TR-010 → `detach_host_tasks_on_delete_in_tx`；TR-016 → `advance_external_process_fence`；TR-017 → `cancel_pending_external_process_timeouts_in_tx`；TR-026 → `insert_outbox_entry_in_tx`；TR-036、TR-037 → 定时触发的三个写声明。计算 handle 方法派发到的实现本来就是 `base` 组的入口。没有一个成为「到达而含汇点、却未报出」。

**闭包（复评 c42 加的第二点）**（`tools/closures.py`，`06-closures.tsv`、`06-closure-encl-status.txt`）：
- 非测试代码里体内含写汇点的匿名函数：40 处汇点、所在声明 24 个。判法是在所在声明的文本上配对 `fn(`/`async fn(` 的函数体（跳过字符串与注释）。箭头写法另查：汇点所在行带 `=>` 的只有 `manifest.mbt:4461` 一处，是 `catch` 分支，不是 lambda。
- 24 个声明在加边后的 P1 里全部 not reached（结算外部过程、发件箱失败、定时触发执行与改期、迁移的表演进与 DDL 日志、迁移运行丢弃、事件源派发、留存清理三个、`TestWriter` 七个）。
- 这些闭包都是直接作实参交给包装函数（`with_transaction`、`run_in_retryable_framework_transaction`、`with_hooked_transaction`、`run_retention_batch_tx`、`protect_from_cancel`），或用局部 `let` 绑定，在所在声明的执行之内调用，不存进结构，也不交给别处以后再调。
- 所以「不被到达、又会被到达的代码调用」的闭包是 **0**，不另加边。

## 2. 第三批的名单

加边后的 P1 报出与停止点共 56 个（12 + 44）。减去首批 6 个、第二批里属 P1 的 18 个（11 个停止点、7 个报出；TR-145 `schedule_timer` 不是写声明），余 32 个：
- **`src/migration` 的 20 个报出**（与加边前相同）；
- **故障注入驱动的 4 个实现**（新报出）；
- **钩子一侧的 8 个新报出**：它们的写入对象与「由谁选定」已在已接受的事实里写明，不进第三批，对应如下：
  - `invalidate_unapplied_in_tx` → 第 (2b) 步 TR-008（与 TR-012）行；
  - `insert_pending_task_in_tx` → 第 (2b) 步 TR-009 行；
  - `detach_host_tasks_on_delete_in_tx` → 第 (2b) 步 TR-010 行；
  - `cancel_pending_external_process_timeouts_in_tx` → 第 (2b) 步事件 × 钩子表 TR-017 的第二行（第 42 圈独立表 3.3）；
  - `insert_outbox_entry_in_tx` → 同表 TR-026 行，以及 TR-017 第一行的派发命令；
  - `upsert_scheduled_trigger_in_tx`、`cancel_scheduled_trigger_by_key_in_tx` → 第二批 TR-145 行（第 41 圈），以及第 (2b) 步 TR-037 的 `Create`、`Delete` 行；
  - `refresh_pending_trigger_payload_in_tx` → 第 (2b) 步 TR-037 的 `Update`/`Any` 行（调用点 `scheduled_trigger.mbt:1136`、`:1260`）。

第三批 = 24 个声明。

## 3. 第三批的事实表

记号：「H」= handle 或计算代码；「C」= 调用方参数；「S」= 已编译 schema 的声明；「P」= 迁移计划（批准的差异与清单）；「E」= 引擎自身。迁移里的 `target` 取自已解析的 handle 的 `target()`（`recompute_executor.mbt:3692`–`:3695`、`keyset_batch.mbt:794`），已解析的 handle 由 `Controller::resolved_handles` 给出，自 D-11 第 (3) 步起被钉为 schema 声明的目标（`PinnedHandle`，`src/runtime/protocol.mbt:1335`–`:1365`、`:1582`–`:1617`）；没有 handle 时取由当前 schema 生成的清单（`migrate.mbt:453`、`recompute_executor.mbt:1586`）。下表据此把迁移的 `target` 记为 S。`handle_id` 取 `handle.id()`，对 `PinnedHandle` 是构造时读的内部 handle 的 `id()`（`protocol.mbt:1364`、`:1613`–`:1617`），工厂一路由工厂选定（N3，见第 6 节）。

人口行：迁移的 20 个都由 `MigrationEngine::migrate`（TR-093）到达；除 `heartbeat`、`seed_scoped_sequences_in_tx` 与 `run_state` 三个外，也由 `generate_migration_diff`（TR-086）、`validate_approved_diff`（TR-087）到达（`tools/up.py` 在边表上上溯，`05-paths.txt` 第 3 节）。

| # | 声明（`文件:行`） | 写的对象（表、行、列） | 由谁选定 | 越出 | 替计算写入？ |
|---|---|---|---|---|---|
| 1 | `apply_pre_recompute_constraint_cleanup_in_tx`（`ddl_executor.mbt:1538`） | DDL：`DROP INDEX IF EXISTS <物理名>`；PostgreSQL 上 `ALTER TABLE <表> DROP CONSTRAINT IF EXISTS <物理名>`（`:1551`、`:1566`） | P：`schema_plan.constraint_changes` 中 `Removed`/`Changed` 的托管约束（物理名、表名由清单差异给出） | 无 | 否：迁移按差异撤约束。属 TR-093（及 TR-086、TR-087） |
| 2 | `ensure_entity_identity_index_for_entity_in_tx`（`:1598`） | DDL：该实体 `EntityIdentity` 托管约束的唯一索引（`compile_managed_constraint_ddl`，`:1617`） | 实体名 C：调用方传接管目标 `Entity(ename)`（`recompute_executor.mbt:4232`），即 S；约束取 `table_map` | 无 | 否：重建前建框架索引。属 TR-093 |
| 3 | `ensure_entity_identity_indexes_in_tx`（`:1629`） | 同 2，对 `table_map.entity_order` 的每个实体（`skip_entities` 除外，`:1649`） | S（`table_map`）；`skip_entities` 由调用方按计划给 | 无 | 否。属 TR-093。与 2 孪生 |
| 4 | `MigrationLockGuard::heartbeat`（`lock.mbt:391`） | SQLite：`_MigrationLock_` 中 `lock_key`、`owner_id` 所指一行的 `heartbeat_at`、`expires_at`（`:431`）；PostgreSQL 只查咨询锁是否仍持有，不写 | E：守卫自身的 `lock_key`、`owner_id`、`lease_ttl_ms` | 无 | 否：迁移锁的租约。属 TR-093 |
| 5 | `invalidate_async_task_table_by_name_in_tx`（`recompute_executor.mbt:1636`） | `DELETE FROM <task_table> WHERE status IN ('pending','success')`（`:1653`），表须在目录里存在 | 表名：调用方 `invalidate_async_tasks_for_target_in_tx` 取 S 的 `async_config` 经 `resolve_task_table_name`（`:1678`）；`invalidate_retired_async_task_tables_in_tx` 取库里上一份清单 `spec_json` 的 `task_table_name`（`:1610`–`:1631`，调用在 `:1688` 起的函数里） | **越出（A1 同根）**：表名只与目录比对，不与实体、关系表比对。`task_record_name` 等于某实体表名、该表有 `status` 列时，这条 `DELETE` 删的是实体行。读码，未运行；同一事实在运行期由第 42 圈 A1 的探针证实（TR-012） | 是：重建前作废该计算未应用的异步任务。属 TR-093 |
| 6 | `apply_fact_backfill_row_in_tx`（`:174`） | `bf.record_name` 中 `rid` 一行的 `bf.property_name` 列，原值为空时写默认值（`update_in_tx`/`update_relation_by_id_in_tx`，`:203`、`:214`） | 记录与列 P（差异中新增的事实属性）；值 S 的 `default_value`，`NamedGenerator` 时由应用注册的生成器给值（`resolve_default_backfill_value`）；行由迁移逐行扫描给 | 无 | 否：新事实属性的默认值回填。属 TR-093 |
| 7 | `clear_computation_internal_cache_in_tx`（`:1745`） | `_RealDictionary_`：键以 `__axiom_{agg_item,sum,avg,bool,rt,ext,kp_key,kp_src}__:<handle_id>:` 开头的行，`clear_transform_state` 时另加 `__axiom_tf__:<handle_id>:` 前缀与 `__axiom_tf_idx__:<handle_id>` 一行，全部 `DELETE`（`:1775`、`:1787`） | 前缀里的 `handle_id`：H（`handle.id()`，`:4209`；工厂一路由工厂选定）；是否清转换状态由 P | 内部状态键，按 D-19「内部状态键、定时器与围栏」一栏：命名空间取 handle 报的 id，不由钉住的绑定求出，同 N3；不是新种类 | 是：重建前清该计算的内部状态 |
| 8 | `write_migration_scalar_value_in_tx`（`:2626`） | `Global(key)`：`_RealDictionary_` 该键（`:2640`）；`Property(entity, property)`：宿主 `host_id` 一行的该列（`:2736`、`:2762`）；列为 `_isDeleted_` 且值为真时删该行或该连接（`:2689`、`:2714`）；`Properties`、`Entity`、`Relation` 不写 | 目标 S（参数 `target`，各调用方传钉住的 `target` 或由它导出的 `state_target`）；宿主 C（迁移扫描或处理器）；值由计算输出、迁移处理器或状态图映射给 | 无：写的键、实体、列都是 S；硬删除只在声明的目标属性就是 `_isDeleted_` 时发生（D-13 (i) 的形态） | 是 |
| 9 | `apply_event_rebuild_properties_row_in_tx`（`:3407`） | `record` 中 `rid` 一行，补丁的键限于 `properties`（`:3553`、`:3566`） | 记录与列 S（调用方按 `Properties(record, properties)` 传入）；值由已批准的事件重建处理器给，键越出 `properties` 时报错（`:3450`–`:3470` 一段）；RSM 状态值另查合法性 | 无 | 是 |
| 10 | `run_migration_recomputations_in_tx`（`:3595`） | 本声明自己的写：接管或身份重置时 `Entity(ename)` 全部行 `delete_in_tx(All)`（`:4221`），关系接管时 `Relation(rname)` 的全部连接逐条删除（`:4257`） | 实体或关系 S（`target`）；是否删除 P（批准的接管、身份变更） | 无 | 是：重建前丢弃旧行。它也是迁移组入口（SC-009） |
| 11 | `seed_scoped_sequences_in_tx`（`:4797`） | `_RealDictionary_` 键 `__axiom_seq__:<spec.name>:<scope_json>` 的值（`:4997`） | 序列规格 S（`find_schema_computation_spec` 按决定里的 `host_record.target_property` 找到的 `ScopedSequence`，`initialize_from` 须与决定一致）；哪些决定 P；值与作用域取宿主行 | 无（对照第 42 圈 N8：那里规格名由公开的 `ScopedSequenceHandle::new` 的调用方给，这里取 schema） | 是：给序列计数器播种 |
| 12 | `mark_migration_op_complete_in_tx`（`run_state.mbt:653`） | `_MigrationOpLog_` 插入 `(migration_id, op_key, completed_at)`（`:660`） | E | 无 | 否：迁移操作日志。属 TR-093 |
| 13 | `update_migration_run_phase_in_tx`（`:925`） | `_MigrationRunState_` 中 `id = migration_id` 一行的 `phase`、`status`、`updated_at`，阶段不后退（`:955`） | E | 无 | 否：迁移运行状态。属 TR-093 |
| 14 | `update_migration_run_checkpoint_in_tx`（`:968`） | 同表同行的 `checkpoint_json`、`updated_at`（`:993`） | E | 无 | 否。属 TR-093。与 13 孪生 |
| 15 | `try_recompute_lookup_set_sql_in_tx`（`set_backfill.mbt:1760`） | 宿主表 `UPDATE … SET <投影的宿主列> = (子查询)`（`:1960`），`_isDeleted_` 投影不走这条路（`:1841`） | 宿主记录 S（`target`）；列 S（`Lookup` 声明的 `projections`，规格由调用方按 `target` 在 schema 里取，`recompute_executor.mbt:4305`） | 无 | 是 |
| 16 | `try_recompute_abelian_agg_set_sql_in_tx`（`:2004`） | 宿主表 `UPDATE … SET <host_property> = (聚合)`（`:2689`）；布尔缓存同步时 `_RealDictionary_` 先删 `__axiom_bool__:<handle_id>:` 前缀，再按宿主 id 插入或更新（`:2565`、`:2694`、`:2697`） | 宿主与列 S；缓存键前缀里的 `handle_id` H（`handle.id()`，同 7） | 列：无。缓存键：同 7（内部状态键，同 N3） | 是 |
| 17 | `try_recompute_extremum_set_sql_in_tx`（`:2719`） | 宿主表 `UPDATE … SET <host_property>`（`:2979`），`_isDeleted_` 不走（`:2733`） | 宿主与列 S | 无 | 是。与 15 孪生 |
| 18 | `try_backfill_fact_property_set_sql_in_tx`（`:847`） | 表 `UPDATE … SET <列> = <默认值> WHERE <列> IS NULL`（合并实体或关系加判别列条件，内联外键关系加外键非空条件，`:1006`） | 记录与列 P；值 S 的 `Literal`/`NowMs` 默认值（`NamedGenerator` 不走这条路） | 无 | 否。属 TR-093。与 6 孪生 |
| 19 | `apply_rsm_state_graph_mapping_in_tx`（`state_machine_migration.mbt:420`） | 宿主各行的状态列：`align_output` 时经 8 写，否则直接改该列（`:478`、`:490`、`:501`） | 宿主与列 S（`target` 与 `rsm_spec.state_property`）；新状态 P（批准的状态图映射） | 无 | 是 |
| 20 | `write_persisted_sm_state_in_tx`（`:44`） | `_RealDictionary_` 键 `sm_migration_state_key(handle_id, host_id)` 的值（`:52`） | `handle_id` H（调用方传 handle 的 id）；宿主 C；值 P | 内部状态键，同 7 | 是 |
| 21 | `impl TransactionConn for FaultInjectingTxConn :: query`（`fault_injector.mbt:490`） | 不自选对象：把调用方的 SQL 与参数原样交给内部连接（`:496`），前后可注入故障 | SQL 由调用这个连接的内核代码给 | 无（它的写就是调用方那一行的写） | 否：故障注入包装。属 TR-088；它到达 P1 是因按名字加边的过近似 |
| 22 | `… FaultInjectingTxConn :: execute`（`:502`） | 同 21（`:508`） | 同 21 | 无 | 否。属 TR-089。与 21 孪生 |
| 23 | `impl DatabaseDriver for FaultInjectingDriver :: query`（`:550`） | 同 21；SQL 含 `_MigrationLock_` 时不注入（`:556`、`:559`） | 同 21 | 无 | 否。属 TR-090 |
| 24 | `… FaultInjectingDriver :: execute`（`:565`） | 同 23（`:572`、`:575`） | 同 21 | 无 | 否。属 TR-091。与 23 孪生 |

## 4. 判断数

按设计第 6 节（一个写声明一行事实、计 1 个判断；孪生合计 1 个）：
- 孪生：2 与 3；6 与 18；13 与 14；15 与 17；21 与 22；23 与 24。
- 其余各 1：1、4、5、7、8、9、10、11、12、16、19、20。
- 合计 18 个判断、24 行，在 20 与 30 之内。

## 5. 新越出与探针

- 5 是第 42 圈 A1 的同一根因（异步任务表名不与实体表比对），这里是迁移的入口，不是新种类。本角色没有为它另写探针（迁移一路要搭批准差异的完整流程），结论是读码。它的修复由 A1 的处置覆盖的条件是：拒绝要落在声明上（`register`、`Schema::compile` 或 D-12 的绑定对照），并且库里上一份清单里的旧表名同样不能是实体表名——后一条读的是存储的清单，不经当前声明。这一点交「下一步要达成的结果」。
- 7、16、20 的内部状态键与 N3 同一事实，按 D-19「内部状态键」一栏在第 (6) 步处置，不是新越出。读码另见：`clear_computation_internal_cache_in_tx` 用 `LIKE '<前缀><handle_id>:%'` 删除，若有另一个计算的 id 以 `<handle_id>:` 开头，它的内部状态也在被删之列。计算 id 能否含 `:` 本角色没有查，未运行，只作记录。
- 其余各行无越出。

## 6. N3 在当前 `src/` 上重跑（账本 N-53 (6)）

在 `61d7a87` 的干净克隆上运行 `evidence/cycle-40/lane-b/probes/run.sh 61d7a87 <scratch>`（`07-n3-rerun-output-native.txt`）：除第一行的提交号外，输出与第 40 圈存档逐行相同。N3 仍是 `__axiom_avg__:self_chosen:rec_1`，N3b 仍 `DuplicateComputation("decl_avg")`。所以 D-11 第 (3) 步没有关闭 N3，按 N-53 (6) 随 D-19「内部状态键」一条在第 (6) 步处置。原因与第 40 圈结论第 9 条的读码相同：内建 handle 拼键用自己的字段，钉住 `id()` 不改变它；迁移一侧的 7、16、20 也取同一个 id（第 3 节）。
