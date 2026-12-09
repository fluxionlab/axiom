```text
status: 已完成
design-round: 1/3
cycle: 9/10
current-milestone: M-04
milestones: 4/4
risks: 8/8
progress: fuzz_and_freeze_gates_missing(down): 26, 22, 16, 11, 10, 8, 6, 2, 0 || 4, 0
reentries: 0
next-step: 无（全部里程碑、契约、风险与终态门禁已通过）
```

# Axiom v2 物理层集合级 SQL 下推、定点数/约束/索引 DDL、层级闭包与合规执行器 — 设计文档

## 1. 背景与基线

- **仓库基线 Git revision**：`34d9019f1a04233341edd7bbb7f35e7ababc64da`（`34d9019 queue(axiom-v2-architecture): dispatch Q-02 axiom-v2-storage-sql-pushdown`），基于已完成并合入 `main` 的 `Q-01`（`axiom-v2-open-compiler-spine`）。
- **干净工作树与权威 CI 基线**（证据：`docs/axiom-v2-storage-sql-pushdown/evidence/d0/baseline_ci.txt`）：
  - `bash scripts/ci.sh` 全量通过，耗时 **`127s`**（`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 双目标 + `wasm-gc` 零警告、`wasm-gc` `34/34`、`native` `311/311`、`js` `311/311`，均包含本机隔离 PostgreSQL `127.0.0.1:55439` 测试）。
  - 单包增量原生测试基线：`src/core` `0.07s`、`src/driver` `0.28s`、`src/runtime` `0.63s`。
- **立项实测事实（证据：`evidence/d0/e02_dialect_probes.txt`、`evidence/d0/e03_contract_slices.txt`、`evidence/d0/e04_returning_and_subquery_cte.txt`）**：
  1. 隔离 PostgreSQL 实例为 **PostgreSQL 18.4**，内置访问方法 `["brin","btree","gin","gist","hash","heap","spgist"]`（`GIN` 索引在 `JSONB` 上原生可用并经实测通过），未安装第三方 `vector`（`pgvector` / `hnsw`）扩展。
  2. PostgreSQL `NUMERIC(18,6)` 列在 `SELECT` 中返回 OID `1700` 精确十进制文本，且在表限定 `ORDER BY "t0"."a"` 下按数值排序（`-12.500000 < 9.500000 < 10.000000`）；SQLite（系统 `3.54.0` 与 Node 26 `node:sqlite`）将 `1 <= p <= 18` 的 `Decimal` 映射为按 $10^s$ 缩放的 64 位定点 `INTEGER`，排序、`SUM/MIN/MAX`、`CHECK ("a" + "b" <= "c")` 与 PostgreSQL 逐位一致。
  3. 命名 `CONSTRAINT "axiom_chk_..." CHECK (...)` 违例在 PostgreSQL 返回 SQLSTATE `23514` + `constraint="axiom_chk_..."`，在 SQLite 返回扩展码 `275`（`SQLITE_CONSTRAINT_CHECK`）+ `message="CHECK constraint failed: axiom_chk_..."`，双库均可精确还原声明约束名。
  4. PostgreSQL `pg_try_advisory_lock(bigint)` 在连接 A 持有期间连接 B 返回 `false`，连接 A 物理断开（未显式 unlock）后连接 B 立即返回 `true`。
  5. 9,000 字节不可压缩随机键直接作为 PostgreSQL `PRIMARY KEY ("ns", "k")` 立即抛出 SQLSTATE `54000`（`index row requires 9016 bytes, maximum size is 8191`），验证了 `_DispatchIdempotency_` 定长 SHA-256 `key_hash` 索引升级的必要性。
  6. SQLite（`3.54.0` 与 Node 26 `node:sqlite`）与 PostgreSQL 18.4 均原生支持 `UPDATE ... SET ... WHERE ... RETURNING ...` 及 `WHERE "t0"."id" IN (WITH RECURSIVE ... SELECT "id" FROM ...)`（PostgreSQL 同步支持外层 `FOR UPDATE`）。
  7. 全仓源码静态普查（`e03_contract_slices.txt`）：`SqlValue::` `950` 处（跨 7 包）、`DriverError::` `191` 处（跨 5 包）、`ColumnLogicalKind::` `77` 处（跨 3 包）、`ManagedConstraintKind::` `36` 处（跨 2 包）；既有 `QueryExecutor` 已使用 `EXISTS (SELECT 1 FROM ...)` 且无 `limit > 500` 剥离路径（`C02-08` 现状通过，需以 >2,000 行大数据集分页测试固化），其余 `26/27` 项契约能力尚未落地。

## 2. 目标与完成定义

| Task 目标 / 编号要求 | 承重关系 | 确立方式与对应决策/里程碑 |
|---|---|---|
| **核心目标 1**（驱动精度、约束/索引 DDL 与可读物理层闭环） | 核心目标 | 契约 **C-01**（双库目录自省 + 千次 `Decimal(18,6)` 精度/排序/CHECK 差分 + `CheckViolation` + Advisory Lock + `.mbti` 冻结）；`D-01`、`D-02`、`M-01` |
| **核心目标 2**（集合级 SQL 下推、层级闭包与并发安全存储原语） | 核心目标 | 契约 **C-02**（SQL 拦截计数判定器 + >2,000 行分页/窗口 `Cap` 下推 + `WITH RECURSIVE` + 丰富查询 + `Q-03` 四原语 + 三大扩展存储模糊测试）；`D-03`、`D-04`、`D-05`、`D-10`、`M-02`、`M-04` |
| **核心目标 3**（读写副本/遥测分流、大载荷卸载与 `@secret`/`@pii` 合规执行） | 核心目标 | 契约 **C-03**（>8KB 幂等键 + 副本 SQL 拦截 + `TelemetrySink` + `ExternalBlobStore` + `@secret` 全通道零泄露 + `erase_subject` 联动级联擦除）；`D-06`、`D-07`、`D-08`、`D-09`、`M-03` |
| **REQ-01**（驱动 `Decimal`、`CheckViolation`、`DriverCapability`、Advisory Lock） | 承重：核心目标 1 | `D-01`；`M-01.1` 实现、`C-01` 验收 |
| **REQ-02**（可读命名、`CheckConstraint`、显式+Pass 5 二级索引、`Q-05` 导出） | 承重：核心目标 1 | `D-02`；`M-01.2` 实现、`C-01` 验收 |
| **REQ-03**（Pass 3 盲集合 `UPDATE`、单遍行内 `FilteredEntity`、批量水合、`Q-03` 四原语） | 承重：核心目标 2 | `D-03`、`D-04`；`M-02.1` 实现、`C-02` 验收 |
| **REQ-04**（`WITH RECURSIVE` + 子树锁、SQL `EXISTS` 分页、窗口 `Retention::Cap`、审计 `result_ids_json`/TTL） | 承重：核心目标 2 | `D-05`、`D-07`；`M-02.2` 实现、`C-02` 验收 |
| **REQ-05**（`count`、`aggregate`、`find_page`、`OrderByExpr::Distance`） | 承重：核心目标 2 | `D-05`；`M-02.2` 实现、`C-02` 验收 |
| **REQ-06**（副本路由、`TelemetrySink`、SHA-256 幂等、`ExternalBlobStore`、`@secret`、`erase_subject`） | 承重：核心目标 3 | `D-06`、`D-07`、`D-08`、`D-09`；`M-03.1`/`M-03.2` 实现、`C-03` 验收 |
| **REQ-07**（全仓跨包模式匹配同步、迁移过渡兼容、扩展三大模糊测试、`.mbti` 冻结） | 承重：核心目标 1、2、3 | `D-02`、`D-10`；`M-01`..`M-04` 同步维护、`M-04.1` 全量收敛 |

**完成定义**：全部 3 份验收契约（`C-01`、`C-02`、`C-03`）通过且残余为 0，全部风险 `R-01..R-08` 退休，全部 4 个里程碑 `M-01..M-04` 状态为 `已完成`，且干净克隆上 `bash scripts/ci.sh` 与扩展 150 种子模糊测试全绿、`src/core/` / `src/driver/` / `src/storage/` / `src/runtime/` 公共 `.mbti` 零漂移零分叉。

## 3. 决定登记

### D-01：驱动层高精度 `Decimal`、`CheckViolation`、`DriverCapability` 与无环会话级 Advisory Lock
- **结论**：
  1. `src/driver/moon.pkg` 引入纯无 FFI 的 `"fluxionlab/axiom/core"`；`SqlValue` 新增 `Decimal(@core.DecimalValue)` 与 `as_decimal(Self) -> @core.DecimalValue?`。PostgreSQL（`native` + `js`）绑定为精确十进制文本并解码 OID `1700`（`NUMERICOID`）直接还原 `SqlValue::Decimal`；SQLite 上 `ERStorage` 对 `1 <= precision <= 18` 统一通过单一权威编解码器按 $10^s$ 缩放为 64 位 `SqlValue::Int` 存入 `INTEGER` 列（严禁存为 `TEXT`），对 `precision > 18` 在 DDL/读写路径按 `DriverCapability::max_decimal_precision`（SQLite `Some(18)`、PostgreSQL `None`）立即返回类型化 `Unsupported` 错误。
  2. `DriverError` 新增 `CheckViolation(constraint~ : String?, message~ : String)`：PostgreSQL 精确分类 SQLSTATE `23514`（提取 `PG_DIAG_CONSTRAINT_NAME`），SQLite 精确分类扩展码 `275`（`SQLITE_CONSTRAINT_CHECK`）及 `"CHECK constraint failed: <name>"` 提取约束名。
  3. `DriverCapability` 新增 `supports_for_update_skip_locked`、`supports_for_share`、`supports_advisory_locks`、`max_decimal_precision : Int32?`（SQLite：`false, false, false, Some(18)`；PostgreSQL：`true, true, true, None`）。
  4. 新增 `pub(open) trait AdvisoryLockHandle`（`lock_key`、`is_held`、`async fn release`）与 `DatabaseDriver::try_acquire_advisory_lock(Self, Int64) -> (&AdvisoryLockHandle)? raise DriverError = _`（并在 `FaultInjectingDriver` 完整转发）。`PostgresDriver`（`native` + `js`）采用与 `active_txs` 相同的 Perceus 无环模式：获取独立物理连接执行 `SELECT pg_try_advisory_lock($1::bigint)`，失败立即归还连接返 `None`，成功以整型 `lock_id` 存入 `active_advisory_locks : Map[Int64, PgConnSlot]` 并返回持有 `(driver, lock_id, key, released)` 的 `PostgresAdvisoryLock`（单向引用，零循环引用）；`release()` 执行 `pg_advisory_unlock` 并归还连接，`driver.close()` 强制销毁全部活跃锁连接触发 PostgreSQL 自动解锁。`SqliteDriver` 提供等价的进程/实例锁表租约实现，使 `Q-05` 跨方言调用一致。
- **理由**：实测 `E-02` 证实 PG OID `1700`、`23514`、SQLite `275` 及 PG 独立连接断开自动解锁；句柄仅存 `lock_id` 避免 Perceus 引用环。
- **证据位置**：`evidence/d0/e02_dialect_probes.txt`、`src/driver/pg_native.mbt`、`src/driver/pg_js.mbt`。
- **被否替代方案**：SQLite 存 `TEXT` 字符串（破坏 `< / > / ORDER BY / SUM / CHECK` 数值语义，Task 明确禁止）；把 `AdvisoryLockHandle` 反向存入 `PostgresDriver`（造成 Perceus 引用环泄漏）。
- **错了的返工后果**：影响 `src/driver` 及下游 `Q-03`/`Q-05` 公开 `.mbti` 契约，导致跨包返工。

### D-02：可读物理命名、`CheckConstraint`（`axiom_chk_*`）、显式与 Pass 5 二级索引（`idx_*`）及 `src/migration/` 过渡兼容
- **结论**：
  1. `SchemaDialect` 提供 `readable_physical_identifier(prefix, semantic_body)`：UTF-8 长度 `<= 63` 字节时直接保留语义可读标识符；仅当超过 63 字节时截断至合法 UTF-8 前缀（`<= 50` 字节）+ `"_"` + 12 字符确定性 FNV-1a64/SHA-256 短哈希后缀（永不生成 `gen_gen_<hash>` 混淆名，也不因长名直接抛错阻塞建表）。既有 `uniq_<hash>` / `axiom_ident_<hash>` / `axiom_nn_<hash>` 保持不变以 100% 兼容既有迁移测试。
  2. `ColumnLogicalKind` 新增 `Decimal(precision~ : Int32, scale~ : Int32)`（替换旧临时 `Custom("decimal(p,s)")`）。
  3. `ManagedConstraintKind` 新增 `Check`，`ManagedConstraintSpec` 新增 `check_expr : @core.ScalarExpr?`，`StorageError` 新增 `CheckConstraintViolation(entity~, constraint~, violation_code~, message~)`。`CheckConstraint` 物理名由公开函数 `managed_check_constraint_name(record_name, constraint_name)` 生成 `axiom_chk_<readable_or_truncated>`，通过公开函数 `compile_check_constraint_ddl` 编译为 SQL `CONSTRAINT "..." CHECK (...)`（SQLite 下对 `Decimal` 列与字面量按公共最大 `scale` 统一缩放为 64 位定点整数表达式，PostgreSQL 下使用原生 `NUMERIC` 表达式），并在写入路径叠加 `@core.DecimalValue` BigInt 前置校验与 `classify_managed_write_error` 驱动异常映射。
  4. 新增 `pub(all) struct ManagedIndexSpec` 存于 `EntityMapping.indexes` / `RelationMapping.indexes`，经 `EntityToTableMap::managed_indexes()` 导出。合并三路来源：① 显式 `Entity/Relation.indexes`；② `schema.plan().inferred_indexes_for(name)`（Pass 5）；③ `KeyedProjectionSpec.key_properties` 自动注册物理唯一索引（`idx_kp_*`），按 `(columns, unique, where_clause, index_method)` 去重且不与既有唯一/外键索引重复。公开导出 `managed_index_name` 与 `compile_managed_index_ddl` 供 `Q-05` 复用：`BTree` 双库原生执行；`Gin` 在 PostgreSQL 18.4 上原生编译并实时建出（SQLite 返回 `StorageError::Unsupported`）；`Hnsw` 在 PostgreSQL 上编译精确 `USING hnsw (<col> <ops>) WITH (m = ..., ef_construction = ...)` DDL（SQLite 返回 `StorageError::Unsupported`，实时执行视 PG 是否安装 `vector` 扩展而定，见 `E-02`）。
  5. 同步更新 `src/migration/catalog.mbt`（`is_managed_check_name` 纳管 `axiom_chk_`，`catalog_check_matches_spec` 支持 `ManagedConstraintKind::Check`）与 `setup_acceptance.mbt` / `diff.mbt`，保持全部既有迁移测试 100% 通过。
- **理由**：`idx_*` 与 `uniq_*`/`axiom_ident_*` 分离避免触发既有迁移测试对“额外 managed unique index”的误报；`axiom_chk_*` 精确接入 `catalog.mbt` 使现有安装校验支持 `CheckConstraint`。
- **证据位置**：`src/migration/catalog.mbt:779-800`、`src/migration/setup_acceptance.mbt:540-585`、`evidence/d0/e02_dialect_probes.txt`。
- **被否替代方案**：把 `IndexSpec` 塞进 `ManagedConstraintSpec`（会污染 `Q-05` 尚未升级的 `setup_acceptance` 唯一约束比对逻辑）；修改既有 `uniq_`/`axiom_nn_` 哈希前缀（破坏现有迁移契约测试）。
- **错了的返工后果**：导致 `Q-05` 无法直接复用 DDL 编译函数或破坏现有迁移验收套件。

### D-03：Pass 3 `live_old_columns` 盲集合 `UPDATE`（`UpdateOldRecordPolicy` 显式边界与动态 Hook 安全降级）、最小列投影、单遍行内 `FilteredEntity` 与批量水合
- **结论**：
  1. **显式 `UpdateOldRecordPolicy` 契约与动态 Hook 安全降级（关闭 `BL-01`）**：
     - 在 `src/storage/` 定义 `pub(all) enum UpdateOldRecordPolicy { FullSnapshot; PlanDriven }`，为 `ERStorage::update` 与 `ERStorage::update_in_tx` 增加可选参数 `old_record_policy~ : UpdateOldRecordPolicy = UpdateOldRecordPolicy::FullSnapshot`。默认 `FullSnapshot` 保持既有低层 `ERStorage::update` 调用 100% 向后兼容（继续返回完整 `old_record = Some(...)` 及逐列比对去重后的精确 `changed_keys`，零破坏 `storage_test.mbt`、`query_and_property_type_test.mbt`、`write_path_structural_fuzz_test.mbt`、`driver_differential_fuzz_test.mbt` 等既有测试）。
     - 在 `src/runtime/protocol.mbt` 为 `RuntimeHook` 新增带默认实现的只读查询方法 `fn requires_full_old_record(Self, _record_name : String) -> Bool = _`（默认返回 `true`，确保既有匿名/测试 `RuntimeHook` 如 `v2_properties_and_routing_test.mbt:700-747` 零改动继续拿到完整 `old_record`；`Q-04` `_Outbox_` 等静态已编译进 Pass 3 的框架 Hook 可覆写返回 `false` 免于拖慢无关实体）。
     - `Controller`（含 `Controller::update_fact`、`ActionWriteContext::update_fact`、`BusinessTransactionScope::update_fact` 与 `Scheduler` 更新路径）统一经 `effective_update_old_record_policy(entity_name)` 推导策略：当存在任一 `hook.requires_full_old_record(entity_name) == true`、存在动态注册（不在静态 `schema.side_effects` 中）且监听该实体 `Update/Any` 的 `RecordMutationSideEffect`、或存在动态通过 `register_computation` 注册且未编译进 `schema.plan()` 的 `ComputationHandle` 订阅该实体时，安全回落 `FullSnapshot`；否则一律传递 **`UpdateOldRecordPolicy::PlanDriven`**！
     - 在 `PlanDriven` 模式下，`ERStorage::update_in_tx_with_ledger` 读取 `self.schema.plan().find_record_plan(base_entity_name)`：
       - **盲集合 `UPDATE` 快路径（0 写前 `SELECT`）**：当非抽象 `MergedEntity`、待改列不含不可变 `identity` 列/内联 FK 列、无受影响 `FilteredEntity`/`FilteredRelation` 视图、`!requires_full_old_record_snapshot`、且待改列与 `live_old_columns` 无交集（Pass 3 已静态汇总所有编译期计算、`OutboxSpec` 与 `schema.side_effects` 的 `old_record` 需求）时，直接编译并执行单条 `UPDATE <table> AS "t0" SET ... WHERE <effective_match> RETURNING <unaliased_physical_cols>`（`RETURNING` 使用无表别名物理列名，经 `E-05` 在 SQLite 3.54 / Node 26 `node:sqlite` / PG 18.4 三端实测通过），产出更新后 `Record` 及 `RecordMutationEvent(old_record=None, changed_keys=patch_keys)`，**写前 `SELECT` 计数严格为 `0`**，物理 DB `CHECK`/`UNIQUE`/`NOT NULL` 约束由数据库原子强制并经 `classify_managed_write_error` 精确分类。
       - **最小活跃列投影路径**：当 `PlanDriven` 下需要旧值（如 `patch_keys ∩ live_old_columns != ∅` 或存在受影响本表视图）且 `!requires_full_old_record_snapshot` 时，仅向预读 `SELECT` 投影最小必需列集（`id` + `patch_keys` + `live_old_columns` + 受影响视图/FK 依赖列），避免 `SELECT *` 读取无关大字段；需要完整快照时才全列投影。
  2. **本表 `FilteredEntity` 单遍内存求值**：新增 `is_local_only_match_exp` 与三值逻辑精确求值器 `eval_local_match_exp`（复用与 SQL 一致的 `T/F/U` 真值表，含 `Decimal` 精确比较）。对于仅依赖本表列的 `FilteredEntity`，在 `create`/`update`/`delete` 写入路径直接对内存中的 `old_rec`/`new_rec` 求值判定 `enter`/`stay`/`leave`，省去写前写后双倍 SQL 往返；含跨表 `RelationMatch`/`HierarchyMatch`/`CustomOp` 的视图继续走 SQL 快照。
  3. **批量关联水合**：固化 `fetch_relation_batch` 的 `IN (...)` 参数化批量水合（对超 500 父 ID 自动分块 `IN` 防止 SQLite 999 变量上限），核验 `n:n` 与自对称关系水合 SQL 次数为 $O(\text{关系层数})$ 而非 $O(N)$。
- **理由**：`UpdateOldRecordPolicy` + `RuntimeHook::requires_full_old_record` 默认保守策略同时满足“全部既有 `storage`/`runtime` 低层单测与动态 Hook 零回归”和“编译期受控 `Controller` 与显式 `PlanDriven` 盲更新严格 0 写前 `SELECT`”；`E-05` 实证无别名 `RETURNING` 跨 SQLite/PG 100% 兼容。
- **证据位置**：`evidence/d0/e04_returning_and_subquery_cte.txt`、`evidence/d1/e05_update_alias_returning.txt`、`src/storage/storage_test.mbt:793-818`、`src/runtime/v2_properties_and_routing_test.mbt:700-747`。
- **被否替代方案**：无条件对所有 `ERStorage::update` 切换盲更新返回 `old_record=None`（经 `BL-01` 证实破坏 5 套既有低层存储/运行时测试）；仅通过禁用全部带 Hook 的 `Controller` 永久放弃盲更新（会阻断 `Q-04` `_Outbox_` 挂载后的盲更新收益，引入 `requires_full_old_record` 默认方法即可优雅解耦）。
- **错了的返工后果**：破坏向后兼容或导致盲更新下推计数断言失败。

### D-04：面向 `Q-03` 并发安全的四项 `ERStorage` 底层原语
- **结论**：在 `ERStorage` 上公开并冻结以下四项事务内原语（带无事务便捷重载按需补充）：
  1. **行锁模式读取**：`pub(all) enum RowLockMode { None; ForUpdate; ForShare; ForUpdateSkipLocked }`，为 `find_in_tx` / `find_one_in_tx` 增加可选 `lock_mode~ : RowLockMode? = None`（兼容既有 `for_update~ : Bool = false`），PostgreSQL 输出对应子句，SQLite 依据 `DriverCapability` 安全忽略行锁提示。
  2. **原子多列条件 CAS 更新**：`ERStorage::compare_and_set_record_in_tx(tx, entity_name, record_id, expected_state?, expected_version?, expected_fence?, patch, events) -> CasUpdateOutcome`（`Applied(Record) | NotFound | StateMismatch(actual~) | VersionMismatch(actual~) | FenceMismatch(actual~)`）。单条带全部期望条件的 `UPDATE ... WHERE id = $1 AND ... RETURNING ...` 执行；命中 0 行时回查单行精确区分未命中原因，同时按需发出单条多列 `RecordMutationEvent` 与视图变更。
  3. **自然键原子 Upsert**：`ERStorage::upsert_by_key_in_tx(tx, entity_name, key_properties, fields, events) -> UpsertOutcome`（`Inserted(Record) | Updated(Record) | Unchanged(Record)`），基于物理唯一索引执行 `INSERT ... ON CONFLICT (<key_cols>) DO NOTHING RETURNING ...`，冲突时在 PostgreSQL 加 `FOR UPDATE` 回查现存行并仅在字段变化时原地 `UPDATE`（严格保持主键 `id` 不变！）。
  4. **参数化 SQL 原子差值更新**：`ERStorage::atomic_delta_in_tx(tx, entity_name, match_exp, deltas : Map[String, SqlValue], events) -> Array[Record]`，生成 `UPDATE <table> SET "col" = COALESCE("col", 0) + $delta WHERE ... RETURNING ...`，对 `Int`、`Float`、`Decimal`（SQLite 按列 `scale` 精确缩放 `delta` 为 64 位定点整数，PostgreSQL 绑定 `NUMERIC` 文本）均保证单 SQL 并发原子增量。
- **理由**：直接满足 `Q-03` `Keyed GroupBy`、`Min/Max/LatestBy`、`Lookup`（`FOR SHARE` + `FOR UPDATE`）、`KeyedProjection`（主键稳定自然键 Upsert）与 `RecordStateMachine`（状态/版本/围栏 CAS）在 `ReadCommitted` 下的并发安全需求，使 `Q-03` 并行 `worktree` 零改动 `src/storage/`。
- **证据位置**：`docs/axiom-v2-architecture/axiom-v2-architecture.md` Q-02/Q-03 正文、`evidence/d0/e04_returning_and_subquery_cte.txt`。
- **被否替代方案**：让 `Q-03` 自行拼写原生 SQL（违反 `src/storage` 唯一 SQL 编译层边界且极易在 SQLite `Decimal` 缩放上漂移）。
- **错了的返工后果**：阻塞 `Q-03` 并行 `worktree` 实施。

### D-05：`HierarchyMatch` `WITH RECURSIVE` CTE、子树锁、丰富查询平面与 SQL 窗口 `Retention::Cap`
- **结论**：
  1. **`HierarchyMatch` CTE 与子树锁**：`MatchExp` 新增 `HierarchyMatch(parent_key~, root_id~, direction~, include_self~, max_depth~)`，`bool_exp_to_match_exp` 完整映射。`SQLBuilder` 将其编译为 `alias."id" IN (WITH RECURSIVE "__h_<n>"("id", "depth", "path") AS (...) SELECT "id" FROM "__h_<n>" [WHERE "depth" > 0])`（SQLite 用 `'|' || id || '|'` + `instr` 防环，PostgreSQL 用 `ARRAY[id]` + `NOT (id = ANY(path))` 防环，经 `E-04` 实测双库与 `FOR UPDATE` 兼容）；同时支持直接属性列与内联外键关系名。`src/runtime/admission_snapshot.mbt` 移除 `HierarchyMatch` 报错分支，通过 `find_in_tx(..., lock_mode=Some(ForUpdate))` 在 PostgreSQL 上对整个匹配子树加排他行锁。
  2. **SQL 分页与丰富查询平面**：
     - 保持 `QueryExecutor` 全程 SQL `EXISTS` 半连接 + 数据库端 `LIMIT / OFFSET`（绝不拉全表切片），并在 >2,000 行含 `x:n` 关系过滤与 `limit = 1000, offset = 500` 数据集上以 SQL 拦截器验证零全表读取。
     - 在 `ERStorage`、只读上下文与 `Controller` 暴露：`count`、`aggregate`（`AggregateRequest { group_by, metrics: Array[AggregateMetric], having?, order_by?, limit? }`，支持 `CountAll/Count/Sum/Min/Max/Avg` 含 SQLite `Decimal` 缩放还原与 PG `NUMERIC` 精确返回）、`find_page`（`PageRequest::Offset(limit~, offset~)` 与 `PageRequest::Keyset(limit~, cursor~)`，`include_total~ : Bool` 在单 SQL 中经 `COUNT(*) OVER()` 返回总条数与下一页游标）、以及 `OrderByExpr`（支持 `Property(String)` 与 `Distance(property~, vector~, metric~)`：PostgreSQL 编译 `<->` / `<=>` / `<#>` 参数化距离排序，SQLite 明确报 `StorageError::Unsupported`）。
  3. **SQL 窗口 `EntityRetention::Cap`**：在 `ERStorage` 新增 `delete_beyond_cap_window_in_tx`（无下游 `Delete` 订阅者时单条 SQL 窗口 `DELETE FROM <table> WHERE "id" IN (SELECT "id" FROM (SELECT "id", ROW_NUMBER() OVER ([PARTITION BY ...] ORDER BY ... DESC NULLS LAST, "id" DESC) AS "__rn" FROM <table>) AS "__cap" WHERE "__rn" > $cap)`）和 `find_beyond_cap_ids_in_tx`（存在下游 `Delete` 订阅者时仅查询 `WHERE "__rn" > $cap LIMIT $batch_size` 返回超额 ID 集，经 `delete_in_tx` + `Scheduler::propagate` 维护下游聚合）。彻底删除 `src/runtime/retention.mbt` 中拉全表进内存分组排序的旧代码。
