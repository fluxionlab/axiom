```text
status: 已完成
design-round: 1/3
cycle: 15/16
current-milestone: M-03
milestones: 3/3
risks: 6/6
progress: m03-main-integration-gates-remaining(down): 0, 2, 2, 4, 4, 6, 6, 8, 8, 8, 8, 9, 12, 12 || 4, 0
reentries: 0
next-step: 无（任务已完成）
```

# 设计文档：axiom-schema-migration（在线 Schema 迁移、声明式兼容验收与回填重算引擎）

## 1. 背景与基线

- **任务基线**：
  - Git 分支：`axiom-schema-migration`（独立 worktree `/Users/camus/Work/fluxionlab/axiom-schema-migration`）
  - 基线提交：`78ffe42b1e7beeb16d3a26153004f1d3ba41bfe0`（`origin/main`，已合入 `Q-01..Q-06`）
  - 工作树状态：基线干净；`bash scripts/ci.sh` 退出码 `0`（`wasm-gc 10/10`、`native 238/238`、`js 238/238`，详见 `docs/axiom-schema-migration/evidence/d0/baseline_ci.log`）。
- **已验证的前置代码事实**：
  1. `src/core/` 全部概念声明（`Entity`、`Property` 含 `DefaultValueSpec` 与 `CustomPropertyTypeDesc`、`Relation`、`RealDictionary`、`UniqueConstraint`、`NonNullConstraint`、`EntityIdentity`、`EntityRetention`、`FilteredEntitySpec`/`FilteredRelationSpec`、`MergedEntitySpec`/`MergedRelationSpec`、全部 12 类 `ComputationSpec` 含 `StateMachineSpec` 与 `ScopedSequenceSpec`、`Schema`）均为 `pub(all)` 不可变值。
  2. `src/storage/` 已公开 `ERStorage`（含 `table_map : EntityToTableMap`、`dialect`、`schema_dialect`、`property_types`）、`compile_managed_constraint_ddl`、确定性约束命名函数（`uniq_*`、`axiom_ident_*`、`axiom_nn_*`）及事务内 CRUD/原子原语。
  3. `src/computations/` 与 `src/async_computations/` 已完备，所有持久化内部计算状态统一存放在 `_RealDictionary_` 的确定性命名空间下（源码实测确认）：
     - `StateMachine`：`__axiom_sm__:<handle_id>:<host_id|__global__>`
     - `Transform`：`__axiom_tf__:<handle_id>:<source_id>` 与 `__axiom_tf_idx__:<handle_id>`
     - `ScopedSequence`：`__axiom_seq__:<seq_name>:<canonical_scope_json>`
     - 聚合与时间：`__axiom_avg__:`、`__axiom_sum__:`、`__axiom_agg_item__:`、`__axiom_rt__:`
     - 异步计算：每计算独立任务表（`resolve_task_table_name`），`AsyncComputationEngine::invalidate_unapplied_tasks` 已公开。
  4. `src/driver/sqlite_stub.c:217` 与 `src/driver/sqlite_js.mbt:23` 均在打开连接时执行 `PRAGMA foreign_keys = ON;`；全仓扫描确认 `src/` 既有测试中对 `_MigrationManifest_` / `MigrationError` / `SchemaSupersetError` / `generate_migration` / `migrate` 零冲突引用（详见 `evidence/d0/r02_runtime_hook_and_pkg_dag_probe.log`）。
  5. `check_q07_gates.mjs` 基线运行通过（发现 `8` 个包，`11/11` 通过，`0` 失败，`0` 未知，`2` 条未触碰范围外 `src/activity` 容器递归树基线注记，PG `127.0.0.1:55439` 可达且 `0` 孤儿库；详见 `evidence/d0/check_q07_gates_controls.log`）。

## 2. 目标与完成定义

| 任务目标 / 要求 | 承重关系 | 确立方式（权威可执行判定器） |
|---|---|---|
| 核心目标 1（规范化清单、声明式兼容验收与两阶段审批规划） | 核心目标 1 | `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1`（`Q07-C1-M1`, `Q07-C1-A1`, `Q07-C1-D1`, `Q07-C1-D2` 双后端双库全过，`unknown=0`, `gatesExit=0`） |
| 核心目标 2（双方言在线迁移执行、约束对账、级联破坏性范围门禁与故障注入断点续跑） | 核心目标 2 | `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2`（`Q07-C2-E1`, `Q07-C2-E2`, `Q07-C2-E3`, `Q07-C2-E4`, `Q07-C2-K1` 双后端双库全过，`unknown=0`, `gatesExit=0`） |
| 核心目标 3（两大迁移生成式模糊防线、目录边界安全与合入 `main`） | 核心目标 3 | `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3`（含 `--fuzz-seeds 100`，`Q07-C3-F1`, `Q07-C3-F2`, `Q07-C3-Q1`）+ `check_q07_gates.mjs` + `origin/main` 干净克隆 `bash scripts/ci.sh` |
| `REQ-01`（`_MigrationManifest_` 规范化 JSON 与确定性 `modelHash`） | 承重：核心目标 1 | `Q07-C1-M1` |
| `REQ-02`（`setup` 兼容验收、声明式只读兼容与 `SchemaSupersetError`） | 承重：核心目标 1 | `Q07-C1-A1` |
| `REQ-03`（两阶段 `generate_migration_diff`、`validate_approved_diff` 与阻塞错误） | 承重：核心目标 1 | `Q07-C1-D1`, `Q07-C1-D2` |
| `REQ-04`（SQLite/PG 结构 DDL 与托管约束目录对账） | 承重：核心目标 2 | `Q07-C2-E1` |
| `REQ-05`（默认值回填、过滤视图差分、拓扑重算、接管、`StateMachine` 映射与 `ScopedSequence` 种子） | 承重：核心目标 2 | `Q07-C2-E2`, `Q07-C2-E3` |
| `REQ-06`（级联破坏性范围模拟/双向审计与任意阶段故障注入 kill-resume） | 承重：核心目标 2 | `Q07-C2-E4`, `Q07-C2-K1` |
| `REQ-07`（`migration_generative_fuzz`、`migration_destructive_fuzz` 与坏真值资格化） | 承重：核心目标 3 | `Q07-C3-F1`, `Q07-C3-F2`, `Q07-C3-Q1` |
| `REQ-08`（worktree 写目录边界、`src/runtime` 向后兼容、DAG 与 Perceus 无环） | 承重：核心目标 3 | `check_q07_gates.mjs` + `Q07-C3-Q1`（残余容忍 `0`） |
| `REQ-09`（`native`/`js` × SQLite/PG 等价、零警告、`.mbti` 零漂移、PG 隔离） | 承重：核心目标 1、2、3 | `check_q07_contracts.mjs` + `check_q07_gates.mjs` + `bash scripts/ci.sh`（残余容忍 `0`） |
| `REQ-10`（合并 `origin/main`、PR 合入 `main` 及 `origin/main` 干净克隆复验） | 承重：核心目标 3 | `M-03` 独立验收者在 `origin/main` 干净克隆执行全量契约、`--fuzz-seeds 100`、`check_q07_gates.mjs --skip-boundary` 与 `bash scripts/ci.sh` |

