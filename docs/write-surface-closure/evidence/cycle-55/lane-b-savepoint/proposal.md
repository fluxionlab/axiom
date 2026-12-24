# 第 55 圈 B 路：保存点的作用域，与两处探针查出的缺陷

起点 `1a72a1b9`，产品代码的终点 `b7c9f6ca`；`a3b15994` 只改 `commit` 的一段注释与一处测试的等待上限。缺陷的经过、根因与证明只在两条台账里：`docs/escaped-defects/2026-12-23-savepoint-takes-back-what-another-task-wrote.md`、`…-postgres-commit-answered-by-a-rollback.md`。

## 1. 提交

| 组 | 红 | 修复 |
|---|---|---|
| 保存点开着时，别的任务使用它的外层作用域（N-193，卡片 1） | `dad850ab` | `dce6fa90` |
| PostgreSQL 以回滚回应 `COMMIT`（N-194 (1)） | `bb6a7b77` | `7069623a` |
| 读在运行时开始派发或保存点（N-194 (2)） | `fd866899` | `b7c9f6ca` |

另：`f17a6b90`，O3、O4、O10 三格测试，在起点上就通过，是补测试。`fd866899` 里另加了一块（派发留在保存点之后，正等下一次尝试），用来抓下面的变体 P6；它在起点上失败，在 `dce6fa90` 上通过（`tests/dispatch-before.txt`、`dispatch-after.txt`）。所以这一块是卡片 1 的红测试，却在修复之后才提交；它在起点上的红是用 `escape-proof.sh` 另跑的。

## 2. 现在的规则

整个事务只有一份的：事务体返回了没有、能不能提交、正在运行的派发与保存点的个数、正在运行的读的个数、保存点名的序号。每个作用域自己的：关闭了没有、被派发还是保存点占用。前一份不引用任何作用域，没有引用环。

- 保存点的回调收到自己的作用域。它开着时，外面每一层对谁都拒绝（`Reentrant`），读也拒绝；它一结束就关闭（`Aborted`）。
- 事务里任何一层有读在运行，就不能开始派发与保存点（`Reentrant`），不等待。读与读可以同时。读失败或被取消之后不再占用。
- 上面说的读，包括经 `RecordReader` 接口的：它的实现只转给作用域自己的方法（`src/runtime/record_reader.mbt:448`–`:532`），没有别的路碰到事务连接。
- 读结束时它的作用域已经关闭，抛 `Aborted`，不交出内容。这一条是我加的，派发里没有写明：保存点回滚之后，留下的读可能已经丢了锁或读到被撤销的行，不拒绝就又是一次「得到成功而不成立」。
- `Abort` 之下，因上面任何一条被拒绝的派发都使事务作废。
- `commit` 的错误：先前的失败是冲突（40001、40P01、55P03）仍报 `RetryableConflict`，别的报 `QueryFailed`（25P02）。理由：接住的若是冲突，重做事务能成功，框架的重试也认这一种；写错的语句重做还是失败，报成可重试只会白试几次。取的是第一次没有被保存点收回的失败，因为它之后的语句都是因它而失败的。没有加新的错误，没有改签名。保证的范围：应用没有自己在这条连接上发事务控制语句时，`commit` 正常返回就是真的提交了；`DatabaseDriver::commit` 的注释照此写。

公开接口：九份 `.mbti` 相对起点没有变化。

## 3. 红、绿、变体

新增五个测试文件，24 块，native 与 js 现在都全过。修复之前的样子（native 与 js 相同，输出在 `tests/`）：

| 文件 | 在哪里跑 | 失败 | 本来就通过的 |
|---|---|---|---|
| `business_transaction_savepoint_scope_test.mbt`，8 块 | `1a72a1b9` | 6 | 作废对每一层都成立；名字不重复 |
| `business_transaction_running_read_test.mbt`，5 块 | `fd866899` | 4 | 读失败或被取消之后作用域空出来 |
| `business_transaction_running_dispatch_test.mbt`，4 块 | `1a72a1b9` | 1（上面说的那一块） | O3、O4、O10 三格 |
| `src/driver/commit_answered_by_rollback_test.mbt`，4 块 | `1a72a1b9`、`e225a67` | 3 | SQLite 一块 |
| `src/runtime/commit_answered_by_rollback_test.mbt`，3 块 | `1a72a1b9`、`e225a67` | 2 | 单个派发一块：它后面还有框架自己的语句，那些语句会失败 |

所以 `COMMIT` 的缺陷不是本任务引入的，基线上就有。在 `e225a67` 上跑时改了测试两处才能编译，写在 `tests/commit-red.txt` 开头。

