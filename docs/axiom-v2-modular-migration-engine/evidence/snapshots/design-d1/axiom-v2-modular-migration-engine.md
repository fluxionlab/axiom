```text
status: 立项中
design-round: 1/3
cycle: 0/8
current-milestone: M-01
milestones: 0/4
risks: 1/6
progress: v2_migration_contracts_missing(down): 24
reentries: 0
next-step: 待修订（d1）：闭合 B-01、B-02
```

# Axiom v2 云原生模块化在线 Schema 迁移与集合回填引擎 — 架构与执行设计

## 1. 背景与基线

- **任务基线 Git Revision**：`7d8e2a840c919430fd42433fb121d7f9e6a04381`（隔离 worktree `/Users/camus/Work/fluxionlab/axiom-v2-modular-migration-engine`，分支 `axiom-v2-modular-migration-engine`，工作树基线干净；已包含 `Q-01`、`Q-02`、`Q-03`、`Q-04` 合入 `main` 的全部上游能力）。
- **全仓基线门禁实测**（`bash scripts/ci.sh`，耗时 `2m45s`）：退出码 `0`，`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 438/438`、`js 438/438` 全绿。
- **`src/migration` 单包基线实测**（证据：`evidence/d0/baseline_migration_tests.txt`）：`native 15/15`（`25.36s`）、`js 15/15`（`14.43s`）全部通过。
- **上游只读接口核验基线**（本任务严格限定写目录为 `src/migration/**`）：
  - `@core`：`Schema::resolved_bindings()`（含内联脱糖 + 外部 `SchemaModule` `ComputationBinding`）、`Schema.policy_bindings`、`Schema.outboxes`、`Schema.scheduled_triggers`、`Schema.external_processes`、`BindingTarget::Properties`、全部 18 种 `ComputationSpec` 变体及显式 `version : String?`。
  - `@driver`：`DatabaseDriver::try_acquire_advisory_lock(Int64) -> &AdvisoryLockHandle?`（PG `PostgresDriver` 在 native/js 均已实现独立长连接 `pg_try_advisory_lock` + `close()` 自动释放；SQLite 实现进程内锁）、`DriverError::CheckViolation`、`SqlValue::Decimal(@core.DecimalValue)`。
  - `@storage`：`EntityToTableMap::managed_indexes()`、`managed_constraints()`、`compile_managed_index_ddl`、`compile_managed_constraint_ddl`、`compile_check_constraint_ddl`、`managed_index_name`、`managed_keyed_projection_index_name`、`managed_check_constraint_name`、`encode_decimal_for_column`、`decode_decimal_for_column`、`check_decimal_dialect_support`。
  - `@async_computations`：`outbox_table_name`、`scheduled_trigger_table_name`、`compile_outbox_ddl`、`compile_scheduled_trigger_ddl`、`resolve_task_table_name`。
  - `@computations`：内部状态缓存键全集已审计——除旧版 `__axiom_agg_item__:`、`__axiom_sum__:`、`__axiom_avg__:`、`__axiom_rt__:`、`__axiom_tf__:`、`__axiom_tf_idx__:`、`__axiom_sm__:`、`__axiom_seq__:` 外，v2 新增 `__axiom_ext__:<handle_id>:`（`Min`/`Max`/`LatestBy`）与 `__axiom_kp_key__:<handle_id>:` / `__axiom_kp_src__:<handle_id>:`（`KeyedProjection`）；`RecordStateMachineHandle` 状态直接存储在宿主表 `state_property` 列。
  - 根包 `src/` 兼容边界：`src/facade.mbt` 通过 `pub using @migration { type ..., <12 个顶层函数> }` 重导出，`src/full_stack_parity_e2e_test.mbt` 动态比较 SQLite 与 PG 快照（含 `run.updated_at`、`model_hash`、`diff_hash`）。保持 12 个既有顶层函数签名不变且不在锁/方言差异路径额外消耗 `next_ts()`，即可保证 `src/pkg.generated.mbti` 零漂移且 `full_stack_parity_e2e_test.mbt` 100% 等价通过。
- **立项切片审计基线**（证据：`evidence/d0/d0_contract_slice_audit.txt`）：24 项 v2 迁移契约当前 `0` 通过、`24` 缺失、`0` 未知。

## 2. 目标与完成定义

