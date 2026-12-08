```text
status: 已完成
design-round: 0/3
cycle: 7/7
current-milestone: M-03
milestones: 3/3
risks: 6/6
progress: m03-main-integration-gates-remaining(down): 0, 3, 5, 7, 9, 12 || 4, 0
reentries: 0
next-step: 无（全部里程碑已完成、全部风险已退休，任务已完成）
```

# 设计文档：axiom-async-computations（跨事务异步计算任务队列引擎与生成式防线）

## 1. 背景与基线

- **任务基线与 Git 状态**：
  - 分支与隔离工作树：`axiom-async-computations`（`/Users/camus/Work/fluxionlab/axiom-async-computations`，从 `main` 切出）。
  - 基线提交：`d61f6a0`（`queue: mark Q-06 axiom-async-computations as 修复中`），修改前工作树干净。
  - 全量基线 CI（`bash scripts/ci.sh`，证据：`docs/axiom-async-computations/evidence/d0/baseline_ci.log`）：退出码 `0` — `moon fmt --check` 通过、`moon info` 与 `moon info --target js` 零漂移零分歧、`moon check --deny-warn` 双后端通过、`src/core` `wasm-gc` `10/10` 通过、`moon test --target native` `113/113` 通过、`moon test --target js` `113/113` 通过。
  - 静态结构与隔离基线（`check_q06_gates.mjs`，证据：`docs/axiom-async-computations/evidence/d0/check_q06_gates_controls.log`）：`8/8` 通过（6 个既有包 + `boundary:write-scope` + `pg:isolation`），中位单包耗时 `7.38 ms`，当前工作树在 `127.0.0.1:55439` 上残留测试库为 `0`。
- **已有代码现状与缺口核实**：
  - `src/core/computation.mbt` 已定义冻结的不可变 `AsyncConfig`（`task_record_name`、`freshness_strategy`、`max_retries`、`timeout_ms`、`orphan_policy`、`retention_ms`）、`CustomComputationSpec.async_config` 与 `TransformSpec.async_config`。
  - `src/storage/er_storage.mbt` 的 `update_in_tx` 已按 `old_val != new_val` 精确计算 `RecordMutationEvent.changed_keys`（同值更新产出空 `changed_keys`），为“依赖属性未发生真实值变化不误触发重复异步任务”提供了底层事实基础；但 `ERStorage` 自动主键格式为文本 `"rec_<n>"`，不能直接用于 SQL `ORDER BY id DESC` 数值最新性排序。
  - `src/runtime/scheduler.mbt` 与 `src/runtime/controller.mbt` 尚存在四处需以纯增量向后兼容方式补齐的挂接点：(1) `Scheduler::initialize_all` 对 `Global`/`Entity`/`Relation` 无条件调用 `compute_full`，未跳过自定义异步计算 `setup` 期初始化；(2) `apply_computation_output` 在 `Value`/`Mutations` 产出（含新旧值相等）时未通知异步引擎按数据上下文作废未投递任务；(3) 宿主记录 `Delete` 未在事务/保存点内将关联异步任务脱链；(4) `Controller` 的 `run_with_transaction_retry` 及事务内传播/提交后通知尚未对 `src/async_computations` 暴露。
  - 并行约束：与 `Q-04`（独占 `src/computations/**`）、`Q-05`（独占 `src/activity/**`）并行，本任务严格限定只修改 `src/async_computations/**`、`src/runtime/**`（纯增量向后兼容）及 `docs/axiom-async-computations/**`。

## 2. 目标与完成定义

### 2.1 核心目标与编号要求对应表

| 编号 | 承重目标 | 确立方式 |
|---|---|---|
| 核心目标 1 | 全作用域跨事务异步计算生命周期与混合交错新鲜度/作废解耦收敛 | `check_q06_contracts.mjs --contract 1`（`Q06-C1-S1..S5`，`5/5` 在 `native`/`js` × SQLite/真实 PG 等量通过，`unknownCount = 0`） |
| 核心目标 2 | 真实 PostgreSQL 并发投递防覆写与 `cleanup_async_tasks` 防陈旧复活清理 | `check_q06_contracts.mjs --contract 2`（`Q06-C2-P1..P2, R1..R2`，`4/4` 在 `native`/`js` × SQLite/真实 PG 等量通过，`unknownCount = 0`） |
| 核心目标 3 | `async_computation_generative_fuzz`、并行目录边界安全与合入 `main` | `check_q06_contracts.mjs --contract all --fuzz-seeds 150`（`12/12`）、`check_q06_gates.mjs` 与 `bash scripts/ci.sh` 在 `origin/main` 干净克隆上退出码均为 `0` |
| `REQ-01` | 核心目标 1 | `Q06-C1-S1`, `Q06-C1-S2`, `Q06-C1-S3`（四作用域建表、单调整数主键、`setup` 零盲跑、同值更新不误触发） |
| `REQ-02` | 核心目标 1 | `Q06-C1-S1`, `Q06-C1-S2`, `Q06-C1-S3`, `Q06-C1-S5`（4 种结果动态交错、1:1 宿主持链置换、删宿主事务内脱链） |
| `REQ-03` | 核心目标 1 | `Q06-C1-S4`（上下文身份物理作废与 `freshnessKey` 解耦、同值同步产出亦作废、`staleBlindWrite` 零复活） |
| `REQ-04` | 核心目标 1 | `Q06-C1-S4`, `Q06-C1-S5`（`handle_async_return` 7 步顺序、全表全局 `freshnessKey` 最大 ID 校验、全部返回码） |
| `REQ-05` | 核心目标 2 | `Q06-C2-P1`, `Q06-C2-P2`（真实 PG 多连接并发同任务/同分区投递零死锁零覆写、`SERIALIZABLE` 升级与冲突重试） |
| `REQ-06` | 核心目标 2 | `Q06-C2-R1`, `Q06-C2-R2`（终态清理、活跃态 fail-fast、防陈旧复活分区跳过、删除升级与逐表隔离错误报告） |
| `REQ-07` | 核心目标 3 | `Q06-C3-Z1`, `Q06-C3-Z2`（`mulberry32` 40 CI / 150 扩展种子预言机对账 + 5 类坏真值敏感性资格化） |
| `REQ-08` | 核心目标 3 | `Q06-C3-Z3` + `check_q06_gates.mjs`（写目录边界、DAG、零 FFI 越界、零全局可变状态、Perceus 无环、向后兼容）。**[c6 复评取舍口径（概念 4 / 概念 8 / `OOS-01`）]**：全量 `src/**` 包维持 `directMutable`（`mut`/`Ref[...]`）环与全部通用门禁硬阻断；`containerOnly`（无 `mut`/无 `Ref`，仅 `Array`/`FixedArray`/`Map`/`HashMap`/`HashSet`/`Set`）环在 `Q-06` 可写包（`src/async_computations`、`src/runtime`）及基础包（`src`、`src/core`、`src/driver`、`src/storage`）维持硬阻断，在 `REQ-08` 禁止修改的未改动并行兄弟包（`src/activity`、`src/computations`、`src/migration`）中透明记入 `outOfScopeBaselineNotes` 不阻断。理由：`origin/main`（`9841612`）既有 `src/activity` 的两处无 `mut`/无 `Ref` 递归值树在纯净 `origin/main` 上原样复现且禁止越界修改（证据：`axiom-async-computations-review.md` `[c6]`、`OOS-01`、`evidence/snapshots/review-c5`）。 |
| `REQ-09` | 核心目标 1/2/3 | `check_q06_contracts.mjs`（强制 `nativeOk == jsOk > 0`）+ `bash scripts/ci.sh` + `check_q06_gates.mjs`（`0` 孤儿 PG 库） |
| `REQ-10` | 核心目标 3 | `M-03 Step 3.2`（`git merge origin/main`、`bash scripts/ci.sh`、PR 合入 `main`、独立验收者在 `origin/main` 干净克隆核验） |

