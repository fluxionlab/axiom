# `Engine::fire_due_timer` 在 `need_root_retry` 重试分支遗漏指数退避导致争用热自旋

```escaped-defect
issue: #78
tier: full
mechanism: concurrency-race
module: engine
lanes: pg, concurrency
status: closed
fix-commit: 6854a55f1d76b487bebef8bc48802f73bd6d7d81
```

同机制既有条目：`grep -l 'mechanism: concurrency-race' docs/escaped-defects/*.md` 在新增本批（`M-03-S2`）条目前共命中 6 篇既有条目（`2026-12-23-cleanup-acts-on-a-definition-it-did-not-admit.md`、`2026-12-24-a-due-trigger-dispatches-after-it-was-taken-away.md`、`2026-12-24-a-list-changed-during-the-call-changes-what-the-call-does.md`、`2026-12-24-a-task-that-has-been-applied-takes-another-result.md`、`2026-12-30-issue-71-ep-same-pk-recreate-fence-collision.md`、`2026-12-31-issue-78-mode-c-ivm-lookup-anchor-overlock.md`），归入 `#78` 事务重试退避完备性治理。

## Escaped defect

- 症状：在 `6854a55f` 之前，当 `Engine::fire_due_timer` 触发带有 `causal_root_key` 锚点的定时任务，且并发事务竞争 `"_CausalRoot_"` 或业务锁触发 `need_root_retry` 重试时，引擎不执行 `sleep_retry_backoff` 即刻 `continue` 热自旋，6 次连续重试在 `retry_base_backoff_ms=250` 下仅耗时 `10ms` 即耗尽 `max_retries` 并加剧 PostgreSQL `40001`/`40P01` 锁争用活锁。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `2c9aafda2e8086854f1df19277d46cba42471bca` 的 `src/engine/outbox_timer.mbt:2651-2660` 中，外层唯一的 `if need_root_retry` 重试分支（事务闭包内 `:2490` 的 `if need_root_retry { Ok(TimerFireOutcome::StaleFenceSkipped) }` 仅为提前返回守卫以跳出至外层 `:2651`）在 `if attempt < self.max_retries { continue }` 处直接 `continue`，未调用 `self.sleep_retry_backoff(retry_rng, attempt)`；而同一文件的其余 3 处重试分支（`:2380` 开启事务失败、`:2673` 事务体可重试错、`:2710` 提交可重试错）以及全 `src/engine/` 其余 21 处 `if attempt < self.max_retries` 重试循环（共 24/25 处）均已调用退避。
  - 在 `2c9aafda` 上运行 `bash scripts/escape-proof.sh`（`native` 与 `js` 一致）：
    `m01_s2_engine_req07: fire_due_timer need_root_retry sleeps retry backoff instead of hot-spinning` 失败：`expected fire_due_timer need_root_retry (6 retries @ base=250ms) to sleep backoff >= max(250, zero+200)ms, got 10ms (zero-backoff=7ms)`（`red [test-failure]`）。
- 层：`engine`（`src/engine/outbox_timer.mbt` `Engine::fire_due_timer`）。
- 根因（机制，而不是看得见的失败）：`Engine::fire_due_timer` 在事务闭包内以 `:2490` 的 `if need_root_retry` 提前返回守卫跳出到外层唯一的 `if need_root_retry` 重试分支（`:2651`），实现该重试分支时遗漏了与同一文件其余 3 处重试分支及全 `src/engine/` 其余 21 处重试分支一致的 `self.sleep_retry_backoff(retry_rng, attempt)` 调用，导致在 `"_CausalRoot_"` 冲突时退化为零等待紧循环重试。
  - 修复（`6854a55f`）：在 `src/engine/outbox_timer.mbt:2656`（`6854a55f`）的 `if attempt < self.max_retries` 块内 `continue` 之前补齐 `self.sleep_retry_backoff(retry_rng, attempt)`，使全 `src/engine` 25/25 处 `if attempt < self.max_retries` 重试分支 100% 具备带抖动指数退避。
- 最近的现有测试（路径）：
  - `src/engine/m03_s32_causal_root_receipt_external_process_test.mbt`（`m03_s32_01`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `2c9aafda` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/engine -f '*m03_s32_01*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B2 缺实例。
- 类别依据：既有 `m03_s32_01` 仅验证了 `"_CausalRoot_"` 并发 `40001` 重试最终收敛的正确性，未针对 `Engine::fire_due_timer` 的 `need_root_retry` 分支断言退避耗时与零热自旋行为。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/engine/m01_s2_projected_matchborn_backoff_test.mbt`（`m01_s2_engine_req07`，PG 18 `native` + `js`）：通过故障注入驱动 `fire_due_timer` 连续命中 `need_root_retry`（6 次重试），对照 `retry_base_backoff_ms=0` 与 `retry_base_backoff_ms=250` 实测墙钟增量，断言真实执行退避而非热自旋。
- 类别普查（修复后；全 `src/engine/` 全部 `if attempt < self.max_retries` 重试循环普查）：

  | 文件 | 重试分支总数 | 带 `sleep_retry_backoff` 数量 | 状态 |
  |---|---|---|---|
  | `src/engine/dispatch.mbt` | 3 | 3 / 3 | covered |
  | `src/engine/causal_external_process.mbt` | 15 | 15 / 15 | covered |
  | `src/engine/erasure.mbt` | 3 | 3 / 3 | covered |
  | `src/engine/outbox_timer.mbt`（`6854a55f` 退避行号 `:2381`、`:2656`、`:2675`、`:2712`；本次修复 `:2656`） | 4 | 4 / 4 | covered（`m01_s2_engine_req07`） |
  | **全 `src/engine/` 合计** | **25** | **25 / 25（100%）** | **0 遗漏** |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`2c9aafda`）：
    - `bash scripts/escape-proof.sh --target native engine 2c9aafda '*m01_s2_engine_req07*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target js engine 2c9aafda '*m01_s2_engine_req07*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m01_s2_engine_req07*'` → 双目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 全仓重试循环结构审计发现）。
- 依赖缺陷（仅 C2）：不适用。
