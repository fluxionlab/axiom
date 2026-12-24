# A failure in a condition handler is told as a refusal

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: runtime, async_computations
lanes: contract, pg, facade-e2e
status: closed
fix-commit: dc4fcc64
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
| 遥测（`TelemetrySink::emit`） | **丢掉，哪里都不写** | 这一批不变；后来修了，见[另一条台账](2026-12-25-what-a-telemetry-sink-fails-with-is-dropped.md) |

内核自己的错误（`RuntimeError`）从这些函数里出来时：

| 函数 | 修复前 | 现在 |
|---|---|---|
| 条件、策略 | `Driver`、`Storage`、并发冲突、幂等、嵌套派发等原样；**`Unsupported`、`InvalidPayload`、`ActionFailed`、`ComputationFailed`、`KeeperMissing`、`SequenceExhausted`、`TransactionRetryExhausted` 等变成 `AdmissionDenied`** | 都原样 |
| 异步计算的 `resolve_target_ids`、`compute`、`async_return` | `Driver`、`Storage`、`Unsupported` 等原样；**`ConcurrencyConflict`、`InvalidPayload`、`ActionFailed` 等变成 `ComputationFailed`，只剩名字** | 都原样 |
| 清理任务时的 `on_tasks_deleted` | `MaintenanceFailed`，里面写着 `ComputationFailed` 与错误的名字 | 仍是 `MaintenanceFailed`，里面只写错误自己的名字 |
| 其余在提交之前运行的 | 原样 | 不变 |

读大对象的 `ExternalBlobReadError::Store`，里面是存储的故障：

| 函数 | 修复前 | 现在 |
|---|---|---|
| 条件、策略 | **`AdmissionDenied`** | `Storage(…)` 或 `Driver(…)` |
| 动作、`after_dispatch`、审计、业务事务的主体 | **`ActionFailed`，只剩名字** | 同上 |
| 异步计算的 `resolve_target_ids`、`compute`、`async_return` | **`ComputationFailed`，只剩名字** | 同上 |
| 清理任务时的 `on_tasks_deleted` | `MaintenanceFailed`，里面写着 `ComputationFailed` 与错误的名字 | 仍是 `MaintenanceFailed`，里面写里面的错误 |

应用自己的错误（`fail("…")`，或应用声明的错误）：

| 函数 | 修复前 | 现在 |
|---|---|---|
| 条件、策略 | **`AdmissionDenied`，带着条件的错误码；办成过的一笔重发时是 `AlreadyDone`** | `ActionFailed`，内容里写明是哪个条件 |
| 其余在提交之前运行的 | `ActionFailed`，异步计算的是 `ComputationFailed` | 不变 |

处理函数里向引擎要东西得到的 `AsyncError`，里面包着驱动、存储或内核的错误：

| 函数 | 修复前 | 现在 |
|---|---|---|
| 条件、策略 | **`AdmissionDenied`；触发器的目标碰上 `ConnectionBusy` 算一次尝试** | 里面的错误；`ConnectionBusy` 不算尝试 |
| 动作、`after_dispatch`、审计、业务事务的主体、保存点里 | **`ActionFailed`，只剩名字；`ConnectionBusy` 同样算一次尝试** | 同上 |
| 异步计算的 `resolve_target_ids`、`compute`、`async_return` | **`ComputationFailed`，只剩名字** | 里面的错误 |
| 清理任务时的 `on_tasks_deleted` | `MaintenanceFailed`，里面写着 `ComputationFailed` 与错误的名字 | 仍是 `MaintenanceFailed`，里面写里面的错误 |

条件的处理函数没有登记：修复前是 `AdmissionDenied`，带着条件的错误码，办成过的一笔重发时是 `AlreadyDone`；现在是 `Unsupported`，写明是哪个条件、哪个名字。副作用的处理函数没有登记时，本来就记成失败，写着 `unregistered side-effect handler`，没有改。

提交之后只留文本的几处，驱动与存储的错误写名字、不写内容，是有意的：内容里可能有数据的值。

## 修复

- **只留一张清单。** 新的 `handler_error` 用 `lift_runtime_error` 那张全的清单认出驱动、存储与内核的错误，原样交出；认不出的才由调用它的一处决定说成什么：条件说成 `ActionFailed`，异步计算说成 `ComputationFailed`。另两张清单删掉。内核以后加错误，只有这一处要写。
- `ExternalBlobReadError::Store` 加进那张清单，按里面的错误交出。
- **应用自己的错误，条件里也是故障**（例如 `fail("…")`）：内核不知道它是什么意思，而它没有说「不准」。报 `ActionFailed`，内容里写明是哪个条件；带幂等键重发时不报 `AlreadyDone`，触发器的目标算一次失败的尝试。照样不放行。说「不准」的只有：返回 `false` 或 `Deny`，抛 `AdmissionDenied` 或 `ActionRejected`。
- **`ExternalBlobReadError::NotFound` 也是故障**：引用在而内容没了，是库坏了；没有配存储时抛的也是它。
- **`AsyncError` 按里面的错误交出。** runtime 看不到那个类型，由各引擎在 `attach` 时用 `Controller::know_engine_errors`（带 `Cap`，应用调不到）交给控制器一个函数，它只看错误，不留住控制器。一个引擎都没有挂的控制器认不出来，仍是 `ActionFailed`。
- **没有登记的条件处理函数报 `Unsupported`**（并入按名字登记的检查之后，`setup` 与会写的派发先报 `HandlersMissing`，到不了这里；只读执行的 `Get` 不先查，仍报这一个），与 `verify_handler_closure` 报缺少动作处理函数时的错误相同。
- 错误的内容现在会出现在条件的错误里。它与动作的错误走同一处，声明为机密的值照样去掉；测的是派发、`Get`、业务事务与策略，触发器记下的失败（`last_error`）由独立检查用探针试过，条件、策略与动作里读到的机密都去掉了。`after_dispatch` 与审计回调自己读到的机密当时会带出，登记为 OOS-154，与触发器的测试一起见 [`2026-12-25-a-secret-read-by-a-handler-is-told-in-its-error.md`](2026-12-25-a-secret-read-by-a-handler-is-told-in-its-error.md)。
- `handler_error` 是公开函数，因为异步计算在另一个包里；它带 `Cap`，应用调不到。

