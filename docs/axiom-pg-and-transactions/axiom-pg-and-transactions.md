```text
status: 已完成
design-round: 1/3
cycle: 5/7
current-milestone: M-03
milestones: 3/3
risks: 6/6
progress: q02-contract-cells-passing(up): 0, 6, 10, 12, 15, 18
reentries: 0
next-step: 已完成
```

# 设计文档：PostgreSQL 双后端驱动、事务协议与并发约束原语（`axiom-pg-and-transactions`）

## 1. 背景与基线

- **任务开始基线**：
  - Git revision：`013b03b`（`main` 分支，工作树干净）。
  - 基线 CI 门禁（`bash scripts/ci.sh`）：全绿通过，耗时 ~3s（`src/core` `wasm-gc` `7/7`，`native` `43/43`，`js` `43/43`，0 警告，6 包 `.mbti` 零漂移与跨后端零分歧；证据：`docs/axiom-pg-and-transactions/evidence/d0/baseline_ci.log`）。
  - 隔离测试容器 `axiom-pg-test`（PostgreSQL 18.4，绑定 `127.0.0.1:55439`，`user=axiom`，`db=axiom_default`）及本机依赖 `/opt/homebrew/opt/libpq/lib/libpq.5.dylib`、`node_modules/pg` 均已就绪。
- **当前代码现状核实**：
  - `src/driver/`：`SqliteDriver` 已实现双后端，但 `open_postgres_placeholder` 仅抛 `DriverError::Unsupported`；尚无真实 PostgreSQL 驱动、多连接事务池与隔离测试库生命周期辅助。
  - `src/storage/`：`ERStorage` 当前 `next_id` 为进程内存自增计数器（多连接/双副本并发创建会碰撞 `PRIMARY KEY`）；建表尚未按外键依赖拓扑排序；尚未落地 PostgreSQL `SchemaDialect` / `ManagedConstraints`（部分唯一索引、`NonNullConstraint`）、`Entity.identity` `ON CONFLICT (<cols>) DO NOTHING` 集合观测、`Entity.retention` 淘汰与 `storage.atomic`。
  - `src/runtime/`：`Controller::dispatch` 仅做单次 `ReadCommitted` 事务，尚无隔离级别配置、冲突自动重试、`AdmissionSnapshot` 行锁、派发幂等、`run_in_business_transaction`（`SAVEPOINT`）、`after_dispatch` vs `post_commit` / `RecordMutationSideEffect` 阶段隔离及 `rerun_*` 补偿。

## 2. 目标与完成定义

| 核心目标 / 编号要求 | 确立方式 | 承重关系 |
|---|---|---|
| **核心目标 1**（PG 双后端真实驱动与并发隔离） | **契约 1**：`check_q02_contracts.mjs --contract 1`（`Q02-C1-D1..D6` 双后端实测）+ `check_q02_gates.mjs`（6 包架构 + `pg:isolation` 零孤儿库） | 承重：`REQ-01`、`REQ-02`、`REQ-09` |
| **核心目标 2**（存储 PG 方言、约束二分、retention、atomic） | **契约 2**：`check_q02_contracts.mjs --contract 2`（`Q02-C2-S1..S6` 双数据库 × 双后端实测 + 剥离 `ON CONFLICT` 等坏真值对照） | 承重：`REQ-03`、`REQ-04`、`REQ-05`、`REQ-09` |
| **核心目标 3**（Controller 事务/BT/幂等/副作用补偿） | **契约 3**：`check_q02_contracts.mjs --contract 3`（`Q02-C3-R1..R6` 双数据库 × 双后端实测 + 根包全栈集成 + 坏真值对照） | 承重：`REQ-06`、`REQ-07`、`REQ-08`、`REQ-09` |

- **全称阻塞性要求确立方式**：
  - `REQ-09`（全仓库 DAG、零外部 FFI、零全局可变注册表、零 Perceus 可变结构体环、零硬编码宿主机 `5432`/`iris-wt-*`、隔离库零残留、零编译警告与 `.mbti` 零分歧）由 `docs/axiom-pg-and-transactions/reference/check_q02_gates.mjs` 与 `bash scripts/ci.sh` 在全量结构派生人口上机检确立，残余容忍为 `0`。
- **完成定义**：契约 1、契约 2、契约 3 全部通过（`q02-contract-cells-passing == 18/18`、`unknownCount == 0`、`gatesExit == 0`），`bash scripts/ci.sh` 退出码 `0`，全部风险 `R-01..R-06` 标为 `已退休`，全部里程碑 `M-01..M-03` 标为 `已完成`。

## 3. 决定登记