| Task 要求 | 承重目标 | 确立方式与可判定验收 |
|---|---|---|
| REQ-01（v2 模块化清单与 AST/语义版本签名） | 核心目标 1 | `C01-01`, `C01-02`, `C01-03`, `C01-09`：全集契约测试验证 `resolved_bindings()`（含 `Properties`）、`PolicyBinding`/`CheckConstraint`/`ManagedIndexSpec`/`Decimal`/`OutboxSpec`/`ScheduledTriggerSpec`/`ExternalProcessSpec` 入清单往返、跨 `SchemaModule` 搬迁零哈希漂移与显式 `version` 精准识别。 |
| REQ-02（目录自省与复用 DDL/系统表对账） | 核心目标 1 | `C01-04`：SQLite + PG 实测 `NUMERIC(p,s)` 精度精确自省、`@storage.compile_managed_index_ddl` 建出与对账（B-Tree/Unique/Partial/PG GIN & HNSW）及 `@async_computations` `_Outbox_`/`_ScheduledTrigger_` 表建出与零漂移校验。 |
| REQ-03（会话级 Advisory Lock 并发互斥） | 核心目标 1 | `C01-05`, `C01-06`：PG 双驱动连接并发迁移触发 `MigrationLockBusy`、关闭持锁连接后新连接立即获锁；SQLite `_MigrationLock_` TTL 租约互斥、心跳续租与过期接管测试。 |
| REQ-04（安全 `ALTER COLUMN` 列类型升格） | 核心目标 2 | `C02-01`, `C02-02`, `C02-03`：PG 原生 `ALTER COLUMN TYPE` 与 SQLite 缩放 `INTEGER` 精确系数转换+事务内影子表原子重建（含外键/索引/Check 重挂与 `PRAGMA foreign_key_check`）；有损缩窄 fail-closed 拦截。 |
| REQ-05（受审计 `Computation Takeover` 双策略） | 核心目标 2 | `C02-04`, `C02-05`, `C02-06`：`TakeoverWithBackfill`（含旧 `"discard-and-rebuild"` 兼容）与 `TakeoverPreserveExisting`（非空/合法状态节点/`CheckConstraint` 强校验）覆盖单列与 `Properties` 多列（`Lookup`/`Keyed GroupBy`/`RecordStateMachine`）。 |
| REQ-06（集合 SQL 回填 + Keyset 游标分批与 kill-resume） | 核心目标 2 | `C02-07`, `C02-08`, `C02-09`, `C02-10`：白盒 SQL 追踪断言集合 SQL 回填零全表拉堆、Keyset 单批读行 $\le \text{batch\_size}$；强制 `batch_size = 17` 在数百行表上多批次 Keyset 游标写入 `_MigrationRunState_.checkpoint_json` 并注入批次故障 `DuringRecomputeBatch` 后断点续跑，与全新库全量构建逐字节一致。 |
| REQ-07（N-1 滚动升级兼容门禁） | 核心目标 1 | `C01-07`, `C01-08`：验证新增可选列/非唯一二级索引/`OutboxSpec`/`ScheduledTriggerSpec`/只读演进判 `compatible = true` 且 N-1 附着通过，删除/缩窄/新增破坏约束/计算变更判 `compatible = false` 并拦截。 |
| REQ-08（升级双模糊预言机与坏真值资格化） | 核心目标 3 | `C03-01`, `C03-02`, `C03-03`, `C03-04`：12 类坏真值 100% 立即变红并打印 `seed=`/`step=`；CI 40 种子与扩展 120 种子在 SQLite + PG × `native`/`js` 全零失败。 |
| REQ-09（独占写边界与合入 `main`） | 核心目标 3 | `C03-05`：相对分叉基线仅改 `src/migration/**`（0 越界），合并最新 `origin/main`，`bash scripts/ci.sh` 全绿，PR 合入 `main` 并在 `origin/main` 干净克隆终态复验通过。 |

**完成定义**：全部 3 份核心验收契约（`C-01..C-03`，共 24 项）通过且残余为 `0`，全部 6 项风险（`R-01..R-06`）已退休，全部 4 个里程碑（`M-01..M-04`）经独立验收标为 `已完成`。

## 3. 决定登记

- **D-01（v2 模块化清单单一来源与模块无关 AST 签名）**
  - **结论**：`build_migration_manifest` 改为遍历 `schema.resolved_bindings()` 构建 `computations`（支持 `BindingTarget::Properties` 为 `target_kind = "properties"`、`target_properties : Array[String]`、`data_context = "properties:" + record + ":" + sorted_props.join(",")`），并在清单新增 `policy_bindings`、`outboxes`、`scheduled_triggers`、`external_processes`、`EntityManifest.check_constraints_json`、`RelationManifest.check_constraints_json` 与 `StorageManifest.managed_indexes`；计算语义 `version` 按 `binding.version -> inline/spec.version -> function_versions.get(id)` 合并解析；`module_name` 严禁参与 `model_hash` 或计算 `signature` 哈希；`from_json` 对历史 JSON 缺省字段安全回退为空数组，并保持 12 个顶层导出函数签名不变。
  - **理由**：彻底消除旧版只扫描内联字段导致的外部绑定盲区与源码/模块重构引发的假阳性迁移；保持根包 `src/pkg.generated.mbti` 与既有测试零破坏。
  - **证据位置**：`src/core/pkg.generated.mbti`（`Schema::resolved_bindings`）、`src/pkg.generated.mbti`、`evidence/d0/d0_contract_slice_audit.txt`。
  - **被否替代方案**：① 把 `module_name` 纳入签名（会导致跨模块重构触发无意义全表重算）；② 升级 `generator_version = "2"` 强断旧 JSON 解析（破坏既有单测对 `"1"` 的断言且无必要）。
  - **错误返工后果**：若清单结构或签名规则遗漏新字段，需返工 `M-01..M-04` 全部 diff 与模糊测试。

- **D-02（PG `NUMERIC(p,s)` 精确自省与零复制复用上游 DDL）**
  - **结论**：`catalog.mbt` 在 PostgreSQL 上查询 `information_schema.columns` 时额外读取 `numeric_precision, numeric_scale`，对 `udt_name == "numeric"` 规范化为 `numeric(p,s)`，同时区分托管二级索引（`idx_*`/`idx_inf_*`/`idx_kp_*` 与表 `managed_indexes` 匹配）与约束索引（`uniq_*`/`axiom_ident_*`）；DDL 执行器与自省对账直接调用 `@storage.compile_managed_index_ddl`、`@storage.compile_managed_constraint_ddl`、`@async_computations.outbox_table_name`/`compile_outbox_ddl` 及 `scheduled_trigger_table_name`/`compile_scheduled_trigger_ddl`，禁止手写副本 SQL。
  - **理由**：实测源码发现当前 `catalog.mbt` 只读 `udt_name` 会把 `NUMERIC(10,2)` 与 `NUMERIC(18,6)` 混同为 `"numeric"`，直接导致精度升格与目录超集校验漏检。
  - **证据位置**：`src/migration/catalog.mbt:591-629`、`src/storage/managed_indexes.mbt:72`、`src/async_computations/pkg.generated.mbti:16-26`。
  - **被否替代方案**：在 `src/migration/` 内复制 `_Outbox_`/`_ScheduledTrigger_`/索引 DDL 拼接逻辑（违反单一事实源与 Q-05 明文边界）。
  - **错误返工后果**：跨包 DDL 漂移与 `Decimal` 精度变更假阴性。

