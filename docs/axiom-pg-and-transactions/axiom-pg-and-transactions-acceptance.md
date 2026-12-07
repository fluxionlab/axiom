# 验收记录：axiom-pg-and-transactions

> 本文件由独立验收者每圈覆盖维护四个常设段落；末尾「工作者提案」由每步工作者填写。当前状态：Cycle 5 验收结论为 **`已完成`**（`M-03` 及全任务最终核验在 commit `fe2739b` 干净克隆 `/private/tmp/axiom-accept-c5-DWGCo7` 全部通过，`q02-contract-cells-passing: 15 -> 18/18`，`M-03` 标为 `已完成`，`milestones: 3/3`，`R-06` 标为 `已退休`，`risks: 6/6`，状态头 `status: 已完成`、`next-step: 已完成`）。

## 未闭合缺陷

无（Cycle 5 在 commit `fe2739b` 干净克隆 `/private/tmp/axiom-accept-c5-DWGCo7` 上完成 `M-03` 全部验收命令、契约 1/2/3 与全量终态核验、双目标 `.mbti` 零分歧核验、5x `src/runtime` & 根包 `src` 双后端并发压力复跑、隔离库零残留核查及 `fe2739b` 全部 8 个改动文件的对抗性审查，无阻塞实现缺陷与验证缺口）。

## 根因与范围

无未闭合缺陷。Cycle 5 核验与终态对账摘要：

- **上一圈（Cycle 4）预期核对（3/3 全部命中）**：
  1. 预期 1（`M-03 Step 3.2` 完成后，`check_q02_contracts.mjs . --contract all` 退出码 `0`、`q02-contract-cells-passing` 从 `15` 推进至 `18`、`unknownCount == 0`、`M-03` 标为 `待审`）：**命中**（干净克隆实测：`--contract all` exit `0`，`q02ContractCellsPassing=18/18`，契约 1 `6/6`、契约 2 `6/6`、契约 3 `6/6`，全部 18 单元在 `native` 与 `js` 等量通过，`unknownCount=0`，`gatesExit=0`；`native 63/63`、`js 63/63`；设计文档中 `M-03` 已标为 `待审`）。
  2. 预期 2（`bash scripts/ci.sh` 返回 `0`、`check_q02_gates.mjs .` 返回 `0`，6 包零架构违例、零孤儿库、`.mbti` 零漂移零分歧，根包 `src/` 包含 SQLite + 真实 PostgreSQL 全栈端到端事务/并发/副作用测试并在双后端全绿）：**命中**（干净克隆 `ci.sh` exit `0`：`wasm-gc 7/7`、`native 63/63`、`js 63/63`、0 警告；`moon info --target native/js` 零 `.mbti` 分歧；`gates` `7/7`、`orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`；根包 `src/pg_full_stack_transactions_e2e_test.mbt` 在双数据库双后端全绿；5x 并发压力复跑 `src/runtime` 与 `src` 在 `native`+`js` 共 20/20 全绿，`psql` 直查 `pg_database` `axiom_test_%` 为 `0`）。
  3. 预期 3（`evidence/cycle-5/` 留存「禁用 `SAVEPOINT` 局部回滚」与「`post_commit` 失败回滚主事务 / 放行非法 `PostCommitRerunError`」坏真值对照日志，`native` 与 `js` 双后端均精准变红，还原后全绿零孤儿库）：**命中**（`docs/axiom-pg-and-transactions/evidence/cycle-5/bad_truth_controls.log` 覆盖 3 组对照：Control 1 禁用 `SAVEPOINT` 回滚在 `native`/`js` `[Q02-C3-R4]` 均精准失败；Control 2 将 `post_commit` 失败转为事务内回滚在 `native`/`js` `[Q02-C3-R4..R6]` 均精准失败；Control 3 放行 `UnsupportedMutationType` 在 `native`/`js` `[Q02-C3-R6]` 均精准失败；还原后 `12/12` 双后端全绿且 `gates 7/7` 零孤儿库）。