- **`D-01`（PostgreSQL 原生非阻塞 `dlopen` `libpq` + JS `pg` 统一多连接事务池与驱动能力/事务归属接口）**：
  - **结论**：
    1. **跨 `&TransactionConn` 事务归属标识（无向下转型）**：在 `src/driver/traits.mbt` 的 `pub(open) trait TransactionConn` 新增 `fn tx_id(Self) -> Int64`。`SqliteDriver` 与 `PostgresDriver` 在每次 `begin_transaction` 时从实例内单调计数器分配唯一 `tx_id`；`PostgresDriver` 维护按 `tx_id` 索引的活跃事务连接映射（`Map[Int64, PgPooledConn]`），`commit(tx)` / `rollback(tx)` 按 `tx.tx_id()` 精准定位对应物理连接执行 `COMMIT`/`ROLLBACK`、移除映射并归还空闲池（断连则销毁）；传入不属于本驱动或已结束的 `tx_id` 立即抛出结构化错误（`DriverError::Closed` / `DriverError::QueryFailed`），彻底消除 `&TransactionConn` trait object 无法识别物理连接的问题且无任何 Perceus 引用环。
    2. **冻结完整 `DriverCapability`**：在 `M-01` 一次性冻结 `src/driver/types.mbt` 的 `DriverCapability`，补齐 `supports_transactions : Bool`（SQLite `true`、PG `true`）与 `supports_for_update : Bool`（SQLite `false`、PG `true`），并提供 `DriverCapability::check_isolation(self, isolation : IsolationLevel) -> Unit raise DriverError`（`!supports_transactions` 或请求 `Serializable` 且 `!supports_serializable` 时抛出 `DriverError::TransactionCapability`），供 `M-02`（`storage.atomic` `FOR UPDATE`）与 `M-03`（`AdmissionSnapshot` `FOR UPDATE`、`TransactionsUnsupported`）直接复用而不产生跨里程碑 `.mbti` 返工。
    3. **双后端非阻塞驱动与统一 SQLSTATE 映射**：`src/driver/pg_stub.c` 沿用 `pthread_once` + `dlopen`（按序尝试 `/opt/homebrew/opt/libpq/lib/libpq.5.dylib`、`libpq.dylib`、`/usr/local/opt/libpq/lib/libpq.5.dylib`、`libpq.5.dylib`、`libpq.so.5`）加载 `libpq`，查询/执行/事务命令全部走非阻塞 `PQsendQueryParams` + `PQflush` + `poll(fd, 0)` + `PQconsumeInput` + `PQisBusy` + `@async.sleep(1)` 协作让出；`pg_js.mbt` 通过 `require("pg").Pool` + `@js_async.Promise::wait` 暴露完全等价的 `PostgresDriver` 与事务连接实现；两侧共享 `classify_postgres_error(sqlstate, constraint, column, message)` 统一映射 `40001`/`40P01`/`55P03`→`RetryableConflict`、`23505`→`UniqueViolation`、`23502`→`NotNullViolation`、`23503`→`ForeignKeyViolation`。保留 `open_postgres_placeholder` 原样返回 `Unsupported` 不破坏 Q-01 测试兼容性，正式入口为 `PostgresDriver::open(url, max_connections?)`。
  - **理由与证据**：MoonBit 不支持 trait object 向下转型，`TransactionConn::tx_id()` 是零反射、Perceus 零环且跨 `native`/`js` 一致的唯一物理连接归属方案；一次性补齐 `supports_transactions` / `supports_for_update` 满足 Task 价值判断第 5 条并消除 `M-01`→`M-02`/`M-03` `.mbti` 返工；立项实验（`evidence/d0/r01_r02_dual_backend_pg_concurrency.log`）实测证实非阻塞 `PQsendQueryParams` + `@async.sleep(1)` 与 JS `pg` 在 `@async.with_task_group` 下均无死锁通过真实锁等待、`23505` 约束名提取与 `SERIALIZABLE` `40001` 写偏序检测，且 `moon info --target js` 零分歧。
  - **被否替代方案**：① 在 `TransactionConn` 上无归属标识仅靠单连接字段（多连接并发事务池无法正确归还连接）；② 延迟到 `M-02`/`M-03` 再改 `DriverCapability`（会导致跨里程碑 `.mbti` 破坏性返工）；③ 同步 `PQexecParams`（双连接锁等待必然死锁）；④ 仅在 `moon.pkg` 静态 `-lpq`（Q-01 实证 MoonBit 1.0 不向下游包测试链接传递 `cc-link-flags`）。
  - **错误返工后果**：若底层连接池归属标识、能力字段或非阻塞轮询有缺口/泄漏，将导致 `M-02`、`M-03` 全部并发测试挂死、连接耗尽或跨包 `.mbti` 返工。

- **`D-02`（PostgreSQL 隔离测试库生命周期与工作树哈希规范）**：
  - **结论**：`src/driver/` 提供窄环境接口 `test_pg_base_url()`（默认 `AXIOM_PG_URL` 或 `postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`，拒绝端口 `5432`）、`test_pg_wt_hash()`（对规范化工作目录 `realpath(cwd)` 计算 FNV-1a 32 位 8 位小写十六进制，与 `reference/check_q02_gates.mjs` 同源一致），以及 `with_isolated_pg_db(suite_tag, f)` 辅助函数：动态创建 `axiom_test_<wt_hash>_<suite_tag>_<seq>` 独立库，在 `errdefer`/`finally` 中关闭连接后向管理连接执行 `DROP DATABASE IF EXISTS "<db>" WITH (FORCE)`（仅允许删除匹配 `^axiom_test_<wt_hash>_` 前缀的库）。
  - **理由与证据**：`evidence/d0/r03_pg18_ddl_and_db_lifecycle.log` 证实 PostgreSQL 18.4 原生支持 `DROP DATABASE ... WITH (FORCE)` 且清理后孤儿计数为 `0`；`check_q02_gates.mjs` 以同一 FNV-1a `<wt_hash>` 校验零残留（`evidence/d0/check_q02_gates_controls.log` NEG-7）。
  - **被否替代方案**：共享 `axiom_default` 表或仅按随机名不带 `<wt_hash>`（无法在 3 并发 worktree 下区分归属并机检残留）。
  - **错误返工后果**：跨 worktree 或干净克隆验收互相干扰或遗留孤儿库触发门禁失败。