### 2.2 完成定义

当且仅当同时满足以下全部条件时任务完成：
1. 全部 3 份核心目标契约（`12/12` 单元）通过且 `unknownCount = 0`；
2. `async_computation_generative_fuzz` 在 `AXIOM_ASYNC_FUZZ_SEEDS=150` 下于 `--target native` 与 `--target js` 均 0 失败；
3. 全部 6 条风险（`R-01..R-06`）状态为 `已退休`；
4. 全部 3 个里程碑（`M-01..M-03`）经独立验收者核验为 `已完成`，且分支已通过 PR 合入 `main` 并在 `origin/main` 干净克隆上通过 `bash scripts/ci.sh` 与 `check_q06_gates.mjs --skip-boundary`。

## 3. 决定登记

### D-01：每异步计算独立专用 SQL 任务表与严格单调数值主键

- **结论**：由 `src/async_computations/` 为每个注册的异步计算独立建表（默认表名 `_AsyncTask_<host>_<prop>` / `_AsyncTask_<global>` / `_AsyncTask_entity_<name>` / `_AsyncTask_relation_<name>`，若 `AsyncConfig.task_record_name` 非空则采用声明名，并经 `SchemaDialect::validate_identifier_length` 校验），主键采用 **SQLite `INTEGER PRIMARY KEY AUTOINCREMENT`** / **PostgreSQL `BIGSERIAL PRIMARY KEY`**，列包含 `id`、`status`（`'pending'|'success'|'applied'|'skipped'`）、`args`（JSON `TEXT`）、`result`（nullable JSON `TEXT`）、`freshness_key`（`TEXT NOT NULL`）以及按作用域区分的上下文列（`property`：`host_record_id TEXT` 可空；`global`：`global_key TEXT NOT NULL`；`entity`：`entity_name TEXT NOT NULL`；`relation`：`relation_name TEXT NOT NULL`），并建 `(freshness_key, id DESC)` 与 `(host_record_id, status)` 索引。
- **理由**：(1) Axiom 的 `@core.Schema` 为不可变值且本任务禁止修改 `src/core/**` 与 `src/storage/**`，不可复刻旧 TS 构造期就地篡改 `entities`/`relations` 数组的做法；(2) `ERStorage` 自动主键为文本 `"rec_<n>"`，SQL `ORDER BY id DESC` 存在 `"rec_9" > "rec_10"` 字典序错判，而 `AUTOINCREMENT`/`BIGSERIAL` 在物理删除行后绝不复用旧 ID，从根本上消除最新性排序漂移与删除后 ID 复用导致的陈旧任务复活；(3) 同一设计模式已被 `src/storage/idempotency.mbt`（`_DispatchIdempotency_`）与 `global_state.mbt`（`_RealDictionary_`）验证成熟。
- **证据位置**：`docs/axiom-async-computations/evidence/d0/r01_monotonic_id_and_pg_for_update_probe.log`（双库实测 `1, 2 -> DELETE 2 -> INSERT = 3` 零复用）。
- **被否的替代方案**：(a) 将任务表作为普通 `Entity` 注入 `Schema`（需改动 `src/core/`/`src/storage/` 且文本主键破坏数值排序）；(b) 使用 `INTEGER PRIMARY KEY` 不带 `AUTOINCREMENT`（SQLite 在删除最大行后会复用该 rowid，破坏陈旧判定单调性）。
- **若错了的返工后果**：需推翻全部任务表读写 SQL、索引、锁查询与预言机对账层（高返工，已通过 `R-01` 立项实验关闭）。

### D-02：`src/runtime/` 纯增量向后兼容异步钩子与框架事务暴露