- **理由**：彻底铲除内存分页与内存 `Cap` 悬崖，单 SQL 窗口下推在双库均有完整标准 SQL 支持。
- **证据位置**：`src/runtime/retention.mbt:358-472`、`evidence/d0/e02_dialect_probes.txt`、`evidence/d0/e04_returning_and_subquery_cte.txt`。
- **被否替代方案**：保留 `retention.mbt` 内存排序或仅对无订阅者下推（违反 Q-02 明确要求“有下游订阅时仅取出 `rn > $cap` 的待删主键 ID 集，零全表拉内存排序”）。
- **错了的返工后果**：大数据集下 OOM 且不满足核心目标 2 验收。

### D-06：读写副本驱动分流、`TelemetrySink` 与可插拔外部服务挂载
- **结论**：保留 `ControllerConfig` 值纯度（`#derive(Eq, Debug)`）并增加可选配置字段（如 `blob_inline_default_bytes` 如需要），同时在 `Controller::new` 增加可选参数 `read_replica_driver~ : &@driver.DatabaseDriver? = None`、`telemetry_sink~ : &TelemetrySink? = None`、`blob_store~ : &ExternalBlobStore? = None` 及对应注册/配置方法（`set_read_replica_driver` / `set_telemetry_sink` / `set_blob_store`）。
  - 当 `plan.route_to_read_replica == true`（`ExecutionMode::ReadOnlyQuery` + `ReadConsistency::Replica`）且已配置 `read_replica_driver` 时，`Controller::dispatch` 使用 `read_replica_driver` 执行只读查询（含条件检查与 `interaction.data` 查询）；未配置时安全回退主驱动。
  - 定义 `pub(open) trait TelemetrySink { async fn emit(Self, TelemetryEvent) -> Unit }`，对 `plan.emit_telemetry == true`（`EventPersistence::TelemetryStream`）在只读查询返回前或写事务提交后投递脱敏后的 `TelemetryEvent`（sink 异常不回滚已提交事务）。