- **`D-03`（PostgreSQL 建表拓扑排序、并发安全序列 ID 与约束/`Entity.identity` 严格二分）**：
  - **结论**：
    1. `ERStorage::setup` 引入 `SchemaDialect`（SQLite vs PostgreSQL 差异封装：标识符长度、字面量编码、部分唯一索引 `WHERE` 谓词、非空约束 `CHECK` / `NOT NULL`）与 `ManagedConstraints` 声明到 DDL 统一编译，并按外键依赖拓扑排序实体建表顺序（自引用外键使用表后 `ALTER TABLE` 或可空列，消除 PG 建表顺序报错）。
    2. PostgreSQL 下自动 ID 分配改用数据库序列 `CREATE SEQUENCE IF NOT EXISTS "_axiom_id_seq"` + `SELECT nextval('"_axiom_id_seq"')`（生成 `"rec_<n>"`，显式传入 `"rec_<k>"` 时调用 `setval` 推进），彻底消除双连接/双 `Controller` 副本碰撞 `PRIMARY KEY`；SQLite 保持现有单连接同步逻辑。
    3. `UniqueConstraint` 编译为 `CREATE UNIQUE INDEX IF NOT EXISTS "uniq_<hash>" ON "<table>" (<cols>) [WHERE ...]`，写入冲突时不做 `ON CONFLICT` 吞错，直接向上抛出结构化 `StorageError::UniqueConstraintViolation` 并回滚事务；`Entity.identity` 编译为 `CREATE UNIQUE INDEX IF NOT EXISTS "axiom_ident_<hash>" ON "<table>" (<identity_cols>)` 且创建路径编译为显式指定目标唯一列集的 `INSERT INTO "<table>" (...) VALUES (...) ON CONFLICT (<identity_cols>) DO NOTHING`：若 `rows_affected == 1` 则发出 `Create` 事件并返回新行；若 `rows_affected == 0`（集合语义命中既有自然键）则同事务按 `<identity_cols>` 回查已存在行、**不发出新的 `Create` 变更事件**直接返回既有行。
  - **理由与证据**：严格对齐 `interaqt` `SchemaDialect.ts` / `ManagedConstraints.ts` 与 `postgresqlApplicationIdentity.spec.ts` 语义；`evidence/d0/r03_pg18_ddl_and_db_lifecycle.log` 已验证序列与 `ON CONFLICT (<cols>) DO NOTHING` 返回 `INSERT 0 1` / `INSERT 0 0`。
  - **被否替代方案**：无目标列的 `ON CONFLICT DO NOTHING`（会错误吞掉 `UniqueConstraint` 或主键冲突，违背严格二分契约）；应用层 `SELECT` 再 `INSERT`（在真实双连接并发下产生竞态 `23505` 错误）。
  - **错误返工后果**：`Entity.identity` 双连接并发测不过或吞掉 `UniqueConstraint` 完整性错误。

- **`D-04`（统一 `_RealDictionary_` 全局状态表的 `storage.atomic` 原语与 `Entity.retention` 分批淘汰设计）**：
  - **结论**：
    1. **单一权威全局状态表 `_RealDictionary_`（消除表分裂）**：`src/storage/` 与 `src/runtime/` 全部全局键值状态统一读写仓库既有的 6 列类型编码表 `_RealDictionary_`（`key TEXT PRIMARY KEY, value_type TEXT NOT NULL, value_int BIGINT/INTEGER, value_float DOUBLE PRECISION/REAL, value_text TEXT, value_bytes BYTEA/BLOB`），严禁另建 `_ComputationState_` 表。表名常量 `pub let real_dictionary_table_name : String = "_RealDictionary_"`、建表逻辑（并入 `ERStorage::setup`）及统一读写/原子原语（`get_global_value`、`set_global_value`、`atomic_compare_and_set_global`、`atomic_increment_global`）统一收口至 `src/storage/` 作为唯一权威实现；`src/runtime/` 保留 `pub let real_dictionary_table_name : String = @storage.real_dictionary_table_name` 导出兼容既有 `.mbti`，并将 `Scheduler`、`Controller`、`ActionWriteContext`、`ConditionCheckContext`、`ComputationContext` 的全部全局读写委托给 `src/storage/`。
    2. **`storage.atomic` 并发原语**：在 `src/storage/` 提供记录字段与 `_RealDictionary_` 全局键两类目标的原子操作：
       - `atomic_increment`（记录字段与 `_RealDictionary_` 全局键）：记录字段执行 SQL 原子 `UPDATE "<table>" SET "<col>" = COALESCE("<col>", 0) + $1 WHERE "id" = $2 RETURNING "<col>"`；全局键先执行 `INSERT INTO "_RealDictionary_" ("key", "value_type", "value_int") VALUES ($1, 'int', 0) ON CONFLICT ("key") DO NOTHING`（浮点为 `'float'`/`value_float`），再执行原子 `UPDATE "_RealDictionary_" SET "value_type" = 'int', "value_int" = COALESCE("value_int", 0) + $1, "value_float" = NULL, "value_text" = NULL, "value_bytes" = NULL WHERE "key" = $2 RETURNING "value_int"`。
       - `atomic_compare_and_set`（记录字段与 `_RealDictionary_` 全局键）：标量记录字段使用条件 `UPDATE ... WHERE "id" = ... AND COALESCE("<col>", default) = expected RETURNING "<col>"`；JSON 字段与 `_RealDictionary_` 多列类型编码全局键在事务内按 `DriverCapability::supports_for_update` 决定是否附加 `SELECT ... FOR UPDATE` 行锁，读取并做类型/规范 JSON 比较后执行条件 `UPDATE`（全局键不存在且 `expected == default` 时经 `INSERT ... ON CONFLICT ("key") DO NOTHING RETURNING ...` 原子首写）。所有原语在已有事务内复用当前 `tx`，否则独立开启单事务，保证 PostgreSQL 多连接并发零丢更新。
    3. **`Entity.retention` 分批淘汰**：支持 `Forever`（无操作）、`Ttl`（按 `timestamp_property <= now_ms - max_age_ms` 删除）与 `Cap`（按 `partition_by` 分区、`order_by` 保留最新 `retain_latest` 条并可叠合可选 `ttl`），通过 `Controller::maintain_entity_retention(now_ms?, entity_names?, batch_size?)` 按实体分批在独立可重试事务内删除并通过 `Scheduler::propagate` 驱动下游派生计算收敛；支持可选 `ControllerConfig::run_retention_after_dispatch`（默认 `false`，开启时在主事务 `COMMIT` 与提交后阶段完成后以独立事务运行，失败记录在 `DispatchResult.entity_retention` 而不回滚主事务）。
  - **理由与证据**：彻底消除 `_ComputationState_` 与现有 `src/runtime/scheduler.mbt:3` `_RealDictionary_` 的双表多副本漂移，保证 `storage.atomic` 与 `Controller::get_global_value` / 全局 `Count` / 下游 `Q-04` `ScopedSequence` 与 `Q-05` `Activity` 读取同一张权威表；`_RealDictionary_` 6 列原子递增与 `FOR UPDATE` CAS SQL 已在 `axiom-pg-test`（PG 18.4）实测通过（证据：`evidence/d1/b02_real_dictionary_atomic_pg_probe.log`）。
  - **被否替代方案**：① 新建独立 `_ComputationState_` 表（与既有 `_RealDictionary_` 分裂导致全局状态漂移与跨包返工）；② 内存读-改-写无锁 CAS（在 PostgreSQL 多连接下必然丢失更新）；③ 不经调度器直接 `DELETE`（会导致下游 `Count` / `Transform` 漂移）。
  - **错误返工后果**：全局状态双表分裂将导致 `M-02`/`M-03` 及下游 `Q-04`/`Q-05` 跨包表结构与接口全线返工。