**测试**：`src/handler_failure_told_as_it_is_test.mbt`，八条，每条都在 SQLite 与 PostgreSQL 上跑，按函数逐处抛出，看报出什么、写下几行。`src/idempotency_key_of_whom_test.mbt` 的 `a failure to find out…` 加五种：没有包的驱动错误、没有包的存储错误、`Unsupported`、`fail("…")`、`ExternalBlobReadError::NotFound`；另加一条 `a condition whose handler is not registered…`。`fail("…")` 那一种原来写在 `in whatever words…` 里，算作拒绝。`src/runtime/v212_record_guard_runtime_test.mbt` 有一处也照旧规则写着，一并改了。`src/run_again_at_serializable_test.mbt` 加 `a condition that needs Serializable has the dispatch run again at it`：条件或策略抛 `RequireSerializableRetry`，派发、触发器的目标在 `Serializable` 上整个重跑，业务事务报 `InsufficientIsolation`，都不报给调用方。

**red-first 证明**

修复前是 `7d9bf0f0`（`538c403c` 上也做过，后加的几条除外），把现在的测试文件放进它的检出里跑，native 与 js 结果相同。下表来自 SQLite：每条测试先跑 SQLite 那一半，修复前红的就红在那里，PostgreSQL 那一半没有走到。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `one of a condition or a policy is told as it is…` | red：`AdmissionDenied(reason="…DriverError.ConnectionFailed", code=Some("NO"))` | green |
| `a busy connection is no attempt of a trigger` | red：条件里的 `1 failed`，动作里的 `0 failed` | green |
| `an error of the kernel in an asynchronous computation…` | red：`InvalidPayload` 变成 `ComputationFailed` | green |
| `idempotency key: a failure to find out…` | red：没有包的驱动错误得到 `["AlreadyDone", "AdmissionDenied", "AdmissionDenied"]` | green |
| `one of any other function is told as it is` | 驱动与存储的错误 green；red：`ExternalBlobReadError::Store` 变成 `ActionFailed` | green |
| `one of an asynchronous computation is told as it is` | 驱动与存储的错误 green；red：`ExternalBlobReadError::Store` 变成 `ComputationFailed` | green |
| `an error of the application in a condition or a policy…` | red：`AdmissionDenied(reason="…HftOwn.Gone", code=Some("NO"))` | green |
| `idempotency key: a condition whose handler is not registered…` | red：`AdmissionDenied`、`AlreadyDone` | green |
| `a condition that needs Serializable…` | 直接抛的 green；red：包在 `AsyncError::Runtime` 里的变成 `AdmissionDenied`，没有重跑 | green |
| `one of a condition or a policy does not tell a secret` | green：那时只说名字 | green |
| `one of an asynchronous computation does not tell a secret` | 见下 | green |

修复分五个提交：`98b5124f`、`70dc5da7`（读大对象）、`104237d0`（应用自己的错误）、`902d84f2`（没有登记的处理函数、`AsyncError`）、`dc4fcc64`（`ExternalBlobReadError::NotFound`）。写着 green 的不是红证明，只是守住本来就对的几处。

`async_return` 抛出的内核错误，内容现在也报出，里面可能有这一行的机密值。去掉它靠 `handle_async_return` 登记读到的行，这是 `main` 上另一处改动（`d54ba94d`）。`one of an asynchronous computation does not tell a secret` 守住两处合在一起的结果：没有那处改动时是 red，报出 `InvalidPayload(detail="pin 7319")`；有了是 `pin [REDACTED]`。

**类别普查**：上面「现状表」一节的各张表就是。函数取自各包 `pkg.generated.mbti` 里应用能登记或能实现的全部入口。`DispatchClaim` 的两个函数也能抛任意错误，但只有引擎造得出要用它的派发。

**没有做的**

- `TelemetrySink::emit` 抛出的错误，这一批没有改。登记为 OOS-148，已另行修复，见[另一条台账](2026-12-25-what-a-telemetry-sink-fails-with-is-dropped.md)。
- `NotFound`、`ContentMismatch`、`DecimalError`、超时，与引擎自己的错误（如 `UnknownComputation`），内核没有对应的 `RuntimeError`，与应用自己的错误一样报 `ActionFailed`，只剩名字。超时没有单独测。
- 只读的 `Get` 不开事务，条件里抛 `RequireSerializableRetry` 时没有可以重跑的，原样报给调用方。内核只在碰到计算时抛它，条件里碰不到；只有应用自己抛才会这样。
- 提交之后只留名字的几处，包着的错误写成 `RuntimeError.Driver`，看不出里面是哪一种；没有包的反而看得出（`DriverError.ConnectionFailed`）。
