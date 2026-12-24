# A due trigger dispatches after it was taken away, and twice

```escaped-defect
issue: #23
tier: full
mechanism: concurrency-race
module: async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 9ca346ab
```

登记行 `OOS-52`（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

## Escaped defect

- 症状：到期触发器的 `target_interaction`、`target_event_source` 可能执行两次，取消或作废之后也可能执行。四种情形：核对租约之后、派发之前租约被收回；`cancel_trigger` 已返回 `true`；宿主已换了 fence；目标提交之后、进度落库之前执行者消失。
- 证据：四种情形，目标是交互、事件源、两者都有，两库都多写一行。
- 层：async_computations 与 runtime。
- 根因：核对租约与宿主、派发目标、记进度是三个事务，中间没有东西拦住别人。派发自己开事务，外面进不去。
- 最近的现有测试：`src/async_computations/scheduled_trigger_test.mbt`。它把「两个执行者各跑一次第一阶段」写成了预期（计 2 次）；取消只在两个阶段之间、或在处理函数里试过。应负责的 lane：facade-e2e、pg。
- 逃逸证明：它在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有枚举「租约在哪两步之间失去」。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- 派发多了一个只限内核用的入口（`dispatch_under_claim`、`dispatch_event_source_under_claim`）。它在派发自己的事务里先做一次核对，不成立就不派发：处理函数不被调用，不留事件行、幂等记录、发件箱条目。
- 触发器引擎在这次核对里先锁宿主行、再锁触发器行，看租约、fence、到期时刻与 `match_exp`，并在同一个事务里记下「这个目标已完成」；最后一个目标就标 `fired`。改期也在这个事务里。
- 不该执行的不算一次失败，次数不加。
- 每个目标仍是自己的事务。中间被取消时，已提交的留下，后面的不再执行。
- 目标自己把宿主换到别的 fence，或删掉宿主，不算作废：进度里记下它留下的 fence，后一个目标照常执行。以前换一个执行者接着做就跳过，同一个执行者就不跳过。`on_due_patches` 以前两种都跳过，现在照常做（宿主已删的仍跳过）。
- 上一条只在宿主因此不再到期、或不再符合 `match_exp` 时成立。宿主仍到期、仍符合的，换 fence 就是重新排上：这一行回到 `pending`，后面的步骤这一次不做，下一次从第一个目标做起。目标每次都这样换，后面的步骤就一直轮不到。
- `Controller::rerun_post_commit` 以前只认交互名，现在也认事件源名。

**第二次修复（`9ca346ab`）。** `a66a0930` 留下一处：各目标都已完成、剩下的步骤（事件源或补丁）在新版本的声明里去掉之后，没有哪一步去标 `fired`。报告说 `Fired`，行仍是 `leased`，租约每次到期都再领一次、再报一次，占 `limit` 的名额。现在在核对租约的同一条语句里标 `fired`，不再问宿主，因为已没有什么要对它做。另外，目标把触发器重新排上时 `drain_due_triggers` 以前没有任何结果，现在报 `Rescheduled`；重新排上又在同一个目标里作废的，报 `StaleFenceSkipped`。

**每一条返回路径。** `execute_spec_trigger_with_dispatch` 返回时触发器行的状态：

| 情形 | 报告 | 行的状态 |
|---|---|---|
| 租约已不在（被取消、被收回、已被别人重新排上） | 无 | 别人写的，不动 |
| 宿主不在、换了 fence、不再到期或不再符合 `match_exp` | `StaleFenceSkipped` | `stale_fence_skipped` |
| 交互调用了 `defer_scheduled_trigger`，或把到期时刻改到将来 | `Rescheduled` | `pending` |
| 目标重新排上了触发器，后面还有步骤 | `Rescheduled`（以前没有结果） | `pending` |
| 目标重新排上又作废，后面还有步骤 | `StaleFenceSkipped`（以前没有结果） | `cancelled` |
| 最后一个目标派发完，没有补丁 | `Fired` | `fired`；这个目标又重新排上的是 `pending`，再作废的是 `cancelled` |
| 目标都已完成，剩下的步骤不再声明 | `Fired` | `fired`（以前仍是 `leased`） |
| 后面有补丁（`execute_spec_trigger_atomic`） | `Fired` 或 `StaleFenceSkipped`；租约已不在的没有 | 与报告相同；补丁自己重新排上的是 `pending` |
| 某一步报错，由 `record_trigger_failure` 记下 | `FailedRetry`、`MovedToDeadLetter` 或 `StaleFenceSkipped`；宿主已不该执行的没有 | `pending`、`dead_letter`、`stale_fence_skipped`；没有结果的那种是 `cancelled` |
| 最后一步提交之后，提交后的钩子报错（OOS-77） | 无 | `fired` |
| 记失败时也报错（例如数据库断了） | 没有结果，`drain_due_triggers` 整个抛错 | 仍是 `leased`，同一批里还没执行的也是；租约到期后重新领 |

返回了结果而行仍是 `leased` 的，修复之后没有了。只执行补丁的触发器、计算的计时器、外部过程超时都只有一个事务，读过每一条返回路径，状态都在那个事务里写定。

**加锁次序。** 凡是两行都锁的事务，一律先宿主、后触发器：