- **`D-05`（无 `AsyncLocalStorage` 环境下的显式能力作用域事务边界与提交后阶段分离）**：
  - **结论**：
    1. MoonBit 无全局 `AsyncLocalStorage`，严禁在 `Controller` 上放全局可变 `in_dispatch` 布尔标志（否则同一 `Controller` 并发池 `dispatch` 会互相误报 `NestedDispatchError`）。改为采用**显式作用域句柄（Scoped Capability Handles）**：
       - `Controller::dispatch`（带可选 `DispatchOptions { isolation, max_retries }`）在独立可重试事务循环中运行：重试触发集合为 `RetryableConflict`（`40001`/`40P01`/`55P03`/`SQLITE_BUSY`）、`RuntimeError::RetryableWriteConflict` 与 `RuntimeError::RequireSerializableRetry`（将下一次尝试隔离级别升级为 `Serializable`）；每次失败前完整回滚数据库事务并**丢弃本次尝试的 `events` 数组与暂存状态**，超限时抛 `RuntimeError::TransactionRetryExhausted`。
       - `AdmissionSnapshot` 在条件求值前对声明的 `RecordLock` / `MatchLock` 在当前事务内执行读取（PostgreSQL 下自动附加 `FOR UPDATE` 行锁，SQLite 串行单连接直接读取），使条件求值看到被锁定/定格的记录快照。
       - 派发幂等通过框架内部表 `_DispatchIdempotency_`（主键 `(namespace, idempotency_key)`，含 `state` `in_flight`/`succeeded`、`result_json`、`context_json`、`created_at`）在事务内协调：查得 `succeeded` 直接返回 `DispatchOutcome::Replayed`（跳过动作、计算与提交后阶段）；查得 `in_flight` 抛 `RuntimeError::Idempotency(InFlight)`；`claim` 撞唯一索引时重查，若已 `succeeded` 转 `Replayed`，若仍在途或冲突抛 `Idempotency(InFlight / Conflict)`。
       - `Controller::run_in_business_transaction(options, async fn(bt) { ... })` 拥有最外层事务并传入显式 `BusinessTransactionScope`（无反向引用环，仅持 `bt_id`、`controller_id`、当前 `&TransactionConn` 与状态标记）：`bt.dispatch(...)` 每次尝试包裹独立 `SAVEPOINT` / `RELEASE SAVEPOINT` / `ROLLBACK TO SAVEPOINT`，仅对同连接可重试错误（`40001`/`40P01`/`RetryableWriteConflict`）做 `SAVEPOINT` 级重试，`RequireSerializableRetry` 与连接致命错快速失败；`on_dispatch_error` 支持 `Abort`（抛错、标记 `bt` 已中止、外层回滚）与 `Continue`（返回带错误结果，由外层决定）；外层 `COMMIT` 成功后统一按序冲刷推迟的 `post_commit` 与 `RecordMutationSideEffect`，外层回滚则全部丢弃。
       - 越界与嵌套拦截全部显式可测：`ActionWriteContext::dispatch` / `ConditionCheckContext::dispatch` / `AfterDispatchContext::dispatch` 抛出 `RuntimeError::NestedDispatch`；`bt.run_in_business_transaction` 抛 `BusinessTransactionBoundary(Reentrant)`；`Controller::run_in_storage_transaction` 传入 `StorageTransactionScope`，其上调用 `tx_scope.dispatch` 抛 `DispatchInNonBtTransaction`、`tx_scope.run_in_business_transaction` 抛 `NestedStorageTransaction`；已结束或已中止 `bt` 句柄上继续调用抛 `Aborted`；驱动无事务或无 savepoint 能力分别抛 `TransactionsUnsupported` / `SavepointUnsupported`。
       - 阶段严格分离：事务内注册 `after_dispatch`（失败随主事务回滚）；提交后阶段按序运行 `post_commit` 与匹配的 `RecordMutationSideEffect`（任何抛错被捕获并结构化写入 `DispatchResult.post_commit_phase` 与 `side_effect_results`，绝不回滚已提交事实）。显式补偿接口 `rerun_post_commit` 与 `rerun_create_mutation_side_effects`（含 `bt` 内禁调、空输入、未知记录名、记录不存在、非 `Create` 变更类型 5 类 `PostCommitRerunError` 校验）。
  - **理由与证据**：严格对齐 `interaqt` `Controller.ts`、`transaction.ts`、`IdempotencyError.ts`、`PostCommitRerunError.ts`，同时满足 MoonBit 无 `AsyncLocalStorage` 与 Perceus 零引用环双约束，并支持同一 `Controller` 实例在 `@async.with_task_group` 下真正并发 `dispatch`。
  - **被否替代方案**：在 `Controller` 上放 `mut active_bt` / `mut in_dispatch` 全局可变状态（并发测试会直接互踩失败，且易形成 `Controller <-> Scope` 引用环违反 Perceus 规则）。
  - **错误返工后果**：并发 `dispatch` 竞态失败或产生原生内存泄漏，导致 `M-03` 与 `Q-05`/`Q-06` 全线返工。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与预设分支 | 状态 |
