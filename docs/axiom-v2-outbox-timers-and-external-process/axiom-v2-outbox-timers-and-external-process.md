```text
status: 已完成
design-round: 0/3
cycle: 8/6
current-milestone: M-04
milestones: 4/4
risks: 6/6
progress: managed_effects_contracts_missing(down): 25, 13, 11, 10, 9, 8, 4, 1, 0
reentries: 0
next-step: 无（全部里程碑已完成，等待主 agent 写终止总结、合入记录并执行队列接力）
```

# Axiom v2 同事务 Outbox、持久化定时触发队列与声明式 ExternalProcess 端口引擎（Q-04）设计文档

## 1. 背景与基线

- **Git 基线与工作树状态**：
  - 隔离工作树：`/Users/camus/Work/fluxionlab/axiom-v2-outbox-timers-and-external-process`，分支 `axiom-v2-outbox-timers-and-external-process`；
  - 基线提交：`ecd1576ceb9defc57b5d690004c0fdc79eaa5155`（工作树干净，见 `evidence/d0/e01_baseline_inventory.txt`）；
  - 基线门禁：`bash scripts/ci.sh` 一次全绿（耗时 `2m19s`：`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 348/348`、`js 348/348`）；
  - `src/async_computations` 既有单包测试：`12/12` 通过（`native 3.57s`、`js 3.19s`）。
- **已就绪的冻结上游契约（严格只读）**：
  - `src/core`（`ports.mbt`、`compile.mbt`、`compiler_passes.mbt`）：已完备定义并静态校验 `OutboxSpec`、`ScheduledTriggerSpec`、`ExternalProcessSpec`、`FieldPatchSpec` / `FieldPatchExpr`（10 变体）、`ScalarExpr`（17 变体）；`CompiledSchemaPlan` Pass 1 已将 `OutboxSpec` 与 `ExternalProcessSpec` 纳入事件活跃度根，Pass 3 已为其汇总 `live_old_columns` / `requires_full_old_record_snapshot`，Pass 4 已产出 `redacted_secret_columns` 与 `pii_bindings`。
  - `src/runtime`（`protocol.mbt`、`controller.mbt`、`compliance.mbt`）：已提供两阶段无递归同事务 `RuntimeHook`（`on_setup`、`after_propagation_before_finalize`、`before_commit`、`after_commit`、`on_schedule_timer`、`requires_full_old_record`）、`PiiErasureHook`、`Controller::run_in_retryable_framework_transaction`、`Controller::propagate_mutations_in_tx`、`Controller::notify_before_commit_in_tx`、`Controller::notify_after_commit` 与 `Controller::initialize_scheduler_only`。
  - `src/storage`（`pkg.generated.mbti`）：已提供 `ERStorage::find_one_in_tx(..., for_update=true)`、`compare_and_set_record_in_tx`、`update_in_tx`、`eval_local_match_exp_bool`、`bool_exp_to_match_exp`、`get_global_value_in_tx` / `set_global_value_in_tx`。
  - `src/driver`（`pkg.generated.mbti`）：PostgreSQL 隔离容器 `axiom-pg-test`（`127.0.0.1:55439`）经实验 `E-02` 实测确认支持单条原子 `WITH candidates AS (... LIMIT $n FOR UPDATE SKIP LOCKED) UPDATE ... FROM candidates ... RETURNING ...` CTE（`23.0ms`，见 `evidence/d0/e02_dialect_and_contract_slice.txt`）。
- **独占写边界约束**：本任务与 `Q-03` 在隔离 worktree 并行，产品代码改动严格限定于 `src/async_computations/**`（流程与证据文档限定于 `docs/axiom-v2-outbox-timers-and-external-process/**`），严禁修改其它子包或根包 `src/`。

## 2. 目标与完成定义

| 编号 | 对应要求 | 确立方式 |
|---|---|---|
| 核心目标 1 / `REQ-01`、`REQ-02`、`REQ-03` | 同事务 `_Outbox_`、公开 DDL、多副本并发消费与 `@secret`/`@pii` 擦除 | 契约 `C-01`（公开符号与 DDL 检查 + SQLite/PG 双库同事务原子性/回滚、`SKIP LOCKED` 多连接零重复认领、退避/死信/重放/租约回收、`@secret` 零泄露与 `PiiErasureHook` 擦除/假名化测试 + `git diff --name-only` 目录守卫） |
| 核心目标 2 / `REQ-01`、`REQ-04`、`REQ-05` | 持久化 `_ScheduledTrigger_`、公开 DDL、`RealTime` 定时器与 `drain_due_triggers` | 契约 `C-02`（公开符号与 DDL 检查 + `ScheduledTriggerSpec` 与 `on_schedule_timer` 同事务注册/刷新/取消、`generation_fence` 过期跳过 `StaleFenceSkipped`、多副本并发 `drain_due_triggers` 零双触发、配额超时释放下游传播与 `RealTime` 精准重算双库测试） |
| 核心目标 3 / `REQ-06`、`REQ-07`、`REQ-08` | `ExternalProcessEngine` 两阶段围栏触发、`settle_external_process` 幂等结算、并发/模糊测试与 PR 合入 `main` | 契约 `C-03`（Phase 1 `attempt_fence` 自增与 `after_dispatch`/幂等可见性、Phase 2 同事务 Outbox+超时注册、`settle_external_process` 5 种 outcome 与 `StaleAttemptIgnored`/`AlreadySettled` 零副作用幂等、PG 多连接僵尸写回竞争测试、`managed_effects_generative_fuzz` 6 类坏真值注入自检 + 双后端 150 种子零失败 + `bash scripts/ci.sh` 全绿 + `origin/main` 干净克隆复验） |