**完成定义**：全部 3 份核心目标契约（`12/12` 单元）通过且 `unknownCount = 0`、`failedCount = 0`，全部 6 项风险（`R-01..R-06`）`已退休`，全部 3 个里程碑（`M-01..M-03`）经独立验收者在干净克隆上核验为 `已完成`（含 `M-03` 在 `origin/main` 干净克隆全绿通过）。

## 3. 决定登记

- **D-01（`src/runtime/` 纯增量向后兼容衔接层与 `_isDeleted_` 硬删除运行时契约）**：
  - **结论**：在 `src/runtime/` 中仅做纯增量/纯内部向后兼容改动（`src/runtime/pkg.generated.mbti` 既有行零删除）：
    - (a) 新增 `pub(open) trait SetupAcceptanceHook`（含 `async fn before_setup(Self, @core.Schema, @storage.ERStorage, &@driver.DatabaseDriver, SetupMode) -> SetupAction raise RuntimeError` 与 `async fn after_setup(...)`）及 `Controller::register_setup_hook`；
    - (b) 新增 `pub(all) enum SetupMode { Default, Install, Attach }` 与 `Controller::setup_with_mode(Self, SetupMode)`（既有 `Controller::setup()` 保持 100% 原行为，当注册了 `SetupAcceptanceHook` 时透传协调，未注册时零行为变化）；
    - (c) 新增供 `src/migration/` 编排的窄访问器 `Controller::driver(Self)`、`Controller::resolved_handles(Self)`、`Controller::reset_scheduler(Self)` 与 `Controller::initialize_scheduler_only(Self)`（仅建立/刷新内存调度器而不破坏性重写存量计算）；
    - (d) 在 `src/runtime/scheduler.mbt`（`apply_computation_output`）内部补齐 `@core.hard_deletion_property_name`（`_isDeleted_`）的实体与关系宿主硬删除语义：当属性名为 `_isDeleted_` 且计算输出为真值（`SqlValue::Bool(true)` 或非零 `SqlValue::Int`）时，实体宿主调用 `ctx.storage.delete_in_tx`，关系宿主按 `(source_id, target_id)` 调用 `ctx.storage.delete_relation_in_tx`，把真实存储层产生的 `Delete`、从属级联及过滤视图退出事件写入 `emitted_out` 以驱动下游拓扑传播（零 `.mbti` 改动），保证全新建库 `Controller::setup`、迁移重算与迁移后 `create_fact`/`update_fact`/`dispatch` 行为 100% 等价。
  - **理由**：隔离并行/下游接口冲突风险，确保既有 `238/238` 测试零回归且 `src/runtime/pkg.generated.mbti` 既有行零删除；并在 `M-01` 一次性闭合 `src/runtime/` 全部交付物，避免在 `M-02`/`M-03` 因 `_isDeleted_` 缺失返工重开 `M-01`。
  - **证据**：`evidence/d0/r02_runtime_hook_and_pkg_dag_probe.log`（实测 `RUNTIME_MBTI_REMOVED=0`, `RUNTIME_MBTI_ADDED=5`, `moon check --deny-warn --target native/js` 与 `moon info --target js` 零警告零分歧）；`evidence/d1/b01_hard_deletion_runtime_probe.log`（实测 `src/runtime/scheduler.mbt` 内部补齐 `_isDeleted_` 硬删除后 `RUNTIME_MBTI_REMOVED=0, RUNTIME_MBTI_ADDED=0`，实体与关系宿主硬删除及下游 `Count` 收敛在 `native` 与 `js` 均 `1/1` 通过）。
  - **被否方案**：直接把完整迁移引擎写进 `src/runtime/`（违反 `docs/agent-project-profile.md` §4 包职责与依赖边界：`src/runtime/` 禁止依赖 `src/computations` 与 `src/async_computations`）；仅在 `src/migration/` 内部实现 `_isDeleted_` 而不补齐 `src/runtime/scheduler.mbt`（会导致全新建库与迁移后增量写入违背 `REQ-06`/`REQ-07`）。
  - **返工后果**：若 `src/runtime` 缺失 `Controller` 内部 `driver`/`handles`/`scheduler` 访问或 `_isDeleted_` 硬删除语义，将导致 `M-02`/`M-03` 无法编排真实计算重算或违背全新建库/增量冒烟等价。

