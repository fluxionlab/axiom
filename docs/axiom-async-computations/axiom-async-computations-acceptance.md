# 验收记录：axiom-async-computations

## 未闭合缺陷

无（Cycle 3 在提交 `b7129fe` / 代码提交 `91b4611` 的干净克隆上独立完成 `M-02 Step 2.1` 复验与对抗审查，全部预期命中，未发现阻塞性实现缺陷或验证缺口；结论：**接受**，`M-02` 按计划保持 `开放`，进度量推进至 `7`，下一步进入 `M-02 Step 2.2`）。

## 根因与范围

无（本圈无实现缺陷或验证缺口）。

- **Cycle 3 预期逐条核对（干净克隆 `/tmp/axiom-q06-verify-c3-98117` 独立实测，核验与独立探针后已清理）**：
  1. **推进预期**（`Q06-C2-P1` 与 `Q06-C2-P2` 在 `--target native` 与 `--target js` 双后端及真实 PostgreSQL 多连接并发上等量通过，`q06ContractCellsPassing >= 7`, `unknownCount == 0`）：**命中** — 干净克隆实测 `check_q06_contracts.mjs . --contract 1`（全仓库）报告 `q06ContractCellsPassing = 7/12`、`perContract["2"].passed = 2`、`unknownCount = 0`、`native 121/121`、`js 121/121`；`check_q06_contracts.mjs . --contract 2 --pkg src/async_computations` 报告 `Q06-C2-P1`（`nativeOk=1, jsOk=1`）与 `Q06-C2-P2`（`nativeOk=1, jsOk=1`）双后端等量通过，`Q06-C2-R1`/`Q06-C2-R2` 按计划留待 `M-02 Step 2.2`（`MISSING_NATIVE, MISSING_JS`），`unknownCount = 0`，`gatesExit = 0`。
  2. **兼容与隔离预期**（`check_q06_contracts.mjs . --contract 1` 保持 `5/5` 零退化、`check_q06_gates.mjs .` 退出码 `0`、`0` 写边界违例、`0` 孤儿 PG 库、至少 1 项真实坏真值自查留证）：**命中** — 干净克隆实测 `check_q06_contracts.mjs . --contract 1` 退出码 `0`（`5/5`, `unknownCount = 0`, `gatesExit = 0`）；`RUNTIME_MBTI_REMOVED_LINES = 0`（`git diff d61f6a0..HEAD -- src/runtime/pkg.generated.mbti` 既有行零删除）；`check_q06_gates.mjs . --base-ref d61f6a0` 前后两次均退出码 `0`（`9/9` 通过，`writeBoundary.violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`）；核验工作者 3 项真实生产代码坏真值探针留证（`evidence/cycle-3/self_check_bad_truth.log`），并由本验收者在干净克隆内独立运行 2 项真实坏真值探针（Probe A：移除 `handle.mbt` 中 `RetryableWriteConflict` 与 `DriverError::RetryableConflict` 透传，`native`/`js` 双红 `exit=2` 命中 `Q06-C2-P2`；Probe B：将 `engine.mbt` PG 分区锁缩窄为单行 `WHERE id = $1 FOR UPDATE`，`native`/`js` 双红 `exit=2` 命中 `Q06-C2-P1` 场景 4 TOCTOU `["T2", "T1"] != ["T1", "T2"]`），探针后 `totalAxiomTestDbs = 0`。
  3. **门禁预期**（`bash scripts/ci.sh` 退出码 `0`，既有 `119/119` 零退化 + 新增通过）：**命中** — 干净克隆运行 `bash scripts/ci.sh` 退出码 `0`（`moon fmt --check` 通过、`moon info` 零漂移、`moon check --deny-warn` `native`/`js` 双过、`wasm-gc 10/10`、`native 121/121`、`js 121/121`）。
  4. **投入预期**（工作者 `18–22 min`，验收者 `7–10 min`）：**命中**（工作者约 `15 min` 且全部主要预期命中；验收者约 `4 min`）。
  5. **偏离核对**：工作者无偏离。
- **对抗性代码审查结论**：逐行核验 `src/async_computations/{async_concurrency_and_retry_test,engine,handle}.mbt` 与 `src/runtime/transaction_retry.mbt`，确认 `Q06-C2-P1` 使用真实 PG 独立连接池（`max_connections=10`）与 `@async.with_task_group` 完整覆盖同任务 4 路并发、同分区双序并发（含跨宿主共享自定义 `freshnessKey`）、真实 TOCTOU 窗口序列化与 5 路逆序无死锁压测并验证连接池排空（`active_tx_count == 0`, `in_flight_count == 0`）；确认 `Q06-C2-P2` 覆盖 SQLite + 真实 PG 的 `RequireSerializableRetry` 自动回滚升级、重试预算耗尽与恢复、多类可重试冲突（`RetryableWriteConflict`/`40001`/`40P01`/`55P03`/晚阶段 `before_commit` `40001`）、以及真实 PG 多连接 SSI `40001` 写偏斜并发重试与同任务升级竞态，无阻塞性缺陷或验证缺口。

