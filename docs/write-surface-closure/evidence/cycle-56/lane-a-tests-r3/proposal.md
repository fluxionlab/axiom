# 第 56 圈 A 路返工：停在闸门上的等待都有尽头

验收卡片 4，账本 N-318。起点 `c1e5b0b3`。只改 `src/runtime/business_transaction_running_read_test.mbt`、它在 `test-changes.md` 的一行，与 `verify.py`。产品代码没有动。

## 1. 改了什么

| 等待 | 原来 | 现在 |
|---|---|---|
| 语句停在闸门上，等放行 | 没有时限 | 至多一分钟（`kept_until`） |
| 过了闸门，等前一条语句结束 | 没有时限 | 同上 |
| 第六块里，保存点的回调等读结束（产品没有拒绝保存点时才走到） | 没有时限 | 同上 |
| 等读到达闸门 | 20 秒 | 不变 |

- **到时怎样失败**：语句报错，闸门记下等的是什么。每一块都经过 `ReadGate::watched`：闸门上有过到时，不论那一块自己怎样处理了那个错误，测试都失败，写明等的是什么，以及后来怎样。例：`the gate was never opened; then: …`。
- **与验收者的补法不同之处**：他让 `pass` 到时报 `DriverError`，只改一个函数。那样测试印出来的是 `RuntimeError.Driver` 或 `RuntimeError.Storage`，与连不上数据库一样；第三块又会吞掉读的错误。所以加了 `watched`，六块各改一行开头，把闸门交给它们。
- 六块的断言一字未动。锁定的文件没有动。

`verify.py` 仍在 `cycle-55/lane-a-tests-r2/tests/`，用法不变：

- 新增 `begins-late`（读在时限之后才开始，两库逐块）、`H2`、`W1`（产品等着这次读）。
- 预期变红的项，原因若是 `RuntimeError.Driver`、`RuntimeError.Storage` 或 `DriverError`，不算结果：自动重跑，至多三次，仍是这样就报不符。
- 每一项写出结束的时刻，原因多印两行。

## 2. 完成条件

native 与 js 都跑。

| 条件 | 结果 | 输出 |
|---|---|---|
| 1. G6，用验收者的 `own.py` 与 `run.py`，逐块 | SQLite 五块、PostgreSQL 六块都变红，最长 6.3 秒，没有挂住的 | `tests/acceptors.txt` |
| 2. H2，SQLite | 「left behind by the body」变红，别的不红 | 同上 |
| 2. W1，SQLite | `:330`、`:384`、`:483` 三块变红，别的不红 | 同上 |
| 3. `verify.py`，两库 | 98 项全部相符，退出 0；没有一项因连不上而重跑。变红的原因逐类看过：等待到时、断言失败、`the gate was never opened`，没有 `RuntimeError.Driver` 或 `Storage` | `tests/verify-both.txt` |
| 误报已修 | 让每个事务开始时都连不上：五块、两个目标，10 项都先重跑两次，再报 `NOT AS EXPECTED`，退出 1 | `tests/unreachable.txt` |
| 不改产品时，三个文件，两库 | 全过 | `verify.py` 的前 6 项 |
| `running_read` 另跑五轮，两库 | 全过 | `tests/rounds.txt` |

块的行号是验收记录里的旧行号。`H2`、`W1` 在 PostgreSQL 上也跑了：H2 相同；W1 多红一块，是只用 PostgreSQL 的第六块。

输出里的提交号是提交之前的临时提交，`src` 的树是 `1b75676c26d35d58a3a95920c0f5f5ac0e381293`，与交验的相同。

## 3. 别的测试里的等待

读了我新增或改过等待的文件：`running_dispatch`、`scope_kept`、`savepoint_scope`、`cancelled`（都在 `src/runtime`）、`computation_context_kept`、`action_context_kept`、`sequence_reserve_transaction`、`commit_answered_with_the_conflict`、`async_cleanup_admits_every_definition`、`async_task_table_name_of_a_dictionary_or_base`、`kernel_map_changed_by_the_application`。这是读代码的结论，没有另写变体。

- **`running_dispatch`**：没有。停住的地方都是 `Hold` 与 `kept_until`，一分钟到时。
- **没有时限的循环只有一处**：`src/computation_context_kept_test.mbt:30`，`cck_cancelled_once` 里等着去取消的任务。它随被取消的操作一起结束，自己不会使测试挂住；操作里由测试停住的地方都有一分钟的时限。文件已锁定，没有改。
- **剩下的一类**：产品自己不结束，而没有等着测试的任何东西，例如取消之后不返回。那时这些测试都会一直等，已登记在 OOS-64。本文件也一样。

其余文件没有等待，或等待都有时限。

## 4. 没有验证的

- 整包与 `ci.sh`，照派发没有跑。
- 加负载时的误报没有重测；不加负载时 `running_read` 五轮，见上。
- 验收者把第六块改到 SQLite 上跑的变体（`S0`、`S-` 开头）对现在的开头那一行不再适用；第六块在 PostgreSQL 上跑过。