变体 40 个，各在 native 与 js 上跑（`tests/variants.sh`、`variants.txt`）。先跑守它的文件，没有变红再跑全部 8 个文件。native 上 39 个变红，js 上 38 个；没有变红的 3 格写在表后面，别的都在两个目标上变红：

| 变体 | 去掉的是什么 | 抓到它的测试 |
|---|---|---|
| P1 | 外层不拒绝 | `savepoint scope` 4 块 |
| P2、P3 | 嵌套时只拒绝最外一层；只拒绝紧挨着的一层 | 嵌套一块 |
| P4、P5 | 子作用域结束后不关闭；只在被取消时不关闭 | 「结束后关闭」一块；P4 另有「每个方法」一块 |
| P6、P7、P8 | 回调留下的派发：不作废；不告诉调用方；都不做 | P6 只有「等下一次尝试」一块，P7、P8 另有「留下的任务」一块 |
| P9 | 每层一份状态，一层使事务不能提交而别的层不知道 | 5 块，其中有「作废对每一层都成立」 |
| P10 | 保存点名重复 | 「名字不重复」一块 |
| P11 | 在已关闭的作用域上被拒绝的派发不使事务作废 | 「结束后关闭」一块 |
| P12 | 保存点结束后不解除占用 | 7 块 |
| P13 | 事务体结束时只看自己这一层有没有派发在运行 | O4 一格 |
| O3 | 等下一次尝试时作用域空出来 | O3 一格，与「等下一次尝试」一块 |
| O4 | 还有派发在运行就清掉已知的机密值 | O4 一格 |
| O10 | 保存点没能回滚仍再尝试 | O10 一格 |
| R1、R2 | 有读在运行时不拒绝；只看自己这一层的读 | 4 块；「被保存点留下」一块 |
| R3、R4 | 读失败后仍占用；保存点结束后仍交出读到的内容 | 各自的一块 |
| R5 | 读与读不能同时 | 「逐个方法」一块 |
| R6 | 因为有读在运行而被拒绝的派发不使事务作废 | 「被拒绝的派发留下什么」一块 |
| R7，9 个 | 逐个让一个读方法不计数 | 「逐个方法」一块；`count` 与 `lock_records` 另有别的块 |
| C1、C2、C3 | 不看命令标记：两个目标；只 native；只 js | 5 块 |
| C4、C5 | 冲突当成别的失败；别的失败当成冲突 | 2 块；3 块 |
| C6、C7、C8 | 报最后一次而不是第一次失败；回滚到保存点后仍记着；带进下一个事务 | 各 1 块 |
| C9 | 不归还连接 | 1 块 |

没有变红的：C8 在 js 上。那里每次取连接都新建一份记录，去掉的那一行没有作用；留着它是为了两个驱动写法相同。C2 在 js、C3 在 native 上不变红，是因为它们只改另一个目标的文件。

## 4. 同类：一段开着的保存点或事务，同一个对象能被别的任务使用（只写，没有修）

| 位置 | 结论 | 怎么知道的 |
|---|---|---|
| 业务事务的作用域 | 修了 | 测试 |
| SQLite 驱动的 `query`、`execute`（`src/driver/sqlite_native.mbt`、`sqlite_js.mbt`） | **有同样的缺陷。** 一个驱动只有一条连接，这两个方法不看有没有事务开着。别的任务直接在驱动上执行的语句落在那个事务里：报成功，事务回滚时一起消失；读到的是没有提交的行。探针里 `OutboxEngine::ack_outbox` 返回 `true`，事务回滚之后那一条仍是 `leased`。第二个 `begin_transaction` 会被拒绝，所以并发的派发只会失败，不会丢 | 探针 `probes/beside.txt` 的 ZZ2，native 与 js；PostgreSQL 各用各的连接，没有问题 |
| 框架里不开事务就经驱动写的 | 上一行的受害者，只在 SQLite 上：`OutboxEngine` 的 `ack_outbox`、`reclaim_expired_leases`、`replay_dead_letter`、`cleanup_terminal_entries`；`AsyncComputationEngine::complete_task_as_worker`；`ScheduledTriggerEngine` 的 `reclaim_expired_leases`、`cancel_trigger`、`cleanup_terminal_triggers`；`ERStorage::set_global_value`；迁移的锁、运行状态与清单。除 `ack_outbox` 外没有逐个试 | 读码 |
| `ActionWriteContext`、`ComputationContext` | 没有保存点方法。一个动作的几个任务共用这次尝试的保存点，一起成功或一起撤销；动作结束时关闭 | 读接口文件与代码 |
| `TransactionalAuditContext` 与各只读上下文 | 没有写，也没有保存点 | 读接口文件 |
| 钩子与清理回调收到的事务连接 | 应用能自己开、回滚保存点，也能交给别的任务。属 OOS-03 | 读码 |
| 重试、留存、迁移、异步引擎自己开的事务 | 连接不交给应用（钩子除外，见上一行） | 读码 |