## 下一步要达成的结果

- **目标步**：`M-02 Step 2.2`（`M-02` 收尾步；全部 `M-02` 验收命令、契约 1/2 与坏真值自查通过后将 `M-02` 标为 `待审`，交由 Cycle 4 独立验收者核验 `M-02` 标 `已完成` 并退休 `R-05`）。
- **要成立的不变量与输入范围**：
  1. **`cleanup_async_tasks` 终态清理、活跃态 fail-fast 与防陈旧复活分区保护（`REQ-06` / `Q06-C2-R1`）**：
     - 显式 `cleanup_async_tasks` 默认仅清理终态行（`applied` / `skipped`），支持调用方指定终态子集（如仅 `[Applied]` 或仅 `[Skipped]`）；
     - 传入包含活跃协议态（`Pending` 或 `Success`）的状态列表或空状态列表时，立即以具名类型化错误（`AsyncError::InvalidCleanupStatus`）fail-fast 拒绝，不开启任何数据库事务且不删除任何任务行；
     - **防陈旧复活分区跳过保护**：凡某个 `freshnessKey` 分区内仍存在任一未投递行（`Pending` 或 `Success`），清理必须跳过该分区的全部终态行（即使该分区同时存在更高 ID 的 `Applied`/`Skipped` 终态行或跨记录共享自定义 `freshnessKey` 的终态行），确保不会因删除高 ID 终态行导致同分区旧的 `Pending`/`Success` 行重新成为最大 ID 并在后续 `handle_async_return` 中复活覆写；
     - 一旦该分区所有行均到达终态（`Applied`/`Skipped`），再次调用 `cleanup_async_tasks` 必须完整删除这些终态行并返回准确的 `removed` 计数；
     - 覆盖 `Property`、`Global`、`Entity`、`Relation` 全部 4 类作用域，并在 SQLite 与真实 PostgreSQL × `--target native` / `--target js` 双库双后端上等量通过。
  2. **`cleanup_async_tasks` `SERIALIZABLE` 升级与逐表独立事务隔离维护报告（`REQ-06` / `Q06-C2-R2`）**：
     - 每张异步任务表在各自独立的可重试框架事务中执行清理，支持在表清理事务内触发删除监听钩子（如校验/扩展钩子在首轮 `ReadCommitted` 尝试中抛出 `RuntimeError::RequireSerializableRetry` 时，自动回滚首轮删除、升级至 `IsolationLevel::Serializable` 重试收敛并正确报告 `removed`）；
     - **逐表事务隔离与结构化错误汇总**：当多张任务表同时参与清理且其中某张（或多张）表发生故障（如不可重试错误或重试耗尽）时，仅回滚该故障表的事务，继续清理其余全部表；全部表遍历完成后，若存在失败，以结构化维护错误（`AsyncError::MaintenanceFailed`）同时返回已提交表的清理报告（`report`）与各失败表的名称及错误原因（`failures`），并实测核验：其余健康表的终态行已真正提交删除、故障表的终态行完整保留未被删除；
     - 在 SQLite 与真实 PostgreSQL × `--target native` / `--target js` 双库双后端上等量通过，且测试后零残留隔离 PG 测试库。
  3. **真实坏真值自查与 `M-02` 待审准备**：
     - 至少执行 2 项针对 `cleanup_async_tasks` 核心保护不变量的真实生产代码坏真值探针（例如：(a) 移除防陈旧复活的未投递分区跳过保护，证明清理后旧任务复活并命中 `Q06-C2-R1` 双后端变红；(b) 将逐表独立事务合并为单一事务或首错中断，证明命中 `Q06-C2-R2` 双后端变红），还原后全绿，留证于 `docs/axiom-async-computations/evidence/cycle-4/`；
     - 在设计文档将 `M-02` 状态标为 `待审`（不标 `已完成`）。