|---|---|---|---|---|
| `R-01` | MoonBit 1.0 `--target native` 非阻塞 `dlopen` `libpq` 在 `@async.with_task_group` 下能否双连接等待 PG 锁而不死锁，并精准提取 `40001`/`23505` + 约束名 | `D-01` | **立项期义务**：已在独立探针验证通过（`evidence/d0/r01_r02_dual_backend_pg_concurrency.log`：双连接 `ON CONFLICT` 锁等待无死锁、`23505` 约束名精确匹配、`SERIALIZABLE` `40001` 命中、0 警告） | **已退休**（d0） |
| `R-02` | MoonBit 1.0 `--target js` `require("pg")` + `@js_async.Promise::wait` 能否在相同 `@async.with_task_group` 并发用例下与 `native` 行为一致且 `moon info --target js` 零分歧 | `D-01` | **立项期义务**：已在同一探针通过（`evidence/d0/r01_r02_dual_backend_pg_concurrency.log`：`moon info --target js` 零分歧，`moon test --target js` 1/1 全绿） | **已退休**（d0） |
| `R-03` | `axiom-pg-test`（PG 18.4 on `127.0.0.1:55439`）对 `CREATE SEQUENCE`、`ON CONFLICT (<cols>) DO NOTHING` 与 `DROP DATABASE ... WITH (FORCE)` 清理是否零残留 | `D-02`、`D-03` | **立项期义务**：已在真实容器实测通过（`evidence/d0/r03_pg18_ddl_and_db_lifecycle.log`：序列递增、`INSERT 0 1`/`INSERT 0 0`、清理后孤儿库为 `0`） | **已退休**（d0） |
| `R-04` | `PostgresDriver` 在 `src/driver/` 实现完整参数绑定（含 `Int64` 边界、`Float`、`Bool`、`Bytes` bytea、`Null`）与连接池异常归还/释放后，下游包链接零配置且高并发零连接泄漏 | `D-01`、`D-02` | 排入 **`M-01`** 消除：在 `src/driver` 实现并跑通 `Q02-C1-D1..D6`（含 `Bytes` bytea 编解码与异常关闭连接池回收测试）及 `check_q02_gates.mjs`；若 `PQexecParams` 文本/二进制 bytea 编码在 `native`/`js` 存在差异，采用统一 `\\x<hex>` hex 编码参数与解码分支 | **已退休**（c1） |
| `R-05` | 真实 PostgreSQL 双连接并发 `Entity.identity` observe 竞态（单 `Controller` 连接池 + 双独立 `Controller` 副本，多轮）能否 100% 零报错收敛且下游 `Count` 精确为 `1`，以及 `storage.atomic` 在 PG 并发竞争下零丢更新 | `D-03`、`D-04` | 排入 **`M-02`** 消除：跑通 `Q02-C2-S1..S6`（含 `>= 5` 轮双连接并发 `Entity.identity` 竞态 + 剥离 `ON CONFLICT` 坏真值变红控制 + 多连接并发 `atomic_compare_and_set`/`atomic_increment` 测试）；若并发 `Count` 增量读取在 `ReadCommitted` 产生计数漂移，在 `Count` 或 `Entity.identity` 写路径显式触发 `RequireSerializableRetry` 或采用 `storage.atomic.increment` 原子递增 | **已退休**（c3） |
| `R-06` | `Controller.dispatch` 真实 PostgreSQL `SERIALIZABLE` 写偏序自动重试、幂等 `InFlight` 并发竞争、`SAVEPOINT` 业务事务与 `post_commit` 补偿在双后端双数据库下是否零状态泄露 | `D-05` | 排入 **`M-03`** 消除：跑通 `Q02-C3-R1..R6` 与根包端到端套件（含真实 PG `SERIALIZABLE` 写偏序重试收敛测试、4 组坏真值注入控制）；若 PG 在事务中止态（`25P02`）下 `ROLLBACK TO SAVEPOINT` 有特殊清理要求，严格在 `rollback_to_savepoint` 后丢弃当次尝试内存状态并仅对 `40001`/`40P01`/`RetryableWriteConflict` 重试 | **已退休**（c5） |

## 5. 验收契约

### 契约 1（对应核心目标 1：真实 PostgreSQL 双后端驱动、多连接并发隔离与架构洁净度）

