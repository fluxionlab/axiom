# 验收记录：axiom-async-computations

## 未闭合缺陷

无（Cycle 1 在提交 `2341a2e` / 代码提交 `51f2f1c` 的干净克隆上独立复验 `M-01 Step 1.1` 通过，未发现阻塞性实现缺陷或验证缺口；结论：**接受**，`M-01` 按计划保持 `开放`）。

## 根因与范围

无（本圈无实现缺陷或验证缺口）。

- **Cycle 1 预期逐条核对（干净克隆独立实测）**：
  1. **推进预期**（`Q06-C1-S1..S3` 在 `native`/`js` 双后端及 SQLite + 真实 PG 等量通过，`q06ContractCellsPassing >= 3` 且 `unknownCount == 0`）：**命中** — 独立复验 `check_q06_contracts.mjs . --contract 1` 报 `q06ContractCellsPassing = 3`，`passedCells = [Q06-C1-S1 (1/1), Q06-C1-S2 (1/1), Q06-C1-S3 (1/1)]`，`unknownCount = 0`，`failedCells = [Q06-C1-S4, Q06-C1-S5]`（预期留待 `Step 1.2`）。
  2. **兼容与隔离预期**（`src/runtime/pkg.generated.mbti` 既有公开签名零删改，`check_q06_gates.mjs .` 退出码 `0`）：**命中** — `git diff d61f6a0..HEAD -- src/runtime/pkg.generated.mbti` 既有行删除数为 `0`；`check_q06_gates.mjs . --base-ref main` 退出码 `0`（`9/9` 通过，`writeBoundary.violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`）。
  3. **门禁预期**（`bash scripts/ci.sh` 退出码 `0`，既有 `113/113` 零退化 + 新增通过）：**命中** — 干净克隆运行 `bash scripts/ci.sh` 退出码 `0`（`moon fmt --check` 通过、`moon info` 零漂移、`moon check --deny-warn` `native`/`js` 双过、`wasm-gc 10/10`、`native 117/117`、`js 117/117`），跑后再次校验 `check_q06_gates.mjs` 确认 `0` 孤儿 PG 库。
- **对抗性代码审查结论**：逐文件核验 `src/runtime/{async_hook,scheduler,controller,business_transaction,retention}.mbt`（含全部 17 处 `propagate_with_async_hooks` 调用点）与 `src/async_computations/{types,ddl,handle,engine,async_lifecycle_test}.mbt` 对齐 `D-01..D-04` 与 `interaqt` 语义基线，并核实立项评审 `N-01..N-03` 均已落位；未发现阻塞性问题。

## 下一步要达成的结果

