# A task that has been applied takes another result

```escaped-defect
issue: #23
tier: full
mechanism: concurrency-race
module: async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 4603e093
```

登记行 `OOS-22`（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

## Escaped defect

- 症状：`complete_task_as_worker` 不看任务原来的状态。已应用的任务可以被改回 `success`，再应用一次：累加的结果加两次，其间同步算出的新值被旧结果盖掉。已跳过的任务也能复活。
- 证据：对已应用的任务再给一次结果，返回改了 1 行，应为 0（两库、native 与 js）。
- 层：async_computations。
- 根因：那条 `UPDATE` 的条件只有 `id`，没有状态。
- 最近的现有测试：`src/async_computations/async_freshness_and_orphan_test.mbt`。它把「已跳过的任务被工人改回 `success`」写成了预期，只守住孤儿任务不再应用，没有看已应用的任务。应负责的 lane：facade-e2e。
- 逃逸证明：它在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有枚举「给结果时任务处在哪个状态」。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- 只有待办（`pending`）的任务收结果，条件写在 `UPDATE` 里，所以两个工人同时给，只有一个成功，另一个得到 0 行。还没有应用时重复给结果，留下的是第一个。
- 标为已应用移到传播之前：传播中再读这个任务，看到的是已应用。

**类别普查。** 改任务状态的语句：

| 位置 | 状态 |
|---|---|
| `complete_task_as_worker` | covered |
| `handle_async_return`（在事务里先锁行、核对 `success`） | covered |
| 工人自己写任务表 | 不由内核执行；升级说明第 6 节写明要带同样的条件 |

**改了的现有测试**：上面那一个。复活改为返回 0 行，任务保持已跳过。

**red-first 证明**（修复前 `5a4e483b`，修复后 `4603e093`，native 与 js）

在 `5a4e483b` 的检出里放上 `4603e093` 的这个测试文件，运行 `bash scripts/escape-proof.sh --target <t> src 5a4e483b`。整个包不能一起放过去：别的测试文件用到这次新增的接口，旧代码上编译不过。

| `src/async_task_applied_once_test.mbt` 的测试 | `5a4e483b` | `4603e093` |
|---|---|---|
| `a task that has been applied or passed over takes no other result` | red | green |
| `a result given twice before it is applied is the first one given` | red | green |