- **判定标准与完成条件**：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1` 退出码 `0`（`5/5` 零退化）；
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 2` 退出码 `0`（`Q06-C2-P1, Q06-C2-P2, Q06-C2-R1, Q06-C2-R2` 全部 `4/4` 在 `native` 与 `js` 双后端等量通过，`q06ContractCellsPassing >= 9`, `unknownCount == 0`, `gatesExit == 0`）；
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs .` 退出码 `0`（`0` 写边界违例、`0` 孤儿 PG 库、`src/runtime/pkg.generated.mbti` 既有签名零删改）；
  - `bash scripts/ci.sh` 退出码 `0`（`moon fmt --check` / `moon info` + `moon info --target js` 零漂移零分歧 / `moon check --deny-warn` / `wasm-gc` / `native` / `js` 全绿，零退化）；
  - 推送检查点提交至 `origin axiom-async-computations`，标 `M-02` 为 `待审`，留证至 `docs/axiom-async-computations/evidence/cycle-4/` 并填写「工作者提案」。
- **下一圈（Cycle 4）可二元判定预期**：
  1. **推进预期**：`check_q06_contracts.mjs . --contract 2` 退出码 `0`，`Q06-C2-P1, Q06-C2-P2, Q06-C2-R1, Q06-C2-R2` 全部 `4/4` 在 `native`/`js` 双后端及 SQLite + 真实 PG 等量通过，`q06ContractCellsPassing >= 9` 且 `unknownCount == 0`；
  2. **坏真值敏感性与兼容隔离预期**：至少 2 项真实生产代码坏真值探针双后端必红留证，`check_q06_contracts.mjs . --contract 1` 保持 `5/5` 零退化，`check_q06_gates.mjs .` 退出码 `0`（`0` 写边界违例、`0` 孤儿 PG 库）；
  3. **门禁预期**：`bash scripts/ci.sh` 退出码 `0`（`wasm-gc 10/10`、`native >= 123`、`js >= 123`），且 `M-02` 具备标为 `已完成` 与退休 `R-05` 的全部条件。
- **预计投入**：工作者活动墙钟 `18–22 min`；独立验收者 `7–10 min`。

## 门禁

- **当前应红**（待 `M-03` 补齐）：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 3`
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all`
- **本步完成应绿**（`M-02 Step 2.2` / `M-02` 待审）：
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs .`（`failedCount == 0`, `unknownCount == 0`, `writeBoundary.violations == []`, `orphanDbsForWorktree == []`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1`（退出码 `0`，`5/5` 通过）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 2`（退出码 `0`，`4/4` 通过，`q06ContractCellsPassing >= 9`, `unknownCount == 0`, `gatesExit == 0`）
- **不得退化**：
  - `bash scripts/ci.sh`（退出码 `0`，`wasm-gc 10/10`、`native >= 121`、`js >= 121` 零失败）

## 工作者提案