| 位置 | 以前 | 现在 |
|---|---|---|
| 普通写宿主，提交前改期或作废触发器 | 先宿主 | 不变 |
| `settle_external_process` | 先宿主 | 不变 |
| 派发目标 | 不加锁 | 先宿主 |
| `on_due_patches`、计算的计时器、外部过程超时 | 先触发器 | 先宿主 |
| 记失败 | 先触发器，宿主只读不锁 | 先宿主 |
| `cancel_trigger` | 只锁一行触发器 | 不变 |
| `reclaim_expired_leases`、`cleanup_terminal_triggers` | 锁多行触发器，次序不定 | PostgreSQL 上跳过别人锁着的行 |

没有宿主的计时器（全局值的计算，或目标是实体、关系而没给 `host_id` 的）没有宿主行可先锁，仍可能与写同一行又重设这个计时器的事务互相等。PostgreSQL 会选一方报 `40P01`，按派发的重试次数重做。用探针在 PostgreSQL 上让两者相遇（关系存成外键与存成连接表各两次）：每次都中断执行者，写者成功，计时器停在写者设的新时刻，次数不加。没有为它写测试。

存成外键的关系没有自己的行，按 id 查不到，所以也没有先锁。带 `host_id` 的计时器不会与写者互相等（同一个探针，没有语句被中断）：执行者锁住触发器行之后找不到宿主，标作废就结束，不再去锁别的行。但这也说明这种计时器从来不会执行；现在设的时候就拒绝，见[没有人存的计时器](2026-12-24-a-timer-or-a-task-that-nobody-keeps-is-dropped.md)。存成连接表的先锁连接那一行，有 `4ce95eb1` 的测试 `a worker that fires a timer on a link and a transaction that sets it again do not deadlock`；去掉这一步锁，它报 `deadlock detected`。

**次序的反例**（native）。在 `a66a0930` 上故意改成先锁触发器，三种触发方式都报 `deadlock detected`。`2afe5501` 上，`on_due_patches` 与计算的计时器也报；派发目标那一种不加锁，红在重复执行。`a66a0930` 里的这个测试只看执行者的结果，次序改反也通过：被中断的执行者随后发现租约已不在，什么都不报。`ceeee5cc` 起由事务连接记下每一条被中断的语句。

**类别普查。** 「核对、执行、记下」不在同一个事务里的：

| 位置 | 状态 |
|---|---|
| 派发 `target_interaction`、`target_event_source` | covered |
| `on_due_patches`、计算的计时器、外部过程超时 | 本来就在一个事务里 |
| 没有写的派发：只读的 `Get`、不落库又没有幂等键的事件源 | 没有事务可放。派发前后各核对一次，执行者恰在中间消失时处理函数会多调用一次；写进了文档 |
| 提交后动作 | 与普通派发相同：提交之后、动作之前进程消失就没有做，用 `rerun_post_commit` 补 |
| 发件箱（`_Outbox_`） | 投递在库外，本来就是至少一次，不属于这一类 |

**改了的现有测试**：`src/async_computations/scheduled_trigger_test.mbt`。第一阶段的次数由 2 改为 1。处理函数里从另一条连接取消自己的触发器、或改自己的宿主，现在要等这次派发结束，所以改成在旁边等，处理函数确认它在等锁之后再失败。

**red-first 证明**（修复前 `2afe5501`，修复后 `a66a0930`，native 与 js）

在 `2afe5501` 的检出里放上 `ceeee5cc` 的这两个测试文件，运行 `bash scripts/escape-proof.sh --target <t> src 2afe5501`。13 个里 10 个红。

| `src/timer_target_runs_once_test.mbt` 的测试 | `2afe5501` | `a66a0930` |
|---|---|---|
| `a trigger whose lease is taken back is dispatched by the next worker only` | red | green |
| `a trigger that cancel_trigger said it cancelled dispatches nothing more` | red | green |
| `a trigger whose row has moved on to another fence dispatches nothing` | red | green |
| `a worker that is gone after the target has committed leaves nothing to dispatch again` | red | green |
| `a trigger that is refused at the last moment leaves nothing and is no failure` | red | green |
| `a trigger that is fired leaves its events, its idempotency records and its outbox entries` | green | green |
| `a worker that has lost the trigger does not write its failure on it` | green | green |
| `a target that moves the row of its trigger on does not keep the next target from running` | red | green |
| `a row that somebody else has moved on is not one to go on for` | red | green |
| `the post-commit handlers of what a trigger dispatched can be run again` | red | green |
| `a trigger whose targets write nothing is fired once and not after it was cancelled` | green | green |

第二次修复（修复前 `0c309060`，修复后 `9ca346ab`，native 与 js），做法相同，日志里共 21 个测试，3 个红。

| `src/timer_target_runs_once_test.mbt` 的测试 | `0c309060` | `9ca346ab` |
|---|---|---|
| `a firing whose remaining steps are no longer declared comes to its end`（去掉事件源，去掉补丁；结束之前租约被收回） | red | green |
| `a firing that a target arms again is reported and begins anew` | red | green |
| `a firing that a target arms again and then cancels is reported as skipped` | red | green |

第一张表里修复前就绿的三个：一个是正对照（该派发的照常留下事件、幂等记录与发件箱条目）；另两个守住原来就对的行为，即丢了租约的执行者不写失败、没有写的目标只到期一次。

| `src/timer_lock_order_test.mbt` 的测试（只在 PostgreSQL 上，不许重试，也不许有语句被数据库中断） | `2afe5501` | `a66a0930` |
|---|---|---|
| `a worker that fires a trigger and a transaction that arms it again do not deadlock` | red | green |
| `workers, writers, cancellations and cleanups run side by side without a deadlock` | red | green |