**完成定义**：全部核心目标契约（`C-01`、`C-02`、`C-03`）通过且残余缺陷为 `0`，全部风险（`R-01..R-06`）退休，全部里程碑（`M-01..M-04`）在干净克隆（含最终里程碑 `origin/main` 干净克隆）上独立验收为 `已完成`。

## 3. 决定登记

- **D-01（三引擎零环分层与顶层统一入口）**：在 `src/async_computations/` 新增三个独立、可组合、严格无引用环（绝不持有 `@runtime.Controller`）的引擎类型：`OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine`，各自提供 `::new(schema, clock?)` 与 `::attach(controller)`，同时导出顶层 `drain_due_triggers` 与 `settle_external_process`（直接基于 `controller.schema` 委托至唯一权威实现）。
  - *理由*：满足 Perceus Native 无环纪律，与 `Q-06` 顶层 `@axiom` 重导出清单完全对齐，且三个引擎各自负责不相交的表写入归属（`OutboxEngine` 仅处理 `schema.outboxes`；`ExternalProcessEngine` 仅处理 `schema.external_processes` 命令与超时；`ScheduledTriggerEngine` 仅处理 `schema.scheduled_triggers` 与 `on_schedule_timer`），杜绝重复写入。
  - *证据*：`src/runtime/pkg.generated.mbti`（`Controller` 持有 `Array[&RuntimeHook]`）、`docs/axiom-v2-architecture/axiom-v2-architecture.md` `Q-04`/`Q-06`。
  - *被否方案*：合并为单一巨型引擎或让引擎反向持有 `Controller` 引用（前者破坏 `Q-06` 门面类型契约，后者在 Native Perceus RC 下造成永久内存泄漏环）。
  - *错了的返工后果*：若接口形态与 `Q-05`/`Q-06` 不符，将导致 `Q-06` 无法直接重导出，需修改全部测试与门面。
- **D-02（公开表名常量与幂等 DDL 生成器契约）**：公开导出 `outbox_table_name = "_Outbox_"`、`scheduled_trigger_table_name = "_ScheduledTrigger_"`、`compile_outbox_ddl(SchemaDialect) -> Array[String]`、`compile_scheduled_trigger_ddl(SchemaDialect) -> Array[String]`；所有索引名经 `bounded_async_index_name` 保证不超过 `schema_dialect.max_identifier_length`（PostgreSQL 63 字节）。所有引擎 `on_setup` 统一调用这两组函数建表建索引。
  - *理由*：单一 DDL 权威源，供 `Q-05` `src/migration/` 直接引用自省，零 SQL 副本漂移。
  - *证据*：`src/async_computations/ddl.mbt`、`docs/axiom-v2-architecture/axiom-v2-architecture.md` `Q-04`/`Q-05`。
  - *被否方案*：在 `on_setup` 内联拼接 DDL（会导致 `Q-05` 被迫复制硬编码 SQL）。
  - *错了的返工后果*：`Q-05` 迁移目录自省与运行时建表结构漂移。
- **D-03（方言感知并发认领协议与 `requires_full_old_record => false`）**：
  - PostgreSQL（`DriverCapability::supports_for_update_skip_locked == true`）在 `claim_outbox_batch` 与 `drain_due_triggers` 认领阶段统一使用单条原子 CTE `WITH candidates AS (SELECT "id" FROM ... WHERE ... ORDER BY ... LIMIT $n FOR UPDATE SKIP LOCKED) UPDATE ... FROM candidates WHERE ... RETURNING ...`；
  - SQLite 使用事务内选择候选 + 条件 CAS `UPDATE ... WHERE "id" = ? AND ((status='pending' AND available_at_ms <= ?) OR (status='leased' AND lease_expires_at_ms <= ?)) RETURNING *`；
  - `OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine` 均显式覆写 `RuntimeHook::requires_full_old_record(_self, _record_name) => false`。
  - *理由*：实验 `E-02` 已在真实 PostgreSQL 18 上验证 CTE 原子性；`CompiledSchemaPlan` Pass 3 已静态登记所有 `OutboxSpec` / `ScheduledTriggerSpec` / `ExternalProcessSpec` 所需 `live_old_columns`，返回 `false` 可保护 `Q-02` `PlanDriven` 盲集合 `UPDATE` 零写前 `SELECT` 优化不被默认 `true` 意外关闭。
  - *证据*：`evidence/d0/e02_dialect_and_contract_slice.txt`、`src/core/compiler_passes.mbt:2367-2446`、`src/runtime/protocol.mbt:835-837`。
  - *被否方案*：使用默认 `requires_full_old_record => true` 或应用层轮询加锁（前者破坏盲更新性能契约，后者违反 `SKIP LOCKED` 非阻塞要求）。
  - *错了的返工后果*：高并发下重复认领或阻塞锁竞争，且全仓更新路径退化为全行写前读。
