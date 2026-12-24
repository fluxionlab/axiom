# What another task runs on the SQLite driver falls into the transaction that happens to be open

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: driver, async_computations
lanes: contract
status: closed
fix-commit: 52809e20
```

由写面关闭任务（`docs/write-surface-closure/`）查出并登记为 OOS-56。跟踪去向是该任务的评审账本，不开 issue、不在 issue 上评论。证据目录：`docs/write-surface-closure/evidence/oos-56/`，下文写作 `R/`。

## Escaped defect

- 症状：SQLite 上，一个任务的事务开着、正在等别的事情时，别的任务直接在驱动上执行的语句落进这个事务。
  1. 写：调用方得到成功，事务回滚时一起撤销。实测 `ack_outbox` 返回 `true`，回滚之后那一条仍是 `leased`。
  2. 读：读到还没有提交、后来又撤销的行。
  3. 同时开始的第二个事务立刻被拒绝，所以并发的派发会失败。
- 证据（测试输出）：`R/repro.txt`，native 与 js 相同；同一个探针在 PostgreSQL 上结果正确。
- 层：driver（`SqliteDriver`）。
- 根因（机制，而不是看得见的失败）：`SqliteDriver` 只有一条连接，语句属不属于正开着的事务，驱动没有区分，也没有让不属于它的等。PostgreSQL 的驱动从连接池里另取一条，所以没有这个问题。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/driver/driver_test.mbt` 的 `sqlite driver transactions, with_transaction rollback, and nested SAVEPOINT partial rollback`。
- 逃逸证明（escape-proof 命令与结果）：`R/runtime-census.txt` 是修复前的代码加上「落进事务就拒绝」跑全部 native 测试的结果，除迁移处理器（另一条台账）以外，只有这一个测试碰到，而它碰到的是第二个事务被拒绝，把拒绝当成对的来断言。没有一个测试碰到第 1、2 条。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有的 SQLite 测试都没有让别的任务在事务开着时使用驱动，上面那次跑全部测试就是证据。
- 要补的覆盖（层、推导方法、目标文件）：`src/driver/statements_beside_a_transaction_test.mbt`：别的任务的写、读、开始事务 × 事务回滚；在自己的事务里直接用驱动的五种写法；等待时与刚轮到时被取消；事务的每一种结束（提交、提交失败、回滚、回滚失败、回调抛错、任务被取消、关闭）之后驱动都空着。
- 修复：`SqliteTurn`。事务从开始到结束占着连接，直接在驱动上执行的一条语句占一次，先到先得。等满 5 秒放弃，报 `DriverError::ConnectionBusy`，语句没有执行。要有上限，是因为驱动分不出调用者是不是正开着的事务自己：任务的身份在 `moonbitlang/core` 的内部包里，不能导入；没有上限，事务的回调里直接用驱动就会一直等自己。
- 由修复带来、一并处理的（`c7b1da76`、`bdcdef9b`）：后台进程的一轮里任何一条语句都可能这样被放弃。`ManagedWorker` 与 `drain_due_triggers` 原来会让这一轮抛错，或把它算成那一条的一次失败；现在写进这一轮的报告，不计次数，租约到期后再认领。`src/async_computations/worker_beside_a_long_transaction_test.mbt` 让一轮里的每一条语句各被放弃一次，条目三种、计时器三种。`src/connection_busy_keeps_its_kind_test.mbt` 守着错误的种类不在转换里丢掉：派发、动作里、业务事务、业务事务的动作里、发件箱与计时器的认领、结算、读，各等一次就返回，之后能照常重做。异步计算的 `handle_async_return` 与清理只把错误交给调用方，任务不变，读码所得，没有改。
- 类别普查（修复后）：产品代码里直接在驱动上执行的有 83 处、59 个函数（`R/direct-driver-calls.txt`），都经过 `SqliteDriver` 的 `query`、`execute` 与 `begin_transaction`，全部覆盖。

  | 位置 | 状态 |
  |---|---|
  | `SqliteDriver` 的 `query`、`execute`、`begin_transaction`，native 与 js | covered |
  | 事务连接自己的语句 | 不适用：本来就属于这个事务 |
  | `PostgresDriver` | 不适用：每个事务有自己的连接 |
  | 同一进程对同一个文件开两个 `SqliteDriver` | 不在本条：各有各的连接，不会落进对方的事务，但会停住整个线程，登记为 OOS-72 |
- red-first 证明（修复后；命令与结果）：`R/proofs.txt`，native 与 js 都是 `red [test-failure]`。
  - `src/driver` 对 `0e28eaad`：8 个里 6 个失败。另外两个守的是新加的排队本身（每种结束之后驱动都空着；刚轮到时被取消），修复前没有排队，所以通过。跑证明时放弃报的还是 `TransactionCapability`，`326b87a7` 把它分成单独的一种。
  - `src/async_computations` 对 `326b87a7`（驱动已修、后台进程未修）：2 个都失败。
- 耗时：没有别的任务在等时，一次 `query`、`execute` 或一个空事务多出的不超过 0.05 微秒（`R/hot-path.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