- **目标步**：`M-01 Step 1.2`（完成本步并通过全部 `M-01` 验收命令与坏真值自查后，将 `M-01` 标为 `待审`，交独立验收者执行完整 `M-01` 里程碑验收与 `R-04` 风险退休核验）。
- **要成立的不变量与输入范围**：
  1. **新鲜度分区与数据上下文物理作废解耦（`REQ-03` / `REQ-04` / `Q06-C1-S4`）**：
     - `Sync` 或 `Resolved` 产出即时结果（**包含计算输出值与宿主/全局当前存储值完全相等的情形**）时，按数据上下文身份（`Property` 仅删该宿主当前持链的 `pending`/`success` 行；`Global`/`Entity`/`Relation` 删本计算整张任务表的 `pending`/`success` 行）物理删除未投递行，**不受自定义 `freshnessKey` 影响**；
     - 外部 worker 对已被物理作废的任务行执行按 `id` 盲写（`complete_task_as_worker` / `staleBlindWrite`）必须命中 `0` 行且不复活，随后 `handle_async_return` 返回 `missing-task`；
     - `handle_async_return` 的最新性判定严格按同 `freshnessKey` 分区**全部存活行**（跨记录共享自定义 `freshnessKey`、含终态 `applied`/`skipped` 行与无宿主链接孤儿行）的最大数值 `id` 校验：非最新者（无论 `pending` 或 `success`）标记 `skipped` 返回 `stale-task`；最新但仍为 `pending` 者保持 `pending` 不变返回 `task-not-success`；终态 `applied`/`skipped` 重入幂等短路返回 `already-handled`；缺失行返回 `missing-task`。
  2. **1:1 宿主持链置换与全写路径删宿主孤儿停放（`REQ-02` / `REQ-04` / `Q06-C1-S5`）**：
     - `Property` 作用域（实体属性与关系属性）同一宿主连续调度新异步任务时，旧任务 `host_record_id` 被置换为 `NULL` 脱链；
     - 宿主删除覆盖全部写路径——`dispatch`、`delete_fact`、`delete_relation`、`maintain_entity_retention` 以及 `run_in_business_transaction`（含内层 `SAVEPOINT` 局部回滚时**不误脱链**、外层删宿主提交后**正确脱链**）——均在事务内将持链任务脱链（遵守 `ParkOrphanedRecord` 默认停放语义，并验证 `DeleteOnHostDelete` 如被触发时的行为边界）；
     - 对脱链/宿主已删的 `Property` 任务调用 `handle_async_return`：优先于 `stale-task` 与 `async_return` 回调拦截，标记 `skipped` 返回 `orphaned-record`；再次投递返回 `already-handled`；即便外部 worker 事后对已停放的孤儿行盲写复活为 `success`，再次投递仍被孤儿守卫拦截并返回 `orphaned-record`（永不崩溃或误 apply）。
  3. **真实生产代码坏真值自查（`M-01` 量反映不了的完成条件）**：
     - 至少执行 2 项覆盖核心不变量的真实生产代码坏真值探针（例如：(a) 移除 `apply_computation_output` 值相等短路前的 `on_sync_output_produced` 调用或按默认 `freshnessKey` 代替上下文作废；(b) 将孤儿守卫置后于最新性判定或 `async_return`），证明双后端（`native` 与 `js`）均精准变红，还原后全绿，完整留证于 `docs/axiom-async-computations/evidence/cycle-2/`。
- **判定标准与完成条件**：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1` 退出码 `0`（`Q06-C1-S1..S5` 全部 `5/5` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 等量通过，`unknownCount == 0`，`gatesExit == 0`）；
  - `bash scripts/ci.sh` 退出码 `0`（全量零退化、`moon fmt --check` / `moon info` / `moon check --deny-warn` / `wasm-gc` / `native` / `js` 全绿）；
  - `src/runtime/pkg.generated.mbti` 相对基线 `d61f6a0` 零既有签名破坏，`check_q06_gates.mjs .` 退出码 `0`（`0` 写边界违例、`0` 孤儿 PG 库）；
  - 推送检查点至 `origin axiom-async-computations`，将 `M-01` 标为 `待审`，留证至 `docs/axiom-async-computations/evidence/cycle-2/` 并填写「工作者提案」。
- **下一圈（Cycle 2）可二元判定预期**：
  1. **推进预期**：`check_q06_contracts.mjs . --contract 1` 退出码 `0`，`Q06-C1-S1..S5` 全部 `5/5` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 等量通过（`q06ContractCellsPassing >= 5`, `unknownCount == 0`）；
  2. **坏真值敏感性与兼容隔离预期**：至少 2 项针对上下文作废/孤儿守卫的真实坏真值探针双后端必红留证，`src/runtime/pkg.generated.mbti` 既有签名零删改，`check_q06_gates.mjs .` 退出码 `0`（`0` 写边界违例、`0` 孤儿 PG 库）；
  3. **门禁预期**：`bash scripts/ci.sh` 在检查点提交上退出码 `0`，且 `M-01` 具备标为 `已完成` 与退休 `R-04` 的全部条件。
- **预计投入**：工作者活动墙钟 `15–20 min`；独立验收者 `7–10 min`。

## 门禁

- **当前应红**（待 `M-02` / `M-03` 补齐）：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 2`
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 3`
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all`
- **本步完成应绿**（`M-01 Step 1.2` / `M-01 待审`）：
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs .`（`failedCount == 0`, `unknownCount == 0`, `writeBoundary.violations == []`, `orphanDbsForWorktree == []`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1`（退出码 `0`，`5/5` 通过，`unknownCount == 0`, `gatesExit == 0`）
- **不得退化**：
  - `bash scripts/ci.sh`（退出码 `0`，`wasm-gc 10/10`、`native >= 117`、`js >= 117` 零失败）

