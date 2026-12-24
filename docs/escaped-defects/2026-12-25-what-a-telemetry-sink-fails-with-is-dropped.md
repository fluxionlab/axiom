# What a telemetry sink fails with is dropped

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: runtime
lanes: contract, pg, facade-e2e
status: closed
fix-commit: 03e1a7fb
```

登记为 OOS-148。

## Escaped defect

- 症状：`TelemetrySink::emit` 抛出的错误哪里都不写。遥测的后端停了，派发照常办成，调用方与日志都看不出遥测一条也没有送到。
- 层：runtime（`Controller::emit_telemetry_best_effort`）。
- 根因：为了不让遥测撤销已经提交的派发，把错误接住就丢了。「不影响派发」与「不说出来」被当成一回事。`after_commit` 与删除大对象的错误后来都写进了 `post_commit_phase.failures`，遥测这一处没有跟着改。
- 书面依据：升级说明第 6.2 节，提交之后的错误另外写出来，后面的步骤照常做。
- 最近的现有测试：`src/runtime/v2_replica_telemetry_blob_test.mbt` 的 `Pluggable TelemetrySink delivery…`。它让 `emit` 抛错，只断言派发办成、`emit` 被调用过，没有看结果里写了什么。
- 逃逸类别与子类：B1 缺维度：只测了「不影响」，没有测「报出来」。

## 现状表：`emit` 抛错时，调用方得到什么

让 `emit` 抛一个应用自己的错误跑出来的（SQLite，js 与 native 相同）。每一格都核对过 `emit` 确实被调用。「提交后的步骤」指提交后处理函数与副作用。

| 派发 | 修复前 | 现在 |
|---|---|---|
| 写的交互 | 照常返回，**没有遥测的错误**；提交后的步骤照做 | `status` 是 `Failed`，`failures` 里第一条是 `telemetry`；提交后的步骤照做，它们自己的错误排在后面 |
| 只读的 `Get` | 照常返回，**`NotRun`，没有错误** | 照常返回数据，`Failed`，写着 `telemetry` |
| 什么都不存的事件源 | **`NotRun`，没有错误** | `Failed`，写着 `telemetry` |
| 带幂等键的事件源 | **`Complete`，没有错误** | `Failed`，写着 `telemetry` |
| 到期触发器派发的目标 | `Fired`，**没有遥测的错误** | `Fired`，`post_commit_failures` 里写着 `telemetry` |
| 业务事务里的写 | 照常返回，**没有遥测的错误** | 写在它自己那一条 `dispatch_results` 里，别的派发不受影响 |
| 业务事务里只读的 `Get` | **哪里都不写** | 不变，见「没有做的」 |
| 重放、失败的派发、保存点撤销了的派发 | 不发遥测，没有可报的 | 不变 |

`emit` 没有抛错时，每一格都与以前相同。

## 修复

- `emit_telemetry_best_effort` 把错误交回来，写法与 `after_commit` 的相同：`name` 是 `"telemetry"`，应用自己的错误只写名字，内核的错误写它的文字，两种都去掉这次派发里的机密值。
- 有提交后阶段的，与删除大对象的错误一起放在这一阶段的最前面；没有提交的（只读的 `Get`、什么都不存的事件源），没有错误时仍是 `NotRun`，有错误时是 `Failed`。
- 业务事务推迟的每条遥测记住它属于哪一次派发。
- 没有加公开的类型或字段。

**测试**：`src/telemetry_failure_told_test.mbt`，三条，每条都写成在 SQLite 与 PostgreSQL 上跑。修复后两种库都通过：SQLite 上 js 与 native，PostgreSQL 上 native。

**red-first 证明**

修复前是 `dc62e562`：把它的 `src/runtime` 放在现在的测试下面跑，js 与 native 结果相同，只跑 SQLite。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `what a sink fails with is told, and changes nothing else` | red：写的交互只有 `__postCommit` 一条，`Get` 是 `NotRun` | green |
| `what a sink fails with is told without the secrets of the dispatch` | red：没有 `telemetry` 这一条 | green |
| `a dispatch that fails has none, and fails with its own error` | green：不是红证明，守住本来就对的 | green |

**类别普查**：`sink.emit` 在内核里只有一处，由五个地方调用，上表都走到了。又在 `src/runtime` 与 `src/async_computations` 里找接住错误又丢掉的地方（这是读代码，不是跑出来的）：应用能实现的函数，另外只有一处，`ManagedWorker` 出错退出时释放计时器的锁（`AdvisoryLockHandle::release`）。那时已经有一个错误要抛，释放的错误不替换它；没有别的错误时，释放的错误写在 `trigger_errors` 里。

**没有做的**

- **业务事务里只读的 `Get`，它的遥测错误仍然不报。** `Get` 的结果在事务里就交给了应用，遥测要等提交之后才发；业务事务的结果 `dispatch_results` 里只有写的派发，没有 `Get` 的位置。要报出，得给业务事务的结果加一个字段。`TelemetrySink` 的说明里写明了这一处。
