# 验收记录：Axiom v2.1 声明式准入、Mealy 状态机代数闭合与托管运行时（Q-02）

## 未闭合缺陷

- **当前里程碑（`M-03`）未闭合阻塞缺陷数：`0`**。
- Cycle 7 独立验收 `M-03-S1`（代码检查点 `1b7814074d6615a4111f8b62b9478984a782d503`）结论为 **`接受`**：
  - `REQ-07`（零环调用栈借用 `PostCommitContext::{dispatch, dispatch_event_source, erase_subject}` + 递归深度上限 16 + 原生 Perceus 200 vs 600 轮 RSS 稳定验证；声明式 `Interaction.auto_erase_subject` 与命令式 `ActionWriteContext::schedule_erase_subject` 同事务尾阶段原子擦除、幂等重放与 `_InteractionEvent_` 保全、单次合并 `before_commit` 及独立 `dispatch` 重试 / `BusinessTransactionScope` `SAVEPOINT` / 外层回滚严格零误删外部 Blob）与 `REQ-08`（`InteractionVisibility::Internal` 全仓 B2 闭合与 Fail-Closed `INTERNAL_INTERACTION_FORBIDDEN(403)` 门控；`_ScheduledTrigger_` 路径 A/B 双路径显式延期重排短路与 `DrainTriggerOutcome::Rescheduled`）均已在独立干净克隆上复验闭合（受影响 5 包 `wasm-gc 58/58`、`native 306/306`、`js 306/306` 全绿，`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；原生 Perceus 200 vs 600 轮 max RSS `11,829,248 B -> 11,927,552 B` [`+96 KiB`] 零线性泄漏；独立对抗探针 P1a–P1d / P2a–P2b / P3a–P3c 在 SQLite + PostgreSQL、`native` + `js` 全绿；7 项独立负向变异控制 M1–M7 7/7 精准击杀；详见 `evidence/cycle-7/verifier_c7_report.txt`）。
  - 风险 `R-05` 标为 **`已退休`**（`risks: 3/6 -> 4/6`）；`R-04` 阶段 1 已实证通过（待 `M-03-S2` 补齐 `ManagedWorker` 全周期压测后退休）；进度量更新为 `剩余未闭合编号要求数(down): 12, 10, 9, 9, 7, 7, 6, 4`；`cycle` 推进至 `7/8`；`M-03` 维持 `开放`，`next-step` 推进至 `M-03-S2`。

## 根因与范围

- 基线提交：`d7c99f55754c75939ce1340fa59e6b94f6423883`（`bash scripts/ci.sh` 全绿：`wasm-gc 48/48`、`native 531/531`、`js 530/530`）。
- 已完成里程碑：
  - `M-01`（`已完成`，`REQ-01..REQ-03`、`C-01`，`evidence/cycle-1/verifier_c1_report.txt`、`evidence/cycle-2/verifier_c2_report.txt`）；
  - `M-02`（`已完成`，`REQ-04..REQ-06`、`C-02`、`R-03` 已退休，`evidence/cycle-4/verifier_c4_report.txt`、`evidence/cycle-5/verifier_c5_report.txt`、`evidence/cycle-6/verifier_c6_report.txt`）。
- 当前里程碑：`M-03`（`开放`，已完成 `M-03-S1` [`REQ-07`、`REQ-08`、`R-05` 已退休]，待完成 `M-03-S2` [`REQ-09`、`REQ-10`、退休 `R-04` 与 `R-06` 并标 `M-03` 为 `待审`]）。
- Cycle 7 未发现新的范围内或范围外缺陷。

## 下一步要达成的结果

- **目标步**：`M-03-S2`（实现并验证 `REQ-09` 与 `REQ-10`，完成 `R-04` 阶段 2 `ManagedWorker` Perceus 压测与 `R-06` PG Advisory Lock 双连接互斥 + `AXIOM_Q06_SNAPSHOT` 哈希零漂移实证，跑通完整 `bash scripts/ci.sh` 并将里程碑 `M-03` 标为 `待审`；本步不提前执行 `M-04` 的 `origin/axiom-v2-1` PR 合入）。
- **必须成立的不变量、输入范围与完成条件**：
  1. **强类型 `ExternalProcessCommand` 与无损 `Int64` 编解码（`REQ-09` / `D-09`）**：
     - 导出强类型 `ExternalProcessCommand`（含 `process_name`、`host_entity`、`record_id`、`attempt_fence : Int64`、`input : Json`）及 `from_json`、`from_outbox_entry`、`to_json`、`parse_external_process_command`；
     - `attempt_fence` 覆盖安全整数范围内兼容与超 `2^53 - 1`（如 `9007199254740993L`、`9223372036854775807L`）无损往返编解码；缺失或非法字段明确拒绝报错。
  2. **多 Topic 单条 SQL `WHERE topic IN (...)` `OutboxEngine`（`REQ-09` / `D-09`）**：
     - `OutboxEngine::claim_outbox_batch`、`claim_outbox_batch_in_tx` 与 `reclaim_expired_leases` 支持 `topics~ : Array[String]?`（与既有 `topic~ : String?` 互斥，同时传入报错；空数组零 SQL 返回空/`0L`；既有单 `topic~` 调用 100% 兼容）；
     - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）、`native` 与 `js` 上通过 SQL 语句数/语句形态拦截断言实证多 Topic 认领与租约回收均仅发**单条参数化 SQL `WHERE ... "topic" IN (...)`**（PostgreSQL 覆盖 `FOR UPDATE SKIP LOCKED` CTE）。
  3. **零环 `ManagedWorker`、PG Advisory Lock / SQLite 互斥与未注册 Topic 闭合自检（`REQ-09` / `D-09` / `R-04` 阶段 2 / `R-06`）**：
     - 在 `src/async_computations` 实现并在顶层 `@axiom` 门面重导出 `ManagedWorker`、`ManagedWorkerConfig`、`ManagedWorkerTickReport` 与 `ManagedRuntime::new_worker`；严格单向引用，零 Perceus 引用计数环；
     - 封装多 Topic Outbox 消费、ExternalProcess 处理器注册与自动 `ExternalProcessCommand` 解析 + `settle_external_process` + `ack_outbox`/`fail_outbox`（覆盖 `Applied`/`AlreadySettled`/`StaleAttemptIgnored`/`HostConditionUnsatisfied` 全部变体）、显式 `ignore_topic` 与 `verify_topic_closure()` 未注册 Topic 闭合自检（漏注册任何 Schema `OutboxSpec.topic` 或 `ExternalProcessSpec.outbox_topic` 时必须 Fail-Closed 报错）；
     - `poll_triggers_once` 在真实 PostgreSQL（`127.0.0.1:55439`）通过 `driver.try_acquire_advisory_lock` 实现多连接池并发互斥（以确定性同步握手验证仅一方排空、另一方跳过并报告 `triggers_skipped_due_to_lock=true`，异常路径无条件释放锁），在 SQLite 上实现进程内按命名空间互斥防并发重入；
     - 扩充 `src/perceus_stress_test.mbt` 覆盖 `ManagedWorker` 创建-轮询-结算-销毁全周期，原生 `--target native` 实测 200 vs 600 轮 RSS 零线性泄漏（为退休 `R-04` 提供实证）。
  4. **`EventPersistence::TransactionalAudit` 原生事务级批次审计回调（`REQ-10` / `D-10`）**：
     - 在 `src/runtime` 定义并导出 `AuditRecordDelta` 与 `TransactionalAuditContext`（实现 `RecordReader`，提供 `interaction_name`、`event_id`、`user_id`、`interaction_ctx`、`occurred_at_ms`、`isolation`、`deltas`，允许同事务 `create_fact`/`create_facts_batch` 写入独立审计表而不递归触发审计或开放 `NestedDispatch`）及 `Controller::register_transactional_audit_callback`；
     - 聚合规则过滤内部 `_InteractionEvent_`/`_DispatchIdempotency_` 行，按 `(record_name, record_id)` 首次出现顺序合并多帧变更（`Create+Update -> Create(None, final)`、`Create+Delete -> 净消除`、`Update+Update -> Update(first_old, final, union_keys)`、`Update+Delete -> Delete(first_old, None)`），并全量经 `@secret`/`SecretPii` 脱敏；
     - 注册回调后对带 `TransactionalAudit` 的单次 `dispatch` 与包含至少一个 `TransactionalAudit` 交互的 `run_in_business_transaction` 在 `Update` 自动保障完整首帧 `old_record`，于 `COMMIT` 前一次性触发回调（回调抛错则整体回滚，已回滚的 `SAVEPOINT` 变更不混入批次视图，非 `TransactionalAudit` 交互或事务失败回滚均不触发）。
  5. **门面同步、全量 `M-03` 待审门禁与检查点**：
     - 全部新增公共类型、Trait 与函数在 `src/facade.mbt` 同步重导出，执行 `moon info && moon fmt` 验证 `native`/`js` `.mbti` 零漂移零分叉；
     - 覆盖 `REQ-09`、`REQ-10` 全部正负控、SQL 语句数断言、PG Advisory Lock 双连接确定性并发握手及原生 Perceus 压测在 SQLite + PostgreSQL、`native` + `js` 与 `src/core` `wasm-gc` 100% 通过；
     - 完整 `bash scripts/ci.sh` 退出 `0`、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、零 `NestedDispatch` 违规、专业术语干净；将设计文档第 6 节 `M-03` 标为 `待审`，提交干净检查点并推送至 `origin axiom-v21-mealy-algebra-and-managed-runtime`，在验收记录末尾写入客观「工作者提案」与 `evidence/cycle-8/` 证据。
- **下一圈（Cycle 8）可二元判定的预期**：
  1. `REQ-09`（无损 `Int64` `ExternalProcessCommand` 含超 `2^53-1`、多 Topic 单条 SQL `WHERE topic IN (...)` 拦截断言、零环 `ManagedWorker` 含 `verify_topic_closure` 闭合自检、真实 PG Advisory Lock 双连接确定性互斥与异常释放锁、SQLite 互斥及原生 Perceus `ManagedWorker` 200 vs 600 轮 RSS 稳定）在 SQLite + PostgreSQL、`native` + `js` 正负控 100% 通过。
  2. `REQ-10`（`TransactionalAudit` 原生事务级批次审计回调：4 类多帧合并与净消除、`@secret`/`SecretPii` 脱敏、单次 `dispatch` 与 `run_in_business_transaction` 含 `SAVEPOINT` 回滚排除、同事务写审计表无递归/无 `NestedDispatch`、回调抛错整事务回滚、非 `TransactionalAudit` 不误触发）在 SQLite + PostgreSQL、`native` + `js` 正负控 100% 通过。
  3. 完整 `bash scripts/ci.sh` 退出 `0`（`native`/`js`/`core wasm-gc` 全绿、`.mbti` 零漂移零分叉、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、既有测试零删减），`M-03` 标为 `待审` 且具备退休 `R-04` 与 `R-06` 的充分证据。
- **预计投入**：工作者约 `28–35` 分钟，验收者约 `12–16` 分钟。

## 门禁

- **当前应红（完成 `M-03-S2` 应转绿）**：
  - `ExternalProcessCommand` 无损 `Int64`（含超 `2^53-1`）编解码与非法输入拒绝；
  - `OutboxEngine` 多 Topic 单条 SQL `WHERE topic IN (...)` 批量认领与过期租约回收（含与 `topic~` 互斥与空数组负控）；
  - `ManagedWorker` 多 Topic 轮询、ExternalProcess 自动结算、未注册 Topic `verify_topic_closure` Fail-Closed 自检、真实 PG Advisory Lock 双连接确定性互斥与异常释放、SQLite 互斥与原生 Perceus 200 vs 600 轮压测；
  - `EventPersistence::TransactionalAudit` 原生事务级批次审计回调（首帧 `old_record` + 终帧 `record` 聚合、`@secret`/`SecretPii` 脱敏、单次 `dispatch` 与 `run_in_business_transaction` `SAVEPOINT` 隔离与回滚安全）。
- **不得退化（完成 `M-03-S2` 须保持全绿）**：
  - 完整 `bash scripts/ci.sh`（`moon fmt --check`、`moon info` native/js `.mbti` 零漂移零分叉、三目标 `moon check --deny-warn`、`src/core` `wasm-gc` 测试、`native` 与 `js` 全量测试含 `M-01`、`M-02`、`M-03-S1` 及既有回归）；
  - `AXIOM_Q06_SNAPSHOT` 三项哈希与基线（`v1=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）逐字符一致。

