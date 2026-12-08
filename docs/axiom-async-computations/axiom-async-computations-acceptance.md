# 验收记录：axiom-async-computations

## 未闭合缺陷

无（Cycle 2 在提交 `61ff8c1` / 代码提交 `4ea6eab` 的干净克隆上独立完成 `M-01` 完整待审验收，全部预期命中，未发现阻塞性实现缺陷或验证缺口；结论：**接受**，`M-01` 标为 `已完成`，`R-04` 标为 `已退休`，当前里程碑推进至 `M-02`，下一步进入 `M-02 Step 2.1`）。

## 根因与范围

无（本圈无实现缺陷或验证缺口）。

- **Cycle 2 预期逐条核对（干净克隆 `/tmp/axiom-q06-verify-c2-77199` 独立实测，核验后已清理）**：
  1. **推进预期**（`check_q06_contracts.mjs . --contract 1` 退出码 `0`，`Q06-C1-S1..S5` 全部 `5/5` 在 `native`/`js` 双后端及 SQLite + 真实 PG 等量通过，`q06ContractCellsPassing >= 5`, `unknownCount == 0`）：**命中** — 干净克隆实测退出码 `0`，`q06ContractCellsPassing = 5/12`，Contract 1 `5/5`（`Q06-C1-S1..S5` 均 `nativeOk=1, jsOk=1`），`unknownCount = 0`，`gatesExit = 0`，`native 119/119`，`js 119/119`。
  2. **坏真值敏感性与兼容隔离预期**（至少 2 项真实坏真值探针双后端必红留证、`src/runtime/pkg.generated.mbti` 既有签名零删改、`check_q06_gates.mjs .` 退出码 `0`）：**命中** — 核验工作者 3 项真实生产代码坏真值探针留证（`evidence/cycle-2/self_check_bad_truth.log`），并由本验收者在干净克隆内独立追加第 4 项坏真值探针（禁用 `insert_pending_task_in_tx` 1:1 宿主持链置换，`native` 与 `js` 均精准变红 `exitCode=2`，命中 `Q06-C1-S4` 与 `Q06-C1-S5`）；`git diff d61f6a0..HEAD -- src/runtime/pkg.generated.mbti` 既有公开行删除数 `0`；`check_q06_gates.mjs . --base-ref d61f6a0` 退出码 `0`（`9/9` 通过，`writeBoundary.violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`）。
  3. **门禁预期**（`bash scripts/ci.sh` 在检查点提交上退出码 `0`，且 `M-01` 具备标为 `已完成` 与退休 `R-04` 的全部条件）：**命中** — 干净克隆运行 `bash scripts/ci.sh` 退出码 `0`（`moon fmt --check` 通过、`moon info` 零漂移、`moon check --deny-warn` `native`/`js` 双过、`wasm-gc 10/10`、`native 119/119`、`js 119/119`）；跑后再次运行 `check_q06_gates.mjs` 确认 `totalAxiomTestDbs = 0`。
  4. **投入预期**（工作者 `15–20 min`，验收者 `7–10 min`）：**命中**（工作者约 `12 min` 且全部主要预期命中；验收者约 `5 min`）。
  5. **估算核对点（`M-01` 完成校核）**：`M-01` 预计 2 圈，实测 2 圈完成（累计工作者约 `31 min`、验收者约 `9.5 min`），单步/单圈耗时均显著优于基线假设，`C = 7` 仍具充足缓冲，无需调整或复评。
- **对抗性代码审查结论**：逐行核验 `src/async_computations/{types,ddl,handle,engine,async_freshness_and_orphan_test}.mbt`、`src/runtime/{controller,scheduler,business_transaction,retention}.mbt`（确认零遗漏 `.propagate(` / `.initialize_all(` 调用点）并与 `/Users/camus/Work/interqat/interaqt/src/runtime/Scheduler.ts` L1243–1435 逐项比对，确认 7 步 `handle_async_return` 顺序、全作用域物理作废解耦、全写路径删宿主脱链与 `SAVEPOINT` 原子回滚语义一致，无阻塞性缺陷。

## 下一步要达成的结果