- **本步做了什么（`M-02 Step 2.2`）**：
  1. 在 `src/async_computations/types.mbt` 新增 `AsyncCleanupHookContext`（纯无环结构，携带 `storage`/`tx`/`isolation`/`attempt`/`computation_id`/`task_table_name`/`deleted_tasks`），并在 `src/async_computations/engine.mbt` 实现 `AsyncComputationEngine::cleanup_async_tasks`（`D-05` / `REQ-06`）：
     - **活跃协议态与空列表 fail-fast**：在开启任何数据库事务之前校验 `statuses`，若为空或包含 `Pending` / `Success`，立即抛出 `AsyncError::InvalidCleanupStatus`；对合法终态列表（默认 `[Applied, Skipped]`）去重后执行；
     - **防陈旧复活分区保护**：在每表独立可重试事务内先快照存在未投递行（`status IN ('pending', 'success')`）的 `freshness_key` 分区集合 `live_keys`（在 PostgreSQL 上以 `ORDER BY id ASC FOR UPDATE` 按升序锁行避免与 `handle_async_return` 发生锁序反转死锁），对命中 `live_keys` 的分区整区跳过清理（超过 250 个活跃分区时自动切换为 `NOT EXISTS` 子查询规避 SQL 绑定参数上限）；在 PostgreSQL 上对非活跃分区的候选终态行同样以 `ORDER BY id ASC FOR UPDATE` 锁行后分批 `DELETE ... RETURNING`；
     - **删除触发钩子、下游传播与 `SERIALIZABLE` 升级**：对已删除任务行按 `id ASC` 构造 `Delete` `RecordMutationEvent`，在事务内依次调用可选 `on_tasks_deleted` 回调与 `controller.propagate_mutations_in_tx(tx, deleted_events, run_before_commit=true)`，使删除监听回调、订阅任务表删除事件的下游 `ComputationHandle` 或 `RuntimeHook::before_commit` 抛出的 `RequireSerializableRetry` 与可重试冲突（`40001`/`40P01`/`55P03`/`RetryableWriteConflict`）均自动回滚首轮删除并升级 `IsolationLevel::Serializable` 重试收敛；提交后调用 `controller.notify_after_commit`；
     - **逐表独立事务隔离与结构化维护错误报告**：按表各自运行独立可重试框架事务；某表失败（不可重试错误或重试耗尽）仅回滚该表事务，使用 `format_cleanup_error` 保留完整结构化错误信息写入 `failures` 并继续处理其余全部表；全部表遍历完成后若存在失败，抛出 `AsyncError::MaintenanceFailed(operation="cleanup_async_tasks", report=committed_reports, failures=failures)`；
  2. 在 `src/async_computations/async_cleanup_test.mbt` 落地覆盖 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` / `--target js` 的 `[Q06-C2-R1]`（活跃态/空列表 fail-fast、`[Applied]`/`[Skipped]`/重复/默认终态子集清理、跨记录共享 `freshnessKey` 及全 4 类作用域含关系属性的防陈旧复活保护与交付后回收、真实 PG `max_connections=8` 并发 `cleanup_async_tasks` + `handle_async_return` 零死锁防复活竞态）与 `[Q06-C2-R2]`（`on_tasks_deleted` / 下游任务表订阅 `ComputationHandle` / `before_commit` 触发 `RequireSerializableRetry` 升级与 `40001` 冲突重试、单表不可重试故障/中表重试耗尽/多表混合故障下的逐表事务隔离与 `MaintenanceFailed` 报告及真实 DB 回滚/提交核验与恢复）；
  3. 同步更新 `src/async_computations/pkg.generated.mbti`（`src/runtime/` 全程零改动，相对基线 `d61f6a0` 既有行零删除），完成 3 项真实生产代码坏真值探针自查并留证于 `docs/axiom-async-computations/evidence/cycle-4/`；
  4. 代码检查点提交：`c13c1a1`（已推送至 `origin axiom-async-computations`）；在设计文档将 `M-02` 状态标为 `待审`。
- **实际投入**：活动墙钟约 17 分钟（低于预计 18–22 min）。
- **对照预期的完成情况**：
  1. **推进预期**：`node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 2` 退出码 `0`（`Q06-C2-P1, Q06-C2-P2, Q06-C2-R1, Q06-C2-R2` 全部 `4/4` 在 `native` 与 `js` 等量通过，`q06ContractCellsPassing = 9/12`, `unknownCount = 0`, `gatesExit = 0`；证据：`evidence/cycle-4/check_q06_contracts_c2.log`）；
  2. **坏真值敏感性与兼容隔离预期**：3 项真实生产代码坏真值探针（Probe 1 移除防陈旧复活 `live_keys` 分区跳过命中 `Q06-C2-R1`、Probe 2 首表失败中断循环破坏逐表隔离命中 `Q06-C2-R2`、Probe 3 禁用活跃协议态 fail-fast 命中 `Q06-C2-R1`）均在 `native` 与 `js` 精准变红（`native_exit=2, js_exit=2`），还原后 `9/9` 全绿（证据：`evidence/cycle-4/self_check_bad_truth.log`）；`check_q06_contracts.mjs . --contract 1` 退出码 `0`（`5/5` 零退化；证据：`evidence/cycle-4/check_q06_contracts_c1.log`）；`src/runtime/pkg.generated.mbti` 相对基线 `d61f6a0` 零既有行删除（`RUNTIME_MBTI_REMOVED_LINES=0`；证据：`evidence/cycle-4/runtime_mbti_diff.log`）；`check_q06_gates.mjs .` 退出码 `0`（`9/9` 通过，`violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`；证据：`evidence/cycle-4/check_q06_gates.log`）；
  3. **门禁预期**：`bash scripts/ci.sh` 退出码 `0`（`moon fmt --check` 通过、`moon info` 与 `moon info --target js` 零漂移零分歧、`moon check --deny-warn` `native`/`js` 零警告通过、`wasm-gc 10/10`、`native 123/123`、`js 123/123`；证据：`evidence/cycle-4/ci.log`）。
- **进度量的本步值及来源**：`q06-contract-cells-passing = 9`（来源：`docs/axiom-async-computations/evidence/cycle-4/check_q06_contracts_c2.log`，`Q06-C1-S1..S5` + `Q06-C2-P1, Q06-C2-P2, Q06-C2-R1, Q06-C2-R2` 共 9/12 单元双后端等量通过；待 Cycle 4 独立验收者复核登记）。
- **下一步提案及理由**：建议 Cycle 4 独立验收者在干净克隆上完成 `M-02` 全套验收命令、契约 1/2 与坏真值复验，验收通过后将 `M-02` 标为 `已完成`、退休 `R-05` 并推进至 `M-03 Step 3.1`（实现 `async_computation_generative_fuzz` 确定性生成式模糊测试与独立预言机、5 类坏真值敏感性资格化及并行目录卫生/向后兼容测试，达成 `Q06-C3-Z1..Z3`，`progress: 9 -> 12`，并在 `AXIOM_ASYNC_FUZZ_SEEDS=150` 下双后端零失败验证）。
- **复评或换量提案**：无（进度量单调推进 `0 -> 3 -> 5 -> 7 -> 9`，`M-02` 按计划 2 圈完成，`C = 7` 估算稳定）。
- **向主 agent 提过的问题及得到的回答**：无。