- **D-03（双数据库会话级并发迁移互斥锁）**
  - **结论**：新增 `MigrationError::MigrationLockBusy(lock_key~ : Int64, holder_id~ : String?, message~ : String)`；在 `MigrationEngine::migrate` 非 `dry_run` 路径入口获取确定性全局锁键 `migration_advisory_lock_key : Int64`：
    - PostgreSQL：调用 `driver.try_acquire_advisory_lock(lock_key)`（由 `Q-02` `PostgresDriver` 在独立长连接上执行 `pg_try_advisory_lock`，连接断开/OOM 自动释放），返回 `None` 立即抛 `MigrationLockBusy`，退出路径必调 `release()`；
    - SQLite：叠加驱动级 `try_acquire_advisory_lock` 与 `_MigrationLock_` 持久化租约表（`lock_key, owner_id, acquired_at, heartbeat_at, expires_at`，默认 `lock_lease_ttl_ms = 30000L` 可经 `MigrationOptions` 配置），每阶段/每批刷新心跳，崩溃残留租约超时后允许新实例原子接管；锁心跳读取 `controller.now_ms()` 而不消耗 `run.updated_at` 的 `next_ts()` 序列。
  - **理由**：彻底根除部署容器 OOM 锁死后续发版问题，同时维持 SQLite/PG 在 `full_stack_parity_e2e_test.mbt` 中 `run.updated_at` 确定性一致。
  - **证据位置**：`src/driver/pkg.generated.mbti:136-152`、`src/driver/sqlite_native.mbt:449-495`、`src/full_stack_parity_e2e_test.mbt:2144-2160`。
  - **被否替代方案**：仅靠 `_MigrationRunState_` 行状态互斥（无法防并发竞态且崩溃不自动释放）；仅用 SQLite 进程内内存锁（无法防跨进程并发与模拟超时接管）。
  - **错误返工后果**：并发迁移互相踩踏或崩溃后永久死锁。

- **D-04（安全无损列类型升格 `ALTER COLUMN` 与 SQLite 精确缩放影子表重建）**
  - **结论**：引入显式 `ColumnEvolutionKind` 分类器与 `ColumnPromotionOp`（挂载于 `MigrationSchemaPlan` 与 `MigrationChange`）：仅允许严格无损扩宽——`Int -> Float`、`Int -> Decimal(p,s)`（`p - s >= 1`）、`Decimal(p1,s1) -> Decimal(p2,s2)`（`s2 >= s1 && (p2 - s2) >= (p1 - s1)`），以及可空性放宽/收紧（收紧前校验零 `NULL`）与 `CheckConstraint` 演进；其余一切缩窄或跨族转换（如 `Float -> Int`、`Decimal(18,6) -> Decimal(10,2)`、`Text -> Int`、`collection` 变更）维持 `BlockingChangeKind::UnsupportedDestructiveSchemaChange` fail-closed 阻断。PG 使用原生 `ALTER TABLE ... ALTER COLUMN ... TYPE ... USING ...`；SQLite 在事务内执行精确缩放（`col * 10^delta_scale` 适配 $10^s$ 定点 `INTEGER`，超 18 位抛 `DialectCapability`）+ 原子影子表 `__axiom_shadow_<table>` 重建 + 全量索引/约束重挂 + `PRAGMA foreign_key_check`。
  - **理由**：SQLite 物理层用缩放 64 位 `INTEGER` 存储 `Decimal(p,s)`（`Q-02` 契约），仅改表元数据而不乘 $10^{\Delta s}$ 会导致数值缩小 $10^{\Delta s}$ 倍的静默数据腐败！
  - **证据位置**：`src/storage/decimal_codec.mbt`、`src/migration/diff.mbt:1465-1499`。
  - **被否替代方案**：在 SQLite 上忽略缩放或用 `TEXT` 转换（严重破坏 `Q-02` 精确整数排序/算术不变量）。
  - **错误返工后果**：线上账本金额错位或影子表重建丢失外键/二级索引。

- **D-05（受审计 `Computation Takeover` 双策略模型与多列目标支持）**
  - **结论**：新增 `pub(all) enum TakeoverStrategy { TakeoverWithBackfill; TakeoverPreserveExisting }` 与 `TakeoverTargetType::Properties` 变体；`MigrationDecision::ComputationTakeover.old_data_strategy` 同时支持 `"takeover-with-backfill"`、`"takeover-preserve-existing"` 与既有兼容别名 `"discard-and-rebuild"`（映射到 `TakeoverWithBackfill`）。`TakeoverWithBackfill` 覆盖重算并传播下游；`TakeoverPreserveExisting` 保留存量值但强制校验：① 非空约束无 `NULL`；② 状态机（`StateMachine`/`RecordStateMachine`）存量值全在合法状态节点内（同步 `StateMachine` `__axiom_sm__` 持久化态）；③ 表上全部 `CheckConstraint` 对存量行成立；任一违例即回滚抛结构化错误。
  - **理由**：补齐生产中把历史手工维护列交由 `Lookup` / `Keyed GroupBy` / `RecordStateMachine` 接管的安全通道，同时 100% 兼容既有测试中 `"discard-and-rebuild"` 审批字面量。
  - **证据位置**：`src/migration/diff_validation.mbt:726-840`、`src/migration/recompute_executor.mbt:852-960`。
  - **被否替代方案**：替换掉 `old_data_strategy : String` 字段类型（会破坏既有 6 个测试文件的构造字面量）。
  - **错误返工后果**：破坏既有单测或在保留模式下放行非法状态/破坏 Check 不变量。

