# A computation that writes `_isDeleted_` itself sets the column and keeps the row

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: runtime, async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 3fac5b46
```

登记行 `OOS-60`（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

现象与 `2026-12-22-migration-sets-is-deleted-without-deleting.md` 相同，路径不同。那一条的普查只列了迁移里写列的位置，漏了这条路。

## Escaped defect

- 症状：异步任务的结果给 `_isDeleted_` 真值时，返回 `Applied`，这一列是真，行还在，计数它的计算照样数它。同一个值由 `compute` 当场交回时，行被删。应用在计算里直接调 `update_owned_property` 写这一列，也只改列。
- 证据：同一个定义，当场交回的库里没有行；经任务交回的 `1 rows, counted 1`（两库、native 与 js）。
- 第一次修复（`4603e093`）之后仍有：给布尔列写 `Text("1")` 或 `Float(1.0)`，读回是 `true` 而行还在；目标是 `Entity` 或 `Relation` 的计算给自己产出的行写真值，只改列；删行之后再写别的列，实体没有事，关系报 `RecordNotFound`。
- 基线 `e225a67`：读码相同。`apply_return_result_in_tx` 已经调 `ComputationContext::update_owned_property`，后者只更新列。所以是更早就有的缺陷，不是写面关闭带来的。没有在那个版本上运行。
- 层：runtime。
- 根因：「真值就是删行」写在调度器应用输出的一段里，不在计算写自己的列的那几个方法里。绕过调度器的写就没有它。判断看的是计算交出的值，不是这一列存下后的值，所以只认布尔与整数。
- 最近的现有测试：`src/async_computations/async_declared_target_test.mbt`，目标都是普通的列。应负责的 lane：facade-e2e。
- 逃逸证明：它在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有枚举「结果写 `_isDeleted_`」与「结果从哪条路来」的组合。
- 依赖缺陷（仅 C2）：不适用。

## 修复

计算写自己的列的方法，凡写 `_isDeleted_` 真值都删行，并交出删除事件；下游照删除重算。行上原来已经是真（以前留下的）时，再写一次真也删。

判断按这一列会存成的布尔值：数不是 0 就是真，整数写成文本也一样（`50a972df`），其余文本照 PostgreSQL 读布尔的写法（`1`、`true`、`yes`、`on` 等）。读不成布尔的文本，两库都报 `InvalidRecord("… takes a boolean")`；以前 SQLite 照存。目标是实体或关系的计算，建行、更新、按键写入时给了真值，都删那一行。行已经不在时再写它的列，实体与关系都没有事；`update_owned_relation_by_id` 要交回那条连接，仍报 `RecordNotFound`。

**类别普查。** 计算写行的全部位置：

| 位置 | 状态 |
|---|---|
| 调度器应用 `RecordPatch`、单值 | 原来就删 |
| `update_owned_property`（异步结果、应用的计算） | covered |
| `atomic_delta_owned` | 同一处判断 |
| `compare_and_set_owned`、`compare_and_set_relation_owned`（状态机） | covered |
| `create_owned_entity`、`update_owned_entity`、`upsert_owned_entity_by_key`（`Transform`、`KeyedProjection`、异步的 `EntityRecords`、应用的计算） | covered（`591f119e`） |
| `create_owned_relation`、`update_owned_relation_by_id`（同上，`RelationLinks`） | covered（`591f119e`） |
| `ensure_group_host_by_key` | 不适用：只写连接用的键列 |
| 迁移的 `write_computation_columns_in_tx` | 由 2026-12-22 那一条修复；用同一个判断。读不成布尔的值以前当成假，现在与派发一样拒绝（`3fac5b46`） |
| 迁移重算 `Transform` 产出的行 | 没有改，只读了码：不归本项，已交给迁移一项 |
| 触发器的 `on_due_patches`、外部过程的补丁 | 这里没有改；后来改成同样删行（OOS-97，`2026-12-24-a-deletion-by-a-declaration-leaves-the-row.md`） |

第二次修复之后仍有：PostgreSQL 上建行、按键写入、比较并写入先写值再判断，布尔列给 `Text("2")`、`Float(0.5)` 报 `22P02`，别的路删行。现在写之前就换成判断出的布尔值（`3fac5b46`）。整数、浮点、十进制与文本的列也有同样的差别，按列的种类换成 1 或 0（`e2811493`）。5 种列、每种 40 个值，12 条路、两种库逐个相同。

**持久化的旧数据**：以前留下的「这一列为真、行还在」的行不会自己消失，下一次由计算写真值时删。

**red-first 证明**（修复前 `5a4e483b`，修复后 `4603e093`，native 与 js）

在 `5a4e483b` 的检出里放上 `4603e093` 的这个测试文件，运行 `bash scripts/escape-proof.sh --target <t> src 5a4e483b`。整个包不能一起放过去：别的测试文件用到这次新增的接口，旧代码上编译不过。

| `src/async_result_deletes_row_test.mbt` 的测试 | `5a4e483b` | `4603e093` |
|---|---|---|
| `a true value for _isDeleted_ deletes the row whichever way it comes` | red | green |
| `a state machine that owns _isDeleted_ deletes the row by its patch` | red | green |

第二次修复（修复前 `818eca55`，修复后 `50a972df`，native 与 js），做法相同。

| `src/async_result_deletes_row_test.mbt` 的测试 | `818eca55` | `50a972df` |
|---|---|---|
| `a value deletes the row when the column holds it as true` | red | green |
| `an integer column for _isDeleted_ deletes the row the same way` | red | green |
| `a computation that makes rows deletes one of them by _isDeleted_` | red | green |
| `a write to a row that has just been deleted does nothing, on an entity and a relation` | red | green |
| `a row made of another is there as long as it is not given as deleted`（`Transform`、`KeyedProjection`） | red | green |
| `rows of an asynchronous result that are given as deleted are not there` | red | green |

第三次修复（修复前 `97e6e948`，修复后 `3fac5b46`，native 与 js），做法相同；迁移的两个在 `src/migration` 上运行。

| 测试 | `97e6e948` | `3fac5b46` |
|---|---|---|
| `a row that is written with a value of _isDeleted_ is deleted by every one that is true`（布尔列；其余各种列到 `e2811493` 才是 green） | red | green |
| `a rebuild refuses a value of _isDeleted_ that is no boolean, as the scheduler does` | red | green |
| `a rebuild takes the same values of _isDeleted_ for a deletion as the scheduler`（加了新的值） | red | green |