- **人口的权威来源**：① 结构发现的 `src/` 全部 `moon.pkg` 包集合（6 包）+ `pg:isolation` 隔离容器检查（`reference/check_q02_gates.mjs`）；② `Q02-C1-D1..Q02-C1-D6` 驱动契约单元集（在 `native` 与 `js` 双后端运行，`reference/check_q02_contracts.mjs --contract 1`）。
- **信任基**：MoonBit 1.0 工具链（`moonc`/`moon`）、macOS 系统 `libsqlite3` 与 Homebrew `libpq` 18、Node 26 `pg` 客户端、PostgreSQL 18.4 隔离容器 `axiom-pg-test`（`127.0.0.1:55439`）及仓库既有的 `scripts/ci.sh` 门禁。
- **未知即失败**：`check_q02_gates.mjs` 对不在 `ALLOWED_DAG` 的包判 `UNKNOWN_PKG` 并以非零退出；`check_q02_contracts.mjs` 对不在 18 单元注册表的 `[Q02-*]` 标签判 `UNKNOWN_CONTRACT_TAG` 并以非零退出。
- **残余容忍**（抄录自 Task「价值判断」）：核心语义不变量（SQLSTATE 精确分类、双连接并发无死锁、架构 DAG/零环/零外部 FFI、隔离测试库零残留）残余缺陷容忍度为 **0**；编译警告与 `.mbti` 漂移/跨后端分歧容忍度为 **0**。
- **资格化方式**：`check_q02_gates.mjs` 已在 `d0` 完成 1 正 7 负对照（未知包、DAG 违例、硬编码 `5432`、外部 `extern`、全局 `Ref` 注册表、Perceus 可变环、真实 PG 孤儿库 `ORPHAN_PG_TEST_DB`，全部精准返回退出码 `1`，还原后返回 `0`；证据：`evidence/d0/check_q02_gates_controls.log`）；`check_q02_contracts.mjs` 已完成未知标签 `[Q02-C9-ROGUE]` 与测试失败负向对照（证据：`evidence/d0/check_q02_contracts_slice.log`）；`M-01` 交付前须再对驱动 SQLSTATE 映射与非阻塞锁等待执行坏真值自检。
- **真实切片运行（基线 commit `013b03b`）**：
  - 架构与隔离库门禁：`passed = 7`（6 包 + `pg:isolation`），`failed = 0`，`unknown = 0`，6 包中位单位成本 `4.46 ms/pkg`，`pg:isolation` `42.23 ms`，总耗时 `69.87 ms`。
  - 驱动契约单元：`passed = 0 / 6`，`failed = 6`（`Q02-C1-D1..D6` 均为 `MISSING_NATIVE, MISSING_JS`），`unknown = 0`；基线全量 43 `native` 测试 `56.80 ms`（`1.32 ms/test`）、43 `js` 测试 `140.09 ms`（`3.26 ms/test`）。
  - 清单位置：`docs/axiom-pg-and-transactions/evidence/d0/check_q02_contracts_slice.log`。

### 契约 2（对应核心目标 2：存储层 PostgreSQL 方言、约束二分、`Entity.retention` 与 `storage.atomic`）

- **人口的权威来源**：`Q02-C2-S1..Q02-C2-S6` 全部 6 个存储与并发原语契约单元（每单元同时覆盖 SQLite 与真实 PostgreSQL，并在 `native` 与 `js` 双后端产生等量通过测试，`reference/check_q02_contracts.mjs --contract 2`）+ `check_q02_gates.mjs`。
- **信任基**：同契约 1，叠加已通过的 `M-01` `PostgresDriver` 与隔离库夹具。
- **未知即失败**：同契约 1（未知 `[Q02-*]` 标签或 `native`/`js` 单元测试数不一致立即失败）。
- **残余容忍**（抄录自 Task「价值判断」）：`UniqueConstraint` 与 `Entity.identity` 严格二分与双连接并发无错收敛、`Entity.retention` 与下游收敛、`storage.atomic` 并发防丢更新残余缺陷容忍度为 **0**；并发竞态测试每项 `>= 5` 轮。
- **资格化方式**：`check_q02_contracts.mjs` 已在 `d0` 经负向对照验证（`evidence/d0/check_q02_contracts_slice.log`）；`M-02` 交付前必须执行两项真实坏真值对照（① 剥离 `Entity.identity` 的 `ON CONFLICT (<cols>) DO NOTHING` 退化为裸 `INSERT` 时，双连接并发测试在 `native`/`js` 立即变红；② 将 `storage.atomic` 退化为非原子更新或跳过 `Entity.retention` 下游传播时测试立即变红）。
- **真实切片运行（基线 commit `013b03b`）**：
  - `passed = 0 / 6`，`failed = 6`（`Q02-C2-S1..S6` 均为 `MISSING_NATIVE, MISSING_JS`），`unknown = 0`；单位测试成本同契约 1 实测（`1.32 ms/test` native、`3.26 ms/test` js；PG 并发测试单用例预计 `80–250 ms`）。
  - 清单位置：`docs/axiom-pg-and-transactions/evidence/d0/check_q02_contracts_slice.log`。

### 契约 3（对应核心目标 3：`Controller` 完整事务边界、业务子事务、幂等与提交后副作用补偿）

- **人口的权威来源**：`Q02-C3-R1..Q02-C3-R6` 全部 6 个运行时事务协议契约单元（同时覆盖 SQLite 与真实 PostgreSQL，在 `native` 与 `js` 双后端等量通过，`reference/check_q02_contracts.mjs --contract 3`）+ `check_q02_gates.mjs` + 全仓库 `bash scripts/ci.sh`。
- **信任基**：同契约 1，叠加已通过的 `M-01` 与 `M-02` 交付能力。
- **未知即失败**：同契约 1（未知 `[Q02-*]` 标签或 `native`/`js` 单元数不一致立即失败）。
- **残余容忍**（抄录自 Task「价值判断」）：事务原子回滚与重试零泄露、隔离级别与能力检查、`SAVEPOINT` 局部回滚与全部 6 类越界拦截、幂等重放/冲突拦截、提交后阶段隔离与 `rerun_*` 补偿及 `PostCommitRerunError` 校验残余缺陷容忍度为 **0**；`bash scripts/ci.sh` 全绿且警告数为 **0**。
- **资格化方式**：`check_q02_contracts.mjs` 已在 `d0` 经负向对照验证（`evidence/d0/check_q02_contracts_slice.log`）；`M-03` 交付前必须执行至少 3 项双后端坏真值对照（① 禁用 `40001` 重试或保留失败尝试暂存事件；② 禁用 `SAVEPOINT` 局部回滚；③ 让 `post_commit` 失败触发主事务回滚或漏检 `PostCommitRerunError`），均在 `native` 与 `js` 精准变红。
- **真实切片运行（基线 commit `013b03b`）**：
  - `passed = 0 / 6`，`failed = 6`（`Q02-C3-R1..R6` 均为 `MISSING_NATIVE, MISSING_JS`），`unknown = 0`；全量 CI 门禁 `bash scripts/ci.sh` 基线耗时 `~3s`（86 个测试 + 7 个 `wasm-gc` 测试）。
  - 清单位置：`docs/axiom-pg-and-transactions/evidence/d0/check_q02_contracts_slice.log` 与 `evidence/d0/baseline_ci.log`。