- **D-06（集合级参数化 SQL 回填 + Keyset 游标分批短事务 + 单表 `_MigrationRunState_` 断点）**
  - **结论**：废除巨型单事务 `SERIALIZABLE` 全表拉堆回填，改为两层执行策略（由 `MigrationOptions.batch_size : Int32 = 256` 与 `prefer_set_based_sql : Bool = true` 控制）：
    1. **集合 SQL 快速路径**：新增 fact 列 `Literal`/`NowMs` 默认值（单条 `UPDATE ... SET col = $val WHERE col IS NULL`）与无自定义回调的白盒 AST 算子（`Lookup`、`Keyed GroupBy` `Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any`、`Min`/`Max`/`LatestBy`）直接编译参数化集合 SQL 在数据库引擎内回填（同步清理 `__axiom_ext__:` / `__axiom_sum__:` / `__axiom_avg__:` / `__axiom_agg_item__:` 缓存并准确处理 `Decimal` 方言编码与 `FilteredEntity` 源谓词）；
    2. **Keyset 游标分批短事务路径**：对含宿主回调的计算（`NamedGenerator` / `Custom` / 带回调聚合 / `Transform` / `KeyedProjection` / `EventRebuildHandler` / `AsyncCompletionHandler`）或强制分批模式，采用 `WHERE "id" > $last_cursor ORDER BY "id" ASC LIMIT $batch_size` 分批短事务（`ReadCommitted`）执行；每批提交时在同一批事务内将 `MigrationBatchCheckpoint` JSON 原子写入 **`_MigrationRunState_.checkpoint_json`**（单一权威控制表列，兼容旧表自动 `ALTER TABLE _MigrationRunState_ ADD COLUMN checkpoint_json TEXT`），配合新故障点 `MigrationFaultPoint::DuringRecomputeBatch` 实现任意批次间崩溃精确续跑；
    3. **白盒可观测统计**：在 `MigrationPlan` 中暴露 `execution_stats : MigrationExecutionStats`（`set_based_sql_backfills`、`keyset_batches_executed`、`max_batch_rows_read`），让验收测试直接白盒断言 SQL 下推与定常内存上限。
  - **理由**：满足生产百万行大表定常内存 $O(\text{batch\_size})$ 与可断点续跑要求；吸取 `Q-04` 教训将批游标作为 `_MigrationRunState_` 同表单一权威列，根绝跨表状态漂移。
  - **证据位置**：`src/migration/migrate.mbt:626-755`、`src/migration/run_state.mbt:107-151`、`docs/axiom-v2-outbox-timers-and-external-process/retro.md`。
  - **被否替代方案**：继续用 `OFFSET/LIMIT` 分页（$O(N^2)$ 扫描且中途插入漂移）；把批游标外置到 `_RealDictionary_`（制造双表撕裂风险）。
  - **错误返工后果**：大表 OOM、批次续跑重复或漏行、或集合下推退化为假下推。

- **D-07（N-1 滚动升级兼容分类与目录超集校验精确化）**
  - **结论**：更新 `classify_migration_compatibility` 与 `find_catalog_superset_violations`：在已有表上新增可空列（无强制应用默认写依赖）、新增非唯一显式/Pass 5 推导二级索引（`ManagedIndexSpec(unique=false)`）、新增外部 `OutboxSpec`/`ScheduledTriggerSpec`/`ExternalProcessSpec`、新增全新表，均判定为 N-1 滚动兼容（`compatible = true`）且允许老副本 `DeclaredCompatible` 附着；而删除表/列、物理路径搬迁、列类型缩窄、在旧表新增 `Unique`/`PartialUnique`/`NonNull`/`Check` 约束或修改/接管老副本依赖的计算均精确判 `compatible = false` 并拦截。
  - **理由**：旧版 `classify_migration_compatibility` 与目录超集校验尚未区分非唯一二级索引与新系统表（`_Outbox_`/`_ScheduledTrigger_`），会导致无害的索引或 Outbox 演进误报 N-1 不兼容。
  - **证据位置**：`src/migration/diff.mbt:1964-2132`、`src/migration/setup_acceptance.mbt:529-611`。
  - **被否替代方案**：放宽目录超集校验忽略全部额外约束（会导致老副本写入触发新 `Check`/`Unique` 约束线上报错）。
  - **错误返工后果**：滚动发版窗口误拒健康老副本或放行不兼容破坏变更。

