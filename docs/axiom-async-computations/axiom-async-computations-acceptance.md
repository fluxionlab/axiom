# 验收记录：axiom-async-computations

## 未闭合缺陷

无（首次立项评审刚通过，尚未进入实现圈）。

## 根因与范围

无（尚无实现缺陷或验证缺口）。

## 下一步要达成的结果

- **目标步**：`M-01 Step 1.1`（`M-01` 仍保持 `开放`，本步完成后交独立验收者核验）。
- **要成立的不变量与范围**：
  1. `src/runtime/` 仅作纯增量向后兼容扩展（`D-02`）：新增 `AsyncTaskLifecycleHook`、`Controller::register_async_hook`、`run_in_retryable_framework_transaction`、`propagate_mutations_in_tx`、`notify_after_commit`、`dialect`、`capabilities` 及 `Scheduler::initialize_all_with_async_hooks` / `propagate_with_async_hooks`（覆盖 `src/runtime/{controller,business_transaction,retention}.mbt` 全部 `propagate` 调用点，且 `handles` 为空时亦不跳过 `on_mutations_propagated`）；`src/runtime/pkg.generated.mbti` 对既有公开签名零破坏。
  2. 新建 `src/async_computations/` 子包（`supported_targets = "native+js"`，遵守 `ALLOWED_DAG`、零 FFI、零全局可变状态、Perceus 无环，提交最新 `pkg.generated.mbti`），实现：
     - 覆盖 `property`（实体属性与关系属性）、`global`、`entity`、`relation` 四类作用域的每计算独立 SQL 任务表自动建表（SQLite `INTEGER PRIMARY KEY AUTOINCREMENT` / PG `BIGSERIAL PRIMARY KEY`，表名与衍生索引名经 `SchemaDialect::validate_identifier_length` 或有界命名避免 PG 63 字节截断）并在 `Controller::setup` 自动建表；
     - `global` / `entity` / `relation` 自定义异步计算在 `setup` 期不盲目触发初始计算；
     - 实体/关系更新中依赖属性无真实值变化（同值写入或仅改无关字段）时不误触发重复异步任务；
     - 单次计算在 `Sync` / `Resolved` / `Async` / `Skip` 四种结果间动态交错，以及基础 `handle_async_return`（含将 `applied` 写入并经 `Scheduler` 传播至下游同步/派生计算）。
- **判定标准与完成条件**：
  - 契约单元 `Q06-C1-S1`、`Q06-C1-S2`、`Q06-C1-S3` 在 `--target native` 与 `--target js` 双后端及 SQLite + 真实 PostgreSQL（`127.0.0.1:55439`，使用 `axiom_test_<wt_hash>_*` 隔离库且测试后零残留）上等量通过（`nativeOk == jsOk > 0`, `nativeFail == jsFail == 0`, `unknownCount == 0`）；
  - `check_q06_gates.mjs .` 全部通过（`failedCount == 0`, `unknownCount == 0`, `writeBoundary.violations == []`, `orphanDbsForWorktree == []`）；
  - `moon fmt --check`、`moon info` / `moon info --target js` 零漂移零分歧、`moon check --deny-warn --target native/js` 全绿；
  - 形成检查点提交并推送至 `origin axiom-async-computations`，输出留证至 `docs/axiom-async-computations/evidence/cycle-1/`，写入「工作者提案」。
- **下一圈（Cycle 1）可二元判定预期**：
  1. **推进预期**：`check_q06_contracts.mjs . --contract 1` 报告 `Q06-C1-S1`、`Q06-C1-S2`、`Q06-C1-S3` 三项在 `native` 与 `js` 双后端等量通过（`q06ContractCellsPassing >= 3` 且 `unknownCount == 0`），覆盖 SQLite 与真实 PostgreSQL 四类作用域；
  2. **兼容与隔离预期**：`src/runtime/pkg.generated.mbti` 相对基线 `d61f6a0` 无任何既有公开签名删改，且 `check_q06_gates.mjs .` 退出码为 `0`（零写边界违例、零 DAG/Perceus/全局状态违例、零孤儿 PG 库）；
  3. **门禁预期**：`bash scripts/ci.sh` 在检查点提交上退出码为 `0`（既有 `113/113` 零退化 + 新增 `src/async_computations` 全部通过）。