- **D-04（Phase 1 → Phase 2 同事务暂存协议与时间源解析）**：
  - `ExternalProcessEngine::after_propagation_before_finalize(ctx, snapshot_events)` 在 Phase 1 读取匹配 `ExternalProcessSpec` 的宿主记录，按 `(process_name, record_id)` 去重合并同事务最早 `old_record` 与最新 `record`，仅在合法触发（Create 满足触发态/条件、Update 新进入触发态/条件，或显式命中 `trigger_interaction_names` 重试）时通过 `ctx.storage.update_in_tx` 递增 `attempt_fence_property`（`current + 1L`），将待发 Outbox 命令与超时计划按 `ctx.tx.tx_id()` 暂存在有界内存映射中，并返回更新事件触发单次非重入下游传播；
  - `ExternalProcessEngine::before_commit(tx, events)` 在 Phase 2 消费并移除 `tx.tx_id()` 对应暂存项，同事务插入 `_Outbox_` 命令、作废旧 `attempt_fence` 的待触发超时并在 `timeout_ms` 非空时插入绑定新 `attempt_fence` 的 `_ScheduledTrigger_` 行；对未触发新 attempt 但离开触发态或被删除的宿主，同事务取消其活跃超时；
  - 同理，三个引擎在 Phase 1 记录 `tx_id -> ctx.now_ms` 供 Phase 2 `before_commit` 读取（并在 `before_commit` 直接被 `recompute_time_dependent` 等路径调用时回退到构造注入的 `clock.now_ms()`），并对暂存映射按容量阈值清理防止回滚事务残留。
  - *理由*：精确适配冻结的 `RuntimeHook` 签名（Phase 1 携带 `ctx.storage` 与 `ctx.now_ms`，Phase 2 仅携带 `(tx, events)`），确保 `after_dispatch` 与幂等缓存立即观察到最新 `attempt_fence`，且事务回滚或 40001 重试换 `tx_id` 时零跨事务串扰。
  - *证据*：`src/runtime/controller.mbt:1854-1899, 2389-2392, 3190-3194`。
  - *被否方案*：在 Phase 1 就写入 `_Outbox_`（违反“幂等封存后、`before_commit` 最终提交前写入信箱”契约）或修改 `RuntimeHook::before_commit` 签名（违反独占写边界）。
  - *错了的返工后果*：触发死循环、`after_dispatch` 读到旧围栏，或事务重试后写入过期命令。
- **D-05（`_ScheduledTrigger_` 统一三源建模与唯一键策略）**：
  - `_ScheduledTrigger_` 表用 `trigger_kind` 区分三类触发器：`"spec"`（`ScheduledTriggerSpec`）、`"realtime"`（`RuntimeHook::on_schedule_timer`）、`"external_process_timeout"`（`ExternalProcessSpec.timeout_ms`）；
  - `trigger_key TEXT NOT NULL UNIQUE`：`"spec"` 用 `"spec:" + spec.name + ":" + record_id`，`"realtime"` 直接沿用 `request.trigger_key`，`"external_process_timeout"` 用 `"extproc:" + proc.name + ":" + record_id + ":" + fence.to_string()`（新 attempt 触发或结单时同事务取消同 `(proc.name, record_id)` 其余活跃超时行）。
  - *理由*：对 `ScheduledTriggerSpec` 与 `RealTime` 天然支持 `ON CONFLICT ("trigger_key") DO UPDATE` 幂等刷新截止期不膨胀；对 `ExternalProcess` 保留每代 attempt 超时行独立可观测状态（旧代明确标为 `cancelled`），同时在 `drain_due_triggers` 二次校验 `generation_fence` 防并发抢占误触发。
  - *证据*：`src/runtime/pkg.generated.mbti:660-669`、`src/core/ports.mbt:84-142`。
  - *被否方案*：所有类型混用不可取消覆盖键（会丢失旧 attempt 超时被作废的可观测审计轨迹）或允许无限重复 pending 行（高频刷新会导致触发器表膨胀）。
  - *错了的返工后果*：重复触发或旧 attempt 超时误杀新 attempt。
- **D-06（`ExternalProcess` 终态幂等封存与零额外系统表）**：
  - `settle_external_process` 在 `controller.run_in_retryable_framework_transaction` 单一事务内先 `FOR UPDATE` 锁定宿主行：
    1. 宿主不存在 → 返回 `SettleOutcome::HostNotFound`；
    2. `attempt_fence <= 0` 或 `attempt_fence != current_fence` → 零副作用返回 `SettleOutcome::StaleAttemptIgnored`；
    3. 核对 `_RealDictionary_` 中同事务记录的 `"__axiom_ep_settled__:" + proc.name + ":" + record_id`（格式 `"<fence>:<outcome_kind>"`）以及宿主 `state_property`（若配置）是否已离开发起/运行态：若当前 `attempt_fence` 已终态结单（或重复 `Started`），零副作用返回 `SettleOutcome::AlreadySettled`；
    4. 否则完整求值对应 `on_started / on_completed / on_failed / on_cancelled / on_expired` 补丁，通过 `storage.compare_and_set_record_in_tx(..., expected_fence=Some((proc.attempt_fence_property, Int(attempt_fence))))` 原子落库（若 `FenceMismatch` 仍返回 `StaleAttemptIgnored`），终态时同事务写入 `_RealDictionary_` 封存键并取消该 `(proc.name, record_id, attempt_fence)` 的活跃超时触发器，调用 `controller.propagate_mutations_in_tx(tx, events, run_before_commit=true)` 传播下游计算与级联 `_Outbox_`，提交后调用 `controller.notify_after_commit`，返回 `SettleOutcome::Applied`。
  - *理由*：复刻 `RealTimeHandle` 成熟的 `_RealDictionary_` 同事务内部状态模式，既无需新增未在 `Q-05` 规划中的第三张系统表，又能在 `state_property == None` 或 `_Outbox_` 清理后依然 100% 精准区分 `AlreadySettled` 与 `StaleAttemptIgnored` 且随主事务原子回滚。
  - *证据*：`src/computations/real_time.mbt:6, 75-82`、`src/storage/pkg.generated.mbti:238, 270-276`。
  - *被否方案*：仅凭 `state_property` 猜测是否已结单（`state_property == None` 时失效）或另建第三张 `_ExternalProcessAttempt_` 表（增加 `Q-05` 迁移自省未约定负担）。
  - *错了的返工后果*：重复回调重复执行 `IncrementInt` / `AddDecimal` 补丁导致账本双扣或状态回退。