- **D-08（`MigrationDependencyGraph` 与 v2 算子内部缓存清理完备化）**
  - **结论**：扩展 `dependency_graph.mbt` 支持 `KeyEquiJoin`、`Lookup`、`KeyedProjection`（多源 `sources` + `data_deps`）、`Min`/`Max`/`LatestBy`、`RecordStateMachine` 与 `Properties` 多列目标（精确到具体 `prop:<Record>.<Prop>` 通道，避免同表假环）；扩展 `clear_computation_internal_cache_in_tx` 清理 `__axiom_ext__:<handle_id>:`、`__axiom_kp_key__:<handle_id>:` 与 `__axiom_kp_src__:<handle_id>:`。
  - **理由**：缺少新算子通道解析会导致级联派生漏重算；漏清 `__axiom_ext__:` / `__axiom_kp_*:` 会导致迁移后首次增量写入读到旧缓存错算。
  - **证据位置**：`src/migration/dependency_graph.mbt`、`src/migration/recompute_executor.mbt:1205-1235`、`src/computations/extremum.mbt:472`、`src/computations/keyed_projection.mbt:117-122`。
  - **被否替代方案**：仅按整表粗粒度全算（引入假环与过度重算）。
  - **错误返工后果**：多级派生迁移后与全新库对账不一致。

## 4. 风险清单

| 编号 | 状态 | 不确定的量 | 依赖它的决定 | 消除方式与分支 |
|---|---|---|---|---|
| R-01 | 已退休 | 上游只读包（`core`/`driver`/`storage`/`async_computations`/`computations`）所需接口是否均已公开导出，以及根包 `src/pkg.generated.mbti` 兼容性 | D-01, D-02, D-03 | 立项期源码与 `.mbti` 核验已全部确认（`evidence/d0/d0_contract_slice_audit.txt` 及 `.mbti` 审计）；12 个根包重导出函数签名保持不变。 |
| R-02 | 开放（M-01 退休） | PostgreSQL 18.4 `pg_get_indexdef` 对 `GIN` / `HNSW` / Partial `WHERE` 与 `information_schema.columns` 对 `NUMERIC(p,s)` 的规范化输出差异（及容器是否预装 `pgvector` 扩展） | D-02 | M-01 在真实 PG 18.4（`127.0.0.1:55439`）实测 `NUMERIC(10,2)` vs `NUMERIC(18,6)` 与 `BTree`/`Partial`/`GIN` 真实建出+自省零漂移；对 `HNSW` 若容器无 `pgvector` 扩展，则验证 DDL 编译字符串精确匹配 + PG 缺失扩展/SQLite `DialectCapability` 路径。 |
| R-03 | 开放（M-01 退休） | SQLite `_MigrationLock_` 租约表与 `full_stack_parity_e2e_test.mbt` 中 `run.updated_at` / catalog 快照字节等价的交互 | D-03 | M-01 实测 PG 双连接并发锁互斥+断连释放、SQLite 租约超时接管，并确保 `_MigrationLock_` 在 `has_existing_database_state` 排除列表内且不消耗 `next_ts()`，跑通 `src/full_stack_parity_e2e_test.mbt` 零退化。 |
| R-04 | 开放（M-02 退休） | SQLite 事务内影子表重建在自引用/跨表外键、`CHECK` 约束、二级索引重挂与缩放 `INTEGER`（含负数、`NULL`、`p = 18`）下的原子性与零漂移 | D-04 | M-02 在 SQLite 内存与文件 DB 上实测含外键+索引+Check+负数十进制的影子表升格，`PRAGMA foreign_key_check` 返回空集且 `introspect_database_catalog` 零违例；若出现大 `p` 乘法溢出则精准拦截并报错回滚。 |
| R-05 | 开放（M-03 退休） | 集合 SQL 回填在三值 `NULL`、`Decimal` 缩放编码、空分组零值/默认值、`FilteredEntity` 源谓词及 Keyset 字符串 `id` 字典序分页下的 SQLite/PG 一致性 | D-06, D-08 | M-03 对每类白盒算子集合 SQL 与 `batch_size = 17` Keyset 游标分批在 SQLite + PG 上双跑，并与「全新库从零全量构建」逐表逐列对账；凡无法保证 100% 语义等价的复杂谓词/回调算子显式回退至 Keyset 分批游标路径（零静默错误）。 |
| R-06 | 开放（M-04 退休） | 升级后 `AXIOM_MIGRATION_FUZZ_SEEDS=120` 在 `native`/`js` × SQLite/PG 上的运行耗时与合入最新 `origin/main` 零冲突 | D-09 | M-04 实测 120 种子双后端耗时并确保每种子步数紧凑可复现（单端 `< 5 min`），合并最新 `origin/main` 通过全仓 `bash scripts/ci.sh` 后经 PR 合入并在 `origin/main` 干净克隆复验。 |

## 5. 验收契约

### 契约 C-01（对应核心目标 1：v2 模块化清单、AST/版本签名、目录对账、Advisory Lock 与 N-1 兼容）
- **人口权威来源**：`src/core/pkg.generated.mbti` 全部 18 种 `ComputationSpec` 变体、5 种 `BindingTarget` 变体、`PolicyBinding`、`CheckConstraint`、`IndexSpec`/`IndexMethod`、`Decimal(p,s)`、`OutboxSpec`、`ScheduledTriggerSpec`、`ExternalProcessSpec`；`src/storage` `ManagedIndexSpec`/`ManagedConstraintSpec`；`src/async_computations` 系统表 DDL 导出函数；共 9 项原子契约 `C01-01..C01-09`。
- **信任基**：MoonBit 1.0 编译器、`src/core` / `src/driver` / `src/storage` / `src/async_computations` 已合入 `main` 的冻结契约、SQLite 3 与 PostgreSQL 18.4（`127.0.0.1:55439`）官方语义、`bash scripts/ci.sh`。
- **未知即失败**：任何未覆盖的 `ComputationSpec`/`BindingTarget` 变体、未识别的索引/约束前缀或清单序列化缺失字段均直接判失败，禁止静默跳过。
- **残余容忍**：`0`（抄录自 Task「价值判断」）。
- **资格化方式**：对模块搬迁哈希稳定、PG `NUMERIC(p,s)` 精度差异检测、`MigrationLockBusy` 互斥与 N-1 非兼容拦截各执行至少 1 组正向与 1 组负向对照断言。
- **立项切片实测**（`evidence/d0/d0_contract_slice_audit.txt` + `evidence/d0/baseline_migration_tests.txt`）：`C01-01..C01-09` 当前通过 `0/9`、失败/缺失 `9/9`、未知 `0/9`；既有 `src/migration` 测试 `native 15/15`（`25.36s`，均值 `1.69s/套件`）、`js 15/15`（`14.43s`，均值 `0.96s/套件`）。