- **预计投入**：工作者活动墙钟 `20–25 min`（参照 `Q-03` 新功能步均值 `22.3 min/步`）；独立验收者 `7–10 min`（参照 `Q-03` 均值 `8.3 min/圈`）。

## 门禁

- **当前应红**（本步后仍预期红，待 `M-01 Step 1.2` / `M-02` / `M-03` 补齐）：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1`（`Q06-C1-S4, Q06-C1-S5` 留待 `Step 1.2`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all`
- **本步完成应绿**（`M-01 Step 1.1`）：
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs .`
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1` 中 `Q06-C1-S1`, `Q06-C1-S2`, `Q06-C1-S3` 进入 `passedCells` 且 `unknownCount == 0`, `gatesExit == 0`
- **不得退化**：
  - `bash scripts/ci.sh`（退出码 `0`，`wasm-gc 10/10`、`native >= 113`、`js >= 113` 零失败）

## 工作者提案

- **本步（`M-01 Step 1.1`）完成了什么**：
  1. 在 `src/runtime/` 完成纯增量向后兼容扩展（`D-02` + `N-02` + `N-03`）：
     - 新增 `src/runtime/async_hook.mbt` 定义 `AsyncTaskLifecycleHook`（`on_setup`、`should_skip_setup_init`、`on_sync_output_produced`、`on_async_scheduled`、`on_mutations_propagated`）；
     - 在 `src/runtime/scheduler.mbt` 新增 `Scheduler::initialize_all_with_async_hooks` 与 `Scheduler::propagate_with_async_hooks`（原 `initialize_all` / `propagate` 签名与语义保持 100% 不变）：`Global`/`Entity`/`Relation` 尊重 `should_skip_setup_init`；`ComputationOutput::Value` 在值相等短路之前无条件调用 `on_sync_output_produced`；`handles` 为空时仍调用 `on_mutations_propagated`（`N-02`）；支持 `start_rank` 从生产者下游开始传播防止自触发环；
     - 在 `src/runtime/controller.mbt` 新增 `register_async_hook`、`dialect`、`capabilities`、`run_in_retryable_framework_transaction`、`propagate_mutations_in_tx`（支持 `from_computation_id` 与 `run_before_commit` 拆步以支持 `N-03`）、`notify_before_commit_in_tx`、`notify_after_commit`，并将 `controller.mbt`、`business_transaction.mbt`（含 `StorageTransactionScope::create_fact`）与 `retention.mbt` 全部 17 处 `sched.propagate` 调用统一收口至 `propagate_with_async_hooks`；
     - 新增 `src/runtime/async_hook_test.mbt` 验证零计算句柄场景下 `create_fact` / `delete_fact` / `StorageTransactionScope::create_fact` / `BusinessTransactionScope` / `maintain_entity_retention` 均稳定送达 `on_mutations_propagated`。
  2. 新建 `src/async_computations/` 子包（`supported_targets = "native+js"`，遵守 `ALLOWED_DAG`、零 FFI、零全局可变状态、Perceus 无环，提交最新 `pkg.generated.mbti`）：
     - `types.mbt`：定义 `AsyncTaskStatus`、`AsyncReturnSkipReason`、`AsyncReturnOutcome`、`AsyncRelationLink`、`AsyncReturnApplyResult`、`AsyncComputeOutcome`、`AsyncReturnContext`、`AsyncTaskRecord`、`AsyncInvalidationScope`、`AsyncCleanupTableReport`、`AsyncCleanupFailure`、`AsyncError` 与不可变 `AsyncComputationDef`；
     - `ddl.mbt`：实现四作用域专用 SQL 任务表 DDL（SQLite `INTEGER PRIMARY KEY AUTOINCREMENT` / PostgreSQL `BIGSERIAL PRIMARY KEY`）、PG 63 字节 NAMEDATALEN 有界索引命名 `bounded_async_index_name`（`N-01`）及 `freshnessKey` 决议顺序（`D-03`）；
     - `handle.mbt`：实现无反向引用的 `AsyncComputationHandle` 适配器、同值/无关字段更新过滤及 `Resolved`/`SyncEntityRecords`/`SyncRelationLinks`/`handle_async_return` 共享单一写路径 `apply_return_result_in_tx`；
     - `engine.mbt`：实现 `AsyncComputationEngine`（Arena 无环索引）、`AsyncTaskLifecycleHook` 完整挂接（建表、跳过非属性 `setup` 盲跑、上下文物理作废、1:1 宿主持链置换、宿主删除脱链）及 7 步 `handle_async_return`（含 PG 分区升序 `ORDER BY id ASC FOR UPDATE` 行锁、在 `before_commit` 前更新 `status='applied'` 满足 `N-03`、下游拓扑传播与 `after_commit` 通知）；
     - `async_lifecycle_test.mbt`：实现覆盖 SQLite + 真实 PostgreSQL（`127.0.0.1:55439`，隔离库前缀 `axiom_test_<wt_hash>_*`）的 `[Q06-C1-S1]`、`[Q06-C1-S2]`、`[Q06-C1-S3]` 全套契约测试（含实体与关系宿主属性、长表名 PG 有界索引、4 模式动态交错、同值/无关字段无重复任务、`dispatch` 交互路径、`setup` 零盲跑、整表上下文作废、派生实体/关系替换与补丁写回及下游同步传播）。
  3. 自查（坏真值探针）：临时破坏 `should_skip_setup_init` 与调换 `before_commit` / `mark_applied` 顺序，确认 `native` 与 `js` 双后端均精准变红，还原后全绿（证据：`docs/axiom-async-computations/evidence/cycle-1/self_check_bad_truth.log`）。