- **理由**：避免把 trait object 放入 `#derive(Eq, Debug)` 结构体破坏既有 `ControllerConfig` 相等比较与单测，同时完全满足 Q-02 `Controller` 副本分流与遥测契约。
- **证据位置**：`src/runtime/pkg.generated.mbti:334-340`、`src/core/pkg.generated.mbti:620-640`。
- **被否替代方案**：删除 `ControllerConfig` 的 `#derive(Eq, Debug)`（可能破坏既有单测断言）。
- **错了的返工后果**：局部接口调整。

### D-07：定长 SHA-256 幂等表、`_Interaction_.result_ids_json` 审计列与 `TransactionalAudit` 独立 TTL
- **结论**：
  1. `_DispatchIdempotency_` 表结构升级为 `("namespace" TEXT NOT NULL, "key_hash" TEXT NOT NULL, "idempotency_key" TEXT NOT NULL, "state" TEXT NOT NULL, "result_json" TEXT, "context_json" TEXT, "created_at" INTEGER/BIGINT NOT NULL, PRIMARY KEY ("namespace", "key_hash"))`，其中 `key_hash = @core.sha256_hex(idempotency_key)`（恒定 64 字节，经 `E-02` 验证彻底免疫 PG >8KB 不可压缩键的 `54000` B-Tree 报错），查询/更新同时核对 `key_hash` 与原文 `idempotency_key` 零碰撞。
  2. `_Interaction_`（`build_default_interaction_event_mapping()`）增加可空列 `result_ids_json : TEXT`；当 `plan.capture_result_ids == true`（`TransactionalAudit(capture_result_ids=true)`）且交互产生结果记录（如 `Get` 返回的 `data`）时，在同事务内将命中的有序记录 ID JSON 数组写入该 `_Interaction_` 行的 `result_ids_json`。
  3. `Controller::maintain_entity_retention` 遍历 `schema.plan().interaction_plans`，对每个声明 `audit_retention_ttl_ms = Some(ttl_ms)` 的交互，按 `interaction_name = $name AND created_at <= $now - $ttl_ms` 分批事务内清理过期 `_Interaction_` 审计行并计入 `RetentionReport`。