## 6. 圈计划

进度量统一采用 **`q02-contract-cells-passing(up)`**（由 `check_q02_contracts.mjs` 实测，范围 `0..18`，仅当单元在 `native` 与 `js` 均全绿且等量时计 `1`）。

### `M-01`（已完成 — 竖切片）：真实 PostgreSQL 双后端异步驱动、多连接并发池与隔离库测试夹具

- **可观察结果**：`src/driver/` 完整提供 `PostgresDriver`（`native` 非阻塞 `dlopen` `libpq` + `js` `require("pg")` 多连接事务池）、精确 SQLSTATE 分类、`DriverCapability` 校验与 `with_isolated_pg_db` 安全隔离库夹具，双后端在 `axiom-pg-test` 上真实并发跑通无死锁且测试后零孤儿库。
- **覆盖要求**：`REQ-01`、`REQ-02`、`REQ-09`（驱动与架构部分）。
- **前置里程碑**：无。
- **验收命令**：
  - `node docs/axiom-pg-and-transactions/reference/check_q02_contracts.mjs . --contract 1`（返回 `0`，`Q02-C1-D1..D6` 6/6 通过，`gatesExit == 0`）
  - `bash scripts/ci.sh`（返回 `0`）
- **退休风险**：`R-04`。
- **进度量目标**：`0 -> 6`。
- **估算圈数及依据**：`1–2` 圈（1 个实现步 + 0–1 次对抗性修复续用；依据 Q-01 实测正常步 `15.7 min/步`、验收 `5.25 min/圈`）。
- **量反映不了的完成条件**：① `evidence/cycle-<c>/` 包含针对驱动 SQLSTATE 分类与非阻塞锁等待的坏真值自检日志；② `src/driver/` 之外零 FFI/C-link 且全部下游包在 `--target native` 零错误链接运行；③ 全部 6 包 `.mbti` 零漂移零跨后端分歧。
- **初始步划分**：
  - **`M-01 Step 1.1`**：按 `D-01`、`D-02` 在 `src/driver/` 补齐并冻结 `TransactionConn::tx_id` 与 `DriverCapability`（含 `supports_transactions`、`supports_for_update`、`check_isolation`），同步适配 `SqliteDriver` 并实现 `pg_stub.c`、`pg_native.mbt`、`pg_js.mbt`、`pg_common.mbt`（含按 `tx_id` 索引的多连接事务池与归还/错归属校验、`SqlValue` 含 `Bytes` bytea 全类型编解码、SQLSTATE 分类、能力检查、安全隔离库夹具 `with_isolated_pg_db`），编写 `[Q02-C1-D1]..[Q02-C1-D6]` 双后端并发测试（含连接池异常归还与防泄露），执行坏真值自检与全量 CI，准备标 `M-01` 为 `待审`。

### `M-02`（已完成）：存储层 PostgreSQL 方言、约束二分、`Entity.identity` 双连接并发、`Entity.retention` 与 `storage.atomic`

- **可观察结果**：`ERStorage` 在 SQLite 与真实 PostgreSQL 双方言均完整支持 `SchemaDialect` / `ManagedConstraints`（唯一、部分唯一、非空）、外键建表拓扑排序、PG 序列并发安全 ID、`UniqueConstraint` 报错回滚 vs `Entity.identity` `ON CONFLICT (<cols>) DO NOTHING` 双连接并发零错收敛（下游 `Count == 1`）、`Entity.retention`（`Ttl` / `Cap` 分批淘汰与下游收敛）以及 `storage.atomic`（`compare_and_set` / `increment` 含 PG 多连接并发防丢更新）。
- **覆盖要求**：`REQ-03`、`REQ-04`、`REQ-05`、`REQ-09`。
- **前置里程碑**：`M-01`。
- **验收命令**：
  - `node docs/axiom-pg-and-transactions/reference/check_q02_contracts.mjs . --contract 2`（叠加 `--contract 1` 共 12/18 通过，`gatesExit == 0`）
  - `bash scripts/ci.sh`（返回 `0`）
- **退休风险**：`R-05`。
- **进度量目标**：`6 -> 12`。
- **估算圈数及依据**：`2–3` 圈（2 个实现步 + 0–1 次续用修复）。
- **量反映不了的完成条件**：① 真实 PG 双连接 `Entity.identity` 竞态覆盖单 `Controller` 并发池与双独立 `Controller` 副本两种拓扑、每拓扑 `>= 5` 轮；② 留存「剥离 `ON CONFLICT` 退化为裸 `INSERT`」及「破坏 `atomic` 或 `retention` 下游传播」坏真值自检在双后端变红并还原全绿的日志。
- **初始步划分**：
  - **`M-02 Step 2.1`**：按 `D-03` 在 `src/storage/` 落地 PostgreSQL `SchemaDialect`、`ManagedConstraints`（唯一/部分唯一/非空）、建表外键拓扑排序、PG 数据库序列并发安全 ID、`UniqueConstraint` 与 `Entity.identity` 严格二分（`ON CONFLICT (<cols>) DO NOTHING` + 同事务回查零重复事件），并补齐 `[Q02-C2-S1]..[Q02-C2-S4]` 双数据库双后端测试（含双连接 5+ 轮竞态 + 下游 `Count == 1` + 剥离 `ON CONFLICT` 坏真值自检）。
  - **`M-02 Step 2.2`**：按 `D-04` 将 `_RealDictionary_` 全局状态建表与读写收口至 `src/storage/`（`src/runtime/` 保持常量导出兼容并委托调用），在 `src/storage/` 与 `src/runtime/` 落地基于统一 `_RealDictionary_` 与记录表的 `storage.atomic`（`compare_and_set` 与 `increment`，按 `DriverCapability::supports_for_update` 决定行锁与条件 `UPDATE ... RETURNING`）与 `Entity.retention`（`Forever`/`Ttl`/`Cap` 分批删除、下游派生收敛、`maintain_entity_retention` 与可选成功派发后自动钩子），补齐 `[Q02-C2-S5]`、`[Q02-C2-S6]` 双数据库双后端测试（含 PG 多连接并发竞争及 `storage.atomic` 与 `Controller::get_global_value` 互通验证），跑通 `M-02` 全部验收命令并标 `M-02` 为 `待审`。

