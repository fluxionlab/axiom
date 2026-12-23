# A computation context wrote after the callback it was given to had ended

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: runtime, computations, async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 0631731ae1e593b217e59be82417f9d4ef322cc4
```

本条是写面关闭任务 M-06 收尾时，逐个试「借给回调用的对象」查出的（账本 N-177 (5)）。同机制的条目用 `grep -l 'mechanism: transaction-boundary' docs/escaped-defects/*.md` 列出；另两个借出的对象是 `2026-12-23-business-transaction-scope-outlives-its-body.md` 与 `2026-12-23-action-write-context-outlives-the-action.md`。

修复与跟踪：跟踪去向是写面关闭任务（`docs/write-surface-closure/`）的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-a-loan/`，下文写作 `R/`。

## Escaped defect

- 症状：应用的回调留下它的 `ComputationContext`，回调结束之后在同一个事务里还能读、写、设计时器、推进围栏。写入随事务提交，但事件已被取走，不再传播：依赖它的派生值仍是原来的值。回调启动、没有等的任务，在回调结束时正写着，结果相同。
- 证据（测试输出）：`src/computation_context_kept_test.mbt` 在 `3a845e7a` 上 7 个测试块全部失败，native 与 js（`R/tests/loan-red.txt`）。
- 层：runtime（`src/runtime/protocol.mbt`）；借出的几处在 computations 与 async_computations。
- 根因（机制，而不是看得见的失败）：上下文没有「已经结束」的状态，能不能写只取决于事务是否还开着，而事务比回调长。框架自己在回调返回之后还要用同一个对象写结果、取事件，所以也没有人能把它关掉。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/computation_write_events_test.mbt`，计算在回调之内经上下文写入，事件都传播。应负责的 lane：`facade-e2e`。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src 3a845e7a 'computation write events*'` → `ESCAPE-PROOF: green`（`R/tests/loan-nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有测试的维度是「哪个回调写什么」，没有「什么时候用」。
- 要补的覆盖（层、推导方法、目标文件）：根包黑盒 `src/computation_context_kept_test.mbt`，两库。
  - 每一处收到上下文的回调：派发 31 处，结算计时器与外部过程的一路 1 处，迁移 8 处（整体与分批）。
  - 公开的 29 个异步方法逐个（由接口文件列出）。
  - 回调报错、被取消之后，在业务事务里再用。
  - 回调结束时还有操作在运行 × 返回、报错、被取消 × 单独派发与业务事务（`Continue`），含主体擦除的传播与它之后的钩子；`async_return` 的投递。
  - 借到的一份再转交给另一个计算。
- 类别普查（修复后）：`ComputationContext` 由谁造、交给谁。

  | 造它的地方 | 交给应用的地方 | 状态 |
  |---|---|---|
  | 派发、建库（`src/runtime/scheduler.mbt`） | 每个 handle 的五个方法（`PinnedHandle`）；内建计算的各个回调；异步定义的函数；`on_async_scheduled`、`on_schedule_timer` | covered |
  | 第一阶段的钩子，两处（`src/runtime/controller.mbt`） | `after_propagation_before_finalize` | covered |
  | 应用异步结果（`src/async_computations/engine.mbt`） | `async_return` | covered |
  | 迁移，整体、分批、模拟（`src/migration`） | 经同一个 `PinnedHandle` | covered |
  | 预留序列号两处（`src/computations/scoped_sequence.mbt`） | 不交给应用 | 不适用 |

  钩子另外收到的事务连接 `tx` 不在借期之内：它本来就能执行任意语句，直到事务结束（该任务的 OOS-03）。不碰数据库的方法（`dialect`、`tx_id`、`schema`、`table_map`、`declared_sequence`、`own_timer`、`require_own_timer`）与字段 `now_ms` 结束之后仍可用。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src 3a845e7a 'kept computation context: *'` → `Total tests: 7, passed: 0, failed: 7`，`ESCAPE-PROOF: red [test-failure]`（`R/tests/loan-red.txt`）。
  - 同一命令在 `0631731a` 上 → `Total tests: 7, passed: 7`，`ESCAPE-PROOF: green`（`R/tests/loan-green.txt`）。
  - 修复：`ComputationContext::lend` 把上下文的一份副本借给回调，期限与计数用 `src/runtime/loan.mbt` 的 `Loan`，与动作的写上下文同一个。回调返回、报错或被取消时关闭这一份（`defer`），之后抛 `RuntimeError::Driver(DriverError::TransactionCapability(…))`。框架留着没有借出的那一份，照常写结果、取事件；两份共用一个事件数组。那时还有操作在运行：派发失败并回滚；业务事务不论 `Abort` 还是 `Continue` 都不能提交。
  - 判别：L1–L9 每个都有测试变红，native 与 js（`R/tests/variants-loan.txt`）；逐个去掉借出的地方与 29 个方法的检查，每一个都变红，native（`R/tests/variants-places.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用（探针发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