- **理由**：定长哈希 PK 彻底解决 PG B-Tree 索引页上限；`result_ids_json` 与独立 TTL 清理闭合 `EventPersistence::TransactionalAudit` 完整语义。
- **证据位置**：`evidence/d0/e02_dialect_probes.txt`、`src/storage/idempotency.mbt`、`src/storage/table_map.mbt:463-532`。
- **被否替代方案**：截断原始 `idempotency_key` 作为主键（会产生前缀碰撞导致错误幂等重放）。
- **错了的返工后果**：超长业务幂等键在 PG 上崩溃或合规审计数据无法独立过期。

### D-08：`ExternalBlobStore` Trait 与 `@storageMode(ExternalBlobRef)` 列及载荷自动卸载
- **结论**：在 `src/storage/` 定义 `pub(all) struct ExternalBlobDescriptor { uri : String, sha256 : String, byte_length : Int32 }`、`pub(open) trait ExternalBlobStore`（`put`、`get`、`delete`）及内置零外部依赖的 `InMemoryBlobStore`（内容寻址 `axiom-blob://sha256/<hex>`），并由 `src/runtime/` 与根包重导出。
  - `ERStorage` 支持可选 `blob_store : &ExternalBlobStore?`（`ERStorage::with_blob_store` / `set_blob_store`，`Controller` 自动透传，若 schema 声明了 `ExternalBlobRef` 而未显式传入则默认绑定内置 `InMemoryBlobStore`）。
  - 写入实体/关系 `Property` 时，若 Pass 4 `RecordAnalysisPlan.external_blob_columns` 标记该列且 UTF-8/字节长度超过 `max_inline_bytes`，自动调用 `blob_store.put(...)` 卸载并将规范 JSON 引用描述符 `{"__axiom_blob_ref__":true,"uri":...,"sha256":...,"byte_length":...}` 写入数据库列（未超阈值保持内联）。
  - 持久化 `_Interaction_` `payload_json` 时，若 Pass 4 `InteractionExecutionPlan.external_blob_payload_items` 标记该项且其 JSON/字符串字节长度超过 `max_inline_bytes`，同样自动卸载并将引用描述符写入 `payload_json`。