### 契约 C-02（对应核心目标 2：安全 `ALTER COLUMN` 升格、双策略 `Computation Takeover`、集合 SQL 回填与 Keyset 游标断点续跑）
- **人口权威来源**：数值无损升格格（`Int -> Float`、`Int -> Decimal(p,s)`、`Decimal(p1,s1) -> Decimal(p2,s2)` + 可空性/`CheckConstraint`）与有损缩窄反例集合；`TakeoverStrategy` 双策略 × 单列/`Properties` 目标（`Lookup`/`Keyed GroupBy`/`RecordStateMachine`）；集合 SQL 白盒算子集（默认值 + `Lookup` + `Keyed GroupBy` + `Min`/`Max`/`LatestBy`）与 Keyset 分批游标（`batch_size = 17`，百行级）+ `DuringRecomputeBatch` kill-resume；共 10 项原子契约 `C02-01..C02-10`。
- **信任基**：同 C-01；全新库从零构建结果作为独立逐字节真值预言机。
- **未知即失败**：任何非无损升格组合默认 fail-closed 拦截；白盒 SQL 统计中若集合 SQL 计数为 0 或 Keyset 单批读行超过 `batch_size` 直接失败。
- **残余容忍**：`0`（抄录自 Task「价值判断」）。
- **资格化方式**：每个子能力配正向收敛与负向拦截对照（有损缩窄报错回滚、`TakeoverPreserveExisting` 含非法状态/违背 Check 报错回滚、白盒追踪验证真实 SQL 下推与分批上限）。
- **立项切片实测**（`evidence/d0/d0_contract_slice_audit.txt`）：`C02-01..C02-10` 当前通过 `0/10`、失败/缺失 `10/10`、未知 `0/10`；单位成本参照基线 `src/migration` 双后端单轮运行 `~40s`。

### 契约 C-03（对应核心目标 3：双模糊预言机升级、坏真值资格化与 `origin/main` 合入）
- **人口权威来源**：确定性 `mulberry32` 种子空间（常驻 CI `seeds = 1..40`；扩展验收 `AXIOM_MIGRATION_FUZZ_SEEDS=120`）覆盖的 `migration_generative_fuzz` + `migration_destructive_fuzz` 全部 v1+v2 变体与 12 类坏真值故障集；全仓 `git diff` 改动路径全集（结构性权威来源，要求 `100%` 落于 `src/migration/**`）；共 5 项原子契约 `C03-01..C03-05`。
- **信任基**：同 C-01，及 `origin/main` 干净 detached worktree 上的 `bash scripts/ci.sh` 全仓门禁。
- **未知即失败**：任何坏真值未被捕获或未打印 `seed=`/`step=` 直接失败；任何 `src/migration/**` 之外的代码改动直接失败。
- **残余容忍**：`0`（抄录自 Task「价值判断」）。
- **资格化方式**：12 类坏真值（8 旧 + 4 新 v2）在 SQLite 与真实 PG 上全量资格化，每类必立即变红并输出 `seed=`/`step=`；终态验收额外执行独立真实源码变异探针抽查。
- **立项切片实测**（`evidence/d0/d0_contract_slice_audit.txt`）：`C03-01..C03-05` 当前通过 `0/5`、失败/缺失 `5/5`、未知 `0/5`；基线全仓 `bash scripts/ci.sh` 实测 `165s`（`2m45s`）。

## 6. 圈计划

统一进度量：`v2_migration_contracts_missing(down)`（初值 `24`，目标 `0`，与 `C-01: 9` + `C-02: 10` + `C-03: 5` 严格一一对应，每圈由验收者独立复跑核对实测未通过数）。

### M-01（状态：`开放`）— 竖切主干：v2 全要素模块化清单、目录自省与系统表/索引对账、会话级 Advisory Lock 与 N-1 兼容门禁
- **可观察结果**：`src/migration/` 完整纳管 Axiom v2 全部开放绑定/策略/索引/约束/`Decimal`/系统表，跨模块搬迁 AST 签名零漂移；PG 双连接并发迁移通过 `pg_try_advisory_lock` 精确互斥且断连自动释放、SQLite TTL 租约互斥可超时接管；N-1 滚动升级兼容门禁精准放行安全演进并拦截破坏性变更。
- **覆盖要求**：`REQ-01`, `REQ-02`, `REQ-03`, `REQ-07`（契约 `C01-01..C01-09`，进度量 `24 -> 15`）。
- **前置里程碑**：无。
- **退休风险**：`R-02`, `R-03`。
- **验收命令**：
  - `moon check --deny-warn --target native && moon check --deny-warn --target js`
  - `moon test -p fluxionlab/axiom/migration --target native`
  - `NODE_PATH="$PWD/node_modules" moon test -p fluxionlab/axiom/migration --target js`
  - `moon test -p fluxionlab/axiom --target native -f full_stack_parity_e2e_test.mbt`（验证 `R-03` 零退化）
