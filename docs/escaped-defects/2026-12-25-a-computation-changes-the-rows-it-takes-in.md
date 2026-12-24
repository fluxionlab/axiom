# A computation changes the rows it takes in

```escaped-defect
issue: #23
tier: full
mechanism: event-folding
module: runtime, migration
lanes: contract, pg, facade-e2e
status: closed
fix-commit: d0f3217c
```

检查 `2b9c2567` 时发现，登记为 OOS-136。

## Escaped defect

- 症状：应用自己写的 `ComputationHandle`，在 `take_in_rows` 里改了收到的行，框架自己的那一份跟着变。
  - 派发里：结果中的建行事件带着改过的值，与库里存的不符；钩子与提交后的处理收到的也是它。
  - `setup()` 里：把行上的值拿掉，框架就当这一行没有值，算一个新的写回去，原有的值被盖掉。
  - 分批的迁移里：应用可以用 `register_computation_factory("ScopedSequence", …)` 换上自己的序列；它改掉行的 `id`，下一批就不知道从哪里接着读，后面的行都不看了。
- 证据（`6c4899cb`，native 与 js）：见下面的 red-first 证明。
- 层：runtime（调度器的 `take_in_rows_with_value`）与 migration（`number_rows_of_sequence_in_tx`）。
- 根因：`take_in_rows` 是 `2b9c2567` 新加的，收到的是框架还要用的那几行。`Record` 的字段是可变的 `Map`，交出去就是交出了改它的权力。同一个调度器里，建行事件交给 `apply_event` 之前是复制过的，新加的这一处没有照做。
- 最近的现有测试：`src/given_to_the_application_test.mbt`，逐个入口核对「交给应用的是它自己的一份」。它的清单是入口加进来之前列的。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试的机制正常，清单里没有这个新入口。

## 修复

交出去之前逐行 `clone()`，放在 `take_in_rows_with_value` 里，`setup()` 与派发里自动建出宿主行的两条路都经过它；迁移自己分批读行，在它调用的地方也逐行复制。

**测试**：`src/rows_taken_in_test.mbt`，一个会改掉收到的每一行的计算，在 SQLite 与 PostgreSQL 上：派发结果里的事件与库里的行；`setup()` 之后原有的值；经 `apply_event` 收到的事件。`src/migration/numbers_of_rows_there_wbtest.mbt` 加两条：换上一个会清空每一行的序列，每批两行，五行都看到；报错里写明是哪一行。

**red-first 证明**

修复前的提交叠上现在的测试文件，逐条跑；下表是 SQLite 上的结果，native 与 js 除注明的以外相同。修复前是 `6c4899cb`。命令是 `bash scripts/escape-proof.sh --target <t> <包> 6c4899cb "<名字>"`，它连 PostgreSQL；六条都这样在两种目标上重做过，结果相同。每条测试先跑 SQLite 那一半，修复前红的就红在那里，PostgreSQL 那一半没有走到。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `rows taken in: what a dispatch tells…` | red：结果里是 `"defaced"`，库里是 `"a"` | green |
| `rows taken in: a row that has a value at setup…` | red：原有的 5 变成 77 | green |
| `rows taken in: an event that is applied…` | green，不是红证明 | green；类别普查里 `apply_event` 那一行的依据，原来就对 |
| `numbers of rows there: a migration tells of every row…` | red：只看到 `r1`、`r2`，应当是五行 | green |
| `numbers of rows there: which row it is…` | red：报错里没有行 `id` | green |
| `sequence: which row it is that waits…` | red：同上，`setup()` | green |

**类别普查**：交给 `ComputationHandle` 的行。

| 哪里 | 状态 |
|---|---|
| `take_in_rows`，`setup()` | covered |
| `take_in_rows`，派发里自动建出的宿主行 | covered |
| `take_in_rows`，迁移（一次事务与分批） | covered |
| `apply_event`、`compute_incremental`、`plan_incremental`、`resolve_target_ids` 的事件 | 原来就对：调度器先给每个计算复制一份（`detached_event`） |

同一次提交还补了一处报错：等着发号而作用域是空的行，`ComputationFailed` 里现在写明是哪个实体的哪一行，派发、`setup()` 与迁移走同一个函数。
