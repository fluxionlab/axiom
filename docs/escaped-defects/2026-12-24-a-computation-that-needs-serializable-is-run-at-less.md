# A computation that needs Serializable is run at less by whoever is not a dispatch

```escaped-defect
issue: #23
tier: full
mechanism: plan-inference
module: core, runtime, async_computations, driver
lanes: facade-e2e, compile, pg
status: closed
fix-commit: a9ba6e11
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

`e5c0d949`；事件行一项在 `b91e6168`，它带进的漏算在 `223dcc1f`、`a9ba6e11` 修好（见「来源只推一次」）。

- 核对放在调度器里：要 `Serializable` 的计算，在它读任何东西之前核对事务的级别，不够就报 `RuntimeError::RequireSerializableRetry`，点名是哪个计算。这样新增入口不必各自记得。
  - 只在真要算的时候核对：计算说这个事件与它无关的，不核对。
  - 声明里写明了只收听哪几个交互，这个事件不在其中的，不为它运行要 `Serializable` 的计算。派发正是因此从 `ReadCommitted` 开始的；而 `Custom`、`RealDictionary`、`RealTime`、数据轨道的 `Transform` 只看记录名，不看声明里的条件，以前会在 `ReadCommitted` 下重算一遍并写回。从上一次的值接着算的，多算的那一遍使值出错：只收听 `c`，派发 `c`、`d`、`c`，得 1、2、3，应为 1、1、2。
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
| `ScopedSequenceHandle::reserve_sequence_range`，单独预留一段编号 | `ReadCommitted`，不核对 | 不用核对，见下 |

**单独预留编号不用核对级别。** 它自己开 `ReadCommitted` 的事务，声明了 `requires_serializable` 的序列也一样。编号只由一条语句给出：给这个作用域的计数加上几，返回加完的数；那一行锁到事务结束，后来的等它，接着它写下的数往下加。先读后写的只有一处：一个作用域第一次用到时，从已有的行算出从几开始。两个事务同时到这一步，只有一个写得进去（`ON CONFLICT DO NOTHING`，另一个等它），另一个用的是前一个写下的计数，不是自己读到的。

由 `src/sequence_reserved_at_once_test.mbt` 证明（PostgreSQL）：预留与预留、预留与建行、建行与预留，各在作用域没有计数与已有计数时同时进行，前一个停在提交之前、后一个确实在等；给出的编号连续、不重复。它在旧代码上同样是绿的：这里没有缺陷，是补上证据。

从已有的行算起点时，别的事务写了还没提交的手工编号看不到。这与级别无关：同一个测试文件里，预留（`ReadCommitted`）与建行（`Serializable`）各作第一个用编号的，旁边都有一个没提交的手工编号 200，两者都从已提交的 100 往下给 101。结果与那个手工编号写在它们之后相同；手工编号本来就不推进计数。

**来源只推一次。** `b91e6168` 照计划跳过计算，而计划与运行时各有一份「这个计算收听什么」的推导，两份不一致的地方就变成漏算，不报错。以前不一致只是多算。检查者找到三处：

| 情形 | 计划 | 运行时 | 结果 |
|---|---|---|---|
| 依赖写成 `PropertyDep("<事件实体>.<列>")` | 当成宿主上的一条路径，认不出 | 认得 | 不再重算：1、2、3 变成 0、0、0 |
| 异步定义自己写了 `_InteractionEvent_`，绑定没有声明 | 没有 | 有 | 不排任务 |
| 应用自己的工厂建的计算，收听的比绑定声明的多 | 没有 | 有 | 不运行 |

- 推导收成一份，在 `src/core/computation_sources.mbt`：`RecordShapes::sources` 给出一个计算收听的全部来源（哪种记录的行来去、哪些列、哪几个交互、哪个字典）。编译计划的路由、计算图、写前要读的旧列，运行时的来源键，都由它而来。
- 建调度器时核对每个计算实际收听的都在绑定的声明里，连交互的名字一起比；多了就报 `RuntimeError::UndeclaredComputationSource`，写明是哪个计算、多了什么、绑定里该加什么。`setup` 必经这一步；没有 `setup` 就派发的，第一次派发时经过。
- 跳过只凭正面的证据：声明对这种事件记着一组名字，而这个名字不在其中。没有记的照常运行，级别不够就重跑。
- 聚合、`Lookup`、状态机与序列的运行时键跟着它们的存法走，仍由各自给出，靠上面的核对与计划一致。

合成一份时，随机比较又查出计划漏记的四处，都已补上：

- 没有声明过的 `_InteractionEvent_`，带宿主的限定名认错。
- 不带条件与带条件的依赖并存时，条件里的名字丢了。
- 过滤关系的外键在哪个实体上没有记。
- 聚合的一端是视图时没有记。

计划的计算图里也有一处与运行时不同：产出自己的行的计算（目标是 `Entity`、`Relation`），依赖里写到自己的实体名，以前当成按宿主逐行算、读自己，报出不存在的环。

**改了的旧测试**

| 测试 | 为什么改 |
|---|---|
| `src/handler_dispatch_isolation_test.mbt` 的对照 | 它写着调用者要 `ReadCommitted` 就照跑；PostgreSQL 上现在重跑成 `Serializable`。SQLite 不变 |
| `src/runtime/pg_business_tx_and_post_commit_test.mbt` 的 5d | 业务事务里回调抛出的 `RequireSerializableRetry`，报出来换成 `InsufficientIsolation`；仍然只跑一次 |
| `src/computations/computation_generative_fuzz_test.mbt` | 作对照的那一份自己开事务算初值，用的是 `ReadCommitted`，改成 `Serializable` |
| `src/core/max_binding_isolation_test.mbt` | 随字段改名为 `serializable_computations_test.mbt` |
| 约 30 个包一层连接的测试 | 各加 `isolation()` 的转发 |
| 约 35 个文件里用自己的工厂或异步定义的测试 | 绑定里补上它们本来就在收听的来源；断言不变 |
| `src/computation_write_authorization_test.mbt` 的 `…creates no host row by a key its declaration does not name` | 冒充的句柄原来按宿主的 `alt` 列找宿主，那一列没有声明，现在 `setup` 就拒绝；改成按 `id`，仍然走到写入时的那道拒绝 |
| `src/event_folded_async_retention_test.mbt`、`src/event_folded_erase_test.mbt`、`src/now_ms_default_insert_paths_test.mbt` | 经异步引擎的那一份收听每一个交互，绑定改成也这样声明；内置的那一份不变 |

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

「来源只推一次」的测试是 `src/handle_beyond_its_declaration_test.mbt`、`src/plan_and_run_agree_on_sources_test.mbt` 与 `src/core/computation_sources_test.mbt`。第三个用到新的接口，旧代码上编译不过。前两个放进 `06b5dd84` 的检出（第一个去掉对新错误类型的匹配，`setup` 成功就照常往下走），native 与 SQLite，10 个里 7 个失败：

| 测试 | 旧代码上的结果 |
|---|---|
| `a handle of the application that is run for what its binding does not declare is refused` | red，收下，照样运行 |
| `a handle of the application that names the interactions it is run for is held to them` | red，收下 |
| `an asynchronous definition that names more sources than its binding is refused` | red，收下 |
| `a computation on the columns of event rows is run for all of them` | red，0、0、0，应为 1、2、3 |
| `what a computation is not run for does not show, by property too` | red，250 个随机 schema 里 68 个，声明了与没有声明 `requires_serializable` 的算出不同的值 |
| `what a computation is not run for does not show, over relations` | red，150 个里 51 个被当成有环，剩下的不够比 |
| `what a computation is not run for does not show, in the event rows` | red，200 个里 68 个。它还给事件行自己算一列（`Lookup`、`Max`、`Count`、`Custom`），证明这些列不被误拒，也不漏算 |

随机比较的办法：同一个 schema 建两份，一份给全局计算声明 `requires_serializable`，一份不声明，派发相同的一串交互，每个值都应相同；从上一次的值接着算的不抽，它另有固定的用例。