- **D-07（`@secret` 强制脱敏与 `@pii` 跨 `_Outbox_` 擦除/假名化协议）**：
  - 写入 `_Outbox_` 前依据 `schema.plan().find_record_plan(source_record)` 的 `redacted_secret_columns`（及交互载荷 `redacted_payload_items`）递归剥离 `record`、`old_record` 与 `input_projection` 中的敏感列，并从 `pii_bindings` 提取归属主体引用列表存入 `subject_refs_json`；
  - `OutboxEngine` 实现 `@runtime.PiiErasureHook::on_erase_subject(tx, subject_kind, subject_id, mode)`：按 `subject_refs_json`、`source_record/record_id` 精确匹配及边界安全文本匹配定位相关 `_Outbox_` 行；`Erase` 模式在同事务内删除匹配行返回删除数，`Pseudonymize(token)` 模式同事务替换载荷中的 PII 字段与主体标识并更新 `subject_refs_json` 返回更新行数。
  - *理由*：严格对齐 `Controller::erase_subject` 事务内 `notify_pii_erasure_hooks_in_tx` 协议，确保 `@secret` 永不落信箱、`@pii` 跨主表与信箱表原子擦除。
  - *证据*：`src/runtime/compliance.mbt:1596-1605`、`src/core/pkg.generated.mbti:924-932`。
  - *被否方案*：在消费端才脱敏或把 PII 擦除放在事务外异步执行（违反静态安全底线与原子性要求）。
  - *错了的返工后果*：敏感密钥落盘泄露或 GDPR 擦除后 `_Outbox_` 残留个人数据。
- **D-08（纯无环 `FieldPatchExpr` & `ScalarExpr` 完整求值器）**：在 `src/async_computations/` 内实现纯函数求值器，完整覆盖 `@core.FieldPatchExpr` 全部 10 个变体（含 `OutcomePath`、`HostField`、`EventPath`、`NowMs`、`IncrementInt`、`AddDecimal`、`Scalar`）与 `@core.ScalarExpr` 全部 17 个变体（含 `@core.DecimalValue` 精确加减乘除与按目标列 `(precision, scale)` 缩放），零占位存根。
  - *理由*：保障 `ScheduledTriggerSpec.on_due_patches` 与 `ExternalProcessSpec.on_*` 支持复杂账本/配额/状态多列归约（如 `Decimal` 预留退回、重试计数递增、时间戳记录）。
  - *证据*：`src/core/ports.mbt:5-16`、`src/core/pkg.generated.mbti:349-372, 1036-1054`。
  - *被否方案*：仅支持 `Literal` 常量赋值（无法承载 `Mesh` 账本与重试计数补丁）。
  - *错了的返工后果*：复杂补丁在运行期报 `Unsupported`，引发后续里程碑返工。
- **D-09（`drain_due_triggers` 对 `RealTime` 与 `now_ms` 参数的时间一致性）**：当 `drain_due_triggers(controller, now_ms?, limit?)` 触发 `"realtime"` 类型触发器时，设 `effective_now_ms = now_ms.unwrap_or(controller.now_ms())`：若 `effective_now_ms == controller.now_ms()`，构造带 `now_ms` 与触发元数据的 `_ClockTick_` 事件经 `controller.propagate_mutations_in_tx(tx, tx_events, run_before_commit=false)` + `controller.notify_before_commit_in_tx(tx, derived_events)` 执行；若显式传入了不同于 `controller.clock` 的 `now_ms`，使用 `controller.initialize_scheduler_only()` 的 `sched.propagate(controller.storage, tx, effective_now_ms, tx_events, ...)` 传入 `effective_now_ms` 并执行 `controller.notify_before_commit_in_tx(tx, derived_events)`，确保 `RealTimeHandle::is_host_due` 精确使用 `effective_now_ms` 并正确触发下次 `on_schedule_timer` 注册。
  - *理由*：兼容用户使用 `ManualClock` 推进或直接传入 `now_ms=Some(...)` 两种调用习惯，零越界修改 `src/runtime/`。
  - *证据*：`src/runtime/controller.mbt:891-896, 928-959, 995-1039`、`src/computations/real_time.mbt:137-187`。
  - *被否方案*：忽略显式 `now_ms` 参数（导致传入 `now_ms=Some(future)` 时 `RealTimeHandle` 误判未到期）。
  - *错了的返工后果*：`RealTime` 定时触发器在显式 `now_ms` 模式下无法推进重算。