- **预计圈数与依据**：`2` 圈（2 步，参照 Q-03/Q-04 实测单位成本 `15–22 min/步`、`6 min/圈`）。
- **量反映不了的完成条件**：`src/pkg.generated.mbti` 零变更；独占写边界 `0` 越界；`moon fmt --check` 与 `moon info` `.mbti` 零漂移。
- **初始步划分**：
  - **`M-01.1`**：升级 `manifest.mbt`（`resolved_bindings()` 全集、`Properties` 多列目标、AST+显式 `version` 无模块名签名、v2 `PolicyBinding`/`ManagedIndex`/`CheckConstraint`/`Outbox`/`ScheduledTrigger`/`ExternalProcess`）、`catalog.mbt`（PG `NUMERIC(p,s)` 精确自省、二级索引规范比对）、`ddl_executor.mbt`（复用 `@storage.compile_managed_index_ddl` 与 `@async_computations.compile_outbox_ddl`/`compile_scheduled_trigger_ddl`）、`dependency_graph.mbt` + `recompute_executor.mbt`（v2 通道与 `__axiom_ext__:`/`__axiom_kp_*:` 清理）及 `diff.mbt`/`setup_acceptance.mbt` N-1 兼容精确化；建立 `v2_modular_migration_contract_wbtest.mbt` 覆盖 `C01-01..04, C01-07..09`。
  - **`M-01.2`**：落地 `MigrationError::MigrationLockBusy` 与双数据库会话级并发互斥锁（PG `try_acquire_advisory_lock` + SQLite `_MigrationLock_` TTL 心跳租约），补齐 `C01-05, C01-06` 双连接并发/断连释放/租约接管测试，验证 `full_stack_parity_e2e_test.mbt` 与 `src/migration` 全绿并标 `M-01` `待审`。

### M-02（状态：`开放`）— 安全 `ALTER COLUMN` 列类型升格与受审计 `Computation Takeover` 双策略
- **可观察结果**：无损列类型扩宽升格（`Int -> Float`、`Int -> Decimal(p,s)`、`Decimal(p1,s1) -> Decimal(p2,s2)` 及可空性/`CheckConstraint` 演进）在 PG 原生 `ALTER COLUMN` 与 SQLite 精确缩放影子表重建上端到端通过，有损缩窄 fail-closed 拦截；`ComputationTakeover` 支持 `TakeoverWithBackfill` 与 `TakeoverPreserveExisting` 双策略覆盖单列与 `Properties` 多列（`Lookup` / `Keyed GroupBy` / `RecordStateMachine`）。
- **覆盖要求**：`REQ-04`, `REQ-05`（契约 `C02-01..C02-06`，进度量 `15 -> 9`）。
- **前置里程碑**：`M-01`。
- **退休风险**：`R-04`。
- **验收命令**：同 `M-01` 的 `moon check` 与 `src/migration` 双后端测试套件（含新增 `v2_column_promotion_and_takeover_wbtest.mbt`）。
- **预计圈数与依据**：`2` 圈（2 步）。
- **量反映不了的完成条件**：SQLite 影子表重建后 `PRAGMA foreign_key_check` 零违例且目录自省零漂移；既有 15 套迁移测试（含 `BlockedTypeChange` 与 `"discard-and-rebuild"`）零退化。
- **初始步划分**：
  - **`M-02.1`**：实现 `ColumnEvolutionKind` 无损升格判定与有损拦截、`diff.mbt` / `diff_validation.mbt` 升格计划与变更表示、`ddl_executor.mbt` PG 原生 `ALTER COLUMN TYPE` 与 SQLite 缩放 `INTEGER` 原子影子表重建（含外键/索引/Check 重挂），落地 `C02-01..C02-03` SQLite+PG 双向测试。
  - **`M-02.2`**：实现 `TakeoverStrategy`（`TakeoverWithBackfill` / `TakeoverPreserveExisting`）与 `TakeoverTargetType::Properties` 多列目标审批、验证与执行（非空/合法状态节点/`CheckConstraint` 强校验），落地 `C02-04..C02-06`（覆盖 `Lookup`/`Keyed GroupBy`/`RecordStateMachine`），全绿后标 `M-02` `待审`。