- **D-02（规范化 `_MigrationManifest_` 持久化与纯 MoonBit SHA-256 确定性 `modelHash`）**：
  - **结论**：迁移清单持久化于独立系统表 `_MigrationManifest_`（列：`key TEXT PRIMARY KEY`, `model_hash TEXT NOT NULL`, `generator_version TEXT NOT NULL`, `manifest_json TEXT NOT NULL`, `updated_at BIGINT NOT NULL`，主记录 `key = "current"`），不占用用户 `_RealDictionary_` 命名空间。规范化序列化器对全部对象键按字典序排序、显式编码全部代数变体与类型标签，使用纯 MoonBit 实现的 SHA-256（UTF-8 字节输入，64 位小写十六进制输出，零 FFI）计算 `modelHash` 与 `diffHash`。清单完整覆盖 `Schema` 中的实体、属性（含 `nullable`/`collection`/`default_value`/自定义 `PropertyType` 方言类型与 `args`）、关系（含基数、`is_symmetric`、`is_target_reliance`、物理布局 `InlineForeignKey`/`JoinTable` 与附加属性）、`RealDictionary`、`Entity.identity`、`Entity.retention`、托管约束（`Unique`/`PartialUnique`/`NonNull`）、`Filtered*`/`Merged*` 视图、全部 12 类 `ComputationSpec`（含数据/事件依赖签名、参数结构签名、`StateMachine` 节点/初始态/转移图拓扑签名、回调名与自定义 `config`/版本标识）以及 `ScopedSequence`（作用域/初值/步长/`allow_manual_value`/`initialize_from`），并强制校验 `generator_version == "1"`。
  - **理由**：纯 MoonBit SHA-256 保证 `native` 与 `js` 产生逐比特一致的哈希且满足零 FFI 越界约束；独立表避免与 `_RealDictionary_` 业务键值或计算内部状态键混淆。
  - **证据**：`src/core/pkg.generated.mbti` 与 `src/storage/pkg.generated.mbti` 全部结构字段已核实为 `pub(all)`，可直接完整遍历序列化。
  - **被否方案**：依赖 JS `node:crypto` 或 C OpenSSL（违反 `src/driver` 外零 FFI 约束）；使用 64 位 FNV-1a 做长期存储模型指纹（碰撞空间不足且与 `interaqt` SHA-256 规范不一致）。
  - **返工后果**：若清单遗漏任何语义维度（如 `StateMachine` 转移、`Every.not_empty`、自定义 `PropertyType` 或 `default_value`），将导致 `diff` 漏检进而引发 `M-02`/`M-03` 静默失真。

- **D-03（`setup` 兼容验收与声明式只读兼容 `SetupAcceptance`）**：
  - **结论**：提供 `MigrationEngine::setup`（并可经 `SetupAcceptanceHook` 接入 `Controller::setup_with_mode`），完整对齐 `interaqt/src/runtime/setupAcceptance.ts`：
    - `Install`：建表、初始化计算后写入 `_MigrationManifest_`；若表已建而计算初始化中途失败，抛出 `MigrationError::InstallFailed` 明确指引修复后重跑 `Install`（禁止落入误导性 `MigrationBaselineError`）；
    - `Attach`：读取已存储清单；无清单且库中已有数据表/行时抛出 `MigrationBaselineError`；无清单且为空库时按新库建表并写基线（或经显式 `create_migration_baseline` 写入基线）；有清单时按 `resolve_manifest_mode` 依次判定 `Exact`（`stored.model_hash == declared.model_hash`）、`DeclaredCompatible`（`stored.compatible_from` 含 `declared.model_hash`）与 `Accepted`（显式 `accept_model_hashes` 含 `stored.model_hash`，硬上限 `2` 个非空不重复哈希，禁止与 `Install`/`Migrate` 组合）；
    - 凡非 `Exact` 放行且 `require_schema_superset == true`（默认），同时执行**逻辑模型超集检查**（复规划期阻塞规则 + 计算属性物理路径移动）与**实时数据库目录超集检查**（SQLite `sqlite_master` + `PRAGMA table_info`；PG `information_schema` + `pg_indexes` + `pg_constraint` + `to_regtype`），任何缺失表/列、不兼容列类型、路径迁移或缺失/多余/定义不同的托管约束均抛出携带结构化 `Array[SchemaSupersetViolation]` 的 `MigrationError::SchemaSuperset`；
    - 迁移写入清单时通过 `classify_migration_compatibility` 自动计算并记录单跳不传递的 `compatible_from`（模型不变的纯约束对账保留原兼容声明）。
  - **理由**：完整覆盖回滚/灰度期间旧版本只读安全挂载与防越权启动语义。
  - **证据**：`evidence/d0/r01_dual_dialect_ddl_catalog_probe.log` 已实测 SQLite 与 PG 目录列类型、索引与 CHECK 约束查询路径。
  - **被否方案**：仅比对 `modelHash` 而不查实时目录（无法捕获库外手工 DDL 破坏或多余约束拒写风险）。
  - **返工后果**：若 `classify_migration_compatibility` 与 `find_model_superset_violations` 口径分裂，将导致 `declared-compatible` 误放行或误拦截。

- **D-04（两阶段 `generate_migration_diff` 与 `validate_approved_diff` 审批协议）**：
  - **结论**：`generate_migration_diff` 始终产出不可变可序列化的 `MigrationDiff`（`from_model_hash`、`to_model_hash`、`diff_hash`、`changes`、`required_decisions`、`blocking_changes`、`compatibility`、`summary`），支持 `dry_run` 预演。`migrate` 强制先执行 `validate_approved_diff`：拒绝空审批、拒绝 `from_model_hash`/`to_model_hash` 过期漂移、拒绝缺失或多余/非法决策（包括 `ComputationDecision`、`ComputationTakeover` 存量计数校验、`EmptyFactRecordRemoval` 零行校验、`ScopedSequenceSeed`/`NoSeed`、`StateGraphMapping` 键集合恰好覆盖 `removed_state_names` 且值属于 `next_node_names` 或 `None`、`EventRebuildHandler`、`AsyncCompletionHandler`、`DestructiveScope`、`ConstraintRemoval` 实时目录物理定义指纹校验），并精确抛出具名类型化错误：`MigrationBaseline`、`PhysicalLayoutChange`、`UnrebuildableComputation`、`AsyncMigrationComputation`、`DestructiveComputedOutput`、`SchemaSuperset`、`DialectCapability`、`InvalidApprovedDiff`。
  - **理由**：杜绝无审阅盲迁、过期 diff 重放与半静默破坏性删除。
  - **证据**：对照 `/Users/camus/Work/interqat/interaqt/src/runtime/migration.ts` `buildMigrationDiff` 与 `validateApprovedDiff`。
  - **被否方案**：允许单步 `migrate(auto_approve=true)` 作为主入口（违反 Q-07 两阶段审批红线；测试中仅允许通过独立的审批辅助函数显式构造 `ApprovedDiff`）。
  - **返工后果**：若决策数据模型在 `M-01` 漏掉 `ConstraintRemoval` 指纹或 `StateGraphMapping` 键校验，将导致 `M-02` 重构审批类型。