- **目标步**：`M-02 Step 2.1`（本步为 `M-02` 第一步，完成后 `M-02` 保持 `开放`，待 `M-02 Step 2.2` 补齐 `cleanup_async_tasks` 契约 `Q06-C2-R1, Q06-C2-R2` 后再标 `M-02` 为 `待审`）。
- **要成立的不变量与输入范围**：
  1. **真实 PostgreSQL 多连接并发 `handle_async_return` 防覆写与零死锁（`REQ-05` / `Q06-C2-P1`）**：
     - 必须在真实 PostgreSQL（`127.0.0.1:55439`，使用独立连接池且 `max_connections >= 8`）上通过真实多任务并发（`@async.with_task_group`）执行，严禁顺序模拟；
     - **同任务并发竞态**：多连接并发对同一 `success` 任务调用 `handle_async_return`，恰好 `1` 次返回 `Applied`，其余全部返回 `Skipped(AlreadyHandled)`，`async_return` 有效提交仅生效一次，下游派生计算状态一致且无死锁/无未处理错误；
     - **同 `freshnessKey` 分区新旧任务双序并发竞态**：在同一 `freshnessKey` 分区下同时存在低 ID 旧 `success` 任务与高 ID 新 `success` 任务（分别验证跨记录共享自定义 `freshnessKey` 或同上下文新旧任务，并覆盖并发进入及两种到达/持锁先后顺序），并发调用 `handle_async_return` 时按 `ORDER BY id ASC FOR UPDATE` 序列化，**零死锁、零陈旧覆写**，旧任务必为 `Skipped(StaleTask)`（若先到达且高 ID 已存在，或在锁释放后发现高 ID 已应用），最终持久化结果与下游派生计算确定性收敛到最新（高 ID）任务结果；
     - 在 `--target native`（`libpq` 多连接池）与 `--target js`（`pg` 异步连接池）双后端等量通过，且测试后零残留隔离 PG 测试库。
  2. **`handle_async_return` 可重试框架事务与 `SERIALIZABLE` 自动升级收敛（`REQ-05` / `Q06-C2-P2`）**：
     - 在 SQLite 与真实 PostgreSQL × `native`/`js` 双后端上验证：`async_return` 回调在首次 `ReadCommitted` 尝试中抛出 `@runtime.RuntimeError::RequireSerializableRetry` 时，`handle_async_return` 自动回滚首轮事务写入、升级至 `IsolationLevel::Serializable` 重试（可观测到 `rctx.attempt` 递增且 `rctx.isolation == Serializable`），并在重试后成功应用结果、传播下游派生计算且将任务标记为 `Applied`；
     - 验证可重试写冲突（如 `RetryableWriteConflict` 或真实 PG `40001` 序列化冲突 / `40P01` / `55P03`）在重试预算内自动回滚并重试收敛，无半提交脏状态、无重复 `after_commit` 通知、且重试耗尽时以结构化错误失败而不静默吞错。
  3. **真实坏真值自查**：
     - 至少执行 1 项面向 `M-02 Step 2.1` 核心并发/锁或重试升级不变量的真实坏真值探针（例如禁用 PG `FOR UPDATE` 分区行锁导致真实双连接竞态出现陈旧覆写或死锁，或屏蔽 `RequireSerializableRetry` 升级重试），证明双后端必红、还原后全绿，留证于 `docs/axiom-async-computations/evidence/cycle-3/`。
- **判定标准与完成条件**：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1` 退出码 `0`（`5/5` 零退化）；
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 2` 报告 `Q06-C2-P1` 与 `Q06-C2-P2` 在 `native` 与 `js` 双后端等量通过（`q06ContractCellsPassing >= 7`, `unknownCount == 0`, `gatesExit == 0`）；
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs .` 退出码 `0`（`0` 写边界违例、`0` 孤儿 PG 库）；
  - `bash scripts/ci.sh` 退出码 `0`（`moon fmt --check` / `moon info` / `moon check --deny-warn` / `wasm-gc` / `native` / `js` 全绿，零退化）；
  - 推送检查点提交至 `origin axiom-async-computations`，`M-02` 保持 `开放`，留证至 `docs/axiom-async-computations/evidence/cycle-3/` 并填写「工作者提案」。
- **下一圈（Cycle 3）可二元判定预期**：
  1. **推进预期**：`Q06-C2-P1` 与 `Q06-C2-P2` 在 `--target native` 与 `--target js` 双后端及真实 PostgreSQL（多连接并发）上等量通过，`q06ContractCellsPassing >= 7` 且 `unknownCount == 0`；
  2. **兼容与隔离预期**：`check_q06_contracts.mjs . --contract 1` 保持 `5/5` 零退化，`check_q06_gates.mjs .` 退出码 `0`（`0` 写边界违例、`0` 孤儿 PG 库），至少 1 项真实坏真值自查留证；
  3. **门禁预期**：`bash scripts/ci.sh` 在检查点提交上退出码 `0`（既有 `119/119` 零退化 + 新增通过）。
- **预计投入**：工作者活动墙钟 `18–22 min`；独立验收者 `7–10 min`。

## 门禁

- **当前应红**（待 `M-02 Step 2.2` / `M-03` 补齐）：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 2`（`Q06-C2-R1`, `Q06-C2-R2` 留待 `M-02 Step 2.2`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 3`
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all`
- **本步完成应绿**（`M-02 Step 2.1`）：
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs .`（`failedCount == 0`, `unknownCount == 0`, `writeBoundary.violations == []`, `orphanDbsForWorktree == []`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1`（退出码 `0`，`5/5` 通过）
  - `Q06-C2-P1`、`Q06-C2-P2` 在 `check_q06_contracts.mjs . --contract 2` 中于 `native` 与 `js` 等量通过（`q06ContractCellsPassing >= 7`, `unknownCount == 0`, `gatesExit == 0`）