- **D-10（`fail_outbox` 重试计数与指数退避语义）**：`OutboxSpec.max_retries` 表示允许的重试次数（`max_retries = 0` 时首次 `fail_outbox` 即 `attempts = 1 > 0` 直接进入 `DeadLetter`；`max_retries = N` 时第 `1..N` 次失败回置 `Pending` 并按 `delay = retry_backoff_ms * 2^(attempts - 1)` 封顶防溢出计算 `available_at_ms = now_ms + delay`，第 `N + 1` 次失败自动转入 `DeadLetter` 并保留 `last_error`）；`replay_dead_letter` 将 `DeadLetter` 行重置为 `Pending`、`attempts = 0`、`available_at_ms = now_ms`、`lease_owner = NULL`、`lease_expires_at_ms = NULL`。
  - *理由*：与 `OutboxSpec::new(max_retries=5, retry_backoff_ms=1000L)` 语义一致，边界 `max_retries = 0` 行为明确无歧义。
  - *证据*：`src/core/ports.mbt:53-65`、`src/core/compile.mbt:1273-1290`。
  - *被否方案*：固定线性延迟或把 `max_retries = 0` 视为无限重试（后者违反背压与死信契约）。
  - *错了的返工后果*：死信边界测试失败或整数位移溢出。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖决定 | 消除方式与归属里程碑 | 状态 |
|---|---|---|---|---|
| R-01 | PostgreSQL 18 隔离容器是否支持 `WITH candidates AS (... FOR UPDATE SKIP LOCKED) UPDATE ... RETURNING` 原子认领 CTE | D-03 | 立项期实验 `E-02` 在 `127.0.0.1:55439` 实测通过（`23.0ms`，见 `evidence/d0/e02_dialect_and_contract_slice.txt`） | **已退休** |
| R-02 | `src/runtime` 冻结两阶段 `RuntimeHook` 与 `requires_full_old_record` 是否足以在不改 `src/runtime/` 的前提下支持 `ExternalProcess` 围栏自增、Outbox 写入与 `PlanDriven` 盲更新 | D-03、D-04 | 立项期源码核验 `src/runtime/controller.mbt`、`src/runtime/protocol.mbt`、`src/core/compiler_passes.mbt` 确认全部钩子与调用序完整就绪 | **已退休** |
| R-03 | PostgreSQL 多连接高并发 `claim_outbox_batch` 与 `drain_due_triggers` 下 `SKIP LOCKED` 是否在 `native` 与 `js` 双后端均零重复认领、零死锁且过期租约可正确回收 | D-03、D-05 | Cycle 1（Outbox 侧：真实 PG 10 连接池 8 并发 40 项 + 6 并发租约抢占）与 Cycle 5（Timer 侧：真实 PG 10 连接池 8 并发 40 项 `drain_due_triggers` + 6 并发 12 项租约回收 + `BUG-M02-01..06` 全部结构性闭合，双后端 `native`+`js` 干净克隆全绿）均已验证消除 | **已退休** |
| R-04 | `ExternalProcess` 与宿主 `RecordStateMachine` 协同管辖 `state_property` 时，在 `Controller::dispatch` 事务内 Phase 1 自增 `attempt_fence` 与 `settle_external_process` / `drain_due_triggers` 并发写回是否可能触发 `DerivedFieldGuard` 误拦截或串代污染 | D-04、D-06 | Cycle 6–7 已在 SQLite 与真实 PG（`native` + `js` 干净克隆）完成 `RecordStateMachine` + `ExternalProcess` 联合协同（静态与动态 `on_started`、跨代围栏隔离、非本地 `trigger_match`、SAVEPOINT 回滚）及 10 连接池 5 组多连接并发竞争压测，闭合 `BUG-M03-01`，零 `DerivedFieldGuard` 误拦截且零串代污染 | **已退休** |
| R-05 | `Controller::erase_subject` 触发 `PiiErasureHook` 时，`_Outbox_` 中 JSON 序列化后的嵌套主体标识与 `@pii` 列在 `Erase` / `Pseudonymize` 两种模式下是否无误伤且无残留 | D-07 | Cycle 1 已在 SQLite 与真实 PG（`native` + `js`）验证前缀重叠主体（`"u1"`/`"u10"`、`"u2"`/`"u20"`）、`N-01` 事务内 `before_commit` 防重插、多跳 `post.author.id`、关系 `source.id` 与非 BMP Unicode 假名化，目标主体 0 残留且无关主体 100% 完好 | **已退休** |
| R-06 | `managed_effects_generative_fuzz` 的 150 种子在 `native` 与 `js` 双后端运行耗时是否可控，且独立指称参考状态机是否对 6 类坏真值故障 100% 敏感 | D-04、D-06、D-10 | Cycle 8 在 `origin/main`（`5971989`）干净克隆实测通过：7 类坏真值故障在 SQLite 与真实 PG 100% 捕获且通过 2 项真实生产源码变异对抗校验（`external_process.mbt` 围栏绕过 `seed=1 step=34` 捕获、`outbox.mbt` `@secret` 脱敏绕过 `seed=1 step=1` 捕获）；`150` 种子双后端全绿且耗时可控（`native 43/43` `45.36s`、`js 43/43` `34.28s`），完整 `bash scripts/ci.sh` `179.44s` 全绿 | **已退休** |