- **D-05（SQLite & PostgreSQL 双方言结构 DDL 与托管约束目录对账）**：
  - **结论**：
    - 结构 DDL：支持新增物理实体表（外键拓扑序）、新增连接表、`ALTER TABLE ADD COLUMN`、以及审批通过的空独占事实表 `DROP TABLE`；拒绝列类型变更、内联外键/连接表物理布局变更与非空事实表删除（抛出 `PhysicalLayoutChange`）。
    - 托管约束目录对账（覆盖 `Unique`、`PartialUnique`、`EntityIdentity`、`NonNull`）：
      - **PostgreSQL**：基于 `pg_indexes`（按规范定义文本比对）与 `pg_constraint`（`contype='c'`）完整支持新增、移除与同物理名改定义重建（重算前 `DROP INDEX` / `ALTER TABLE DROP CONSTRAINT`，重算后 `CREATE UNIQUE INDEX` / `ALTER TABLE ADD CONSTRAINT`）；
      - **SQLite**：基于 `sqlite_master`（`type='index'` 与 `type='table'`）完整支持索引类约束（`Unique`、`PartialUnique`、`EntityIdentity`）的新增、移除与同物理名改定义重建；新建表直接内联 `NonNullConstraint` `CHECK` 子句，已有表上未变更的 `NonNullConstraint` 经目录识别幂等跳过；对已有 SQLite 表请求新增/移除/改定义 `NonNullConstraint` 时，因 SQLite 缺乏原地 `ALTER TABLE ADD/DROP CONSTRAINT` 且连接启用了 `PRAGMA foreign_keys = ON`（`R-02` 实测），显式抛出 `MigrationError::DialectCapability`（与 `interaqt` `SchemaDialect.ts:305` 对齐，绝不静默跳过或冒外键失效风险）。
  - **理由**：以实时目录而非“仅建不删”对账，根治旧约束残留、改定义被 `IF NOT EXISTS` 跳过及非幂等 `ADD CONSTRAINT` 故障；同时严格遵守 SQLite 方言边界。
  - **证据**：`evidence/d0/r01_dual_dialect_ddl_catalog_probe.log`、`evidence/d0/r02_runtime_hook_and_pkg_dag_probe.log`。
  - **被否方案**：在 SQLite `PRAGMA foreign_keys = ON` 下盲目 `DROP TABLE` 重建被引用的父表（会触发外键约束崩溃或静默丢失外键引用完整性）。
  - **返工后果**：若约束清理未在重算前执行，放宽约束与写入新派生行在同一迁移内会相互死锁失败。

- **D-06（在线回填、拓扑重算、`StateMachine` 状态图迁移与异步纪元作废）**：
  - **结论**：重算事务内严格按以下顺序执行：(1) `pre_recompute_constraint_cleanup`；(2) 新增事实属性默认值回填（`Literal`、`NowMs` 经 `Controller` 时钟、`Property::backfilled_by` 经注册回调）；(3) 计算新增/变更 `FilteredEntity` / `FilteredRelation` 的成员进入/退出事件；(4) 复核 `computation-takeover` 存量计数；(5) `MigrationScheduler` 按 `ComputationSourceMap` 拓扑序逐个处理受影响计算：
    - 对 `StateMachine`：若批准了 `state-graph-mapping`，先映射持久化 `__axiom_sm__:<handle_id>:<host>`（及无 `compute_value` 时的属性列，`None` 映射至新初始态）；随后对所有进入重算计划的 `StateMachine`（**含 `state-only`**，不得因 `!rebuild_output` 跳过）执行持久化状态名合法性扫描，拦截图外非法残留状态；
    - `rebuild_output == false`（如 `state-only`）绝不执行输出重算；
    - 若目标为异步计算且 `rebuild_output == true`，在应用 `AsyncCompletionHandler` 输出前先按数据上下文整表物理作废未投递（`pending`/`success`）异步任务行，防旧纪元任务晚到覆写迁移产出；
    - 输出落库（属性更新、与 `D-01` `src/runtime/scheduler.mbt` 同语义的 `_isDeleted_` 实体/关系宿主硬删除、`Transform` 实体/关系对齐与 stale 删除、事件重建处理器、接管丢弃重建）一律捕获 `ERStorage` 真实产出的 `RecordMutationEvent`（天然携带前态快照、从属级联删除与过滤视图进入/退出派生事件）馈送下游拓扑重算，严禁手工伪造裸事件导致过滤视图退出失明；
    - (6) `ScopedSequence` 种子初始化：按与 `src/computations/scoped_sequence.mbt` 完全一致的 `__axiom_seq__:<seq_name>:<canonical_scope_json>` 键格式写入 `max` 或 `replace` 种子值，并对 `no-seed` 决策断言宿主计数仍为 `0`。
  - **理由**：与 Axiom 现有 `ERStorage`、`src/computations` 与 `src/async_computations` 持久化契约无缝对齐。
  - **证据**：源码已实测确认全部 `__axiom_*` 状态键格式（第 1 节）。
  - **被否方案**：重算时手工构造简化 `RecordMutationEvent`（会丢失 `FilteredEntity` 退出派生事件，已在 `interaqt` 历史复盘中证实会导致聚合残留旧值）。
  - **返工后果**：若事件流与 `storage` 脱节，将导致 `M-03` `migration_destructive_fuzz` 的 `transformValueChange` 变体直接失败。

