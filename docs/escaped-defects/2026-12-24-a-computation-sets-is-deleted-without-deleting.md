# A computation that writes `_isDeleted_` itself sets the column and keeps the row

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: runtime, async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 4603e093
```

登记行 `OOS-60`（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

现象与 `2026-12-22-migration-sets-is-deleted-without-deleting.md` 相同，路径不同。那一条的普查只列了迁移里写列的位置，漏了这条路。

## Escaped defect

- 症状：异步任务的结果给 `_isDeleted_` 真值时，返回 `Applied`，这一列是真，行还在，计数它的计算照样数它。同一个值由 `compute` 当场交回时，行被删。应用在计算里直接调 `update_owned_property` 写这一列，也只改列。
- 证据：同一个定义，当场交回的库里没有行；经任务交回的 `1 rows, counted 1`（两库、native 与 js）。
- 基线 `e225a67`：读码相同。`apply_return_result_in_tx` 已经调 `ComputationContext::update_owned_property`，后者只更新列。所以是更早就有的缺陷，不是写面关闭带来的。没有在那个版本上运行。
- 层：runtime。
- 根因：「真值就是删行」写在调度器应用输出的一段里，不在计算写自己的列的那几个方法里。绕过调度器的写就没有它。
- 最近的现有测试：`src/async_computations/async_declared_target_test.mbt`，目标都是普通的列。应负责的 lane：facade-e2e。
- 逃逸证明：它在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有枚举「结果写 `_isDeleted_`」与「结果从哪条路来」的组合。
- 依赖缺陷（仅 C2）：不适用。

## 修复

计算写自己的列的方法，凡写 `_isDeleted_` 真值都删行，并交出删除事件；下游照删除重算。行上原来已经是真（以前留下的）时，再写一次真也删。

**类别普查。** 计算写宿主列的全部位置：

| 位置 | 状态 |
|---|---|
| 调度器应用 `RecordPatch`、单值 | 原来就删 |
| `update_owned_property`（异步结果、应用的计算） | covered |
| `atomic_delta_owned` | 同一处判断 |
| `compare_and_set_owned`、`compare_and_set_relation_owned`（状态机） | covered |
| 迁移的 `write_computation_columns_in_tx` | 由 2026-12-22 那一条修复 |
| 触发器的 `on_due_patches`、外部过程的补丁 | 没有改：不是计算的输出，`_isDeleted_` 照普通的列写，与动作更新事实相同（只读了码） |

**持久化的旧数据**：以前留下的「这一列为真、行还在」的行不会自己消失，下一次由计算写真值时删。

**red-first 证明**（修复前 `5a4e483b`，修复后 `4603e093`，native 与 js）

在 `5a4e483b` 的检出里放上 `4603e093` 的这个测试文件，运行 `bash scripts/escape-proof.sh --target <t> src 5a4e483b`。整个包不能一起放过去：别的测试文件用到这次新增的接口，旧代码上编译不过。

| `src/async_result_deletes_row_test.mbt` 的测试 | `5a4e483b` | `4603e093` |
|---|---|---|
| `a true value for _isDeleted_ deletes the row whichever way it comes` | red | green |
| `a state machine that owns _isDeleted_ deletes the row by its patch` | red | green |
