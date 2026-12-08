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

（待 Cycle 1 工作者填写）