## 5. 验收契约

### 契约 C-01（核心目标 1：同事务 `_Outbox_` 持久化信箱、并发消费与 `@secret`/`@pii` 合规）
- **人口权威来源**：① `src/async_computations/pkg.generated.mbti` 全部公开符号清单（10 项核心符号）；② `Schema::outboxes` 全部 `OutboxSpec` 组合维度（交互事件、实体/关系 `Create/Update/Delete`、`match_exp`、`payload_fields`、`include_old_record`、`@secret`、`@pii`）；③ `git diff --name-only origin/main...HEAD` 改动文件全集。
- **信任基**：MoonBit 1.0 编译器（`moon check --deny-warn`）、SQLite 与 PostgreSQL 18 事务原子性与 `FOR UPDATE SKIP LOCKED` 文档语义、仓库门禁 `bash scripts/ci.sh`。
- **未知即失败**：任何缺失符号、未知 `OutboxStatus` 数据库编码、未匹配目录白名单的改动文件或未分类错误一律判失败。
- **残余容忍**：`0`（同事务零双写丢失与回滚零脏行、并发零重复认领、`@secret` 零泄露、`@pii` 擦除零残留、独占写边界零越界）。
- **资格化方式**：正向验证（SQLite + PG 双库、native + js 双后端端到端契约与多连接并发测试）+ 负向验证（主事务中途抛错回滚断言 0 行、过期 Worker `ack_outbox` 被拒、超出 `max_retries` 自动进入 `DeadLetter`、越界文件目录守卫）。
- **立项真实切片运行**（证据：`evidence/d0/e02_dialect_and_contract_slice.txt`）：样本数 `10` 项，`pass=0, fail=10, unknown=0`，切片检查耗时 `0.02ms`；单包基线测试单位成本 `~3.4s / 目标`（中位 `3.38s`），全仓 `ci.sh` `139s`（实测 `2m19s`）。

### 契约 C-02（核心目标 2：持久化定时触发队列 `_ScheduledTrigger_` 与 `drain_due_triggers`）
- **人口权威来源**：① `src/async_computations/pkg.generated.mbti` 定时触发公开符号清单（7 项核心符号）；② 三类触发器全集（`ScheduledTriggerSpec`、`RealTime`/`on_schedule_timer`、`ExternalProcess` 超时）及其全部状态迁移（`Pending`、`Leased`、`Fired`、`Cancelled`、`StaleFenceSkipped`、`DeadLetter`）。
- **信任基**：同 C-01，加上 `Controller::now_ms` / `ManualClock` 确定性时钟语义。
- **未知即失败**：任何未知 `ScheduledTriggerStatus` / 触发器类型字符串或未实现 `FieldPatchExpr` / `ScalarExpr` 变体一律判失败。
- **残余容忍**：`0`（过期 `generation_fence` 零误触发、多副本并发 `drain_due_triggers` 零双触发、提前离态/删记录零孤儿触发、事务回滚零脏触发行）。
- **资格化方式**：正向验证（三类触发器双库双后端端到端演进 + 下游 `Summation`/配额释放增量传播）+ 负向验证（过期围栏返回 `StaleFenceSkipped` 零副作用、未到期触发不被认领、主事务回滚触发行回滚）。
- **立项真实切片运行**（证据：`evidence/d0/e02_dialect_and_contract_slice.txt`）：样本数 `7` 项，`pass=0, fail=7, unknown=0`，切片检查耗时 `0.01ms`。

### 契约 C-03（核心目标 3：`ExternalProcess` 代际围栏运行时、并发/模糊测试与 `main` 合入）
- **人口权威来源**：① `src/async_computations/pkg.generated.mbti` 与 `src/async_computations/*_test.mbt` 外部过程及模糊/并发套件清单（8 项核心契约项）；② `ExternalProcessOutcome` 全部 5 种变体（`Started`、`Completed`、`Failed`、`Cancelled`、`Expired`）与 `SettleOutcome` 全部分支；③ 确定性 `mulberry32` 生成式模糊测试人口（常驻 CI `40` 种子、扩展验收 `>= 150` 种子，每种子 `30..60` 步随机交错操作）。
- **信任基**：同 C-01，加上独立指称参考状态机预言机（须先通过 6 类坏真值故障注入自检全部变红）。
- **未知即失败**：参考预言机与真实数据库（SQLite/PG）在任意步骤出现字段、围栏、Outbox 或触发器状态差异，或任意坏真值注入未被拦截，一律判失败。
- **残余容忍**：`0`（僵尸旧 `attempt_fence` 写回零污染、重复结单零副作用不抛异常、150 种子零失败、既有 `AsyncComputationEngine` 零回归、`bash scripts/ci.sh` 零警告零漂移）。
- **资格化方式**：6 类坏真值注入敏感性自检（必红）+ 真实 PG 多连接僵尸写回与重试并发竞争测试 + 双后端双库 `managed_effects_generative_fuzz` & `async_computation_generative_fuzz`（40 CI / 150 扩展）+ `origin/main` 干净克隆完整 `bash scripts/ci.sh`。
- **立项真实切片运行**（证据：`evidence/d0/e02_dialect_and_contract_slice.txt`）：样本数 `8` 项，`pass=0, fail=8, unknown=0`，切片检查耗时 `0.72ms`。总切片初值：`25` 项缺失（`0/25` 通过）。