- **对抗性代码审查与终态全量核验**：
  - 精读 `src/runtime/errors.mbt`、`src/runtime/business_transaction.mbt`、`src/runtime/post_commit.mbt`、`src/runtime/controller.mbt`、`src/runtime/idempotency.mbt`、`src/runtime/pg_business_tx_and_post_commit_test.mbt`、`src/pg_full_stack_transactions_e2e_test.mbt` 及 `src/runtime/pkg.generated.mbti` 差异：
    - 确认 `Controller::execute_dispatch_attempt_in_tx` 为 `Controller::dispatch` 与 `BusinessTransactionScope::dispatch` 共用的单一权威管线；`BusinessTransactionScope` 与 `StorageTransactionScope` 为无 `Controller` 反向引用、无全局可变标志的显式能力句柄（Perceus 零环且支持同一 `Controller` 在 PG 连接池上真正并发 `run_in_business_transaction`）。
    - 确认 `is_bt_savepoint_retryable_error` 严格限定为 `40001`、`40P01` 与 `RetryableWriteConflict`，对 `RequireSerializableRetry` 与连接致命错快速失败；`Abort` 模式即使外层回调吞错也会通过 `bt.aborted` 守卫强制回滚最外层事务；`Continue` 模式精准局部回滚并允许继续；Stage P 在业务事务内推迟至外层 `COMMIT` 后按序冲刷，外层回滚时全部清空丢弃。
    - 确认 `NestedDispatch` 覆盖 `ConditionCheckContext` / `ActionWriteContext` / `AfterDispatchContext` 全部 3 处；`BusinessTransactionBoundaryCode` 完整覆盖全部 6 种变体；`PostCommitRerunErrorCode` 完整覆盖全部 5 种前置校验且不污染既有失败列表；`after_dispatch` 失败回滚主事务并跳过 Stage P，Stage P 失败隔离记录于 `post_commit_phase` 与 `side_effect_results` 且绝不回滚已提交事实；幂等 `Replayed` 跳过 `after_dispatch` 与 Stage P。
    - 确认全任务 3 条核心目标、全部 9 条编号要求 `REQ-01..REQ-09`、全部 3 个里程碑 `M-01..M-03`、全部 6 项风险 `R-01..R-06` 均已完整达标且无 `Q-03..Q-08` 范围外实现；硬预算已用量：`0 / 0` 付费调用、`0 / 0` 宿主机 `5432`/非 axiom 容器触碰。
- **证据位置**：
  - 干净克隆全量复验与 5x 并发压测：`docs/axiom-pg-and-transactions/evidence/cycle-5/acceptor_clean_clone.log`
  - 坏真值敏感性对照：`docs/axiom-pg-and-transactions/evidence/cycle-5/bad_truth_controls.log`

## 下一步要达成的结果

任务已达终态 **`已完成`**，无剩余实现步。

- **全部里程碑状态**：`M-01`（已完成）、`M-02`（已完成）、`M-03`（已完成），`milestones: 3/3`。
- **全部风险状态**：`R-01..R-06` 全部 `已退休`，`risks: 6/6`。
- **最终进度量**：`q02-contract-cells-passing(up): 0, 6, 10, 12, 15, 18`（`18/18` 全绿，`unknownCount == 0`）。
- **交接主 agent**：请按「运行记录」补充任务终止总结、向用户报告，并按任务特定说明第 1 条执行队列接力。

## 门禁

- **当前应红**：无（全部门禁与契约已全绿）。
- **已完成并保持全绿**：
  - `node docs/axiom-pg-and-transactions/reference/check_q02_contracts.mjs . --contract all`（退出码 `0`，`18/18`，`unknownCount == 0`，`gatesExit == 0`）
  - `node docs/axiom-pg-and-transactions/reference/check_q02_contracts.mjs . --contract 1`（退出码 `0`，`6/6`）
  - `node docs/axiom-pg-and-transactions/reference/check_q02_contracts.mjs . --contract 2`（退出码 `0`，`6/6`）
  - `node docs/axiom-pg-and-transactions/reference/check_q02_contracts.mjs . --contract 3`（退出码 `0`，`6/6`）
  - `node docs/axiom-pg-and-transactions/reference/check_q02_gates.mjs .`（退出码 `0`，`7/7`，零架构违例、零孤儿库）
  - `bash scripts/ci.sh`（退出码 `0`，`wasm-gc 7/7`、`native 63/63`、`js 63/63`、0 警告、6 包 `.mbti` 零漂移零跨后端分歧）

## 工作者提案

（任务已完成，无后续工作者提案。）