## 工作者提案

- **目标步与代码检查点**：`M-03-S2`；代码检查点提交 `881169afe3bfcf5f2b1ea88b0887aee90dddc5fc`；已将设计文档第 6 节里程碑 `M-03` 标为 `待审`。
- **本步修改与交付文件清单**（17 个文件，均位于 `src/`）：
  - `REQ-09` / `D-09` / `R-06`：
    - `src/async_computations/external_process.mbt`（新增 `ExternalProcessCommand` 结构体、`new`、`to_json`、`from_json`、`from_outbox_entry`、`parse_external_process_command`，含安全整数范围兼容与超 `2^53 - 1` 无损 `Int64` 编解码；更新 `build_external_process_command_payload_json`）
    - `src/async_computations/outbox.mbt`（`claim_outbox_batch_in_tx`、`claim_outbox_batch`、`reclaim_expired_leases` 新增 `topics~ : Array[String]?`，与 `topic~` 互斥，空数组零 SQL 返回，非空编译为单条参数化 SQL `WHERE ... "topic" IN (...)` 覆盖 PG `FOR UPDATE SKIP LOCKED` CTE 与 SQLite 单条 `UPDATE ... WHERE "id" IN (SELECT ...) RETURNING ...`）
    - `src/async_computations/managed_worker.mbt`（新增零环 `ManagedWorker`、`ManagedWorkerConfig`、`ManagedWorkerTickReport`，含 `register_outbox_handler`、`register_external_process_handler`、`ignore_topic`、`unregistered_topics`、`verify_topic_closure`、`registered_topics`、`poll_outbox_once`、`poll_triggers_once` [PG `try_acquire_advisory_lock` + SQLite 互斥与异常 `errdefer` 释放]、`tick_once`）
    - `src/async_computations/moon.pkg`（添加 `"moonbitlang/core/async"` 主导入用于 `errdefer` 取消保护）
    - `src/async_computations/v21_managed_worker_and_multi_topic_test.mbt`（新增 6 项测试：无损 `Int64` 编解码与负控、SQLite/PG 单条 SQL 拦截断言与超 `2^53 - 1` 端到端、Topic 闭合自检与 4 类 `SettleOutcome` 结算、SQLite/PG 双连接池确定性握手互斥与异常释放锁）
    - `src/async_computations/pkg.generated.mbti`
  - `REQ-10` / `D-10`：
    - `src/runtime/audit.mbt`（新增 `AuditRecordDelta`、`TransactionalAuditContext` [实现 `RecordReader`、同事务 `create_fact`/`create_facts_batch` 无递归、显式拒收 `NestedDispatch`]、`Controller::register_transactional_audit_callback`、4 类多帧合并/净消除与内部表过滤、`@secret`/`SecretPii` 脱敏及提交前调用内核）
    - `src/runtime/protocol.mbt`、`src/runtime/compliance.mbt`、`src/runtime/controller.mbt`、`src/runtime/business_transaction.mbt`（注册回调时为 `TransactionalAudit` 单次 `dispatch` 与 `BusinessTransactionScope` 升级 `FullSnapshot`、接入提交前一次性批次审计及 `with_savepoint` 水位截断与回滚安全）
    - `src/runtime/v21_transactional_audit_test.mbt`（新增 3 项测试：SQLite/PG 单次 `dispatch` 与 `run_in_business_transaction` + `SAVEPOINT`/`Continue`/回调失败回滚/脱敏/非 `TransactionalAudit` 静默）
    - `src/runtime/pkg.generated.mbti`
  - 根包门面与 Perceus 压测（`R-04` 阶段 2）：
    - `src/facade.mbt`、`src/pkg.generated.mbti`（重导出 `AuditRecordDelta`、`TransactionalAuditContext`、`ExternalProcessCommand`、`parse_external_process_command`、`ManagedWorker`、`ManagedWorkerConfig`、`ManagedWorkerTickReport` 及新增 `ManagedRuntime::new_worker`）
    - `src/v21_managed_worker_and_audit_facade_test.mbt`（新增 1 项根包 `@axiom` 门面 SQLite + PG 端到端测试）
    - `src/perceus_stress_test.mbt`（新增 1 项原生 Perceus `ManagedWorker` + `TransactionalAudit` 压测）