- **结论**：在 `src/runtime/` 仅作**纯增量向后兼容**扩展（零修改 `ComputationHandle`、`RuntimeHook`、`IncrementalPlan`、`ComputationOutput` 或既有 `Scheduler`/`Controller` 公共签名）：
  1. 新增 `pub(open) trait AsyncTaskLifecycleHook`（`src/runtime/async_hook.mbt`），提供 5 个钩子方法：`on_setup`、`should_skip_setup_init`、`on_sync_output_produced`、`on_async_scheduled`、`on_mutations_propagated`。
  2. 在 `Controller` 新增 `register_async_hook(&AsyncTaskLifecycleHook)`、`run_in_retryable_framework_transaction`（直接复用已验证的 `run_with_transaction_retry`）、`propagate_mutations_in_tx`（执行 `Scheduler` 传播 + `before_commit`）、`notify_after_commit`（执行 `after_commit`）及 `dialect` / `capabilities` 只读访问器。
  3. 在 `Scheduler` 内部增加 `initialize_all_with_async_hooks` 与 `propagate_with_async_hooks`（原公开方法委托给空 `async_hooks=[]`）：
     - `initialize_all_with_async_hooks` 对 `Global`/`Entity`/`Relation` 调用 `hook.should_skip_setup_init(handle.id(), target)`，命中时跳过 `setup` 期盲跑；
     - `apply_computation_output` 在 `ComputationOutput::Value(_)` 与 `ComputationOutput::Mutations(_)` 路径上**无条件先于值相等短路**调用 `hook.on_sync_output_produced(ctx, handle.id(), target, host_id)`；在 `ComputationOutput::AsyncScheduled(payload)` 与 `IncrementalPlan::Async(payload)` 路径上同时通知 `RuntimeHook::on_async_scheduled` 与 `AsyncTaskLifecycleHook::on_async_scheduled`；
     - `propagate_with_async_hooks` 结束前调用 `hook.on_mutations_propagated(ctx, events)`，使 `dispatch`、`delete_fact`、`delete_relation`、`maintain_entity_retention` 与 `run_in_business_transaction`（含 `SAVEPOINT` 局部回滚）中的所有宿主 `Delete` 事件都能在同一事务边界内完成任务脱链。
- **理由**：彻底隔离并行 worktree（`Q-04`、`Q-05`）的接口面，确保合入 `main` 时 `src/computations/**`、`src/activity/**` 与根包测试零编译冲突；同时保证所有写路径（包括 `BT` savepoint）的作废与脱链严格原子。
- **证据位置**：`docs/axiom-async-computations/evidence/d0/r02_runtime_hook_backward_compat_probe.log`（实测 `src/runtime/pkg.generated.mbti` 既有行删除数为 `0`，`native`/`js` `--deny-warn` 双过，写边界零违例）。
- **被否的替代方案**：向 `RuntimeHook` 或 `ComputationHandle` 追加新方法（会破坏 `src/computations/`、`src/merged_and_downstream_freeze_test.mbt` 与并行 `Q-04`/`Q-05` 实现类，直接触发跨目录编译失败）。
- **若错了的返工后果**：会破坏并行 worktree 合并兼容性并触发跨包接口返工（已通过 `R-02` 立项实验关闭）。

### D-03：新鲜度分区与数据上下文物理作废解耦 + 1:1 宿主持链与孤儿停放

- **结论**：
  - **动态返回建模**：`AsyncComputationEngine` 通过标准 `&@runtime.ComputationHandle` 适配器向 `Controller` 注册四类作用域的异步计算；其 `compute` 回调可按数据动态返回 `AsyncComputeOutcome`：`SyncValue(@driver.SqlValue)` / `SyncMutations(Array[@storage.RecordMutationEvent])` / `SyncEntityRecords(Array[Map[String, @driver.SqlValue]])` / `SyncRelationLinks(Array[AsyncRelationLink])` / `Resolved(result~ : Json, args~ : Json)` / `Async(args~ : Json, freshness_key~ : String?)` / `Skip`。
    - 返回 `Resolved(result, args)` 时在当前事务内直接求值 `async_return(ctx, host_id, result, args)` 并输出对应同步结果，从而统一走 `on_sync_output_produced` 触发物理作废；
    - 返回 `Async(args, freshness_key)` 时将载荷打包为 `ComputationOutput::AsyncScheduled(...)`（携带解析后的 `freshness_key` 与 `args`），由 `on_async_scheduled` 在同一事务内写入 `pending` 行；
    - `plan_incremental` 严格依据 `event.kind` 与 `event.changed_keys` 判断是否命中计算声明的依赖属性/源（`Update` 若无真实值变更则直接返回 `Skip`）。
  - **`freshnessKey` 决议顺序**：(1) 显式 `Async(freshness_key=Some(k))` 或 `args["freshnessKey"]`；(2) `AsyncConfig.freshness_strategy`：`CustomKey(k)`（非空）→ `k`，`ByComputationGlobal` → 目标名称，`ByRecordAndComputation`（默认）→ `Property` 取 `host_id`、`Global`/`Entity`/`Relation` 取目标名称。
  - **1:1 宿主持链与置换（`Property` 作用域）**：写入新 `pending` 任务前，先执行 `UPDATE <task_table> SET host_record_id = NULL WHERE host_record_id = ?` 置换旧任务持链（使旧任务脱链成为无宿主链接行，与宿主删除后的孤儿形态一致）；宿主 `Delete` 时 `on_mutations_propagated` 执行同样的 `SET host_record_id = NULL WHERE host_record_id = ?`。
  - **上下文物理作废（与 `freshnessKey` 解耦）**：`on_sync_output_produced` 在 `Property` 作用域执行 `DELETE FROM <task_table> WHERE host_record_id = ? AND status IN ('pending', 'success')`；在 `Global`/`Entity`/`Relation` 作用域（或显式 `invalidate_unapplied_tasks(All)`）执行 `DELETE FROM <task_table> WHERE status IN ('pending', 'success')`。被物理删除的行若遭外部 worker 按 `id` 盲写 `UPDATE ... SET result = ?, status = 'success' WHERE id = ?`，命中 0 行且绝不复活。
- **理由**：与 `/Users/camus/Work/interqat/interaqt/src/runtime/Scheduler.ts` 及 `asyncComputationGenerativeFuzz.spec.ts` 语义 100% 逐位一致：分区负责「并发异步任务之间谁最新」，数据上下文身份负责「非任务轨即时产出后本上下文旧任务全部作废」。
- **证据位置**：`/Users/camus/Work/interqat/interaqt/src/runtime/Scheduler.ts` L1243–1435；`tests/runtime/asyncComputationGenerativeFuzz.spec.ts` L133–261。
- **被否的替代方案**：(a) 按默认 `freshnessKey` 作废（自定义 `freshnessKey` 分区下的旧 pending 任务会逃逸作废并覆写新同步值）；(b) 标记 `skipped` 代替物理删除（外部 worker 盲写会将 `skipped` 复活为 `success`）。
- **若错了的返工后果**：导致 `Q06-C1-S4`、`Q06-C1-S5` 与生成式预言机全面不收敛。

### D-04：`handle_async_return` 独立可重试事务与 PostgreSQL 分区有序行锁协议

