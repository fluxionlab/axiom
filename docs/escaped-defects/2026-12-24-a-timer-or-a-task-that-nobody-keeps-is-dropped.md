# A timer or an asynchronous output that nobody keeps is dropped

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: runtime, computations, async_computations
lanes: facade-e2e, pg, contract
status: closed
fix-commit: 946629d2
```

登记行 `OOS-51`、`OOS-66`（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

## Escaped defect

- 症状：派发成功，结果却再也不会来：
  1. 控制器上没有挂 `ScheduledTriggerEngine` 时，`schedule_timer` 不存也不报错。`RealTime` 到期的重算从此不发生。
  2. 异步引擎没有这个目标的定义，或根本没有挂引擎时，计算交回 `AsyncScheduled` 或计划 `Async`，没有任务，目标列留空。
  3. 目标是关系、关系存成外键时，带 `host_id` 的计时器存下了，到期却一律报「宿主不在」跳过。这种关系没有自己的行；`create_owned_relation` 交回的是外键所在的那一行，应用很容易拿它的 id 来用。
- 证据：`setup` 与派发都成功，`_ScheduledTrigger_` 与任务表里没有行（两库、native 与 js）。
- 层：runtime。
- 根因：两种请求都是逐个告诉已登记的钩子，没有一个钩子存下它时，运行时无从知道，当作成功。
- 最近的现有测试：`src/computations/v2_sequence_range_and_realtime_timer_test.mbt` 有一段「没有钩子也照常」，`src/timers_set_in_migration_test.mbt` 有一段「没有钩子的迁移也通过」。两处都把丢掉请求写成了预期。应负责的 lane：facade-e2e。
- 逃逸证明：两个文件在修复前是 green。
- 逃逸类别与子类：A5 判定器缺口。
- 类别依据：测试看到了这种组合，但预期与实现有同一个错误。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- 钩子说明自己存什么：`RuntimeHook::keeps_timers`、`RuntimeHook::keeps_tasks_of(target)`，默认都是否。两个引擎照实回答。
- 计算说明自己要什么：`ComputationHandle::needs_keeper`。`setup` 最先核对，没有人存就报 `RuntimeError::KeeperMissing(computation~, work~)`，库还没有改动。
- 内置登记处造的自定义计算，声明成异步而没有登记处理函数的，`setup` 报同一个错误（`24557146`）；第一次修复之后，要到第一次建行才报 `ComputationFailed`。登记了处理函数的不要求有人存：它可以当场算出值，真的交回异步输出时由派发拒绝。声明了 `async_config` 的 `Transform` 等内置计算没有引擎的定义时当场算，也不要求。
- 只有运行时才知道的（自定义计算里的 `schedule_timer`，工厂交回的异步输出），派发时报同一个错误，整个事务回滚。取消计时器也一样。
- 目标是存成外键的关系时，设计时器给了 `host_id` 就报 `RuntimeError::Unsupported`（`946629d2`），取消也一样。改用不带 `host_id` 的计时器，用 `name` 区分是哪一条连接。
- 同一个目标有两个都说存任务，报 `DuplicateComputation`：否则结果会应用两次。
- 迁移为审批做的模拟不存计时器，也不要求有人存；真正执行时要求。

**类别普查。** 交给钩子、必须有人接的请求：

| 位置 | 状态 |
|---|---|
| `ComputationContext::schedule_timer`（派发、`async_return`、迁移） | covered |
| 交回 `AsyncScheduled` | covered |
| 计划 `Async` | covered |
| `RuntimeHook` 的其余方法 | 不适用：是通知，没有人接也不丢东西 |

**改了的现有测试**：上面两处改为先拒绝、登记之后照常。`src/async_task_table_late_registration_test.mbt` 的两个测试给控制器补上了处理函数，原来既没有处理函数也没有定义。自己收计时器或任务的测试钩子补上了声明。

**red-first 证明**（修复前 `5a4e483b`，修复后 `4603e093`，native 与 js）

在 `5a4e483b` 的检出里放上 `4603e093` 的这个测试文件，运行 `bash scripts/escape-proof.sh --target <t> src 5a4e483b`。整个包不能一起放过去：别的测试文件用到这次新增的接口，旧代码上编译不过。

| `src/timer_request_kept_or_refused_test.mbt` 与 `src/async_output_kept_or_refused_test.mbt` 的测试 | `5a4e483b` | `4603e093` |
|---|---|---|
| `a schema whose computations wait for the time is refused without an engine for timers` | red | green |
| `a timer set in a dispatch without an engine for timers fails the dispatch` | red | green |
| `a timer set in async_return without an engine for timers leaves the task to be applied` | red | green |
| `an asynchronous computation that no engine defines is refused by setup` | red | green |
| `an asynchronous output that no engine keeps fails the dispatch` | red | green |
| `a plan to go on asynchronously that no engine keeps fails the dispatch` | red | green |
| `an asynchronous computation that the engine defines has its task` | green（正对照） | green |

第二次修复（修复前 `818eca55`，修复后 `24557146`，native 与 js），做法相同。

| `src/async_output_kept_or_refused_test.mbt` 的测试 | `818eca55` | `24557146` |
|---|---|---|
| `a declared asynchronous computation that nothing defines is refused by setup` | red | green |
| `a declared asynchronous computation is the engine's with the built-in registry too` | green（正对照） | green |

第三次修复（修复前 `0c309060`，修复后 `946629d2`，native 与 js），做法相同，日志里共 12 个测试，1 个红。

| `src/computation_timer_test.mbt` 的测试 | `0c309060` | `946629d2` |
|---|---|---|
| `a timer for a link that is stored as a foreign key is refused when it is set` | red | green |
