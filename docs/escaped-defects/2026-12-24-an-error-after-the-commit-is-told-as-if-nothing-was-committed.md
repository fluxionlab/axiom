# 提交之后的错误，报得像没有提交，或者干脆不报

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: runtime, async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 4568dacf
```

本条关闭写面关闭任务账本的 OOS-77 与 OOS-90。`after_commit` 的错误先在 `5835cf1c`（异步交付、外部过程）与 `b5fc3da9`（其余）修好；那时只改了通知钩子这一步，提交之后的别的步骤仍会抛错，检查时查出，在 `1ca1e68e` 改为全部走同一个出口；后台工人的两处（下面的 10 与 11）在 `fix-commit` 修好。

## Escaped defect

- 症状：事务已经提交，之后 `RuntimeHook::after_commit` 报错：
  1. 派发把这个错误当成自己的抛出来，提交后的处理函数与副作用都不再运行，调用者以为要重做；
  2. 计时器已经触发、库里记的是 `fired`，`drain_due_triggers` 的结果里没有这一条，错误也不见；遇到 `ConnectionBusy` 的写成 `FailedRetry`；
  3. 保留期清理停在这一批，其余的不清理；
  4. 任务清理把这张表算作失败，尽管它的行已经删掉；擦除、异步交付抛出钩子的错误；
  5. 外部过程的结算抛出钩子的错误，后台工人把条目记为一次失败，之后又调用一次外部处理函数，尽管这次尝试已经结算。
  另外，前一个钩子报错，后面的钩子就收不到通知。
  在 `b5fc3da9` 之后仍有的：
  6. 擦除已经提交，从外部存储删大对象失败：`dispatch`、业务事务与 `erase_subject` 抛错，`after_commit` 没有通知，提交后的处理函数没有运行，其余的对象也不再去删；计时器派发的，库里是 `fired`，结果是 `[]` 或 `FailedRetry`，带 `on_due_patches` 的留在 `pending`，目标会再执行一次；
  7. 开了 `run_retention_after_dispatch`，计时器派发之后那次清理的错误不在 `DrainTriggerOutcome` 里；
  8. 保留期清理的后一批失败，前面已经提交的批次删了什么、它们的钩子报了什么错，都看不到；
  9. 到期排空时记录一次失败又出错，前面已经触发的那些结果也一起丢掉；
  10. 外部过程已经结算，或处理函数已经做完，而后台工人确认不了条目：算作条目的一次失败；
  11. 后台工人记不下一个条目的失败，或释放不了计时器的锁：整份报告丢失，里面有已经做完的。
- 证据（测试输出，修复之前，两种库、native 与 js 相同）：计时器 `, row fired, notes 1, then []`，应为 `Fired and an error, row fired, …`；钩子报 `ConnectionBusy` 时是 `FailedRetry, row fired`，先写字段再派发的那种，动作已经提交而计时器留在 `pending` 或 `leased`；外部过程 `acked 0, failed 1, …, calls 2`，应为 `acked 1, failed 0, …, calls 1`；`erasure raised, retention raised, left 1 1 1`，应为 `erasure told, retention told, left 1 0 0`；清理报 `MaintenanceFailed`，报告里同时有删掉的行；异步交付 `error error Applied Applied`。
- 层：runtime（`Controller::notify_after_commit` 与它的调用者）与 async_computations（到期排空、清理）。
- 根因（机制，而不是看得见的失败）：提交之后的步骤写在操作的同一条错误通路上，提交之前与之后的错误到了调用者那里是同一种；结果的类型里没有地方放「已经提交，但是」。第一次修复只看了登记项里写到的那一步，没有把每个 COMMIT 之后的步骤逐个列出来，所以留下了 6 至 11。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/async_computations/scheduled_trigger_test.mbt` 的 4a，它让 `after_commit` 报错，断言的是「不覆盖别人的进度」，把派发因此失败当成前提。
- 逃逸证明（escape-proof 命令与结果）：这个场景在 `be7895e3` 上通过（该分支的整包测试），它没有问报告是否属实。
- 逃逸类别与子类：A5 判定器缺口。
- 类别依据：测试把错误的行为当成前提写进了场景。
- 测试体系的修正：4a 改为不依赖派发失败；它原来经过的「失去租约之后又失败」另由 `src/timer_target_runs_once_test.mbt` 的 `a worker that fails once its lease is taken back leaves the trigger as it is` 用真实的失败（下一个事务开不了）覆盖。
- 类别普查（修复后）：内核开的每一个事务，提交之后还做什么。开事务的四个函数（`run_with_transaction_retry`、`with_hooked_transaction`、`run_retention_batch_tx`、`run_in_retryable_framework_transaction`）只交出 `Committed[T]`。

  | 提交的是 | 之后的步骤 | 错误在哪里 | 状态 |
  |---|---|---|---|
  | 派发 | 删大对象、通知、提交后处理函数、副作用、清理 | `post_commit_phase.failures`；清理的在 `entity_retention` | covered |
  | 事件源派发 | 同上，没有大对象 | 同上 | covered |
  | 业务事务 | 同上，逐个派发 | 各次派发的 `post_commit_phase.failures` | covered |
  | `erase_subject` | 删大对象、通知 | `SubjectErasureReport.post_commit_failures` | covered |
  | 到期排空的各步 | 通知；目标派发自己的提交后步骤与清理 | `DrainTriggerOutcome` 每种结果的 `post_commit_failures` | covered |
  | 到期排空，后一条的失败记不下来 | 其余的计时器 | 这一条报 `FailedRetry`，`error` 写明没能记下 | covered |
  | 保留期清理的每一批 | 通知，下一批 | `RetentionReport.post_commit_failures`；下一批失败时是 `RetentionIncomplete`，带着报告 | covered |
  | 任务清理的每张表 | 通知 | `AsyncCleanupTableReport.post_commit_failures` | covered |
  | 异步交付、外部过程 | 通知 | `Applied` 的 `post_commit_failures`；后台工人照常确认条目 | covered |
  | 后台工人处理的一个条目 | 确认条目 | `outbox_errors` 与 `outbox_unacknowledged`；条目留在租约里 | covered |
  | 后台工人的一轮 | 记下一个条目的失败、下一个条目、释放计时器的锁、计时器那一半 | `outbox_errors`、`trigger_errors`；报告照常返回 | covered |
  | `recompute_time_dependent`、`TestWriter` | 通知 | `RuntimeError::AfterCommitFailed`，返回值里没有地方放 | covered：`src/runtime/after_commit_test.mbt` |
  | 作废未应用的任务、预留序号、领取计时器、标记触发完毕、`setup` 的钩子 | 没有 | | 不适用 |
  | `claim_outbox_batch`、`fail_outbox`、不经控制器的预留序号：直接用 `@driver.with_transaction` | 没有，返回的就是事务的结果 | | 不适用 |
  | 迁移、存储层自己开的事务 | 没有走 `Committed` | 迁移由许多事务组成，进度在它自己的日志里 | 不在本条 |