## 工作者提案

- **本步完成内容（`M-01 Step 1.2`，代码检查点提交 `4ea6eab`）**：
  1. **系统核实并落地 `Q06-C1-S4`（新鲜度分区 vs 数据上下文物理作废解耦、`REQ-03` / `REQ-04`）**（`src/async_computations/async_freshness_and_orphan_test.mbt`）：
     - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`，`axiom_test_<wt_hash>_q06_c1_s4_*`）× `native` / `js` 双后端上系统验证：
       - `Property` 作用域：`Sync` 与 `Resolved` 产出即时结果（包含新产出值与当前已存值完全相等的情形，以及任务已处 `success` 状态的情形）均按宿主身份物理删除未投递行，**不受自定义 `freshnessKey` 影响**，且绝不误删共享同一自定义 `freshnessKey` 的另一宿主任务；终态 `applied`/`skipped` 行在同步作废后完整保留；
       - `Global` / `Entity` / `Relation` 作用域：等值 `Sync` / `Resolved` / `Resolved(NoOp)` / 空 `SyncRelationLinks([])` 均按整表身份物理删除不同自定义 `freshnessKey` 下的全部 `pending`/`success` 行，并保留终态行；
       - 外部 worker 对已物理作废任务行执行盲写（`complete_task_as_worker` / `staleBlindWrite`）返回 `0` 行受影响且永不复活，随后 `handle_async_return` 返回 `Skipped(MissingTask)`（`missing-task`）；
       - 表全局 `freshnessKey` 最大数值 ID 判定覆盖跨记录共享分区、`pending` / `applied` / `skipped` / 孤儿行全量存活行：非最新者（无论 `success` 还是 `pending`）一律标记 `skipped` 返回 `stale-task`；最新但 `pending` 者保持不变返回 `task-not-success`；终态重入返回 `already-handled`；不存在 ID 返回 `missing-task`；
       - 验证「1:1 置换脱链 + 同步物理作废」双机制合围（被置换旧任务经孤儿守卫中和，当前持链任务经物理删除中和）及显式 `invalidate_unapplied_tasks(PropertyHost | All)` API 边界。
  2. **系统核实并落地 `Q06-C1-S5`（1:1 宿主持链置换、全写路径删宿主孤儿停放与 `DeleteOnHostDelete` 边界、`REQ-02` / `REQ-04`）**（`src/async_computations/async_freshness_and_orphan_test.mbt`）：
     - 在 SQLite 与真实 PostgreSQL × `native` / `js` 双后端上系统验证：
       - `Property` 作用域（实体属性与关系属性）同一宿主连续调度新任务时，旧任务 `host_record_id` 置换为 `NULL` 脱链；
       - 孤儿守卫严格优先于 `stale-task` 与 `async_return` 回调（同时满足脱链与非最新时返回 `orphaned-record` 且 `async_return` 调用次数 `0` 增量），重投递短路 `already-handled`，即便外部 worker 盲写将已停放孤儿复活为 `success`，再次投递仍拦截返回 `orphaned-record` 且不调用 `async_return`；同时验证绕过钩子直接 SQL 删宿主的防御性 Step 4 兜底路径；
       - 覆盖全部宿主删除写路径：`controller.dispatch`、`controller.delete_fact`、`controller.delete_relation`（含端点实体删除级联删关系）、`controller.maintain_entity_retention`（TTL 淘汰）以及 `controller.run_in_business_transaction`（验证 `after_dispatch` 在 `propagate_with_async_hooks` 已执行脱链 SQL 后抛错触发内层 `SAVEPOINT` 回滚时**原子恢复 `host_record_id` 不误脱链**、外层 BT 提交正确脱链、外层 BT 中止完整回滚脱链）；
       - 验证 `OrphanTaskPolicy::DeleteOnHostDelete` 边界：宿主删除时物理删除未投递（`pending`/`success`）行、保留并脱链终态（`applied`）行。
  3. **真实生产代码坏真值自查（3 项双后端探针，留证于 `docs/axiom-async-computations/evidence/cycle-2/self_check_bad_truth.log`）**：
     - 探针 1（`src/runtime/scheduler.mbt` 将 `on_sync_output_produced` 移入 `rec.get(property) != Some(new_val)` 之后，破坏等值同步产出作废）：`native` 与 `js` 均立即变红（`Q06-C1-S4` 等 3 项失败，`exitCode=2`）；
     - 探针 2（`src/async_computations/engine.mbt` 将 `PropertyHost` 作废改为按 `freshness_key = host_id` 过滤，破坏上下文与分区解耦）：`native` 与 `js` 均立即变红（`Q06-C1-S4` 失败，`exitCode=2`）；
     - 探针 3（`src/async_computations/engine.mbt` 将 Step 4 孤儿守卫移至 Step 5 最新性检查之后）：`native` 与 `js` 均立即变红（`Q06-C1-S5` 失败：`Skipped(StaleTask) != Skipped(OrphanedRecord)`，`exitCode=2`）；
     - 还原后 `native` 与 `js` 均 `5/5` 全绿。
  4. **全量验收命令、兼容检查与门禁自测**：
     - `git diff d61f6a0 -- src/runtime/pkg.generated.mbti`：既有公开行删除数 `0`（`evidence/cycle-2/runtime_mbti_diff.log`）；
     - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1`：退出码 `0`，`q06ContractCellsPassing = 5/12`，Contract 1 `5/5`（`Q06-C1-S1..S5` 均 `nativeOk=1, jsOk=1`），`unknownCount = 0`，`gatesExit = 0`（`evidence/cycle-2/check_q06_contracts_c1.log`）；
     - `bash scripts/ci.sh`：退出码 `0`（`moon fmt --check`、`moon info` 零漂移、`moon check --deny-warn` `native`/`js`、`wasm-gc 10/10`、`native 119/119`、`js 119/119`）（`evidence/cycle-2/ci.log`）；
     - `node docs/axiom-async-computations/reference/check_q06_gates.mjs .`：退出码 `0`（`9/9` 通过，`writeBoundary.violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`）（`evidence/cycle-2/check_q06_gates.log`）。