## 6. 圈计划

| 里程碑 | 状态 | 覆盖要求 | 前置 | 退休风险 | 进度量 | 预计圈数与依据 |
|---|---|---|---|---|---|---|
| **M-01**：竖切主干 — 公开 DDL + 同事务 `_Outbox_` + 并发消费 + `@secret`/`@pii` 擦除 | `已完成` | REQ-01, REQ-02, REQ-03 | 无 | R-05, R-03（Outbox 侧） | `managed_effects_contracts_missing(down)`（目标 `25 -> 15`，实测 `25 -> 13`） | `1–2` 圈（实测 `1` 圈完成） |
| **M-02**：持久化定时触发队列 `_ScheduledTrigger_` + 完整补丁求值器 + `drain_due_triggers` | `已完成` | REQ-01, REQ-04, REQ-05 | M-01 | R-03（Timer 侧） | `managed_effects_contracts_missing(down)`（目标 `15 -> 8`，实测 `13 -> 8`） | `1–2` 圈（实测 `4` 圈完成，闭合 `BUG-M02-01..06`） |
| **M-03**：`ExternalProcessEngine` 两阶段围栏触发、`settle_external_process` 与 PG 并发压测 | `已完成` | REQ-06, REQ-07（并发） | M-02 | R-04 | `managed_effects_contracts_missing(down)`（目标 `8 -> 1`，实测 `8 -> 1`） | `1` 圈（实测 `2` 圈完成，闭合 `BUG-M03-01`） |
| **M-04**：`managed_effects_generative_fuzz` 坏真值自检、150 种子双后端验收与 PR 合入 `main` | `已完成` | REQ-07（模糊）, REQ-08 | M-03 | R-06 | `managed_effects_contracts_missing(down)`（目标 `1 -> 0`，实测 `1 -> 0`） | `1` 圈（实测 `1` 圈完成，PR #5 合入 `origin/main` `5971989` 干净克隆终态复验全绿） |

### 各里程碑可观察结果、验收命令、量反映不了的完成条件与初始步划分

- **M-01（竖切片，最高架构/并发风险前置）**
  - *可观察结果*：`outbox_table_name`、`scheduled_trigger_table_name`、`compile_outbox_ddl`、`compile_scheduled_trigger_ddl` 与 `OutboxEngine` 在 SQLite 与真实 PG（`native` + `js`）上端到端工作；主事务回滚零残留；多连接 PG `SKIP LOCKED` 零重复认领；`ack/fail/reclaim/replay/cleanup` 与 `PiiErasureHook` 完整通过；`PlanDriven` 盲更新不被破坏。
  - *验收命令*：`moon info && moon fmt --check && moon check --deny-warn --target native && moon check --deny-warn --target js && moon test src/async_computations --target native && NODE_PATH="$PWD/node_modules" moon test src/async_computations --target js` + `git diff --name-only origin/main...HEAD` 独占写边界检查。
  - *量反映不了的完成条件*：`.mbti` native/js 零分叉；`OutboxEngine` 无 `Controller` 反向引用环；`requires_full_old_record => false` 已验证不破坏 `PlanDriven`；PG 真实多连接并发测试确认零重复认领。
  - *初始步划分*：**`M-01.1`**：在 `src/async_computations/` 新增公开 DDL 模块与 `OutboxEngine` 实现及 SQLite/PG 双库契约与并发/PII 测试，使 `C-01` 全部 10 项通过并推检查点到 `origin axiom-v2-outbox-timers-and-external-process`。
- **M-02**
  - *可观察结果*：完整 `FieldPatchExpr`（10 变体）+ `ScalarExpr`（17 变体，含 `DecimalValue`）求值器、`ScheduledTriggerEngine` 与顶层 `drain_due_triggers` 在 SQLite 与真实 PG（`native` + `js`）上工作；`ScheduledTriggerSpec` 与 `on_schedule_timer`（`RealTime`）同事务写入/刷新/取消；过期围栏返回 `StaleFenceSkipped`；多副本并发 `drain_due_triggers` 零双触发；超时应用补丁后联动下游计算与级联 `_Outbox_`。
  - *验收命令*：同 M-01 单包全矩阵命令 + 独占写边界检查。
  - *量反映不了的完成条件*：`FieldPatchExpr` 全部 10 变体与 `ScalarExpr` 全部 17 变体均有正/边界单测覆盖；`RealTime` 精准重算同时覆盖 `ManualClock` 推进与显式 `now_ms=Some(...)`。
  - *初始步划分*：**`M-02.1`**：实现纯补丁/表达式求值器、`ScheduledTriggerEngine`、`drain_due_triggers` 及双库并发/围栏/`RealTime` 契约测试，使 `C-02` 全部 7 项通过并推送检查点。
