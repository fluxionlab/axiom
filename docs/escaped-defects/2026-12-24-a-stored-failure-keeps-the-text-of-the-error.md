# 失败记进库里时连原文一起存，读不到宿主行就带着机密，或者记不下来

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: async_computations
lanes: facade-e2e, pg, contract
status: closed
fix-commit: 70ef70ed
```

本条关闭写面关闭任务账本的 OOS-61。

## Escaped defect

- 症状：
  1. 计时器的动作读了别的行，把读到的写进拒绝的代码与文字；处理发件箱的函数从自己的途径知道机密。两种错误原样存进 `_ScheduledTrigger_.last_error` 与 `_Outbox_.last_error`。
  2. 登记投递失败时宿主行读不到：SQLite 上原文照存；PostgreSQL 上那条读语句使事务作废，这次失败没有记下，条目停在 `leased`、失败次数不变，租约到期后再投，永远进不了死信。
- 证据（测试输出，修复之前，native 与 js 相同）：第 1 种在两种库上都存了文字、整数、JSON 三列的明文；第 2 种 SQLite 是 `Pending, 1 failed`，存有 `TOK-SECRET-1`，PostgreSQL 是 `Leased, 0 failed`。
- 层：async_computations（`fail_outbox`、`record_trigger_failure`）。
- 根因（机制，而不是看得见的失败）：存的是错误的原文，再靠名单从里面去掉机密；名单只来自这一行自己的宿主，而错误的文字可以来自任何地方。要去得干净就得先读得到行，于是「记下失败」又依赖一次与它无关的读。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/async_computations/v21_secret_pii_channels_test.mbt`，机密在宿主行上，宿主行读得到。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh src/async_computations d8ab848d 'async_computations: Secret & SecretPii*'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有把「机密从哪里来」与「宿主行还在不在」列成维度。
- 要补的覆盖（层、推导方法、目标文件）：`src/secrets_in_errors_test.mbt` 的 `secrets in errors: a stored failure…` 与 `secrets in errors: a failure is noted…`，两种库。
- 类别普查（修复后）：框架的表里存错误的列。

  | 列 | 状态 |
  |---|---|
  | `_Outbox_.last_error` | covered |
  | `_ScheduledTrigger_.last_error` | covered |
  | 异步任务表 | 不存错误：表里没有错误列（`AsyncTaskRecord` 的九个字段），状态只有 `pending`、`success`、`applied`、`skipped`，也没有登记失败的函数；工人交回的结果照原样存 |
  | `_DispatchIdempotency_` | 不存错误：失败的派发连记录一起回滚 |
  | 迁移运行表的 `error_message` | covered：同一个 `StoredFailure`，见 `2026-12-25-a-migration-hands-out-and-notes-secrets.md` |

- 现在的做法：只存哪一种错误（`kind`）和内核、数据库或 schema 自己定的代码（`code`：SQLSTATE、`violation_code`、内核的错误代码），外加第几次、时刻、执行者（`StoredFailure`）。应用自己起的代码不存，因为它可以是任何文字；这一行写 `code_not_stored`，与错误没有代码的分得开。声明里给出业务码之后再存，由写入模型的外部过程那一步关闭。`fail_outbox` 收的是错误本身，不再读宿主行。原文只交给当场的调用者：`ManagedWorker` 报告的 `outbox_errors`、`drain_due_triggers` 的结果。
- 没有变的：计时器记失败时仍要读宿主行，用来判断该取消还是再试；宿主表读不到时，`drain_due_triggers` 仍抛错，条目留到租约到期。`ManagedWorker` 报告的 `outbox_errors` 是处理函数自己的错误原文，内核不改。
- red-first 证明（修复后；命令与结果）：与 `2026-12-24-an-error-outside-a-dispatch-tells-the-secrets-it-was-made-from.md` 同一次运行。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