- **实际投入**：约 30 分钟。
- **执行的验证命令、退出码与证据位置**：
  - `moon info && moon fmt` -> 退出码 `0`（接口差异见 `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-8/mbti_diff.txt`）
  - `AXIOM_PERCEUS_ITERS=200 /usr/bin/time -l moon test --target native ./src --filter "*ManagedWorker and TransactionalAudit zero-cycle*"` -> 退出码 `0`（`1/1`，`max RSS = 18,169,856 B`，`peak footprint = 9,781,800 B`）
  - `AXIOM_PERCEUS_ITERS=600 /usr/bin/time -l moon test --target native ./src --filter "*ManagedWorker and TransactionalAudit zero-cycle*"` -> 退出码 `0`（`1/1`，`max RSS = 18,251,776 B` [`+80 KiB`]，`peak footprint = 9,847,312 B` [`+64 KiB`]；原始输出见 `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-8/perceus_managed_worker_rss.txt`）
  - `bash scripts/ci.sh`（于检查点 `881169a` 上运行） -> 退出码 `0`（耗时 `2m25s`：`moon fmt --check` 通过；`moon info` native/js `.mbti` 零漂移零分叉通过；三目标 `moon check --deny-warn` 通过；`wasm-gc` `58/58`、`native` `582/582`、`js` `581/581` 全绿；`AXIOM_Q06_SNAPSHOT` 三项哈希 `v1=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf` 与基线逐字符一致；完整日志见 `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-8/ci_full_run.txt`）
- **进度量本步实测值**：候选 `剩余未闭合编号要求数(down) = 2`（对应 `REQ-09`、`REQ-10` 交付并就绪，待验收者独立判定并核验退休 `R-04` 与 `R-06`）。
- **下一步请求**：请 Cycle 8 独立验收者复验检查点 `881169afe3bfcf5f2b1ea88b0887aee90dddc5fc` 与 `M-03` 全量待审门禁；若通过，将 `M-03` 标为 `已完成`、退休 `R-04` 与 `R-06` 并推进至 `M-04-S1`。
- **向主 agent 提过的问题及回答**：无。