- **结论**：`AsyncComputationEngine::handle_async_return(controller, computation_id, task_id, options~)` 在 `controller.run_in_retryable_framework_transaction(...)` 中严格按 7 步执行：
  1. 预读目标行 `freshness_key`；缺失 → 返回 `AsyncReturnOutcome::Skipped(MissingTask)`。
  2. 当 `driver.capabilities().supports_for_update` 为 `true`（PostgreSQL）时，执行 `SELECT "id" FROM "<task_table>" WHERE "freshness_key" = $1 ORDER BY "id" ASC FOR UPDATE` 按升序锁定整个 `freshness_key` 分区的所有存活行（零死锁序列化并发投递）。
  3. 持锁后重读目标任务完整行；缺失 → `Skipped(MissingTask)`；`status` 为 `Applied` 或 `Skipped` → `Skipped(AlreadyHandled)`。
  4. 若为 `Property` 作用域：若 `host_record_id` 为 `None`，或经 `storage` 查验宿主记录（实体或关系）已不存在 → `UPDATE status = 'skipped'` 并返回 `Skipped(OrphanedRecord)`（先于最新性判定与 `async_return` 调用，防止缺宿主崩溃）。
  5. 最新性判定：`SELECT "id" FROM "<task_table>" WHERE "freshness_key" = ? ORDER BY "id" DESC LIMIT 1`（覆盖该分区所有存活行，含 `applied`/`skipped`/孤儿行，跨记录全局判定）。若 `latest_id != task_id` → `UPDATE status = 'skipped'` 并返回 `Skipped(StaleTask)`（对 `pending` 与 `success` 均适用）。
  6. 若 `status != Success`（即 `Pending`）→ 空操作，返回 `Skipped(TaskNotSuccess)`。
  7. 调用 `async_return(ctx, host_id, result, args)`（支持抛出 `RuntimeError::RequireSerializableRetry` 触发自动升级 `SERIALIZABLE` 重试），将产出写回目标作用域（`Global` 写 `_RealDictionary_`、`Property` 更新宿主实体或关系属性、`Entity`/`Relation` 替换或按补丁更新派生记录/链接），调用 `controller.propagate_mutations_in_tx(tx, emitted)` 传播下游计算与 `before_commit`，`UPDATE status = 'applied'`，提交后调用 `controller.notify_after_commit(...)`，返回 `AsyncReturnOutcome::Applied`。
- **理由**：升序 `FOR UPDATE` 锁定全分区消除 TOCTOU 竞态与双连接死锁；`orphaned-record` 优先于 `stale-task` 与 `async_return` 完全对齐 `interaqt` 契约并避免悬挂任务成为毒丸。
- **证据位置**：`docs/axiom-async-computations/evidence/d0/r01_monotonic_id_and_pg_for_update_probe.log`（真实 PG 双连接锁等待 `92.56 ms`、零死锁、零陈旧覆写）。
- **被否的替代方案**：仅锁定目标单行 `WHERE id = $1 FOR UPDATE`（无法阻塞并发连接同时投递同分区的另一新/旧任务，会产生陈旧覆写）。
- **若错了的返工后果**：真实 PG 并发测试 `Q06-C2-P1` 出现陈旧覆写或死锁。

### D-05：`cleanup_async_tasks` 防陈旧复活清理与逐表维护事务隔离

- **结论**：`AsyncComputationEngine::cleanup_async_tasks(controller, statuses~, options~)`：
  1. 默认 `statuses = [Applied, Skipped]`；若包含 `Pending` / `Success` 或数组为空，立即抛出 `AsyncError::InvalidCleanupStatus`（不开启任何数据库事务）。
  2. 遍历全部已注册异步计算任务表，每表在各自独立的 `controller.run_in_retryable_framework_transaction` 中执行：
     - 若表开启 PostgreSQL `FOR UPDATE`，先按分区/状态读取全部 `status IN ('pending', 'success')` 的不同 `freshness_key` 集合 `live_keys`（并在 PG 上锁行或由可重试事务保障一致性）；
     - 构造删除条件：`status IN (requested_statuses)` 且当 `live_keys` 非空时追加 `freshness_key NOT IN (live_keys)`，执行物理删除并记录 `removed` 计数；
     - 若注册了任务删除监听回调（如验证 `SERIALIZABLE` 升级或故障注入测试钩子），在同一事务内调用，支持 `RequireSerializableRetry` 自动升级 `SERIALIZABLE` 重试。
  3. 单表执行抛错时，仅该表事务回滚，将 `(task_table_name, err.to_string())` 收集入 `failures` 并继续处理其余表；全部表处理完后若 `failures` 非空，抛出 `AsyncError::MaintenanceFailed(operation="cleanup_async_tasks", report=committed_reports, failures=failures)`；否则返回 `Array[AsyncCleanupTableReport]`。
- **理由**：完整保留 `interaqt` `Controller.cleanupAsyncTasks` 的三大语义边界——活跃态禁止误删、含未投递行分区整区跳过防陈旧复活、单表故障不阻断其他表清理。
- **证据位置**：`/Users/camus/Work/interqat/interaqt/src/runtime/Controller.ts` L692–741；`tests/runtime/asyncTaskRetention.spec.ts` L130–367。
- **被否的替代方案**：所有任务表塞进单一事务（首表失败会连带回滚其余成功表，违反 `asyncTaskRetention.spec.ts` 契约）；或按单行 ID 判断清理而非按分区跳过（容易在并发或跨记录共享自定义 `freshnessKey` 时误删高 ID 终态行导致旧 `pending` 复活）。
- **若错了的返工后果**：违反 `REQ-06` 与 `Q06-C2-R1`/`R2`。

### D-06：`async_computation_generative_fuzz` 预言机、种子重置与坏真值资格化方案