- **理由**：统一列与载荷两套卸载路径与同一描述符格式，保护 OLTP 缓冲池与事件扫描内存。
- **证据位置**：`src/core/pkg.generated.mbti:490-493,638,931`。
- **被否替代方案**：仅卸载载荷不卸载 `Property` 列（违反 Q-02 “对标注 `@storageMode(ExternalBlobRef)` 的 `Property` 列与 `_Interaction_` 载荷在超阈值时自动卸载”明确要求）。
- **错了的返工后果**：不满足核心目标 3。

### D-09：`@sensitivity(Secret)` 全链路强制脱敏与联动 `Scheduler` 的 `Controller::erase_subject`
- **结论**：
  1. **`@secret` 零泄露**：建立统一脱敏出口 `redact_dispatch_result`、`redact_mutation_events`、`redact_json_secrets` 与 `sanitize_error_message`：
     - `DispatchResult.data`（含全深度 `AttributeQuery::Tree`）剥离全部 `@secret` 列；
     - `DispatchResult.mutations` 的每条 `RecordMutationEvent`（`record` 与 `old_record`）在对外返回、进入 `PostCommit` / `TelemetrySink` / 幂等缓存前统一剥离 `@secret` 列（事务内 `Scheduler::propagate` 仍可按需使用内部原始事件，不破坏授权条件比对）；
     - `_DispatchIdempotency_` 的 `result_json` 与 `context_json` 序列化前递归剥离所有声明为 `@secret` 的键与值；
     - `RuntimeError` / `StorageError` 构造对外错误文本时擦除请求上下文中出现的 `@secret` 载荷值与列值。
  2. **`Controller::erase_subject(subject_kind, subject_id, mode : PiiErasureMode) -> SubjectErasureReport`**：
     - 沿用 `Q-01` 已冻结的 `PiiErasureMode::Erase | Pseudonymize(String)`（并可提供静态构造 `PiiErasureMode::delete()` 作为语义别名，零破坏 `.mbti` 兼容）。
     - 在单个可重试事务内执行：① 从 `self.schema.plan().pii_bindings_for_subject(subject_kind)` 收集所有目标事实表及主体键路径；② `Erase` 模式下通过 `ERStorage::delete_in_tx` 删除匹配该主体的基础事实记录，`Pseudonymize(token)` 模式下通过 `ERStorage::update_in_tx` 将匹配行的全部 `@pii` 列覆写为确定性假名值（文本/JSON 用 `token`，可空非文本置 `Null`）；③ 立即调用 `sched.propagate_with_async_hooks` 级联刷新所有下游 `Lookup` / `KeyedProjection` / `GroupBy` / `Count` / `Summation` 派生表与派生列；④ 同事务清理 `_Interaction_` 中归属该主体的记录（`user_id = $subject_id` 或载荷中携带该主体标识）以及 `_DispatchIdempotency_` 中归属/包含该主体的缓存记录；⑤ 调用 `self.notify_pii_erasure_hooks_in_tx(tx, subject_kind, subject_id, mode)` 通知所有外部表擦除钩子（如 `Q-04` `_Outbox_`）；⑥ 返回包含各层擦除计数的 `SubjectErasureReport`。
- **理由**：确保隐私擦除与派生视图强一致且原子提交，避免“事实已删但派生/审计/幂等表残留 PII”的合规漏洞。
- **证据位置**：`src/runtime/read_query.mbt:375-555`、`src/runtime/protocol.mbt:710-727`、`src/core/pkg.generated.mbti:212`。
- **被否替代方案**：直接发原生 SQL `DELETE` 绕过 `ERStorage` 与 `Scheduler::propagate`（会导致下游派生聚合与视图残留过期 PII）。
- **错了的返工后果**：违反核心目标 3 合规不变量。