- **D-07（级联感知破坏性删除范围模拟与执行期双向审计）**：
  - **结论**：利用 `R-01` 实测确认的 SQLite + PostgreSQL 双向事务性 DDL 回滚能力，在 `generate_migration_diff` / `migrate` 入口通过 `simulate_cascade_deletion_scope`（在 `SERIALIZABLE` 事务内执行预重算 DDL + 过滤差分 + `MigrationScheduler(Simulate)` 后以哨兵错误强制 `ROLLBACK`，期间不派发外部副作用回调）收集精确的级联删除 ID 集合；审批必要性不变量：仅 `v1` 清单中已存在的记录类型允许产生 `destructive-scope` 要求/决策（同一迁移新建宿主上的 `_isDeleted_` 与 `state-only` 项零存量删除，严禁要求破坏性审批）。真实重算阶段 `MigrationScheduler(Enforce)` 收集全部实际执行的输出删除，提交前由 `assert_executed_deletions_approved` 与已批准范围做双向精确对账，任意未批准或偏差立即抛出 `DestructiveComputedOutputError` 并整笔事务回滚。
  - **理由**：一阶静态分析无法预知上游收缩引发的链式级联删除 ID，事务内模拟 + 执行期双向审计是唯一零误报零漏报的精确方案。
  - **证据**：`evidence/d0/r01_dual_dialect_ddl_catalog_probe.log`（SQLite 与 PG 实测 `CREATE TABLE`/`ALTER TABLE`/`DELETE` 在事务 `ROLLBACK` 后零残留）。
  - **被否方案**：仅在入口做静态一阶估算（会在链式 `Transform` / `_isDeleted_` 级联删除上失真并引发 kill-resume 死循环）。
  - **返工后果**：若模拟未隔离外部监听或未覆盖硬删除属性，将导致 `M-02`/`M-03` 破坏性门禁失效。

- **D-08（分阶段 `_MigrationRunState_` + `_MigrationOpLog_` 与故障注入断点续跑）**：
  - **结论**：持久化两张迁移控制表：`_MigrationRunState_`（`id`, `target_model_hash`, `approved_diff_hash`, `phase`, `status`, `error_message`, `updated_at`）与 `_MigrationOpLog_`（`migration_id`, `op_key`, `completed_at`）。阶段严格单调：`pending` → `schema-applied` → `computation-applied` → `constraints-applied` → `manifest-written` → `succeeded` / `failed`。
    - 预重算增量 DDL（新表/新列）结合 `_MigrationOpLog_` 与目录幂等检查在主重算事务前执行，且每次续跑均无条件初始化本进程存储映射与句柄，彻底避免跨进程续跑空指针死锁；
    - 约束清理、默认值回填、过滤视图差分、拓扑重算、`ScopedSequence` 种子、空表删除、后置约束重建校验与 `_MigrationManifest_` 切换全部置于同一可重试 `SERIALIZABLE` 事务内原子提交；事务内若在任意阶段注入故障，数据与后置 DDL 随事务完整回滚，重跑 `migrate`（含全新 `Controller` 实例）检测未完成 run 或幂等操作日志并安全收敛至 `succeeded`；
    - 提供纯接口级 `MigrationFaultInjector`（按阶段回调与包装 `&@driver.DatabaseDriver` 按第 N 次执行注错），在双后端零修改生产驱动的前提下覆盖全阶段与随机调用点故障注入。
  - **理由**：保证任意点崩溃后库状态要么完整提交要么可幂等重放至精确终态。
  - **证据**：`evidence/d0/r01_dual_dialect_ddl_catalog_probe.log`、`evidence/d0/r03_pg_migration_fuzz_benchmark.log`。
  - **被否方案**：把重算与清单写入拆成多个非原子独立提交（中途崩溃后重跑难以避免增量回放重复写入或半迁移态暴露给业务流量）。
  - **返工后果**：若续跑跳过进程侧初始化或重复执行非幂等 DDL，将导致 `Q07-C2-K1` 与双模糊测试偶数种子失败。

## 4. 风险清单

| 编号 | 状态 | 不确定的量 | 依赖它的决定 | 消除方式与预设分支 |
|---|---|---|---|---|
| `R-01` | **已退休**（`d0`） | SQLite 与真实 PG（`127.0.0.1:55439`）事务性 DDL 回滚与实时目录（列类型/索引/CHECK）内省能力 | `D-03`, `D-05`, `D-07` | 已于 `d0` 实测（`evidence/d0/r01_dual_dialect_ddl_catalog_probe.log`）：双方言均支持事务内 `CREATE TABLE`/`ALTER TABLE`/`DELETE` 完整 `ROLLBACK`；SQLite `sqlite_master`/`PRAGMA table_info` 与 PG `information_schema`/`pg_indexes`/`pg_constraint`/`to_regtype` 全通。 |
| `R-02` | **已退休**（`d0`） | `src/runtime/` 纯增量钩子零破坏 `.mbti` 兼容、`src/migration/` 导入全部 6 上游子包双后端零警告编译及全仓已有测试冲突扫描 | `D-01`, `D-02`, `REQ-08` | 已于 `d0` 在独立 `/tmp` 克隆实测（`evidence/d0/r02_runtime_hook_and_pkg_dag_probe.log`）：`RUNTIME_MBTI_REMOVED=0`, `RUNTIME_MBTI_ADDED=5`，`moon check --deny-warn --target native/js` 与 `moon info --target js` 零警告，全仓零冲突测试；同步发现 SQLite 驱动开启了 `PRAGMA foreign_keys = ON`，已固化进 `D-05`。 |
| `R-03` | **已退休**（`d0`） | 真实 PG 隔离库执行 `40` / `100` 种子 Schema 演进 + `DROP SCHEMA public CASCADE` 复位 + 事务回滚重放的吞吐与零孤儿库 | `D-08`, `REQ-07`, `REQ-09` | 已于 `d0` 实测（`evidence/d0/r03_pg_migration_fuzz_benchmark.log`）：`40` 种子 `84.63 ms`（`2.12 ms/种子`），`100` 种子 `171.40 ms`（`1.71 ms/种子`），`orphanDbs = []`，完全在预算内。 |
| `R-04` | **已退休**（`cycle 4`） | 全部 12 类 `ComputationSpec`（尤其 `StateMachine` 状态图、`ScopedSequence` 作用域、自定义 `PropertyType`）的规范清单签名完备性与双库 `setup` 超集校验等价性 | `D-02`, `D-03`, `D-04` | 已于 `M-01`（`cycle 4`）在提交 `16ebd2f` 干净克隆经 `Q07-C1-M1`/`A1`/`D1`/`D2` 双后端双库与全量 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native 244/244`、`js 244/244`）复验退休（`evidence/cycle-4/verifier_clean_clone.log`、`verifier_adversarial_probes.log`）。 |
| `R-05` | **已退休**（`cycle 12`） | `simulate_cascade_deletion_scope` 与真实重算在复杂链式视图/硬删除/接管/异步作废下的精确一致，以及跨全新 `Controller` 任意阶段故障注入 kill-resume 幂等收敛 | `D-05`, `D-06`, `D-07`, `D-08` | 已于 `M-02`（`cycle 12`）在提交 `666cefc5` 干净克隆经 `Q07-C2-E1..E4` + `Q07-C2-K1`（`Contract 2` `5/5`）、全量 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native 249/249`、`js 249/249`）及 4 组独立对抗未列名故障注入变体（SQLite + 真实 PG × `native`/`js` 全通）复验退休（`evidence/cycle-12/verifier_clean_clone.log`、`verifier_adversarial_probes.log`）。 |
| `R-06` | **已退休**（`cycle 15`） | 两大生成式模糊套件（`40` CI / `100` 扩展种子）双后端双库零失败与坏真值敏感性、以及 `git merge origin/main` + PR 合入 `main` 后 `origin/main` 干净克隆全绿 | `REQ-07`, `REQ-10` | 已于 `M-03`（`cycle 15`）在 PR #4（`mergeCommit 49a7b1cdb537ea71a924bf731c6f06921e157133`）合入 `origin/main` 后的独立干净克隆上经 `check_q07_gates.mjs`（`--skip-boundary` `10/10`、`--base-ref 78ffe42b` `12/12`、`0` 越界、`runtimeMbtiCompat.removedCount=0`）、`check_q07_contracts.mjs --contract all --skip-boundary`（`12/12`、`native 252/252`、`js 252/252`）、`--contract 3 --pkg src/migration --fuzz-seeds 100 --skip-boundary`（`3/3` / `12/12` 双后端双库零失败）与 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native 252/252`、`js 252/252`）全绿复验退休，清理后零残留目录与 PG 库（`evidence/cycle-15/verifier_origin_main_clean_clone.log`）。 |