### `M-03`（已完成）：`Controller` 可重试事务边界、`AdmissionSnapshot`、派发幂等、`run_in_business_transaction` 与提交后副作用补偿全闭环

- **可观察结果**：`Controller` 在 SQLite 与真实 PostgreSQL 双方言完整交付可重试事务隔离边界、`AdmissionSnapshot` 行锁、派发幂等协议、`run_in_business_transaction`（`SAVEPOINT` + 嵌套与越界全拦截）、`after_dispatch` vs `post_commit` / `RecordMutationSideEffect` 严格阶段分离与显式 `rerun_*` 补偿及全栈端到端验收测试。
- **覆盖要求**：`REQ-06`、`REQ-07`、`REQ-08`、`REQ-09`。
- **前置里程碑**：`M-02`。
- **验收命令**：
  - `node docs/axiom-pg-and-transactions/reference/check_q02_contracts.mjs . --contract all`（返回 `0`，`18/18` 通过，`unknownCount == 0`，`gatesExit == 0`）
  - `bash scripts/ci.sh`（返回 `0`）
- **退休风险**：`R-06`。
- **进度量目标**：`12 -> 18`。
- **估算圈数及依据**：`2–3` 圈（2 个实现步 + 0–1 次续用修复）。
- **量反映不了的完成条件**：① 留存至少 3 项坏真值自检（禁用 `40001` 重试/泄露重试前事件、禁用 `SAVEPOINT` 回滚、让 `post_commit` 失败回滚主事务或放行非法 `PostCommitRerunError`）在双后端变红并还原全绿的日志；② 根包 `src/` 包含真实 PostgreSQL + SQLite 全栈端到端事务/并发/副作用验收测试，且不引入 `Q-03..Q-08` 范围外功能。
- **初始步划分**：
  - **`M-03 Step 3.1`**：按 `D-05` 在 `src/runtime/` 落地 `Controller::dispatch` 可配置隔离级别与可重试循环（`40001`/`40P01`/`55P03`/`RetryableWriteConflict`/`RequireSerializableRetry` 升级、失败完整清空暂存事件与已写事实、`TransactionRetryExhausted`）、`AdmissionSnapshot`（PG `FOR UPDATE` 行锁/匹配锁）与 `_DispatchIdempotency_` 幂等协议（三作用域、`Replayed` 短路、`IdempotencyError` `InFlight`/`Conflict`），补齐 `[Q02-C3-R1]..[Q02-C3-R3]` 双数据库双后端测试（含真实 PG `SERIALIZABLE` 写偏序自动重试收敛）。
  - **`M-03 Step 3.2`**：按 `D-05` 在 `src/runtime/` 落地 `run_in_business_transaction`（`BusinessTransactionScope`、`SAVEPOINT`、`Abort`/`Continue`、推迟提交后阶段、`NestedDispatchError` 与全部 6 种 `BusinessTransactionBoundaryError`）、`after_dispatch` vs `post_commit` + `RecordMutationSideEffect` 阶段隔离及 `rerun_post_commit` / `rerun_create_mutation_side_effects`（含全部 5 种 `PostCommitRerunError`），补齐 `[Q02-C3-R4]..[Q02-C3-R6]` 与根包 `src/` 全栈端到端集成测试，执行 3 项坏真值对照与全量 `ci.sh` / `check_q02_contracts.mjs --contract all`，标 `M-03` 为 `待审`。

## 7. 估算与硬预算

- **预计总圈数 `C = 7`**（计划 5 个实现步，按上一个同仓库任务 `Q-01` 终止总结的实测返工比 `8 圈 / 6 步 = 1.33` 折算并向上取整为 `7` 圈）。
- **单位成本来源与假设**：
  - 直接引用 `Q-01`（`docs/axiom-vertical-spine/retro.md` 终止总结）实测单位成本：工作者正常新步均值 `15.7 min/步`、续用修复步均值 `5.5 min/步`、独立验收均值 `5.25 min/圈`、独立评审均值 `3.75 min/次`、复评率 `0.00`；本任务 `d0` 实测单次全量 `check_q02_contracts.mjs` 耗时 `0.31s`（`native` `1.32 ms/test`、`js` `3.26 ms/test`、`gates` `69.87 ms`），叠加真实 PG 建库/删库与并发测试后单次全量 `ci.sh` 预计 `8–20s`。
  - **下一次估算核对点**：`M-01` 完成时（约 `cycle = 1..2`）按实测真实 PG 测试耗时与每步墙钟复核 `C = 7` 是否仍可信。
- **用户硬预算（与估算严格分开，不随估算上调）**：
  - 付费外部 API 调用上限：`0` 次（当前已用量：`0 / 0`）。
  - 宿主机 `127.0.0.1:5432` 及非 `axiom` 容器触碰次数上限：`0` 次（当前已用量：`0 / 0`）。