- **实际投入**：活动墙钟约 `12 min`（在预计 `15–20 min` 之内）。
- **对照预期的完成情况**：
  1. 推进预期（`check_q06_contracts.mjs . --contract 1` 退出码 `0`，`Q06-C1-S1..S5` `5/5` 等量通过，`unknownCount == 0`）：自测达成（`5/5`，`unknownCount = 0`）；
  2. 坏真值敏感性与兼容隔离预期（>=2 项真实坏真值探针双后端必红留证、`src/runtime/pkg.generated.mbti` 零删改、`check_q06_gates.mjs .` 退出码 `0`）：自测达成（3 项探针全红后还原全绿、`RUNTIME_MBTI_REMOVED_LINES=0`、`gatesExit=0`、`0` 孤儿库）；
  3. 门禁预期（`bash scripts/ci.sh` 退出码 `0`，`M-01` 标为 `待审`）：自测达成，已在设计文档里程碑表将 `M-01` 标为 `待审`。
- **进度量的本步值及来源**：`q06-contract-cells-passing = 5`（来源：`docs/axiom-async-computations/evidence/cycle-2/check_q06_contracts_c1.log`；由独立验收者在干净克隆上独立复跑并调用 `progress append` 记账）。
- **下一步提案及理由**：提案在 Cycle 2 独立验收者核验 `M-01` 完成并退休 `R-04` 后，进入 `M-02 Step 2.1`（真实 PostgreSQL 多连接并发 `handle_async_return` 投递防覆写零死锁验证与 `RequireSerializableRetry` 升级/冲突重试收敛，达成 `Q06-C2-P1, Q06-C2-P2`，`progress: 5 -> 7`）。理由：`M-01` 核心单连接四作用域生命周期、新鲜度/作废解耦与孤儿停放契约已 100% 闭环，下一步直接消解 `R-05` 高风险真实 PG 多连接并发面。
- **复评或换量提案**：无（进度量 `q06-contract-cells-passing` 准确反映当前剩余契约单元，前两步投入均优于预期，无需复评或换量）。
- **向主 agent 提过的问题及得到的回答**：无（本步无未决设计歧义）。