### D-10：三大存储模糊测试扩展与坏真值敏感性自检策略
- **结论**：扩展 `src/storage/` 三大既有模糊测试套件（`match_semantics_fuzz_test.mbt`、`write_path_structural_fuzz_test.mbt`、`driver_differential_fuzz_test.mbt`），纳入 `Decimal(18, 6)` 算术/排序/`CHECK`、`CheckConstraint`、`HierarchyMatch` 递归树、SQL 下推分页与盲集合 `UPDATE` 差分对账；统一采用确定性 `mulberry32` PRNG，默认 CI 运行 `40` 个固定种子（`seed = 1..40`），通过环境变量 `AXIOM_FUZZ_SEEDS`（或独立扩展调用入口）在开发与验收期无缝扩展至 `>= 150` 个种子；为每类新增预言机与 SQL 计数判定器内置坏真值故障注入枚举（`Fault`），验证故障注入后预言机立即变红拦截。
- **理由**：完全符合 Task 价值判断第 2 条，同时保持常驻 `bash scripts/ci.sh` 在 `~2.5–3 min` 内快速收敛。
- **证据位置**：`src/storage/driver_differential_fuzz_test.mbt:1-10`、`src/storage/match_semantics_fuzz_test.mbt:117-121`、`src/storage/write_path_structural_fuzz_test.mbt:1-10`。
- **被否替代方案**：把 150 种子硬编码进默认 `ci.sh` 导致每次单步验收超时退化。
- **错了的返工后果**：验证成本飙升或漏检双库方言分歧。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与分支 | 状态 |
|---|---|---|---|---|
| **R-01** | 隔离 PostgreSQL 18.4 容器是否安装 `pgvector` / `hnsw` 扩展、`GIN` 是否原生可用、SQLSTATE `23514` 与 SQLite `275` 约束名回传格式及 PG Advisory Lock 断连自动解锁语义 | `D-01`、`D-02`、`D-05` | 立项期义务：已在 `E-02`（`evidence/d0/e02_dialect_probes.txt`）于真实 PG 18.4 与 SQLite 上实测验证——`GIN` 原生可用、`vector`/`hnsw` 未安装（采用 DDL/SQL 精准编译 + 条件实库执行）、`23514`/`275` 均返回完整 `axiom_chk_*` 名、PG 断连立即自动释放 Advisory Lock | **已退休**（d0） |
| **R-02** | SQLite（macOS 系统 `-lsqlite3` + Node 26 `node:sqlite`）与 PG 18.4 是否原生支持 `UPDATE ... RETURNING` 与 `IN (WITH RECURSIVE ...)`（含 PG 外层 `FOR UPDATE`） | `D-03`、`D-04`、`D-05` | 立项期义务：已在 `E-04`（`evidence/d0/e04_returning_and_subquery_cte.txt`）实测全部原生通过，无需额外 CTE 提升或回退二次查询 | **已退休**（d0） |
| **R-03** | 全仓 `SqlValue` / `DriverError` / `ColumnLogicalKind` / `ManagedConstraintKind` 跨包穷尽匹配影响面规模 | `D-01`、`D-02` | 立项期义务：已在 `E-03`（`evidence/d0/e03_contract_slices.txt`）完成全仓源码普查（950 / 191 / 77 / 36 处，边界清晰集中在 7 个子包），确定 `M-01.1` 先统一打通驱动+跨包编译再推进 `M-01.2` | **已退休**（d0） |
| **R-04** | SQLite 64 位定点 `INTEGER` 对 `Decimal(18, 6)` 连续乘除/多列 `CHECK (a + b <= c)` 与 SQL `SUM`/`AVG` 在极端大数下是否存在中间态 64 位溢出 | `D-01`、`D-02`、`D-05` | 在 `M-01.2` 与 `M-02.2` 中以千次连续加减乘除 + 负值/跨位数/大额边界测试双向对账 SQLite vs PG；若 `SUM`/`CHECK` 乘法中间态超出 `Int64` 范围则在应用层 `@bigint.BigInt` 预检并明确文档化 SQLite `1 <= p <= 18` 乘积边界 | **已退休**（Cycle 5 / `M-02.2`，`evidence/cycle-5/acceptance_c5_clean_ci.txt`） |
| **R-05** | `src/migration/` 既有 `catalog.mbt` / `setup_acceptance.mbt` / 迁移模糊测试在引入 `axiom_chk_*` 与 `idx_*` 二级索引后是否出现“extra index / extra check”误报 | `D-02` | 在 `M-01.2` 同步适配 `catalog.mbt`、`setup_acceptance.mbt` 与 `diff.mbt` 并运行全量 `src/migration` 测试（native + js + PG）验证零退化 | **已退休**（Cycle 2 / `M-01`，`evidence/cycle-2/acceptance_c2_clean_ci.txt`） |
| **R-06** | `UpdateExecutor` 在 `PlanDriven` 盲集合 `UPDATE` 快路径下是否会在隐式依赖（`MergedEntity`、`FilteredEntity`、`InlineForeignKey`、`OutboxSpec`、`RecordMutationSideEffect` 或动态 `RuntimeHook`/动态 `ComputationHandle`）下漏发 `old_record` 导致下游计算或既有测试漂移 | `D-03` | 在 `M-02.1` 构造覆盖全部隐式依赖与动态 Hook（`requires_full_old_record=true/false`）的保守回退矩阵 + SQL 拦截计数器测试（证明 `PlanDriven` 盲更新 `SELECT == 0`、需旧值/动态 Hook 时自动回退 `FullSnapshot`），并在 `M-04.1` 纳入写路径结构模糊测试验证 | **已退休**（Cycle 4 / `M-02.1`，`evidence/cycle-4/acceptance_c4_clean_ci.txt`） |
| **R-07** | `WITH RECURSIVE` 层级闭包在深层树、多分支菱形图与环路图中是否存在重复行或 PG/SQLite 性能/类型差异 | `D-05` | 在 `M-02.2` 于 SQLite 与 PG 18.4 双库实测深层树（深度 >= 12）、自环/互相引用环、`max_depth` 截断、`include_self = true/false`、`Ancestors`/`Descendants` 及并发两连接 `AdmissionSnapshot` 子树 `FOR UPDATE` 阻塞序列化 | **已退休**（Cycle 5 / `M-02.2`，`evidence/cycle-5/acceptance_c5_clean_ci.txt`） |
| **R-08** | `Controller::erase_subject` 在存在外键约束、多跳下游派生计算（`Count`/`Summation`/视图）与并发事务时是否出现删除顺序冲突或 `_Interaction_`/`_DispatchIdempotency_` PII 残留 | `D-09` | 在 `M-03.2` 于 SQLite 与 PG 18.4 双库实测 `Erase` 与 `Pseudonymize` 两种模式，核验下游派生值精确收敛、内部表零残留与 `PiiErasureHook` 事务原子性（异常时整事务回滚） | **已退休**（Cycle 8 / `M-03.2`，`evidence/cycle-8/acceptance_c8_clean_ci.txt`） |

## 5. 验收契约

### 契约 C-01：驱动精度、约束/索引 DDL 与可读物理层（对应核心目标 1、REQ-01、REQ-02、REQ-07）
- **人口的权威来源**：
  1. `src/driver/pkg.generated.mbti` 与 `src/storage/pkg.generated.mbti` 全部新增/变更公共符号及 `src/**/pkg.generated.mbti` 跨目标接口一致性；
  2. 全仓非测试源码 `src/**/*.mbt` 中对 `SqlValue`、`DriverError`、`ColumnLogicalKind`、`ManagedConstraintKind` 的全部模式匹配点（由 `moon check --deny-warn --target native/js` 穷尽性检查自动派生）；
  3. 本任务 `C-01` 专项双库测试套件覆盖的全部 `10` 类物理层契约能力（`C01-01..C01-10`，见 `evidence/d0/e03_contract_slices.txt`），含 SQLite + PostgreSQL 18.4 目录自省与千次 `Decimal(18, 6)` 差分。
- **信任基**：MoonBit 1.0 编译器穷尽模式匹配与 `--deny-warn` 类型检查、`moon info` `.mbti` 生成器、macOS `-lsqlite3` / Node 26 `node:sqlite`、Docker `axiom-pg-test` PostgreSQL 18.4 及其系统目录 `pg_indexes` / `pg_constraint` / `sqlite_master`。
- **未知即失败**：任何无法在目标数据库系统目录识别的约束/索引、未分类的驱动错误码、或未验证的跨包符号均判未知并失败。
- **残余容忍**（抄录自 Task 价值判断）：定点 `Decimal` 跨 SQLite/PostgreSQL 算术/排序/`CHECK` 精度残余容忍度 **0**；`CheckConstraint` 违例分类与回滚残余 **0**；编译警告与 `.mbti` 分叉残余 **0**。
- **资格化方式**：正向运行 `C-01` 双库测试与目录自省全部通过；负向注入坏真值（如 SQLite `Decimal` 退化为 `TEXT` 字典序或跳过 `CheckViolation` 分类）立即触发失败变红，还原后全绿。
- **立项真实切片运行（`evidence/d0/e03_contract_slices.txt` + `evidence/d0/e02_dialect_probes.txt`）**：
  - 实际处理成员数：`10`（全查 `C01-01..C01-10`）；
  - 计数：**通过 `0` / 失败 `10` / 未知 `0`**；清单位置：`evidence/d0/e03_contract_slices.txt`；
  - 测得单位成本：静态契约探针中位数 `0.031 ms/项`；增量原生驱动测试 `0.28s`；全仓 `bash scripts/ci.sh` `127s`。

### 契约 C-02：集合级 SQL 下推、层级闭包、丰富查询与并发安全原语（对应核心目标 2、REQ-03、REQ-04、REQ-05、REQ-07）
- **人口的权威来源**：
  1. `src/storage/`、`src/runtime/retention.mbt`、`src/runtime/admission_snapshot.mbt` 中全部写/查/淘汰 SQL 下推入口与 `ERStorage` 四项并发原语（`C02-01..C02-10`，见 `evidence/d0/e03_contract_slices.txt`）；
  2. 通过包装 `&DatabaseDriver` 的可观测 **SQL 拦截计数器判定器** 统计真实发出的 `SELECT` / `UPDATE` / `DELETE` 语句与返回行数；
  3. 扩展后的三大存储模糊测试套件（`match_semantics_fuzz_test.mbt`、`write_path_structural_fuzz_test.mbt`、`driver_differential_fuzz_test.mbt`）：CI 默认 `40` 种子（`seed = 1..40`），验收扩展池 `>= 150` 种子。