- **结论**：
  - 在 `src/async_computations/async_fuzz_test.mbt` 中以确定性 `mulberry32(seed)` 实现 `async_computation_generative_fuzz`，包含 Property 级与 Global 级两个异步计算（数据驱动动态切换 `sync` / `resolved` / `async` / `skip` 四模式，并按种子 50% 启用自定义跨记录共享 `freshnessKey`），操作菜单涵盖 `createHost` / `updateHost`（含同值写入） / `deleteHost` / `workerComplete` / `daemonReturn`（含 `pending`/`success`/陈旧/孤儿） / `daemonReturnRaw`（重复投递 `applied`/`skipped`） / `staleBlindWrite`（盲写已物理删除任务行） / `cleanupAsyncTasks`。
  - 独立实现纯内存状态模型预言机 `AsyncLifecycleOracle`，每步逐位核对：宿主 `output` 可见值、全局字典值、Property/Global 任务表全部存活行（按 `id ASC` 逐位比对 `status`、`freshness_key`、`host_record_id` 含孤儿桶）及 `handle_async_return` 返回码。
  - SQLite 使用内存库逐种子独立创建；真实 PostgreSQL 在单个 `with_isolated_pg_db("q06_async_fuzz", ...)` 隔离库内于每个种子前执行 `DROP SCHEMA public CASCADE; CREATE SCHEMA public;` 重置，常驻 CI 默认 `40` 种子（每种子 `40` 步），通过 `@driver.get_env("AXIOM_ASYNC_FUZZ_SEEDS")` 支持扩展至 `>= 150` 种子。
  - `Q06-C3-Z2` 显式构造 5 个可控故障注入开关（(1) 跳过同步作废、(2) 按默认分区键而非上下文作废、(3) 跳过最新性检查允许陈旧 apply、(4) 跳过孤儿守卫、(5) 清理不跳过含未投递行的分区），验证全部 5 类坏真值均在确定性种子上立即失败并打印精确 `seed` 与 `step`。
- **理由**：完整覆盖 `interaqt` `asyncComputationGenerativeFuzz.spec.ts` 的全部历史逃逸轴，且额外将 `cleanup_async_tasks` 纳入随机交错生成域；单 PG 隔离库 schema 重置避免创建 150 个独立数据库导致超时或连接耗尽。
- **证据位置**：`docs/axiom-async-computations/evidence/d0/r03_pg_fuzz_reset_benchmark.log`（实测 40 种子 `149.54 ms`，150 种子 `462.84 ms`，0 孤儿库）。
- **被否的替代方案**：每个种子创建/销毁一个独立 PG 数据库（150 种子 × 双后端 = 300 次 `CREATE/DROP DATABASE`，显著拖慢 CI 且易触及容器 I/O 瓶颈）。
- **若错了的返工后果**：模糊测试超时或漏检历史逃逸缺陷（已通过 `R-03` 立项压测关闭）。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与分支 | 状态 |
|---|---|---|---|---|
| `R-01` | SQLite `AUTOINCREMENT` 与 PG `BIGSERIAL` 在物理删除后是否严格不复用 ID，以及 PG 双连接 `ORDER BY id ASC FOR UPDATE` 是否无死锁序列化并发投递 | `D-01`, `D-04` | **立项期义务**：在真实 SQLite (`node:sqlite`) 与 `axiom-pg-test` (`127.0.0.1:55439`) 双连接上实测验证；若发现复用或死锁则改用显式单调序列 + 分区锁表。**已实测验证**：双库 `1,2 -> DEL 2 -> 3` 零复用；PG 双连接锁等待 `92.56 ms`、零死锁零覆写（`evidence/d0/r01_monotonic_id_and_pg_for_update_probe.log`）。 | `已退休` |
| `R-02` | `src/runtime/` 纯增量新增 `AsyncTaskLifecycleHook` 与新建 `src/async_computations/` 是否满足既有 `.mbti` 零破坏、双后端 `--deny-warn` 零警告、Perceus 无环与写目录边界 | `D-02` | **立项期义务**：在独立 `/tmp` 克隆注入原型并运行 `moon info`、`moon check --deny-warn`（`native`/`js`）及 `check_q06_gates.mjs`；若触及既有接口则改用无侵扰适配方案。**已实测验证**：`supported_targets = "native+js"` 下双后端 `check=0`、既有 `.mbti` 零行删除、`gatesExit=0`（`evidence/d0/r02_runtime_hook_backward_compat_probe.log`）。 | `已退休` |
| `R-03` | `async_computation_generative_fuzz` 40/150 种子在真实 PG 上通过 `DROP SCHEMA public CASCADE; CREATE SCHEMA public;` 重置是否满足耗时预算与零孤儿库 | `D-06` | **立项期义务**：在 `axiom-pg-test` 实测 40 与 150 种子 schema 重置 + 建表 + 读写基准；若超 30s 则改为每批次 `TRUNCATE` + `RESTART IDENTITY`。**已实测验证**：40 种子 `149.54 ms`、150 种子 `462.84 ms`、`orphanDbs=[]`（`evidence/d0/r03_pg_fuzz_reset_benchmark.log`）。 | `已退休` |
| `R-04` | 四类数据上下文（含关系属性）、混合返回交错、同值更新过滤及全写路径宿主删除脱链（含 BT `SAVEPOINT` 回滚）在 SQLite/PG × `native`/`js` 上是否零分歧 | `D-02`, `D-03` | 消解于 `M-01`：以 `Q06-C1-S1..S5` 在双库双后端端到端实测收敛；若发现某写路径漏发 `Delete` 事件，在 `src/runtime/` 统一收口至 `propagate_with_async_hooks`。**已于 Cycle 2 干净克隆独立验证通过**：`Q06-C1-S1..S5` 全部 `5/5` 在 SQLite + 真实 PG × `native`/`js` 等量通过，`bash scripts/ci.sh` `119/119` 全绿，4 项真实坏真值探针双后端均精准变红。 | `已退休` |
| `R-05` | 真实 PostgreSQL 多连接并发 `handle_async_return` 在 MoonBit `native` (`libpq` 多连接池) 与 `js` (`pg` 异步池) 下是否均能通过 `@async.with_task_group` 稳定复现并发锁争用并零死锁收敛，且 `cleanup_async_tasks` 逐表隔离正确 | `D-04`, `D-05` | 消解于 `M-02`：以 `Q06-C2-P1..P2, R1..R2` 在 `axiom-pg-test` 上开启 `max_connections >= 4` 真实并发验证；若 `native` 驱动连接池参数需显式配置则在测试夹具使用 `with_isolated_pg_db(..., max_connections=8)`。**已于 Cycle 3–4 干净克隆独立验证通过**：`Q06-C2-P1..P2`（真实 PG `max_connections=10` 多连接并发与 SSI `40001` 重试）与 `Q06-C2-R1..R2`（4 作用域防陈旧复活清理、PG 并发清理/投递竞态、`SERIALIZABLE` 升级与逐表独立事务 `MaintenanceFailed` 报告）全部 `4/4` 在 `native`/`js` 双后端等量通过，`bash scripts/ci.sh` `123/123` 全绿，独立坏真值探针全部精准变红，PG 零孤儿库。 | `已退休` |
| `R-06` | `async_computation_generative_fuzz` 150 种子扩展压测、5 类坏真值敏感性及合并最新 `origin/main`（可能已合入 `Q-04`/`Q-05`）后是否零冲突通过全量 CI | `D-06` | 消解于 `M-03`：在 `M-03 Step 3.1` 跑通 150 种子与 5 类坏真值，在 `M-03 Step 3.2` 执行 `git merge origin/main`、`bash scripts/ci.sh` 与 PR 合入，并在 `origin/main` 干净克隆由独立验收者复验。**已于 Cycle 7 `origin/main`（`f1fa9c2`）干净克隆独立验证通过**：PR #2 经 `gh pr merge --merge` 合入 `main`，在干净克隆上 `check_q06_gates.mjs . --skip-boundary`（`9/9`, `outOfScopeBaselineNotes=2` 透明输出 `OOS-01`, `0` 孤儿 PG 库）、`check_q06_contracts.mjs . --contract all --skip-boundary`（`12/12`, `native 151/151`, `js 151/151`, `gatesExit=0`）、`--fuzz-seeds 150 --skip-boundary`（`3/3`, `native 12/12`, `js 12/12`, `gatesExit=0`）与 `bash scripts/ci.sh`（`wasm-gc 10/10`, `native 151/151`, `js 151/151`）全部退出码 `0`，且 7/7 独立门禁正负对照全部命中。 | `已退休` |