### M-03（状态：`开放`）— 集合级参数化 SQL 回填、Keyset 游标分批短事务与断点续跑
- **可观察结果**：彻底废除巨型 `SERIALIZABLE` 全表拉堆回填；新增默认值列与白盒 AST 算子（`Lookup`、`Keyed GroupBy`、`Min`/`Max`/`LatestBy`）走数据库端集合级参数化 SQL 回填；回调计算与显式分批走 `WHERE id > $last_cursor ORDER BY id ASC LIMIT $batch_size` Keyset 游标短事务并将游标原子写入 `_MigrationRunState_.checkpoint_json`，强制 `batch_size = 17` 在数百行表上经批次中途故障注入（`DuringRecomputeBatch`）断点续跑后与全新库全量构建逐字节一致。
- **覆盖要求**：`REQ-06`（契约 `C02-07..C02-10`，进度量 `9 -> 5`）。
- **前置里程碑**：`M-02`。
- **退休风险**：`R-05`。
- **验收命令**：同 `M-01` 的 `moon check` 与 `src/migration` 双后端测试套件（含新增 `v2_set_backfill_and_keyset_resume_wbtest.mbt` 与 `kill_resume_contract_wbtest.mbt`）。
- **预计圈数与依据**：`2` 圈（2 步）。
- **量反映不了的完成条件**：白盒 SQL 统计显式证实集合 SQL 下推真实生效且 Keyset 单批读行严格 $\le \text{batch\_size}$；既有 11 故障点 kill-resume 零退化。
- **初始步划分**：
  - **`M-03.1`**：实现集合级参数化 SQL 回填编译器与执行器（`Literal`/`NowMs` 默认值、白盒 `Lookup`、`Keyed GroupBy` 阿贝尔聚合、`Min`/`Max`/`LatestBy` 极值）及 `MigrationExecutionStats` 白盒追踪，落地 `C02-07` SQLite+PG 双向与全新库逐字节对账测试。
  - **`M-03.2`**：扩展 `_MigrationRunState_.checkpoint_json` 单表持久化游标、`MigrationOptions.batch_size`、`MigrationFaultPoint::DuringRecomputeBatch`、Keyset 游标分批短事务重算引擎与 `RecordStateMachine`/`Properties` 分批兼容，落地 `C02-08..C02-10`（含 `batch_size = 17` 百行级多批次 kill-resume 双向逐字节对账），全绿后标 `M-03` `待审`。

### M-04（状态：`开放`）— 双模糊预言机升级、12 类坏真值资格化、120 种子扩展验收与合入 `main`
- **可观察结果**：`migration_generative_fuzz` 与 `migration_destructive_fuzz` 全面覆盖 v2 模块化迁移全矩阵，12 类坏真值资格化 100% 变红并输出 `seed=`/`step=`；`AXIOM_MIGRATION_FUZZ_SEEDS=120` 在 SQLite + PG × `native`/`js` 全零失败；合并最新 `origin/main`（非 rebase），`bash scripts/ci.sh` 全绿，PR 仅含纯净 `src/migration/**` 并合入 `main`，最终在 `origin/main` 干净克隆上复验全通过。
- **覆盖要求**：`REQ-08`, `REQ-09`（契约 `C03-01..C03-05`，进度量 `5 -> 0`）。
- **前置里程碑**：`M-03`。
- **退休风险**：`R-06`。
- **验收命令**：
  - `AXIOM_MIGRATION_FUZZ_SEEDS=120 moon test -p fluxionlab/axiom/migration --target native`
  - `AXIOM_MIGRATION_FUZZ_SEEDS=120 NODE_PATH="$PWD/node_modules" moon test -p fluxionlab/axiom/migration --target js`
  - `bash scripts/ci.sh`（于 `origin/main` 干净克隆执行全仓门禁）
  - 独占写边界检查：`git diff --name-only 7d8e2a8...origin/main` 除 `src/migration/**` 外越界数为 `0`
- **预计圈数与依据**：`2` 圈（2 步）。
- **量反映不了的完成条件**：PR 已 `MERGED` 至 `origin/main`；代码 PR 不夹带 `docs/axiom-v2-modular-migration-engine/` 流程文档（由主 agent 终态后另行合入 `main`）；验收者在 `origin/main` 干净克隆额外运行真实源码变异探针验证模糊预言机判别力。
- **初始步划分**：
  - **`M-04.1`**：升级 `migration_generative_fuzz_wbtest.mbt`、`migration_destructive_fuzz_wbtest.mbt`、`migration_qualification_wbtest.mbt`（12 类坏真值），在 `native` 与 `js` 双后端跑通 `AXIOM_MIGRATION_FUZZ_SEEDS=120` 与常驻 `40` 种子零失败（覆盖 `C03-01..C03-04`）。
  - **`M-04.2`**：执行 `git fetch origin && git merge origin/main`（不用 rebase），验证独占写边界 `0` 越界与 `bash scripts/ci.sh` 全绿，推送分支并执行 `gh pr create --fill` + `gh pr merge --merge` 合入 `main`，标 `M-04` `待审` 交验收者在 `origin/main` 干净克隆终态复验（覆盖 `C03-05`）。

## 7. 估算与硬预算

- **预计总圈数 `C = 8`**（`M-01: 2`、`M-02: 2`、`M-03: 2`、`M-04: 2`）。
- **估算假设与实测单位成本来源**：直接引用本仓库前序同规模隔离 worktree 任务 `Q-03`（`docs/axiom-v2-relational-ivm-and-reducers/retro.md`：8 圈收敛，工作者均值 `21.2 min/步`，验收者均值 `6.1 min/圈`，复评率 `0/8`）与 `Q-04`（`docs/axiom-v2-outbox-timers-and-external-process/retro.md`：8 圈收敛，工作者均值 `15.4 min/步`，验收者均值 `6.25 min/圈`，复评率 `0/8`）；本任务单包基线测试 `native 25.4s + js 14.4s`，预计单步工作者 `15–25 min`、单圈验收者 `5–10 min`（收口圈含 120 种子与全仓 `ci.sh` 预计 `12–16 min`）。下次核对点：`M-01` 完成后（第 2 圈结束时）。
- **硬预算（与估算分离，不可随估算上调）**：
  - **付费与外部资源调用上限**：**`0`**（来源：队列文档「各项共同约定」第 5 条与 Task「价值判断」；当前已用量：`0`）。
  - **圈数硬上限**：无（仅 `C = 8` 参照估算，到达不自动停止）。
  - **本地隔离 PostgreSQL 约束**：仅允许连接 `127.0.0.1:55439` `axiom-pg-test` 且严格使用 `@driver.with_isolated_pg_db`，禁止触碰 `127.0.0.1:5432` 或外部容器。