- **信任基**：SQLite / PostgreSQL 18.4 执行引擎、SQL 拦截包装驱动忠实透传并记录全部 `query`/`execute` 调用、确定性 `mulberry32` PRNG。
- **未知即失败**：任何无法观测 SQL 语句计数或未比对参考预言机的路径判未知并失败。
- **残余容忍**（抄录自 Task 价值判断）：SQL 集合下推真实性（盲更新 0 写前 `SELECT`、本表 `FilteredEntity` 0 额外快照 SQL、>2,000 行分页与 `Retention::Cap` 零全表拉内存）残余容忍度 **0**；双库与双后端差分残余 **0**。
- **资格化方式**：对 SQL 拦截计数器与三大扩展模糊预言机执行坏真值敏感性自检（注入退化为写前 `SELECT`、全表加载切片、错误缩放或漏事件故障时判定器立即变红），还原后全绿。
- **立项真实切片运行（`evidence/d0/e03_contract_slices.txt`）**：
  - 实际处理成员数：`10`（全查 `C02-01..C02-10`）；
  - 计数：**通过 `1`（`C02-08` 既有 `EXISTS` 基础） / 失败 `9` / 未知 `0`**；清单位置：`evidence/d0/e03_contract_slices.txt`；
  - 测得单位成本：静态契约探针中位数 `0.101 ms/项`；全仓 `bash scripts/ci.sh` `127s`。

### 契约 C-03：读写副本/遥测分流、大载荷卸载与 `@secret`/`@pii` 全链路合规（对应核心目标 3、REQ-06、REQ-07）
- **人口的权威来源**：
  1. `src/storage/idempotency.mbt`、`src/storage/` `ExternalBlobStore` 与 `src/runtime/` 全部对外输出及合规执行路径（`C03-01..C03-07`，见 `evidence/d0/e03_contract_slices.txt`）；
  2. 全通道 `@secret` 泄露审计人口：覆盖 `DispatchResult.data`（含嵌套 `Tree`）、`DispatchResult.mutations`（`record` & `old_record`）、`_DispatchIdempotency_` 持久化行、`TelemetryEvent`、与错误文本；
  3. `@pii` 主体擦除审计人口：覆盖声明 `@pii` 的基础事实表、全部下游派生表/列、`_Interaction_`、`_DispatchIdempotency_` 与注册的 `PiiErasureHook`。
- **信任基**：`CompiledSchemaPlan` Pass 4 `redacted_secret_columns` / `pii_bindings` / `external_blob_columns`（已在 `Q-01` 验收冻结）、SQLite / PostgreSQL 18.4 事务原子性。
- **未知即失败**：任一对外载体未做 `@secret` 检查、或任一声明表/内部表在 `erase_subject` 后未核查残留均判未知并失败。
- **残余容忍**（抄录自 Task 价值判断）：`@secret` 全通道泄露计数容忍度 **0**；`@pii` 跨基础表/派生表/内部表擦除残余 **0**；>8KB 不可压缩幂等键 PG 失败残余 **0**。
- **资格化方式**：对 `@secret` 审计与 `@pii` 擦除测试执行坏真值负向自检（跳过 `mutations` 脱敏或跳过 `_DispatchIdempotency_` 清理时立即变红），还原后全绿。
- **立项真实切片运行（`evidence/d0/e03_contract_slices.txt`）**：
  - 实际处理成员数：`7`（全查 `C03-01..C03-07`）；
  - 计数：**通过 `0` / 失败 `7` / 未知 `0`**；清单位置：`evidence/d0/e03_contract_slices.txt`；
  - 测得单位成本：静态契约探针中位数 `0.014 ms/项`；增量原生 `src/runtime` 测试 `0.63s`；全仓 `bash scripts/ci.sh` `127s`。

## 6. 圈计划

进度量统一从 `v2_pushdown_contracts_missing(down)` 起步（立项实测 `26` = `C-01` 缺 10 + `C-02` 缺 9 + `C-03` 缺 7），各里程碑按需换量或持续归零。

### M-01（竖切）：驱动精度/约束分类/Advisory Lock + 存储可读命名/`CheckConstraint`/索引 DDL + 迁移过渡兼容（状态：`已完成`）
- **可观察结果**：`src/driver/` 完成 `SqlValue::Decimal`（PG OID `1700`）、`CheckViolation`（`23514`/`275`）、`DriverCapability` 扩展与会话级 `AdvisoryLockHandle`；`src/storage/` 完成 `ColumnLogicalKind::Decimal`（SQLite 64 位定点 $10^s$ 缩放与 `p > 18` 能力报错）、可读物理命名（超 63B 前缀截断+短哈希）、`CheckConstraint`（`axiom_chk_*` 双层校验 + DDL）、显式 + Pass 5 + `KeyedProjection` 二级索引（`idx_*`）及 `Q-05` 公开命名/DDL 导出；全仓跨包模式匹配与 `src/migration/` 过渡兼容全绿；`C-01` 双库（SQLite + PG 18.4）判定器（含坏真值自检）端到端跑通。
- **覆盖 Task 要求**：`REQ-01`、`REQ-02`、`REQ-07`（驱动/存储/迁移过渡部分）。
- **前置里程碑**：无。
- **验收命令**：`moon test src/driver src/storage src/migration --target native`、`NODE_PATH="$PWD/node_modules" moon test src/driver src/storage src/migration --target js`，`待审` 时运行完整 `bash scripts/ci.sh`。
- **退休风险**：`R-04`（部分，连同 `M-02` 聚合完成全退休）、`R-05`。
- **进度量**：`v2_pushdown_contracts_missing(down)`（目标：`26 -> 16`；`M-01` 内全部 `10` 项 `C-01` 归零）。
- **估算圈数及依据**：`2` 初始步 + `1` 圈对抗修复缓冲 = `3` 圈（参考 `Q-01` 实测均值：初始步 `16.8 min/步`，修复步 `7.7 min/步`，验收 `7.25 min/圈`）。
- **量反映不了的完成条件**：`Decimal(18, 6)` 千次连续加减乘除与负数/跨位数排序/CHECK 在 SQLite 与 PG 18.4 逐位一致；PG 独立连接断连自动释放 Advisory Lock；`GIN` 索引在 PG 18.4 真实建出并经 `pg_indexes` 自省；坏真值负向自检变红。
- **初始步划分**：
  - **M-01.1**：`src/driver/` 全面实现（`core` 依赖、`SqlValue::Decimal` + PG OID `1700`、`CheckViolation`、`DriverCapability`、无环会话级 `AdvisoryLockHandle`）+ 全仓跨包穷尽模式匹配与 `FaultInjectingDriver` 转发同步 + 驱动双库双后端测试。
  - **M-01.2**：`src/storage/`（`ColumnLogicalKind::Decimal` + SQLite 定点缩放编解码与 `p > 18` 能力错误、可读物理命名、`CheckConstraint` `axiom_chk_*`、显式+Pass 5+`KeyedProjection` 二级索引及 `Q-05` 公开导出）+ `src/migration/` 过渡兼容 + `C-01` 双库目录自省/精度/坏真值判定器套件 -> 标 `待审`。