- **检查点提交**：代码与接口提交 `51f2f1c`（及本轮证据/记录提交，均已推送至 `origin axiom-async-computations`）。
- **实际投入**：工作者活动墙钟约 19 分钟（低于预计 20–25 分钟）。
- **对照预期的完成情况**：
  1. 推进预期：`check_q06_contracts.mjs . --contract 1` 报告 `Q06-C1-S1`、`Q06-C1-S2`、`Q06-C1-S3` 三项在 `native` 与 `js` 双后端等量通过（`nativeOk=1, jsOk=1`），`q06ContractCellsPassing = 3`，`unknownCount = 0`（证据：`docs/axiom-async-computations/evidence/cycle-1/check_q06_contracts_c1.log`）；
  2. 兼容与隔离预期：`src/runtime/pkg.generated.mbti` 相对基线 `d61f6a0` 删除既有行数为 `0`（证据：`docs/axiom-async-computations/evidence/cycle-1/runtime_mbti_diff.log`），`check_q06_gates.mjs .` 退出码 `0`（`9/9` 通过，0 写边界违例，0 孤儿 PG 库；证据：`docs/axiom-async-computations/evidence/cycle-1/check_q06_gates.log`）；
  3. 门禁预期：`bash scripts/ci.sh` 退出码 `0`（`moon fmt --check`、`moon info` / `moon info --target js` 零分歧、`moon check --deny-warn` 双后端、`wasm-gc 10/10`、`native 117/117`、`js 117/117` 全绿；证据：`docs/axiom-async-computations/evidence/cycle-1/ci.log`）。
- **进度量的本步值及来源**：`q06-contract-cells-passing = 3`（来源：`docs/axiom-async-computations/evidence/cycle-1/check_q06_contracts_c1.log`；`M-01` 仍保持 `开放`，待 `Step 1.2` 完成 `Q06-C1-S4, S5` 后标 `待审`）。
- **下一步提案及理由**：进入 `M-01 Step 1.2`——补齐并系统验证 `Q06-C1-S4`（`freshnessKey` 分区全局最大 ID 最新性跨记录/终态/孤儿行判定 vs 数据上下文物理作废解耦，含同值同步输出亦作废、`staleBlindWrite` no-op、`stale-task`/`task-not-success`/`already-handled`/`missing-task` 全返回码）与 `Q06-C1-S5`（1:1 宿主持链置换与 `dispatch`/`delete_fact`/`delete_relation`/`maintain_entity_retention`/`BT` savepoint 回滚等全写路径删宿主孤儿停放、`orphaned-record` 优先于 `stale-task` 与 `already-handled` 重入幂等），完成 `M-01` 坏真值自查并将 `M-01` 标为 `待审`。
- **复评或换量提案**：无（进度量准确反映当前里程碑剩余工作，决定与估算均成立）。
- **向主 agent 提过的问题及得到的回答**：无（Task、设计与项目规则已清晰覆盖本步全部契约与细节）。