- **M-03**
  - *可观察结果*：`ExternalProcessEngine` 与顶层 `settle_external_process` 在 SQLite 与真实 PG（`native` + `js`）上工作；Phase 1 自增 `attempt_fence` 并向 `after_dispatch`/幂等缓存暴露最新围栏且零递归重入；Phase 2 同事务写入 `_Outbox_` 命令、作废旧超时并注册新超时；`settle_external_process` 覆盖 5 种 outcome，僵尸旧围栏返回 `StaleAttemptIgnored`、重复结单返回 `AlreadySettled`（零副作用不抛异常）；与宿主 `RecordStateMachine` 协同及 `drain_due_triggers` 触发 `Expired` 自动释放冻结配额端到端通过；PG 多连接僵尸写回并发竞争与回滚原子性测试全绿。
  - *验收命令*：同 M-01 单包全矩阵命令 + 独占写边界检查。
  - *量反映不了的完成条件*：零新增非规范系统表（仅 `_Outbox_`、`_ScheduledTrigger_` + 既有 `_RealDictionary_` 终态键）；所有 5 种 `ExternalProcessOutcome` 与并发抢占路径均在 SQLite 与真实 PG 验证。
  - *初始步划分*：**`M-03.1`**：实现 `ExternalProcessEngine`、`settle_external_process`、与 `drain_due_triggers` 超时协同以及双库完整生命周期与 PG 多连接并发竞争测试，推送检查点。
- **M-04（含 PR 合入 `main`）**
  - *可观察结果*：`managed_effects_generative_fuzz` 完成并先通过 6 类坏真值注入敏感性自检（全部变红），默认 `40` 种子常驻 CI、扩展 `150` 种子在 `native` 与 `js` 双后端（SQLite + PG）零失败；既有 `AsyncComputationEngine` 与 `async_computation_generative_fuzz`（150 种子）零回归；合并最新 `origin/main`（`git merge origin/main`），完整 `bash scripts/ci.sh` 全绿，独占写边界零越界，通过 `gh pr create --fill` 与 `gh pr merge --merge` 合入 `main`，并在 `origin/main` 干净克隆复验通过。
  - *验收命令*：
    1. `AXIOM_MANAGED_EFFECTS_FUZZ_SEEDS=150 AXIOM_ASYNC_FUZZ_SEEDS=150 moon test -v src/async_computations --target native`
    2. `AXIOM_MANAGED_EFFECTS_FUZZ_SEEDS=150 AXIOM_ASYNC_FUZZ_SEEDS=150 NODE_PATH="$PWD/node_modules" moon test -v src/async_computations --target js`
    3. `bash scripts/ci.sh`（最终在 `origin/main` 干净克隆上复验）
    4. `git merge-base --is-ancestor HEAD origin/main` 与 `git diff --name-only <base>...HEAD` 独占写边界校验
  - *量反映不了的完成条件*：PR 已合入 `origin/main`，`origin/main` 干净克隆上 `bash scripts/ci.sh` 与 150 种子双后端模糊测试一次全绿，0 阻塞实现缺陷，0 验证缺口。
  - *初始步划分*：**`M-04.1`**：编写 `managed_effects_generative_fuzz`（含 6 类坏真值自检）、完成 150 种子双后端验证、合并 `origin/main`、通过 `bash scripts/ci.sh` 并经 `gh pr create --fill` + `gh pr merge --merge` 合入 `main`。

## 7. 估算与硬预算

- **单位成本参照（取自本项目 `Q-01`、`Q-02` 终止总结实测值）**：
  - 工作者单步墙钟：`Q-01` 均 `13.4 min/步`、`Q-02` 均 `19.4 min/步`（初始步 `~17–23 min`，续修步 `~7 min`）；
  - 验收者单圈墙钟：`Q-01` 均 `7.25 min/圈`、`Q-02` 均 `5.2 min/圈`（单包复验 `~4–5 min`，含完整 `ci.sh` + 150 种子终态复验 `~7–8 min`）；
  - 独立评审：`~4 min/次`，运行期复评与圈数之比 `0`（`Q-01: 0/8`，`Q-02: 0/9`）；
  - 单次门禁实测：`src/async_computations` 双后端单包测试 `~7s`；全仓 `bash scripts/ci.sh` `~139s`（本次基线实测 `2m19s`）。
- **总圈数估算 `C = 6`**：
  - 4 个里程碑初始步（`M-01.1`、`M-02.1`、`M-03.1`、`M-04.1`）= `4` 圈，按 `Q-01`/`Q-02` 实测 `× 1.5` 对抗性审查修复缓冲预留 `2` 圈，总计 `C = 6` 圈（预计总活动墙钟 `~120–150 min`）；
  - *假设*：独占写目录 `src/async_computations/**` 无需跨包适配协调，单包快速迭代周期 `<10s`；
  - *下一次核对点*：`M-01` 验收结束（Cycle 1/2）时核对实际单步耗时与缺陷率。
- **用户硬预算（与估算严格分开）**：
  - 付费外部调用硬上限：**`0`**（已用量：`0`，全部离线在 SQLite 与本机 Docker `127.0.0.1:55439` 完成）；
  - 独立写目录硬边界：**仅 `src/async_computations/**` 与 `docs/axiom-v2-outbox-timers-and-external-process/**`**；
  - 外部参考仓库与宿主机 `127.0.0.1:5432` 触碰上限：**`0`**。
