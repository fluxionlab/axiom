# 提交之后的错误，报得像没有提交，或者干脆不报

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: runtime, async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: b5fc3da9
```

本条关闭写面关闭任务账本的 OOS-77 与 OOS-90。异步交付与外部过程两处的修复在 `5835cf1c`，其余在 `fix-commit`。

## Escaped defect

- 症状：事务已经提交，之后 `RuntimeHook::after_commit` 报错：
  1. 派发把这个错误当成自己的抛出来，提交后的处理函数与副作用都不再运行，调用者以为要重做；
  2. 计时器已经触发、库里记的是 `fired`，`drain_due_triggers` 的结果里没有这一条，错误也不见；遇到 `ConnectionBusy` 的写成 `FailedRetry`；
  3. 保留期清理停在这一批，其余的不清理；
  4. 任务清理把这张表算作失败，尽管它的行已经删掉；擦除、异步交付抛出钩子的错误；
  5. 外部过程的结算抛出钩子的错误，后台工人把条目记为一次失败，之后又调用一次外部处理函数，尽管这次尝试已经结算。
  另外，前一个钩子报错，后面的钩子就收不到通知。
- 证据（测试输出，修复之前，两种库、native 与 js 相同）：计时器 `, row fired, notes 1, then []`，应为 `Fired and an error, row fired, …`；钩子报 `ConnectionBusy` 时是 `FailedRetry, row fired`，先写字段再派发的那种，动作已经提交而计时器留在 `pending` 或 `leased`；外部过程 `acked 0, failed 1, …, calls 2`，应为 `acked 1, failed 0, …, calls 1`；`erasure raised, retention raised, left 1 1 1`，应为 `erasure told, retention told, left 1 0 0`；清理报 `MaintenanceFailed`，报告里同时有删掉的行；异步交付 `error error Applied Applied`。
- 层：runtime（`Controller::notify_after_commit` 与它的调用者）与 async_computations（到期排空、清理）。
- 根因（机制，而不是看得见的失败）：通知钩子写在操作的同一条错误通路上，提交之前与之后的错误到了调用者那里是同一种；结果的类型里没有地方放「已经提交，但是」。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/async_computations/scheduled_trigger_test.mbt` 的 4a，它让 `after_commit` 报错，断言的是「不覆盖别人的进度」，把派发因此失败当成前提。
- 逃逸证明（escape-proof 命令与结果）：这个场景在 `be7895e3` 上通过（该分支的整包测试），它没有问报告是否属实。
- 逃逸类别与子类：A5 判定器缺口。
- 类别依据：测试把错误的行为当成前提写进了场景。
- 测试体系的修正：4a 改为不依赖派发失败；它原来经过的「失去租约之后又失败」另由 `src/timer_target_runs_once_test.mbt` 的 `a worker that fails once its lease is taken back leaves the trigger as it is` 用真实的失败（下一个事务开不了）覆盖。
- 类别普查（修复后）：调用钩子的只有 `Controller::tell_committed`，它不抛错，错误交回；下面是它的全部去向。

  | 操作 | 错误在哪里 | 状态 |
  |---|---|---|
  | 派发、事件源、业务事务 | `post_commit_phase.failures` | covered |
  | 到期排空 | `DrainTriggerOutcome` 每种结果的 `post_commit_failures` | covered |
  | 保留期、擦除、任务清理 | 报告的 `post_commit_failures` | covered |
  | 异步交付、外部过程 | `Applied` 的 `post_commit_failures`；后台工人照常确认条目 | covered |
  | `recompute_time_dependent` | `RuntimeError::AfterCommitFailed`，返回值里没有地方放 | covered：`src/runtime/after_commit_test.mbt` |
- red-first 证明（修复后；命令与结果）：与 `2026-12-24-what-the-application-changes-in-what-it-was-given-decides-what-the-kernel-does.md` 同一次运行；属于本条的是 `given: a timer that has fired…`、`given: an async result that has been applied…`、`given: a retention run and an erasure…`、`given: a worker is done with an external process…`，在 `be7895e3` 上失败，修复之后通过。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