## 5. 验收契约

所有契约共用信任基：MoonBit 1.0 工具链（`moon fmt` / `moon info` / `moon check --deny-warn` / `moon test`）、SQLite 与真实 PostgreSQL（`axiom-pg-test` `127.0.0.1:55439`）ACID/事务 DDL/目录语义、以及仓库既有门禁 `bash scripts/ci.sh`。未知即失败：任何未注册的 `[Q07-*]` 测试标签或未列入权威 9 包 DAG 的 `src/**/moon.pkg` 一律判 `UNKNOWN` 并返回非零退出码。

### 契约 1（核心目标 1：规范化清单、声明式兼容验收与两阶段审批规划）
- **人口权威来源**：`docs/axiom-schema-migration/reference/check_q07_contracts.mjs` 声明的 Contract 1 封闭单元集（`Q07-C1-M1`, `Q07-C1-A1`, `Q07-C1-D1`, `Q07-C1-D2`，共 `4` 单元）与 `moon test -v --target native/js` 全量测试输出，叠加 `check_q07_gates.mjs` 静态/边界/PG 隔离全集。
- **残余容忍**（抄自 Task 价值判断）：核心语义不变量、编译警告、`.mbti` 跨后端分歧与越界修改残余容忍为 **0**。
- **资格化方式**：已于 `d0` 完成正负对照资格化（`evidence/d0/check_q07_contracts_slice.log` 实测未知标签 `[Q07-C9-UNKNOWN]` 触发 `unknownCount=1, exit=1`，失败用例触发 `passedCount=0, exit=1`，通过用例触发 `passedCount=1, unknownCount=0`；`evidence/d0/check_q07_gates_controls.log` 实测 6 负向 + 1 正向对照 `7/7` 全命中）。
- **真实切片首次运行**：`node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract all --pkg src/core`（`evidence/d0/check_q07_contracts_slice.log`）→ Contract 1 通过 `0/4`、失败 `4`、未知 `0`、`gatesExit = 0`（`11/11` 门禁通过，`medianPkgMs = 8.18 ms`、`unitMsPerCell = 7.19 ms` on `src/core` 10 tests）。

### 契约 2（核心目标 2：双方言在线迁移执行、约束对账、级联破坏性范围门禁与故障注入断点续跑）
- **人口权威来源**：`check_q07_contracts.mjs` 声明的 Contract 2 封闭单元集（`Q07-C2-E1`, `Q07-C2-E2`, `Q07-C2-E3`, `Q07-C2-E4`, `Q07-C2-K1`，共 `5` 单元）与双后端 `moon test -v` 输出 + `check_q07_gates.mjs`。
- **残余容忍**（抄自 Task 价值判断）：迁移前后数据/计算/状态机合法性等价、未授权破坏性删除拦截、故障注入断点续跑幂等性与零警告残余容忍为 **0**。
- **资格化方式**：与契约 1 共享已资格化的 `check_q07_contracts.mjs` 与 `check_q07_gates.mjs`，并辅以 `M-02` 真实故障注入双库对账验证。
- **真实切片首次运行**：`evidence/d0/check_q07_contracts_slice.log` → Contract 2 通过 `0/5`、失败 `5`、未知 `0`、`gatesExit = 0`、`unitMsPerCell = 7.19 ms`。

### 契约 3（核心目标 3：两大迁移生成式模糊防线、目录边界安全与合入 `main`）
- **人口权威来源**：`check_q07_contracts.mjs` 声明的 Contract 3 封闭单元集（`Q07-C3-F1`, `Q07-C3-F2`, `Q07-C3-Q1`，共 `3` 单元，含 `--fuzz-seeds 100` 扩展种子压测）、`check_q07_gates.mjs` 递归扫描 `src/**/moon.pkg` + `git diff` 写边界 + `src/runtime/pkg.generated.mbti` 兼容性 + PG 隔离库全集，以及仓库既有全量门禁 `bash scripts/ci.sh`。
- **残余容忍**（抄自 Task 价值判断）：`40` 种子 CI 与 `>= 100` 种子扩展模糊对账残余失败容忍 **0**；`>= 6` 类坏真值注入漏检容忍 **0**；目录写边界、DAG、Perceus 无环、PG 孤儿库、警告与 `.mbti` 漂移容忍 **0**。
- **资格化方式**：`check_q07_gates.mjs` 已完成 6 负向 + 1 正向对照（`evidence/d0/check_q07_gates_controls.log`）；两大模糊预言机在 `M-03` 经 `Q07-C3-Q1` 完成 `>= 6` 类坏真值故障注入资格化（每个坏真值必须在 `native` 与 `js` 立即变红并打印 `seed` 与 `step`）。
- **真实切片首次运行**：`evidence/d0/check_q07_contracts_slice.log` → Contract 3 通过 `0/3`、失败 `3`、未知 `0`、`gatesExit = 0`；`evidence/d0/r03_pg_migration_fuzz_benchmark.log` 实测 PG `40` 种子 `84.63 ms`、`100` 种子 `171.40 ms`、`orphanDbs = []`。