## 5. 验收契约

### 契约 1（对应核心目标 1：全作用域跨事务异步生命周期与新鲜度/作废解耦）

- **人口权威来源**：`docs/axiom-async-computations/reference/check_q06_contracts.mjs` 中封闭声明的 Contract 1 单元集（`Q06-C1-S1..S5`，共 5 单元）与 `moon test -v --target native/js` 解析的全部 `[Q06-*]` 测试标签全集；同时联动 `check_q06_gates.mjs` 扫描 `src/**/moon.pkg` 与工作树改动文件全集。
- **信任基**：MoonBit 1.0 工具链（`moon test` / `moon check --deny-warn` / `moon info`）、SQLite 与 PostgreSQL（`axiom-pg-test`）官方 ACID 语义、`bash scripts/ci.sh`。
- **未知即失败**：任何测试名中出现未在封闭注册表登记的 `[Q06-*]` 标签一律归类为 `UNKNOWN` 并返回退出码 `1`；任何未在 `ALLOWED_DAG` 登记的包归类为 `UNKNOWN` 并失败；单元必须在 `native` 与 `js` 两侧均具正整数通过数且 `nativeOk == jsOk`。
- **残余容忍**：`0`（抄录自 Task「价值判断」）。
- **资格化方式**：已于立项期在隔离 `/tmp` 克隆执行正负对照（`evidence/d0/check_q06_contracts_slice.log`、`evidence/d0/check_q06_gates_controls.log`）：未知标签 `[Q06-UNKNOWN-PROBE]` 命中 `unknownCount=1, exit=1`；失败标签命中 `NATIVE_FAILED(1)+JS_FAILED(1), exit=1`；通过标签精准计入 `passedCount=1`；`check_q06_gates.mjs` 全部 5 类负向注入（越界写入、未知包、DAG 违例、Perceus 循环、5432 引用）均 `exit=1` 捕获。
- **真实切片首次运行结果**（`evidence/d0/check_q06_contracts_slice.log`）：
  - 命令：`node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all`
  - Contract 1 计数：`passed = 0`，`failed = 5`（`Q06-C1-S1..S5` 均 `MISSING_NATIVE, MISSING_JS`），`unknown = 0`，`gatesExit = 0`（`8/8`）。
  - 实际处理样本与单位成本：全量 `12` 单元全查（`native 113/113` 耗时 `22735.86 ms`，`js 113/113` 耗时 `16627.92 ms`），单位成本 **`3280.32 ms/单元`**；静态门禁 `6` 包中位耗时 **`7.38 ms/包`**。

### 契约 2（对应核心目标 2：真实 PostgreSQL 并发投递与 `cleanup_async_tasks` 防陈旧复活）

- **人口权威来源**：`docs/axiom-async-computations/reference/check_q06_contracts.mjs` 封闭声明的 Contract 2 单元集（`Q06-C2-P1, Q06-C2-P2, Q06-C2-R1, Q06-C2-R2`，共 4 单元）及 `check_q06_gates.mjs`（含 `pg:isolation` 实时校验）。
- **信任基**：同契约 1，外加 PostgreSQL `READ COMMITTED` / `SERIALIZABLE` 与 `SELECT ... FOR UPDATE` 官方行锁文档语义。
- **未知即失败**：同契约 1（未知 `[Q06-*]` 标签、未知包或 `nativeOk != jsOk` 均失败）。
- **残余容忍**：`0`（抄录自 Task「价值判断」）。
- **资格化方式**：同契约 1（已于立项期完成 `check_q06_contracts.mjs` 与 `check_q06_gates.mjs` 正负对照，并经 `R-01` 真实双连接 PG `FOR UPDATE` 实验验证锁等待与无死锁性）。
- **真实切片首次运行结果**（`evidence/d0/check_q06_contracts_slice.log`）：
  - Contract 2 计数：`passed = 0`，`failed = 4`（`Q06-C2-P1, P2, R1, R2` 均 `MISSING_NATIVE, MISSING_JS`），`unknown = 0`，`gatesExit = 0`。
  - 实际处理样本与单位成本：同契约 1（全量 `12` 单元实测 `3280.32 ms/单元`）。

### 契约 3（对应核心目标 3：`async_computation_generative_fuzz`、目录卫生与合入 `main`）