- **不得退化**：
  - `bash scripts/ci.sh`（退出码 `0`，`wasm-gc 10/10`、`native >= 119`、`js >= 119` 零失败）

## 工作者提案

- **本步做了什么（`M-02 Step 2.1`，代码检查点提交 `91b4611`）**：
  - 新增 `src/async_computations/async_concurrency_and_retry_test.mbt`（零修改 `src/runtime/` 及 `.mbti` 公共契约），完整覆盖 `REQ-05` 的两条契约单元：
    1. **`[Q06-C2-P1]`（真实 PostgreSQL 多连接并发 `handle_async_return` 防覆写与零死锁，独立连接池 `max_connections=10` + `@async.with_task_group`）**：
       - 场景 1（`Global` 同任务 4 连接并发竞态）：恰好 `1` 次 `Applied` + `3` 次 `Skipped(AlreadyHandled)`，`async_return` 仅执行 `1` 次，`after_commit` 仅触发 `1` 次，下游 `conc_mirror` 同步收敛。
       - 场景 2（`Property` 同任务 4 连接并发竞态）：恰好 `1` 次 `Applied` + `3` 次 `Skipped(AlreadyHandled)`，`async_return` 仅执行 `1` 次，`ConcDoc.summary` 与下游 `ConcDoc.badge` 收敛。
       - 场景 3a/3b（同 `freshnessKey` 分区新旧任务双序并发竞态）：在 `Global` 作用域（4 轮交替先发顺序）与跨宿主共享自定义 `freshnessKey` 的 `Property` 作用域（`HostA`/`HostB` 4 轮交替先发顺序，确保 `T_A` 保持持链未孤儿化）上验证零死锁、旧任务必为 `Skipped(StaleTask)` 且永不进入 `async_return`、最终收敛至最新任务。
       - 场景 4（真实 TOCTOU 陈旧覆写防线，3 轮）：旧任务 `T1` 先进入 `handle_async_return` 持分区 `FOR UPDATE` 锁进入 `async_return` 窗口；并发连接在同分区插入新任务 `T2`、worker 写 `success` 并调用 `handle_async_return(T2)`；验证 `T2` 严格阻塞于 `ORDER BY id ASC FOR UPDATE` 直至 `T1` 提交（`apply_order == ["T1", "T2"]`），最终值确定性收敛至 `T2` 零陈旧覆写。
       - 场景 5（5 连接逆序无死锁压测）：同分区 4 个任务 `T1 < T2 < T3 < T4` 外加重复 `T4` 按 `[T4, T1, T3, T2, T4]` 5 路并发投递，零死锁、3 `StaleTask` + 1 `Applied` + 1 `AlreadyHandled`，连接池 `active_tx_count == 0`、`in_flight_count == 0`。
    2. **`[Q06-C2-P2]`（`handle_async_return` 可重试框架事务与 `SERIALIZABLE` 自动升级收敛，SQLite + 真实 PostgreSQL 双库）**：
       - `RequireSerializableRetry` 自动回滚首轮 `ReadCommitted` 写入（核验 `RetryAudit` attempt 1 零残留）并升级 `IsolationLevel::Serializable` 重试（`observed_attempts == [(1, ReadCommitted), (2, Serializable)]`），单次 `after_commit` 且下游派生同步更新；同时覆盖 `max_retries=0` 耗尽返回结构化 `TransactionRetryExhausted(attempts=1, isolation=Serializable)` 且任务停留在 `Success` 可后续恢复。
       - 覆盖 `RetryableWriteConflict`、`40001`、`40P01`、`55P03` 以及晚阶段 `before_commit` `40001` 冲突自动回滚重试与零重复 `after_commit`；覆盖持久化 `40001` 重试耗尽（`max_retries=2 -> attempts=3`）零脏写、零 `after_commit` 且故障解除后恢复收敛。
       - 真实 PostgreSQL 多连接并发 SSI `40001` 写偏斜（3 轮，双连接均由 `RequireSerializableRetry` 升级至 `Serializable` 后在 `SharedBudget` 上撞出真实 PG `40001` 并自动重试，`round_serializable_calls >= 3`，不变量 `still_active == 1` 零违例）与同任务并发 `RequireSerializableRetry` 升级竞态（3 连接 `1 Applied + 2 AlreadyHandled`），结束核验 `active_tx_count == 0`、`in_flight_count == 0`。
  - 完成 **3 项真实生产代码坏真值自查**（`docs/axiom-async-computations/evidence/cycle-3/self_check_bad_truth.log`）：
    - Probe 1（在 `src/async_computations/engine.mbt` 禁用 PG `FOR UPDATE`）：`native` 与 `js` 均精准变红（`exitCode=2`，命中 `Q06-C2-P1` `4 != 1` 与 `Q06-C2-P2` `3 != 1`）；
    - Probe 2（在 `src/async_computations/handle.mbt` `lift_async_callback_error` 移除 `RequireSerializableRetry` 透传）：`native` 与 `js` 均精准变红（`exitCode=2`，命中 `Q06-C2-P2`）；
    - Probe 3（将 `engine.mbt` Step 2 锁从整分区 `WHERE freshness_key = $1 ORDER BY id ASC FOR UPDATE` 缩窄为 `D-04` 被否替代方案单行 `WHERE id = $1 FOR UPDATE`）：`native` 与 `js` 均精准变红（`exitCode=2`，命中 `Q06-C2-P1` 场景 4 TOCTOU `["T2", "T1"] != ["T1", "T2"]`）；
    - 还原生产代码后 `native`/`js` 均恢复 `7/7` 全绿。
  - `M-02` 按计划保持 `开放`（待 `M-02 Step 2.2` 落地 `cleanup_async_tasks` 及 `Q06-C2-R1, Q06-C2-R2` 后再标 `待审`）。
