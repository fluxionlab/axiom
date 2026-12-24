# A computation that needs Serializable is run at less by whoever is not a dispatch

```escaped-defect
issue: #23
tier: full
mechanism: plan-inference
module: core, runtime, async_computations, driver
lanes: facade-e2e, compile, pg
status: closed
fix-commit: ae0f8f1c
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

`e5c0d949`、`985c6a2c`、`ae0f8f1c`。中间试过两种别的做法，都退了，见「不凭计划跳过，也不核对声明」。

- 核对放在调度器里：要 `Serializable` 的计算，在它读任何东西之前核对事务的级别，不够就报 `RuntimeError::RequireSerializableRetry`，点名是哪个计算。这样新增入口不必各自记得。
  - 只在真要算的时候核对：计算说这个事件与它无关的，不核对。
  - 计划说这个事件与它无关的，也核对。`Custom`、`RealDictionary`、`RealTime`、数据轨道的 `Transform` 只看记录名，不看声明里 `interaction_name` 的条件，会为被排除的交互重算一遍并写回；派发是从 `ReadCommitted` 开始的，所以重跑一次。`e5c0d949` 对这一种放过，计算照样在 `ReadCommitted` 下写值。
- 级别由连接自己说：`TransactionConn::isolation`。没有默认实现，自己包一层连接的要转发；SQLite 恒为 `Serializable`。
- 框架自己开事务的入口都经 `run_with_transaction_retry`，收到这个错误就从头以 `Serializable` 重跑。`setup`、`recompute_time_dependent`、测试写入以前不重试，按期清理有自己的一份、不升级，都改用同一份。
  - 为抬级而重跑的那一次不占 `max_retries`，一次调用最多抬一次：它没有输给别的事务。所以 `max_retries` 为 0 的派发仍然成功。已经在 `Serializable` 下还要求抬级的（只有回调自己抛出才会），照普通的重试算。
  - 重跑只在提交之前。提交之后运行的（`postCommit`、记录变更的副作用）只运行一次，它们自己抛出这个错误也不重跑。
- 计划按绑定的 `id` 点名，计算运行时用的是 `ComputationBinding::computation_id`。绑定没写 `id`、目标是一列时，两者不同（`property:Page.no` 与 `Page.no`）。`e5c0d949` 直接拿计划的名字去认计算，这一种声明了也从来不核对；调度器与 `Controller::require_isolation_of` 现在都先换成计算自己的 `id`。
- 序列在给号之前先看已经带着编号的行，把计数移到它们之后（`take_in_rows`，`setup` 时与传播中计算建出的行各一处）。它读写计数，同样先核对。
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
| 宿主自己新建的行（算它自己的列） | `ReadCommitted` | covered |
| `settle_external_process` | `ReadCommitted` | covered |
| `erase_subject`、异步任务的清理 | `ReadCommitted` | 同一次核对，同一个重试；没有各自的测试 |
| `setup` | `ReadCommitted` | covered |
| `recompute_time_dependent` | `ReadCommitted` | covered |
| `maintain_entity_retention` | `ReadCommitted` | covered |
| `TestWriter` | `ReadCommitted` | covered |
| 迁移的重算 | `ReadCommitted`，不经调度器，直接运行计算 | 没有改，见下 |
| `ScopedSequenceHandle::reserve_sequence_range`，单独预留一段编号 | `ReadCommitted`，不核对 | 不用核对，见下 |

**迁移的重算没有核对。** `src/migration/recompute_executor.mbt` 与 `keyset_batch.mbt` 在自己的 `ReadCommitted` 批次里直接运行计算，不经调度器，隔离不够也不重跑；它拿的锁只挡别的迁移，不挡业务写入。升级说明第 1 节要求先停掉业务写入与旧进程，照做就没有别的事务同时写；不停写就迁移的，重算仍可能漏掉同时写的行。

**单独预留编号不用核对级别。** 它自己开 `ReadCommitted` 的事务，声明了 `requires_serializable` 的序列也一样。编号只由一条语句给出：给这个作用域的计数加上几，返回加完的数；那一行锁到事务结束，后来的等它，接着它写下的数往下加。先读后写的只有一处：一个作用域第一次用到时，从已有的行算出从几开始。两个事务同时到这一步，只有一个写得进去（`ON CONFLICT DO NOTHING`，另一个等它），另一个用的是前一个写下的计数，不是自己读到的。

由 `src/sequence_reserved_at_once_test.mbt` 证明（PostgreSQL）：预留与预留、预留与建行、建行与预留，各在作用域没有计数与已有计数时同时进行，前一个停在提交之前、后一个确实在等；给出的编号连续、不重复。它在旧代码上同样是绿的：这里没有缺陷，是补上证据。

算起点时，别的事务写了、还没提交的行看不到。这与级别无关：同一个测试文件里，预留（`ReadCommitted`）与建行（`Serializable`）各作第一个用编号的，旁边都有一行没提交的，两者都从已提交的往下给。

**不凭计划跳过，也不核对声明。** 两种都试过，都退了：

1. 跳过（`b91e6168`）：计划说与某个计算无关的事件，不为它运行这个计算。这要求计划一处不漏，漏一处就是旧值，不报错。先后找到四处：

   | 情形 | 计划 | 运行时 | 结果 |
   |---|---|---|---|
   | 依赖写成 `PropertyDep("<事件实体>.<列>")` | 当成宿主上的一条路径，认不出 | 认得 | 不再重算：1、2、3 变成 0、0、0 |
   | 异步定义自己写了 `_InteractionEvent_`，绑定没有声明 | 没有 | 有 | 不排任务 |
   | 应用自己的工厂建的计算，收听的比绑定声明的多 | 没有 | 有 | 不运行 |
   | 收听 `c` 的事件行，条件里又有 `Exists(<事件实体>, d)` | 只记着 `c` | 每次都运行 | `d` 之后留着旧值：1、1、3，应为 1、2、3 |

2. 核对（`223dcc1f`、`a9ba6e11`）：来源只推一次，`setup` 时每个计算实际收听的多于声明就报错。它只为让跳过安全，却拒绝了正当的内置计算：有合并实体、关系的一端是它的输入时，全局的 `Count(HostItem)`、`Count(ItemTag)` 与依赖 `RecordDep("HostItem")` 的 `RealDictionary`；没有合并实体时带 `callback_name` 的 `Count(HostItem)`。`Count` 没有 `data_deps` 可写，照报错也补不了。

两种都去掉之后，计划漏一处来源，只多重跑一次，值不会错。代价是从上一次的值接着算的（`use_last_value`）会为被排除的交互多算一遍，声明不声明 `requires_serializable` 都一样，是原有的限度，写在升级说明 5.7。

**改了的旧测试**

| 测试 | 为什么改 |
|---|---|
| `src/handler_dispatch_isolation_test.mbt` 的对照 | 它写着调用者要 `ReadCommitted` 就照跑；PostgreSQL 上现在重跑成 `Serializable`。SQLite 不变 |
| `src/runtime/pg_business_tx_and_post_commit_test.mbt` 的 5d | 业务事务里回调抛出的 `RequireSerializableRetry`，报出来换成 `InsufficientIsolation`；仍然只跑一次 |
| `src/computations/computation_generative_fuzz_test.mbt` | 作对照的那一份自己开事务算初值，用的是 `ReadCommitted`，改成 `Serializable` |
| `src/core/max_binding_isolation_test.mbt` | 随字段改名为 `serializable_computations_test.mbt` |
| `src/business_transaction_dispatch_isolation_test.mbt` | 它的 schema 里有一个带 `interaction_name` 条件、数事件行的 `Count`，声明了 `Serializable`：现在同一个 schema 里留下事件行的每个交互都要 `Serializable`，`ReadCommitted` 的业务事务里全被拒。换成只收听那一个交互的事件轨道 `Transform`，各格的断言不变；被拒的那一种由 `run_again_at_serializable_test.mbt` 断言 |
| 约 30 个包一层连接的测试 | 各加 `isolation()` 的转发 |

**red-first 证明**

新测试是 `src/serializable_on_every_way_test.mbt`：两个事务同时进行的七种组合（送达、计时器、派发两两组合，前一个停在提交之前），各对声明了的求和与数据轨道的 `Transform`；以及每个入口提交时数据库说的级别。

别的测试文件实现了新方法 `isolation()`，在旧代码上编译不过，所以在 `0e46e8d4` 的检出里只放这一个文件，运行 `moon test --target <t> src/serializable_on_every_way_test.mbt`。native 与 js 相同，8 个里 5 个失败：

| 测试 | SQLite | PostgreSQL | 旧代码上的结果 |
|---|---|---|---|
| `a computation declared Serializable counts what another transaction wrote…` | 不适用 | red | 七种组合错四种：送达＋送达、派发＋送达、计时器＋计时器、派发＋计时器 |
| `a data-track Transform counts what another transaction wrote…` | 不适用 | red | 同样四种 |
| `every way to a computation that needs Serializable commits at it` | green | red | 各入口都在 `ReadCommitted` 提交 |
| `the result of an asynchronous computation that needs Serializable is written at it` | green | red | 同上；它没有别的计算在下游 |
| `a computation that needs Serializable commits at it also for the event of an interaction it does not read` | green | red | 被排除的交互在 `ReadCommitted` 提交 |

SQLite 上绿的三个是对照：它的写事务本来就一个接一个。

`src/run_again_at_serializable_test.mbt` 用一层包装让 SQLite 也报事务开始时要的级别，所以两种库都走重跑这条路。修复之前的结果（SQLite）：前三条在照计划跳过、抬级也占 `max_retries` 的检出上，后三条在没有 `ae0f8f1c` 的检出上：

| 测试 | 修复之前 | 说明 |
|---|---|---|
| `a computation gives the same whether it is declared to need Serializable or not` | red | `Exists` 三例，关系与合并实体的例子，依赖别的行的例子；声明与不声明的值要相同，提交时的级别要对。`Exists` 与依赖别的行的几例后来编译不过（OOS-110），改由 `a computation of what only other rows tell does not compile…` 断言拒绝 |
| `however a computation listens, it runs once and at Serializable` | red | 五种收听方式：事件行、带 `interaction_name` 条件、事件行的一列、异步定义自己写的、工厂自己写的；`max_retries` 为 0 也成功，`ReadCommitted` 的业务事务里报 `InsufficientIsolation` |
| `what is told after a commit is told once, and does not have it run again` | red | 被排除的交互要重跑一次，提交之后的只运行一次 |
| `a new row and the end of an external process are run again at Serializable` | red | 新行的那一列，绑定没写 `id`，从来不核对 |
| `an asynchronous column without an id is run again at Serializable` | red | 与新行同一个原因，经异步任务的两步 |
| `a sequence is told of the rows that have a number at Serializable` | red | 绑定没写 `id`；写了 `id` 的，看已有编号的那一步也不核对 |

`src/async_computations/async_concurrency_and_retry_test.mbt` 原来断言 `max_retries` 为 0 时抬级报 `TransactionRetryExhausted`，改成断言它成功、只提交一次。回调一直抛 `RequireSerializableRetry` 的，由 `asking for Serializable again when it is there already is counted as a retry` 断言次数：从 `ReadCommitted` 开始的跑 `max_retries + 2` 次，从 `Serializable` 开始的跑 `max_retries + 1` 次，然后报 `TransactionRetryExhausted`。

重跑与幂等键：每次尝试都在自己的事务里重新判断准入、再查键，第一次尝试占的键随它回滚。`a dispatch with a key that is run again takes effect once and leaves one key` 断言只办成一次、键只记一条；并在两次尝试之间让同一个键先办成一次：同一个调用者的得到重放，已不再准入的得到 `AlreadyDone`，别人的键不算，照常办成或被拒。