- 守住它的是编译器：`src/internal/committed` 的 `Committed[T]` 不能直接取值，只能经 `then` 交给一个 `noraise` 的步骤，所以写在 `then` 里的步骤抛不出错误，要用提交的结果就得写在里面。它管不到的是 `then` 返回之后再写的代码；`recompute_time_dependent` 与 `TestWriter` 就是在那里有意抛出 `AfterCommitFailed`。后台工人的步骤不在一个事务里，不经 `Committed`：确认条目与记下失败的两个函数声明为 `noraise`，释放锁与 `tick_once` 靠测试。
- 没有做的：提交之后任务被取消的，之后的步骤停下，调用方得不到结果；删除失败的对象不会重试，内核只报出地址；重试另行处理。
- red-first 证明（修复后；命令与结果）：与 `2026-12-24-what-the-application-changes-in-what-it-was-given-decides-what-the-kernel-does.md` 同一次运行；属于本条的是 `given: a timer that has fired…`、`given: an async result that has been applied…`、`given: a retention run and an erasure…`、`given: a worker is done with an external process…`，在 `be7895e3` 上失败，修复之后通过。6 至 11 另在 `src/after_the_commit_test.mbt`，`68fbc560` 是第一次修复之后、这一次之前的代码：`bash scripts/escape-proof.sh --target native|js src 68fbc560 'after the commit: *'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，6 条全部失败；修复之后两种库、native 与 js 全部通过
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
