# A failure in a condition handler is told as a refusal

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: runtime, async_computations
lanes: contract, pg, facade-e2e
status: closed
fix-commit: 98b5124f
```

登记为 OOS-143。

## Escaped defect

- 症状：条件或策略处理函数里，数据库连不上，派发却报 `AdmissionDenied`，还带着这个条件的 `violation_code`。调用方看到的是「不准」，不会重试，也看不出库出了问题。
  - 这一笔以前办成过、带着幂等键重发的，得到 `AlreadyDone`。
  - 到期触发器派发的目标，条件里碰上连接正忙（`ConnectionBusy`），记为一次失败的尝试；同样的错误出在动作里就不记。几次之后，触发器会因为库忙而进死信。
- 只在错误没有包成 `RuntimeError::Driver` 或 `RuntimeError::Storage` 时如此：处理函数自己用驱动，或直接抛 `DriverError`、`StorageError`。包好的一直是对的。内核的另一些错误（`Unsupported`、`InvalidPayload`、`ActionFailed` 等）包着也被当成拒绝。
- 层：runtime（`lift_condition_handler_error`），async_computations（`lift_async_callback_error`）。
- 根因：处理函数抛的是任意 `Error`，要换成 `RuntimeError`。这件事有三处各写一张清单：动作等用的 `lift_runtime_error` 是全的；条件用的只列了一部分，没有列到的一律当成拒绝；异步计算用的也只列了一部分，没有列到的一律当成 `ComputationFailed`，只留错误的名字。内核每加一种错误，后两张就又漏一种。
- 书面依据：`docs/agent-project-profile.md` 把准入拒绝与其它错误分开；升级说明第 3.3 节写着准入途中出的故障原样报出。
- 最近的现有测试：`src/idempotency_key_of_whom_test.mbt` 的 `a failure to find out whether a dispatch is admitted…`。它在修复前是绿的：抛的都是包好的错误，加上没有包的之后才变红。
- 逃逸类别与子类：B1 缺维度：没有分「包好的」与「没有包的」，也没有把内核的每一种错误都试一遍。

## 现状表：应用写的函数抛出故障，各自变成什么

在 `538c403c` 上逐处抛出，跑出来的结果（SQLite）。抛的是没有包的 `DriverError` 与 `StorageError`，结果是同一类，表里写 `DriverError::ConnectionFailed("gone")`；注明「签名」的几处抛不出没有包的，抛的是包好的。

| 函数 | 修复前 | 现在 |
|---|---|---|
| 条件（派发、只读的 `Get`、业务事务） | **`AdmissionDenied(reason="…DriverError.ConnectionFailed")`** | `Driver(ConnectionFailed("gone"))` |
| 条件（到期触发器派发的目标） | **`FailedRetry`，写的是 `AdmissionDenied`；`ConnectionBusy` 也算一次尝试** | `FailedRetry`，写的是原来的错误；`ConnectionBusy` 不算尝试 |
| 策略 | **同条件** | 同条件 |
| 动作（派发、业务事务、触发器）、`after_dispatch`、事务内审计、业务事务的主体、保存点里 | `Driver(ConnectionFailed("gone"))`，什么都没有写 | 不变 |
| 同步计算的回调、运行时的钩子（签名只许 `RuntimeError`） | `Driver(ConnectionFailed("gone"))`，什么都没有写。跑的是 `Custom` 的 `compute_full` 与 `before_commit` | 不变 |
| 迁移的回调（签名只许 `MigrationError`） | 没有跑，看的是签名 | 不变 |
| 异步计算的 `resolve_target_ids`、`compute`、`async_return` | `Driver(ConnectionFailed("gone"))` | 不变 |
| 清理任务时的 `on_tasks_deleted` | `MaintenanceFailed`，里面写着 `DriverError::ConnectionFailed: gone` | 不变 |
| 提交后处理函数、副作用 | 已经提交；`post_commit_phase.failures` 里写错误的名字 | 不变 |
| 发件箱、外部过程的处理函数 | 记一次失败的尝试，`outbox_errors` 里写错误的名字；`ConnectionBusy` 不算尝试 | 不变 |
| 遥测（`TelemetrySink::emit`） | **丢掉，哪里都不写** | 不变，见「没有做的」 |

内核自己的错误（`RuntimeError`）从这些函数里出来时：

| 函数 | 修复前 | 现在 |
|---|---|---|
| 条件、策略 | `Driver`、`Storage`、并发冲突、幂等、嵌套派发等原样；**`Unsupported`、`InvalidPayload`、`ActionFailed`、`ComputationFailed`、`KeeperMissing`、`SequenceExhausted`、`TransactionRetryExhausted` 等变成 `AdmissionDenied`** | 都原样 |
| 异步计算的函数 | `Driver`、`Storage`、`Unsupported` 等原样；**`ConcurrencyConflict`、`InvalidPayload`、`ActionFailed` 等变成 `ComputationFailed`，只剩名字** | 都原样 |
| 其余在提交之前运行的 | 原样 | 不变 |

读大对象的 `ExternalBlobReadError::Store`，里面是存储的故障：

| 函数 | 修复前 | 现在 |
|---|---|---|
| 条件、策略 | **`AdmissionDenied`** | `Storage(…)` 或 `Driver(…)` |
| 动作、`after_dispatch`、审计、业务事务的主体 | **`ActionFailed`，只剩名字** | 同上 |
| 异步计算的函数 | **`ComputationFailed`，只剩名字** | 同上 |

提交之后只留文本的几处，驱动与存储的错误写名字、不写内容，是有意的：内容里可能有数据的值。

## 修复

- **只留一张清单。** 新的 `handler_error` 用 `lift_runtime_error` 那张全的清单认出驱动、存储与内核的错误，原样交出；认不出的才由调用它的一处决定说成什么：条件说成 `AdmissionDenied`，异步计算说成 `ComputationFailed`。另两张清单删掉。内核以后加错误，只有这一处要写。
- `ExternalBlobReadError::Store` 加进那张清单，按里面的错误交出。
- **应用自己的错误，条件里仍算拒绝**（例如 `fail("…")`）：内核不知道它是什么意思，条件是否成立没有查明，就不放行。这一条没有改。
- 错误的内容现在会出现在条件的错误里。它与动作的错误走同一处，声明为机密的值照样去掉。
- `handler_error` 是公开函数，因为异步计算在另一个包里；它带 `Cap`，应用调不到。

**测试**：`src/handler_failure_told_as_it_is_test.mbt`，六条，每条都在 SQLite 与 PostgreSQL 上跑，按函数逐处抛出，看报出什么、写下几行。`src/idempotency_key_of_whom_test.mbt` 的 `a failure to find out…` 加三种：没有包的驱动错误、没有包的存储错误、`Unsupported`。

**red-first 证明**

修复前是 `538c403c`，把现在的测试文件放进它的检出里跑，native 与 js 结果相同。下表来自 SQLite：每条测试先跑 SQLite 那一半，修复前红的就红在那里，PostgreSQL 那一半没有走到。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `one of a condition or a policy is told as it is…` | red：`AdmissionDenied(reason="…DriverError.ConnectionFailed", code=Some("NO"))` | green |
| `a busy connection is no attempt of a trigger` | red：条件里的 `1 failed`，动作里的 `0 failed` | green |
| `an error of the kernel in an asynchronous computation…` | red：`InvalidPayload` 变成 `ComputationFailed` | green |
| `idempotency key: a failure to find out…` | red：没有包的驱动错误得到 `["AlreadyDone", "AdmissionDenied", "AdmissionDenied"]` | green |
| `one of any other function is told as it is` | 驱动与存储的错误 green；red：`ExternalBlobReadError::Store` 变成 `ActionFailed` | green |
| `one of an asynchronous computation is told as it is` | 驱动与存储的错误 green；red：`ExternalBlobReadError::Store` 变成 `ComputationFailed` | green |
| `one of a condition or a policy does not tell a secret` | green：那时只说名字 | green |

写着 green 的不是红证明，只是守住本来就对的几处。

**类别普查**：上面两张表就是。函数取自各包 `pkg.generated.mbti` 里应用能登记或能实现的全部入口。`DispatchClaim` 的两个函数也能抛任意错误，但只有引擎造得出要用它的派发。

**没有做的**

- `TelemetrySink::emit` 抛出的错误仍然丢掉。它的说明写着与派发隔离，没有写会不会报出。要报出，应与 `after_commit` 的错误一样进 `post_commit_phase.failures`，要改五处派发的收尾，另行决定。
- 应用自己的错误在条件里仍是拒绝，办成过的一笔重发时仍报 `AlreadyDone`。内核认不出来的还有：`ExternalBlobReadError` 的 `NotFound` 与 `ContentMismatch`，条件里调用异步引擎得到的 `AsyncError`（runtime 看不到那个包），`DecimalError`。它们在条件里也算拒绝。
- 提交之后只留名字的几处，包着的错误写成 `RuntimeError.Driver`，看不出里面是哪一种；没有包的反而看得出（`DriverError.ConnectionFailed`）。