## 6. 圈计划

### `M-01`（竖切片：最小 `src/runtime` 衔接 + 清单/哈希、`setup` 兼容验收与两阶段 Diff/审批）
- **状态**：`已完成`
- **前置里程碑**：无
- **覆盖要求**：`REQ-01`, `REQ-02`, `REQ-03`, `REQ-08`, `REQ-09`
- **退休风险**：`R-04`
- **可观察结果**：`src/runtime/` 完成纯增量向后兼容 `SetupAcceptanceHook`/`SetupMode`/访问器接入以及 `scheduler.mbt` 内部 `_isDeleted_` 实体/关系宿主硬删除语义（双后端验证通过）；`src/migration/` 跑通规范 `_MigrationManifest_` 与纯 MoonBit SHA-256 `modelHash`、`setup` `Install`/`Attach`/`DeclaredCompatible`/`Accepted` 与双库实时目录 `SchemaSupersetError`、以及两阶段 `generate_migration_diff` / `validate_approved_diff` 与全部阻塞错误及专项决策模型。
- **验收命令**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
  - `bash scripts/ci.sh`
- **进度量**：`q07-contract-cells-passing(up)`（目标：`0 -> 4`）
- **量反映不了的完成条件**：`src/runtime/pkg.generated.mbti` 相对基线零行删除；`src/runtime/` 新增 `_isDeleted_` 实体/关系硬删除与下游聚合传播测试在 `native` 与 `js` 双后端通过；坏真值自查（如篡改 `StateMachine` 转移或跳过超集列类型校验）在交付前双后端必红留证。
- **估算圈数**：`2` 圈（依据：`Q-06` `M-01` 5 单元耗 2 圈，本里程碑 4 单元分 2 步）。
- **初始步划分**：
  - `M-01 Step 1.1`：`src/runtime/` 纯增量向后兼容钩子与访问器 + `src/runtime/scheduler.mbt` `_isDeleted_` 实体/关系宿主硬删除与双后端单测 + `src/migration/` 包骨架 + 规范 `_MigrationManifest_` & 纯 MoonBit SHA-256 `modelHash` + `setup` 验收、声明式只读兼容与双库实时目录超集检查，达成 `Q07-C1-M1`、`Q07-C1-A1`（`progress: 0 -> 2`）。
  - `M-01 Step 1.2`：两阶段 `generate_migration_diff`、`validate_approved_diff`、兼容性分类、全部专项决策（`computation-takeover`、`empty-fact-record-removal`、`scoped-sequence-seed`/`no-seed`、`state-graph-mapping`、`constraint-removal`、自定义 `PropertyType`）与全部阻塞错误，达成 `Q07-C1-D1`、`Q07-C1-D2`（`progress: 2 -> 4`，标 `M-01` `待审`）。