发 `COMMIT` 的地方见第二条台账的普查表：两个 PostgreSQL 驱动修了，SQLite 本来就报错，别处没有自己发的。

## 5. 另外看到的（没有修）

1. PostgreSQL 上，应用自己在事务连接上执行 `ROLLBACK`，之后的 `COMMIT` 仍报成功（SQLite 报错）。只有钩子与清理回调做得到；主 agent 已定：不修，记到 OOS-03。`probes/transaction-control.txt` 的 YY1。
2. native 的 PostgreSQL 上，同一个事务里两个读真正同时发语句，后一个报错；js 上排队，两个都成功。报错的一方知道自己失败，事务仍能提交。所以「读与读可以同时」在 native 上只是作用域不拒绝，驱动仍可能拒绝。同一文件的 YY2。
3. 冲突在保存点或派发里面被接住时，随后的 `RELEASE SAVEPOINT` 或下一条语句先报 25P02，调用方看到的是不可重试的错误，不是冲突。没有假的成功，只是错误的种类不准。读码所得，没有单独试。
4. 单个派发失败时，`on_rollback` 对同一个事务 id 通知两次。修复前就这样（写测试时在 `1a72a1b9` 上看到，输出没有留档），与本次无关。

## 6. 升级说明

1. 在 `with_savepoint` 的回调里仍用外层的变量（派发、开保存点、读），会得到 `Reentrant`。改用回调收到的那一个。`Abort` 之下，这样被拒绝的派发还使事务不能提交。
2. 同一个作用域上不能同时开两个保存点。
3. 保存点的回调结束时，它启动的派发或保存点还在运行，`with_savepoint` 抛 `Aborted`，事务不能提交。先等它们结束。
4. 回调收到的作用域在回调结束之后不能再用，`is_active` 是 `false`。
5. 有读在运行时，派发与 `with_savepoint` 得到 `Reentrant`，不等待。同时做的读要先等完。`Abort` 之下，这样被拒绝的派发也使事务不能提交。读与读虽可同时，native 的 PostgreSQL 驱动仍会拒绝真正同时发出的第二条语句（第 5 节第 2 条，以前就是这样）。读结束时保存点已经结束的，抛 `Aborted`。
6. PostgreSQL 上，事务里有语句失败、错误被接住而没有回滚到保存点的，`with_transaction`、`run_in_business_transaction` 与各个写方法现在报错；以前报成功而什么都没有写。要接住错误继续做，把那条语句放进 `with_savepoint`，在它外面接住错误。

## 7. 检查

- 整个包在 `b7c9f6ca` 上：`src/driver`、`src/runtime`、`src/async_computations`、`src/storage`、`src/computations`、`src/migration` 与根包，native 与 js 都全过（`tests/runs.txt`）。之后的 `a3b15994` 只改注释与一个测试文件，只重跑了那个文件。多跑了几个包，因为驱动的改动影响每一个事务。没有跑 `ci.sh`。
- `moon check --deny-warn` 两个目标通过；`moon info` 不改变接口文件。
- 人口文件：`population.txt`、`derive-changes.txt`。
- 测试登记：五个新文件各一行。`new-tests-registered.sh` 还报的 3 个属计时器一路。

## 8. 请主 agent 定或登记

1. SQLite 上一条连接的写入会落进别的任务的事务（第 4 节第二行）：同样是「得到成功而写入不在提交里」，但修法是驱动的事（例如事务开着时拒绝不属于它的语句，或让它们等），影响每一个用 SQLite 又有后台任务的应用。建议另立一步。
2. 第 5 节的各条要不要登记。
3. 「读结束时作用域已关闭就拒绝」是我加的一条，请确认。
4. HX-085 的依据仍写「唯一的构造点」，位置取自 `fb0990e`，在现在的代码上不对；它的结论不靠这一句，所以没有动（`derive-changes.txt` 第 2 条）。要不要改，由你定。
5. 台账里同机制（`transaction-boundary`）的条目现在是 6 条；同一天的三条旧条目写的「共 4 条」是当时的数，没有改。合并时在 PR 描述里点出。