- **人口权威来源**：`docs/axiom-async-computations/reference/check_q06_contracts.mjs` 封闭声明的 Contract 3 单元集（`Q06-C3-Z1, Q06-C3-Z2, Q06-C3-Z3`，共 3 单元）、`check_q06_gates.mjs` 遍历的 `src/**/moon.pkg` + `git diff` 写边界 + `pg_database` 全集，以及 `origin/main` 干净克隆上的全量 `bash scripts/ci.sh`。
- **信任基**：同契约 1，外加独立实现的纯内存状态模型预言机（须在 `Q06-C3-Z2` 通过 5 类坏真值注入敏感性验证）。
- **未知即失败**：同契约 1（越界文件、未知包、未知 `[Q06-*]` 标签、任何孤儿 `axiom_test_<wt_hash>_*` 库均失败）。
- **残余容忍**：`0`（抄录自 Task「价值判断」；40 CI 种子与 `>= 150` 扩展种子均零失败）。
- **资格化方式**：`check_q06_gates.mjs` 与 `check_q06_contracts.mjs` 已于立项期完成正负对照（保留旧基线 `evidence/d0/check_q06_gates_controls.log`）；`Q06-C3-Z2` 已在 `M-03 Step 3.1` 完成 5 类真实坏真值敏感性资格化；按 `[c6]` 运行期复评裁决修订 `check_q06_gates.mjs` 的 `directMutable` vs `containerOnly` 跨并行目录分级后，须于 `M-03 Step 3.2` 合入 PR 前在 `/tmp` 副本补做 `4` 负向 + `1` 正向对照并留证 `evidence/cycle-6/check_q06_gates_controls.log`（证明 `src/async_computations` 与 `src/runtime` 的 `Array` 环、`src/activity` 的 `mut`/`Ref` 环及越界写入均 `exit=1` 拒绝，当前合并树 `exit=0` 且 `outOfScopeBaselineNotes.length == 2` 透明输出 `OOS-01`）。
- **真实切片首次运行结果**（`evidence/d0/check_q06_contracts_slice.log` 与 `evidence/d0/r03_pg_fuzz_reset_benchmark.log`）：
  - Contract 3 计数：`passed = 0`，`failed = 3`（`Q06-C3-Z1..Z3` 均 `MISSING_NATIVE, MISSING_JS`），`unknown = 0`，`gatesExit = 0`。
  - 实际处理样本与单位成本：全量 `12` 单元 `3280.32 ms/单元`；真实 PG 种子重置基准 `3.74 ms/种子`（40 种子）/ `3.09 ms/种子`（150 种子）。

## 6. 圈计划

| 里程碑 | 状态 | 覆盖要求 | 前置 | 退休风险 | 进度量目标 | 预计圈数 |
|---|---|---|---|---|---|---|
| `M-01` | `已完成` | `REQ-01..04, REQ-08, REQ-09` | 无 | `R-04` | `q06-contract-cells-passing`: `0 -> 5` | 2 圈 |
| `M-02` | `已完成` | `REQ-05, REQ-06, REQ-08, REQ-09` | `M-01` | `R-05` | `q06-contract-cells-passing`: `5 -> 9` | 2 圈 |
| `M-03` | `已完成` | `REQ-07..REQ-10` | `M-02` | `R-06` | `q06-contract-cells-passing`: `9 -> 12`；`m03-main-integration-gates-remaining`: `4 -> 0` | 2–3 圈 |

### M-01（竖切核心：运行时异步钩子、全作用域任务引擎、混合交错与孤儿停放）