### `M-02`（双方言在线迁移执行、约束对账、级联破坏性范围门禁与故障注入断点续跑）
- **状态**：`已完成`
- **前置里程碑**：`M-01`
- **覆盖要求**：`REQ-04`, `REQ-05`, `REQ-06`, `REQ-08`, `REQ-09`
- **退休风险**：`R-05`
- **可观察结果**：SQLite 与真实 PostgreSQL 双方言完整跑通结构 DDL 与托管约束目录对账、默认值回填、过滤视图差分与拓扑重算、计算接管、`ScopedSequence` 种子、异步旧纪元任务作废、`StateMachine` 状态图映射与持久化合法性守卫、级联破坏性删除范围模拟/执行期双向审计，以及任意阶段故障注入断点续跑（含跨全新 `Controller` 续跑）。
- **验收命令**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration`
  - `bash scripts/ci.sh`
- **进度量**：`q07-contract-cells-passing(up)`（目标：`4 -> 9`）
- **量反映不了的完成条件**：SQLite `NonNullConstraint` 已有表变更显式抛出 `DialectCapability` 而非静默跳过；模拟事务回滚零副作用泄露；跨全新 `Controller` 实例续跑通过真实 SQLite（文件/共享连接）与真实 PG 实测；**Cycle 8 复评新增结构性完成条件**（`N-04`）：(1) 全包计算输出写与硬删除收口至唯一受审计汇点（`item.rebuild_output == true` 时 `StateGraphMapping` 只迁持久化 `__axiom_sm__` 状态而不抢先写输出/硬删除，`collect_audited_deletions` 对作用于 `v1` 既有目标记录的 `Delete` 一律审计而不因 `!item.rebuild_output` 跳过，禁止 `StateOnly + StateGraphMapping` 无审批静默删行）；(2) `diff.mbt` 脏传播与 `recompute_executor.mbt` 拓扑排序共享 `src/migration/` 内唯一属性级权威依赖图（区分 `lifecycle`/`prop`/`dict` 三通道与结构归属边，移除粗粒度 `ComputationSourceMap` 硬边覆盖，严禁修改 `src/runtime/scheduler.mbt` 与 `src/computations/**`），并经独立未列名拓扑变体与坏真值注入核验成立。
- **估算圈数**：`8` 圈（旧值 `3` 圈；`c8` 复评按实测修正：`Step 2.1` 实测 2 圈 `c5–c6`，`Step 2.2` 实测 2 圈 `c7–c8` + 复评 1 圈 `c9` + 结构性闭合预计 1 圈 `c10`，`Step 2.3` 预计 2 圈 `c11–c12`）。
- **初始步划分**：
  - `M-02 Step 2.1`：双方言结构 DDL 与托管约束目录对账（`Q07-C2-E1`）+ 默认值回填、过滤视图差分、拓扑重算、计算接管、`ScopedSequence` 种子与异步作废（`Q07-C2-E2`），达成 `progress: 4 -> 6`。
  - `M-02 Step 2.2`：`StateMachine` 状态图迁移映射与持久化合法性守卫（`Q07-C2-E3`）+ 级联破坏性删除范围模拟与执行期双向审计（`Q07-C2-E4`），达成 `progress: 6 -> 8`（`c8` 复评补充：在 `src/migration/` 内完成上述两项结构性修改以闭合 `DEF-C8-01`、`DEF-C8-02` 后进入 `Step 2.3`）。
  - `M-02 Step 2.3`：分阶段 `_MigrationRunState_` / `_MigrationOpLog_` 与全阶段/随机调用点故障注入 kill-resume（含跨全新 `Controller` 续跑，SQLite & 真实 PG，按 `D-08` 与 `N-02` 完整落盘 `schema-applied` 及后续阶段并保证跨进程幂等续跑）（`Q07-C2-K1`），达成 `progress: 8 -> 9`，标 `M-02` `待审`。

### `M-03`（两大迁移生成式模糊防线、坏真值资格化与合入 `main`）
- **状态**：`已完成`
- **前置里程碑**：`M-02`
- **覆盖要求**：`REQ-07`, `REQ-08`, `REQ-09`, `REQ-10`
- **退休风险**：`R-06`
- **可观察结果**：`migration_generative_fuzz` 与 `migration_destructive_fuzz` 在 `native`/`js` 双后端及 SQLite + 真实 PG 上完成 `40` 种子常驻 CI、`>= 100` 种子扩展压测零失败与 `>= 6` 类坏真值敏感性资格化；合并最新 `origin/main`、通过全量 `bash scripts/ci.sh` 后经 PR 合入 `main`，并由独立验收者在 `origin/main` 干净克隆上复验全绿。
- **验收命令**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`（`origin/main` 干净克隆使用 `--skip-boundary`）
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract all`（`origin/main` 干净克隆使用 `--skip-boundary`）
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`origin/main` 干净克隆使用 `--skip-boundary`）
  - `bash scripts/ci.sh`
- **进度量**：进入 `M-03 Step 3.1` 沿用 `q07-contract-cells-passing(up)`（`9 -> 12`）；进入 `M-03 Step 3.2` 按「进度量」换量为 `m03-main-integration-gates-remaining(down)`（`4 -> 0`：合并 `origin/main`、全量 CI + 100 种子通过、PR 合入 `main`、`origin/main` 干净克隆复验）。
- **量反映不了的完成条件**：PR 使用 `gh pr merge --merge` 合入 `origin/main`（非 rebase 强推）；`origin/main` 干净克隆测试后无残留临时目录与 `axiom_test_*` PG 库。
- **估算圈数**：`4` 圈（旧值 `2` 圈；`c8` 复评按实测 2 圈/步修正：`Step 3.1` 预计 2 圈 `c13–c14`，`Step 3.2` 预计 2 圈 `c15–c16`）。
- **初始步划分**：
  - `M-03 Step 3.1`：实现 `migration_generative_fuzz`、`migration_destructive_fuzz` 与 `>= 6` 类坏真值敏感性资格化及 hygiene 验证，达成 `Q07-C3-F1`、`Q07-C3-F2`、`Q07-C3-Q1`（`progress: 9 -> 12`）。
  - `M-03 Step 3.2`：合并最新 `origin/main`（`git merge origin/main`）、跑通 `bash scripts/ci.sh` 与 `--fuzz-seeds 100`、`gh pr create --fill` + `gh pr merge --merge`，标 `M-03` `待审` 供独立验收者在 `origin/main` 干净克隆上核验。

## 7. 估算与硬预算

- **圈数与活动墙钟估算（当前修正 `C = 16`；保留初始估算旧值 `C = 7`）**：
  - **初始估算（立项 `d0`：`C = 7`）**：参照 `Q-06`（`7/7` 圈）与 `Q-04`（工作者 `24.9 min/步`、验收者 `14.8 min/圈`、独立评审 `7.4 min/轮`），初估 `C = 7`（`M-01`: 2、`M-02`: 3、`M-03`: 2，未计入每步对抗性缺陷修复圈与运行期复评）。
  - **运行期复评实测修正（`c8 → c9`：`C = 16`）**：
    - 实测（Cycles 1–8）：`M-01` 实耗 `4` 圈（2 步 × 2 圈/步）；`M-02 Step 2.1` 实耗 `2` 圈；`M-02 Step 2.2` 已耗 `2` 圈（因多副本漂移复现进入复评）。实测单位成本：功能步工作者中位 `23 min`（`19–28 min`）、修复步工作者中位 `10.5 min`（`6–13 min`）、独立验收者中位 `9 min`（`4–16 min`，含全量 CI 里程碑闭环约 `18 min`）、独立评审 `3–7 min/轮`；运行期复评与圈数之比 `1/9 ≈ 0.11`。
    - 修正后总圈数 `C = 16`：`M-01` 实测 `4` 圈（`c1–c4`，已完成）+ `M-02` 预计 `8` 圈（`c5–c8` 已耗 4 圈 + `c9` 复评 + `c10` `Step 2.2` 结构性闭合 + `c11–c12` `Step 2.3`）+ `M-03` 预计 `4` 圈（`c13–c14` `Step 3.1` + `c15–c16` `Step 3.2`）。
    - **下一次核对点**：`M-02` 完成后核对 `Step 2.2`（`c10`）与 `Step 2.3`（`c11–c12`）实际圈数与耗时。
- **硬预算（来自 Task 价值判断与项目规则，不可随估算上调）**：
  - 付费外部 API 调用上限：`0`（已用量：`0`）；
  - 宿主机 `127.0.0.1:5432` 或 `iris-wt-*` 容器触碰上限：`0`（已用量：`0`）；
  - 写目录边界外文件改动上限：`0`（已用量：`0`）。
