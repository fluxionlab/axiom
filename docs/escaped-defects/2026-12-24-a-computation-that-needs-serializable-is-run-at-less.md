# A computation that needs Serializable is run at less by whoever is not a dispatch

```escaped-defect
issue: #23
tier: full
mechanism: plan-inference
module: core, runtime, async_computations, driver
lanes: facade-e2e, compile, pg
status: closed
fix-commit: b91e6168
```

登记行 `OOS-78`（`docs/write-surface-closure/write-surface-closure-review.md`）的第一部分。不另开 issue。其余部分（没有声明 `requires_serializable` 的计算在 `ReadCommitted` 下漏算）不在本条。与 `2026-12-20-handler-dispatch-isolation.md` 是相邻的一条：那里补的是登记了处理器的派发。

## Escaped defect

- 症状：PostgreSQL 上，声明了 `requires_serializable` 的计算与数据轨道的 `Transform`，由异步任务送达结果、到期触发器、`setup`、按期清理、`recompute_time_dependent` 或测试写入触发时，在 `ReadCommitted` 的事务里算。两个这样的事务同时进行，算出的值漏掉其中一个写的行，不报错。
- 证据：声明了 `Serializable` 的求和，两次送达各写 10，另有两行各 10：得 30，应为 40。后写的一方是送达或计时器的四种组合都错，后写的一方是派发的都对。
- 层：runtime（开事务的各个入口）。
- 根因：级别由派发在开事务之前照计划决定，计算自己跑之前没有人核对。别的入口各自开事务，都用默认的 `ReadCommitted`；计算拿不到事务的级别，调度器也不问。
- 最近的现有测试：`src/handler_dispatch_isolation_test.mbt`，只经 `Controller::dispatch`。应负责的 lane：facade-e2e、pg。
- 逃逸证明：它在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：那一条的普查列的是「执行处理器的入口」，不是「会跑计算的入口」。
- 依赖缺陷（仅 C2）：不适用。

## 修复

`e5c0d949`，事件行一项在 `b91e6168`。

- 核对放在调度器里：要 `Serializable` 的计算，在它读任何东西之前核对事务的级别，不够就报 `RuntimeError::RequireSerializableRetry`，点名是哪个计算。这样新增入口不必各自记得。
  - 只在真要算的时候核对：计算说这个事件与它无关的，不核对。
  - 计划推出某个交互的事件行到不了某个计算的，不为它运行这个计算。派发正是因此从 `ReadCommitted` 开始的；而 `Custom`、`RealDictionary`、数据轨道的 `Transform` 只看记录名，不看声明里的条件，以前会在 `ReadCommitted` 下重算一遍并写回。
- 级别由连接自己说：`TransactionConn::isolation`。没有默认实现，自己包一层连接的要转发；SQLite 恒为 `Serializable`。
- 框架自己开事务的入口都经 `run_with_transaction_retry`，收到这个错误就从头以 `Serializable` 重跑。`setup`、`recompute_time_dependent`、测试写入以前不重试，按期清理有自己的一份、不升级，都改用同一份。
- 异步结果不经传播就写下计算的值，所以送达时另外核对它自己的那个计算。
- 业务事务是应用的，不能重跑：报 `InsufficientIsolation`，这次派发退回到它的保存点。
- 调用者用 `DispatchOptions` 要了更低的级别，也不能低于计算所需：以前照要的跑，现在重跑一次。
- 计划里点名：`CompiledSchemaPlan::serializable_computation_ids` 取代 `max_binding_isolation`，`explain()` 在每个交互与事件源后面写出是哪几个计算抬的。

**类别普查。** 会跑计算的入口，两边各列一遍：开事务的函数（`run_with_transaction_retry`、`with_hooked_transaction`、`@driver.with_transaction`）与运行计算的函数（`propagate_with_async_hooks`、`propagate_mutations_in_tx`、`propagate_mutations_with_phase1_in_tx`、`initialize_all`）在非测试代码里的全部调用方。

| 入口 | 修复前 | 状态 |
|---|---|---|
| `Controller::dispatch`，有处理器 | 开始前抬级 | covered |
| `Controller::dispatch`，计划没有料到的变更（钩子补的事件） | `ReadCommitted` | covered |
| `Controller::dispatch`，调用者要了 `ReadCommitted` | `ReadCommitted` | covered |
| 事件源的派发 | 照计划 | 与派发同一条路 |
| `BusinessTransactionScope::dispatch` | 照计划拒绝，没有料到的照跑 | covered |
| `handle_async_return` | `ReadCommitted` | covered |
| `drain_due_triggers` | `ReadCommitted` | covered |
| `settle_external_process`、`erase_subject`、异步任务的清理 | `ReadCommitted` | 同一次核对，同一个重试；没有各自的测试 |
| `setup` | `ReadCommitted` | covered |
| `recompute_time_dependent` | `ReadCommitted` | covered |
| `maintain_entity_retention` | `ReadCommitted` | covered |
| `TestWriter` | `ReadCommitted` | covered |
| 迁移的重算 | 不经调度器，独占执行 | 不在本条 |

**改了的旧测试**

| 测试 | 为什么改 |
|---|---|
| `src/handler_dispatch_isolation_test.mbt` 的对照 | 它写着调用者要 `ReadCommitted` 就照跑；PostgreSQL 上现在重跑成 `Serializable`。SQLite 不变 |
| `src/runtime/pg_business_tx_and_post_commit_test.mbt` 的 5d | 业务事务里回调抛出的 `RequireSerializableRetry`，报出来换成 `InsufficientIsolation`；仍然只跑一次 |
| `src/computations/computation_generative_fuzz_test.mbt` | 作对照的那一份自己开事务算初值，用的是 `ReadCommitted`，改成 `Serializable` |
| `src/core/max_binding_isolation_test.mbt` | 随字段改名为 `serializable_computations_test.mbt` |
| 约 30 个包一层连接的测试 | 各加 `isolation()` 的转发 |

**red-first 证明**

新测试是 `src/serializable_on_every_way_test.mbt`：两个事务同时进行的七种组合（送达、计时器、派发两两组合，前一个停在提交之前），各对声明了的求和与数据轨道的 `Transform`；以及每个入口提交时数据库说的级别。

别的测试文件实现了新方法 `isolation()`，在旧代码上编译不过，所以在 `0e46e8d4` 的检出里只放这一个文件，运行 `moon test --target <t> src/serializable_on_every_way_test.mbt`。native 与 js 相同，8 个里 6 个失败：

| 测试 | SQLite | PostgreSQL | 旧代码上的结果 |
|---|---|---|---|
| `a computation declared Serializable counts what another transaction wrote…` | 不适用 | red | 七种组合错四种：送达＋送达、派发＋送达、计时器＋计时器、派发＋计时器 |
| `a data-track Transform counts what another transaction wrote…` | 不适用 | red | 同样四种 |
| `every way to a computation that needs Serializable commits at it` | green | red | 各入口都在 `ReadCommitted` 提交 |
| `the result of an asynchronous computation that needs Serializable is written at it` | green | red | 同上；它没有别的计算在下游 |
| `a computation that needs Serializable is not run for the event of an interaction it does not read` | red | red | 每次派发都重算 |

SQLite 上绿的两个是对照：它的写事务本来就一个接一个。