- **可观察结果**：在 `src/runtime/` 落齐纯增量向后兼容 `AsyncTaskLifecycleHook` 与可重试框架事务辅助接口，在 `src/async_computations/` 建成覆盖 `property`（实体及关系属性）、`global`、`entity`、`relation` 四类作用域的跨事务异步计算引擎；四模式（`Sync`/`Resolved`/`Async`/`Skip`）动态交错、全局 `freshnessKey` 分区最新性判定、按数据上下文物理作废解耦、同值更新静默过滤、1:1 宿主持链置换及全写路径删宿主孤儿停放在 SQLite 与真实 PostgreSQL × `native`/`js` 上全部收敛。
- **验收命令**：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1`（`5/5` 通过，`unknownCount=0`，`gatesExit=0`）
  - `bash scripts/ci.sh`
- **量反映不了的完成条件**：
  - `src/runtime/pkg.generated.mbti` 零破坏既有公共签名；
  - 至少 2 项真实生产代码坏真值自查（如移除同值同步产出的作废、或将孤儿守卫置后于 apply）在双后端精准变红并留证于 `evidence/cycle-<c>/`。
- **初始步划分**：
  - **`M-01 Step 1.1`**：实现 `src/runtime/` 纯增量向后兼容钩子（`D-02`）与 `src/async_computations/` 引擎核心（`D-01`、四作用域自动建表与单调主键、`AsyncComputationHandle` 适配器、基础 `handle_async_return` 与下游传播），达成 `Q06-C1-S1, Q06-C1-S2, Q06-C1-S3`（`progress: 0 -> 3`），推送检查点至 `origin axiom-async-computations`。
  - **`M-01 Step 1.2`**：补齐 `freshnessKey` 全局最新性 vs 上下文物理作废解耦（含同值同步输出与 `staleBlindWrite` no-op）、1:1 宿主持链置换、全写路径删宿主孤儿停放（含 `dispatch`/`delete_fact`/`delete_relation`/`maintain_entity_retention`/`BT` savepoint 回滚）及全部交付返回码，达成 `Q06-C1-S4, Q06-C1-S5`（`progress: 3 -> 5`），完成坏真值自查并标 `M-01` 为 `待审`。

### M-02（并发投递与任务保留清理：真实 PG 并发防覆写与 `cleanup_async_tasks`）

- **可观察结果**：`handle_async_return` 在真实 PostgreSQL 多连接并发投递同任务与同分区新旧任务时零死锁、零陈旧覆写、零重复应用，并支持 `RequireSerializableRetry` 升级与冲突自动重试；显式 `cleanup_async_tasks` 拒绝活跃协议态、按分区跳过含未投递行的全部终态行（防陈旧复活）、支持删除触发 `SERIALIZABLE` 升级，并实现逐表独立事务隔离与结构化维护失败报告。
- **验收命令**：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1`（无退化 `5/5`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 2`（`4/4` 通过，`unknownCount=0`，`gatesExit=0`）
  - `bash scripts/ci.sh`
- **量反映不了的完成条件**：
  - `Q06-C2-P1` 必须使用真实 PostgreSQL 多连接并发执行（`@async.with_task_group` + `max_connections >= 8`）而非顺序模拟；
  - 真实坏真值自查（如移除 PG `FOR UPDATE` 或移除清理分区保护）留证于 `evidence/cycle-<c>/`。
- **初始步划分**：
  - **`M-02 Step 2.1`**：落地并验证真实 PostgreSQL 多连接并发 `handle_async_return`（分区 `ORDER BY id ASC FOR UPDATE` 序列化、同任务与同分区双序竞态）以及 `RequireSerializableRetry` 升级与冲突重试收敛，达成 `Q06-C2-P1, Q06-C2-P2`（`progress: 5 -> 7`）。
  - **`M-02 Step 2.2`**：实现并验证 `cleanup_async_tasks` 全套契约（终态过滤、活跃态 fail-fast、防陈旧复活分区跳过、删除触发 `SERIALIZABLE` 升级、逐表事务隔离与结构化 `MaintenanceFailed` 汇总报告），达成 `Q06-C2-R1, Q06-C2-R2`（`progress: 7 -> 9`），标 `M-02` 为 `待审`。

### M-03（生成式防线、并行目录卫生与合入 `main`）

- **可观察结果**：建成确定性 `mulberry32` 驱动的 `async_computation_generative_fuzz` 套件与 5 类坏真值敏感性资格化，40 CI 种子与 150 扩展种子在 SQLite + 真实 PG × `native`/`js` 全部零失败；严格通过并行目录边界与向后兼容校验；合入最新 `origin/main` 后通过全量 `bash scripts/ci.sh`，经 PR 合入 `main`，并在 `origin/main` 干净克隆上复验全绿。
- **验收命令**：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all`（`12/12` 通过，`unknownCount=0`，`gatesExit=0`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150`（`3/3` 通过，`0` 失败）
  - `bash scripts/ci.sh`（合入 `main` 后在 `origin/main` 干净克隆上复验退出码 `0`，并运行 `check_q06_gates.mjs . --skip-boundary` 验证 `0` 架构违例与 `0` 孤儿库）
- **量反映不了的完成条件**：
  - 5 类坏真值注入均打印精确 `seed` 与 `step` 且双后端必红；
  - `check_q06_gates.mjs` 经 `[c6]` 复评口径修订后通过 `4` 负向 + `1` 正向对照（留证 `evidence/cycle-6/check_q06_gates_controls.log`），对 `OOS-01`（`src/activity` 2 项无 `mut`/无 `Ref` 递归值树）在 `outOfScopeBaselineNotes` 中透明呈现而非隐藏；
  - `git merge origin/main`（禁用 rebase）零冲突残留，`gh pr merge --merge` 已将分支合入 `main`，`git merge-base --is-ancestor HEAD origin/main` 在合入提交上成立（终态记录提交留待主 agent 终态合入）。
- **初始步划分**：
  - **`M-03 Step 3.1`**：实现 `async_computation_generative_fuzz`、独立状态模型预言机、5 类坏真值资格化测试与并行目录卫生/向后兼容测试，达成 `Q06-C3-Z1, Q06-C3-Z2, Q06-C3-Z3`（`progress: 9 -> 12`），并在 `AXIOM_ASYNC_FUZZ_SEEDS=150` 下双后端零失败验证。
  - **`M-03 Step 3.2`**：执行 `git fetch origin && git merge origin/main`（如 `origin/main` 已合入 `Q-04`/`Q-05`，按仓库规则无损解决冲突）、按 `[c6]` 运行期复评裁决修订并资格化 `check_q06_gates.mjs`（留证 `evidence/cycle-6/check_q06_gates_controls.log`）、重跑全量 `bash scripts/ci.sh`、`check_q06_gates.mjs .`、`check_q06_contracts.mjs . --contract all` 与 `--fuzz-seeds 150`、推送 `origin axiom-async-computations`、`gh pr create --fill` 并 `gh pr merge --merge` 合入 `main`，标 `M-03` 为 `待审` 交由独立验收者在 `origin/main` 干净克隆上执行最终全量核验。

## 7. 估算与硬预算

- **单位成本参照来源**：沿用本仓库前序任务 `Q-03` 终止总结实测值（`docs/axiom-erstorage-views-and-fuzz/retro.md`）：
  - 工作者实测均值：`18.3 min/步`（新功能步 `22.3 min/步`，缺陷续用修复 `10.3 min/步`）；
  - 独立验收者实测均值：`8.3 min/圈`；
  - 独立评审实测均值：`4.75 min/轮`；运行期复评频率 `0/9 = 0.00`；
  - 本任务 `check_q06_contracts.mjs` 全量双后端实测：`39.57 s/次`（`3280.32 ms/单元`）；PG 150 种子重置开销 `0.46 s`。
- **预计总圈数 `C = 7`**：
  - `6` 个规划步（`M-01` 2 步 + `M-02` 2 步 + `M-03` 2 步）+ `1` 圈对抗审查/合并修复缓冲 = `7` 圈；
  - 预计总活动墙钟：工作者 `~130 min` + 验收者 `~58 min` + 立项/评审 `~18 min` ≈ `206 min`；
  - **关键假设**：`origin/main` 上并发合入的 `Q-04`/`Q-05` 不修改 `src/runtime/` 既有内部文件（符合路线图各自独占写目录边界），且 `M-02` PG 并发测试不触发 `libpq` 驱动底层缺陷。
  - **下一次估算核对点**：`M-01` 标为 `已完成` 时对照实际圈数与单步耗时校核 `C`（已于 Cycle 2 校核命中；Cycle 6 运行期复评复核实测：前 5 圈全部一次通过且 `M-01`/`M-02` 已完成、Cycle 6 为本次复评、Cycle 7 为 `origin/main` 干净克隆终验，合计正好 `7` 圈，`C = 7` 无需上调）。
- **硬预算**：
  - 外部付费调用预算上限：`0`（来源：Task「价值判断」；已用量：`0`）；
  - 时间与圈数硬上限：无用户给定硬上限（`C = 7` 仅为参照估算，到达不触发停止）。