### M-02：集合级 SQL 下推、并发安全存储原语、`WITH RECURSIVE`、丰富查询平面与 SQL 窗口 `Retention::Cap`（状态：`已完成`）
- **可观察结果**：`UpdateExecutor` 消费 Pass 3 `live_old_columns` 实现盲集合 `UPDATE ... RETURNING`（0 写前 `SELECT`）与最小活跃列投影；本表 `FilteredEntity` 写入单遍内存求值（0 额外快照 SQL）；`n:n`/自对称批量水合固化；`ERStorage` 冻结四项 `Q-03` 并发原语；`HierarchyMatch` 编译为双库 `WITH RECURSIVE` CTE 且 `AdmissionSnapshot` 支持子树 `FOR UPDATE` 锁；>2,000 行 `x:n` 关联过滤分页（`limit=1000, offset=500`）全程 SQL 下推；`count`/`aggregate`/`find_page`/`OrderByExpr::Distance` 落地于 `ERStorage` 与 `Controller`/只读上下文；`EntityRetention::Cap` 全面升级为 SQL `ROW_NUMBER()` 窗口下推（无订阅单条窗口删除、有订阅仅取超额 ID 集联动 `Scheduler::propagate`）；`_Interaction_.result_ids_json` 与 `TransactionalAudit.retention_ttl_ms` 清理就绪。
- **覆盖 Task 要求**：`REQ-03`、`REQ-04`、`REQ-05`。
- **前置里程碑**：`M-01`。
- **验收命令**：`moon test src/storage src/runtime --target native`、`NODE_PATH="$PWD/node_modules" moon test src/storage src/runtime --target js`，`待审` 时运行完整 `bash scripts/ci.sh`。
- **退休风险**：`R-04`（完全退休）、`R-06`、`R-07`。
- **进度量**：`v2_pushdown_contracts_missing(down)`（目标：`16 -> 7`；`C-02` 全部 `9` 项待建契约归零）。
- **估算圈数及依据**：`2` 初始步 + `1` 圈对抗修复缓冲 = `3` 圈。
- **量反映不了的完成条件**：SQL 拦截计数器判定器证明盲更新 `SELECT == 0`、本表 `FilteredEntity` 额外快照 `SELECT == 0`、>2,000 行 `x:n` 分页与 `Cap` 窗口无全表扫描、并发两连接 PG 子树 `FOR UPDATE` 阻塞序列化，且坏真值注入即刻变红。
- **初始步划分**：
  - **M-02.1**：`UpdateExecutor` Pass 3 盲集合 `UPDATE` 与最小列投影 + 本表 `FilteredEntity` 单遍内存求值 + 批量水合分块加固 + `ERStorage` 四项 `Q-03` 并发原语 + SQL 拦截计数器双库测试与坏真值自检。
  - **M-02.2**：`HierarchyMatch` `WITH RECURSIVE` CTE + `AdmissionSnapshot` 子树锁 + >2,000 行 `x:n` 分页验证 + `ERStorage`/`Controller`/只读上下文丰富查询平面（`count`/`aggregate`/`find_page`/`OrderByExpr::Distance`）+ SQL 窗口 `Retention::Cap` + `_Interaction_.result_ids_json` 与 `TransactionalAudit` TTL 清理 -> 标 `待审`。

### M-03：读写副本/遥测分流、SHA-256 幂等键、`ExternalBlobStore`、`@secret` 零泄露与 `@pii` 级联擦除（状态：`已完成`）
- **可观察结果**：`_DispatchIdempotency_` 升级为定长 SHA-256 `key_hash` PK（PG >8KB 不可压缩键零报错）；`Controller` 支持 `read_replica_driver` 只读副本分流与可插拔 `TelemetrySink`；`ExternalBlobStore` 与内置 `InMemoryBlobStore` 自动卸载超阈值 `ExternalBlobRef` 列与 `_Interaction_` 载荷；`@secret` 在 `DispatchResult`（`data` + `mutations`）、幂等缓存、遥测与错误上下文零泄露；`Controller::erase_subject` 同事务删改事实表、联动 `Scheduler::propagate` 刷新下游派生数据、擦除 `_Interaction_`/`_DispatchIdempotency_` 并回调 `PiiErasureHook`。
- **覆盖 Task 要求**：`REQ-06`。
- **前置里程碑**：`M-02`。
- **验收命令**：`moon test src/storage src/runtime --target native`、`NODE_PATH="$PWD/node_modules" moon test src/storage src/runtime --target js`，`待审` 时运行完整 `bash scripts/ci.sh`。
- **退休风险**：`R-08`。
- **进度量**：`v2_pushdown_contracts_missing(down)`（目标：`7 -> 0`；`C-03` 全部 `7` 项归零）。
- **估算圈数及依据**：`2` 初始步 + `1` 圈对抗修复缓冲 = `3` 圈。
- **量反映不了的完成条件**：PG 实测 >8KB 随机幂等键 claim/replay 成功；副本 SQL 拦截确认分流命中；`@secret` 泄露审计全通道 `0` 泄露；`erase_subject` 联动下游聚合实时更新且内部表零残留；坏真值负向自检变红。
- **初始步划分**：
  - **M-03.1**：`_DispatchIdempotency_` SHA-256 `key_hash` PK + `ExternalBlobStore` Trait/内置宿与列/载荷超阈值卸载 + `Controller` `read_replica_driver` 路由与 `TelemetrySink` + 双库测试。
  - **M-03.2**：`@secret` 全链路强制脱敏（`data`/`mutations`/幂等缓存/遥测/错误上下文）+ `Controller::erase_subject` 联动 `ERStorage`/`Scheduler::propagate`/内部表/`PiiErasureHook` + `C-03` 合规审计与坏真值自检 -> 标 `待审`。

### M-04：三大存储模糊测试扩展、公共门面重导出与 `.mbti` 终态冻结（状态：`已完成`）
- **可观察结果**：三大存储模糊测试（`match_semantics_fuzz_test.mbt`、`write_path_structural_fuzz_test.mbt`、`driver_differential_fuzz_test.mbt`）完整覆盖 `Decimal`、`CheckConstraint`、`HierarchyMatch`、SQL 下推分页/盲更新与双库一致性（默认 40 种子 + 环境变量支持 `>= 150` 种子扩展 + 坏真值自检）；根包 `src/facade.mbt` 同步重导出 v2 驱动/存储/运行时公共类型；`src/core/`、`src/driver/`、`src/storage/`、`src/runtime/` 全部 `.mbti` 稳定冻结，全仓 `bash scripts/ci.sh` 与 150 种子扩展验证一次性全绿。
- **覆盖 Task 要求**：`REQ-07`（模糊测试与终态冻结）。
- **前置里程碑**：`M-03`。
- **验收命令**：`AXIOM_FUZZ_SEEDS=150 moon test src/storage --target native`、`AXIOM_FUZZ_SEEDS=150 NODE_PATH="$PWD/node_modules" moon test src/storage --target js`、`bash scripts/ci.sh`。
- **退休风险**：无（确认全风险 `8/8` 已退休）。
- **进度量**：`fuzz_and_freeze_gates_missing(down)`（`M-04` 进入时由验收者按 `progress redefine` 换量，初始 4 项：3 个扩展模糊套件 + 门面/.mbti 冻结门禁 -> `0`）。
- **估算圈数及依据**：`1` 初始步 = `1` 圈。
- **量反映不了的完成条件**：三大模糊测试 150 种子零失败且每个预言机坏真值变异均即时变红；`src/core`、`src/driver`、`src/storage`、`src/runtime` `.mbti` 零漂移零分叉。
- **初始步划分**：
  - **M-04.1**：扩展三大存储模糊测试（40 默认 / 150 扩展 + 坏真值自检）+ 根包 `src/facade.mbt` 重导出同步 + 全仓 `bash scripts/ci.sh` 与 150 种子双后端双库全量验证 -> 标 `待审`。

## 7. 估算与硬预算

- **预计总圈数 `C = 10`**：
  - 依据：7 个初始实现步（`M-01`: 2、`M-02`: 2、`M-03`: 2、`M-04`: 1）× `~1.43` 对抗性修复缓冲（直接引用本项目上一个已完成任务 `Q-01` `axiom-v2-open-compiler-spine` 终止总结实测数据：5 初始步实跑 8 圈，因子 `1.6`；平均每步工作者 `13.4 min`，每圈验收 `7.25 min`，`ci.sh` 单次 `127s`）。
  - 预计总墙钟：`~210 min`（10 圈 × `~20.5 min/圈`）；下一次估算核对点：`M-01` 验收完成时（约第 `2–3` 圈）。
  - 估算假设：隔离 PostgreSQL 容器 `127.0.0.1:55439` 稳定在线，无外部环境中断。
- **用户硬预算（与估算严格分开）**：
  - 来源：Task「价值判断」第 3 条（源自队列文档「各项共同约定」第 5 条）：**付费外部调用硬上限 = `0`**（已用量：`0`）。
  - 圈数与墙钟无用户硬上限；到达 `C` 不触发自动停止。
