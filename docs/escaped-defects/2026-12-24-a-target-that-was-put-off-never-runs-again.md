# A target that was put off never runs again

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: runtime, async_computations
lanes: contract, pg, facade-e2e
status: closed
fix-commit: 357b384d
```

写面关闭那一项登记的 OOS-79。

## Escaped defect

- 症状：到期触发器的目标交互以行的 `id` 为幂等键，动作里调用 `defer_scheduled_trigger` 改期。改定的时刻到了，动作不再执行，触发器也不结束。
- 证据（`8efb21c1`）：改到 2000，之后在 2500、3000、3500 各排空一次，每次都报 `Rescheduled(next_due_at_ms=2000)`，动作一共执行过一次，触发器一直是 `pending`。
- 层：runtime（幂等重放）与 async_computations（触发器）。
- 根因：第一次到期时，改期这件事作为结果的一部分存进了幂等记录。下一次到期的键相同，重放把它原样交回，触发器照着又改到那个已经过去的时刻。
- 最近的现有测试：`src/timer_target_runs_once_test.mbt` 有带键的目标，也有会改期的目标，没有两样都有的。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：缺的是「幂等键 × 改期」这一格；两样各自有测试。

## 修复

由触发器派发的，不看幂等键，也不留幂等记录。每次到期只生效一次，由租约与同一个事务里的记号保证，比键更准：键分不清「同一次到期重来」与「又一次到期」。

没有采用「重放时去掉改期」：那样触发器会结束，而改到以后做的事没有做，也没有人知道。也没有把到期时刻并进键：改到一个已经过去的时刻时，两次到期的时刻会相同。

**测试**：`idempotency key: a target with one runs at the time it was put off to, and when its row is due again`，两种库；改期、到时执行、同一行重新排期再执行。修复前 red（第二次到期得到的不是 `Fired`），修复后 green。`idempotency key: a firing that is sent again does not run its targets again`：目标已提交，工作者在写「已触发」之前消失，租约过期后由另一个在更晚的时刻再送，键相同而载荷里的时刻不同，目标只执行一次；修复前后都是 green，守住「不看键」没有丢掉这一层。`a trigger that is fired leaves…` 原来要求两行幂等记录，现在要求没有。

**类别普查**：派发的结果里，除了告诉调用者的，还有谁照着做事。

| 哪里 | 状态 |
|---|---|
| 触发器读改期的时刻 | covered：它派发的不再重放 |
| 没有事务的派发（只读的 `Get`、不落库又没有键的事件源） | 不属于：没有重放 |
| 提交之后的回调、发件箱 | 原来就对：重放不运行它们 |