- **实际投入**：约 `15 min`（预计 `18–22 min`）。
- **对照预期的完成情况**：
  1. 推进预期：`check_q06_contracts.mjs . --contract 2` 实测 `Q06-C2-P1`（`nativeOk=1, jsOk=1`）与 `Q06-C2-P2`（`nativeOk=1, jsOk=1`）双后端等量通过，`q06ContractCellsPassing = 7/12`，`unknownCount = 0`（证据：`docs/axiom-async-computations/evidence/cycle-3/check_q06_contracts_c2.log`）。
  2. 兼容与隔离预期：`check_q06_contracts.mjs . --contract 1` 退出码 `0`（`5/5` 零退化，证据：`docs/axiom-async-computations/evidence/cycle-3/check_q06_contracts_c1.log`）；`check_q06_gates.mjs .` 退出码 `0`（`9/9` 通过，`writeBoundary.violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`，证据：`docs/axiom-async-computations/evidence/cycle-3/check_q06_gates.log`）；3 项真实坏真值探针双后端必红留证。
  3. 门禁预期：`bash scripts/ci.sh` 退出码 `0`（`moon fmt --check` 通过、`moon info` + `moon info --target js` 零漂移零分歧、`moon check --deny-warn` 双后端通过、`wasm-gc 10/10`、`native 121/121`、`js 121/121`，证据：`docs/axiom-async-computations/evidence/cycle-3/ci.log`）。
- **进度量的本步值及来源**：`q06-contract-cells-passing = 7`（自 `5 -> 7`，来源：`node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1` 与 `--contract 2` 实测 JSON `q06ContractCellsPassing: 7`；待 Cycle 3 独立验收者复核并写入状态头）。
- **下一步提案及理由**：提案推进至 **`M-02 Step 2.2`**（按设计文档 `D-05` 实现 `AsyncComputationEngine::cleanup_async_tasks` 终态清理、活跃态 fail-fast、防陈旧复活分区跳过、删除钩子触发 `SERIALIZABLE` 升级、逐表独立可重试事务与结构化 `MaintenanceFailed` 汇总报告，落地 `Q06-C2-R1, Q06-C2-R2` 达成 `progress: 7 -> 9`，完成坏真值自查并标 `M-02` 为 `待审`）。理由：`M-02 Step 2.1` 已在真实 PG 多连接并发下验证 `R-05` 的前半部分（并发投递防覆写与重试升级收敛）且双后端零退化，顺接 `Step 2.2` 即可闭合 `M-02` 并退休 `R-05`。
- **复评或换量提案**：无（进度量 `q06-contract-cells-passing` 准确反映剩余契约单元，实际耗时优于预计，无需复评或换量）。
- **向主 agent 提过的问题及得到的回答**：无。
