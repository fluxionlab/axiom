# An increment beyond the range of its column is stored as a float on SQLite

```escaped-defect
issue: #23
tier: full
mechanism: dialect-divergence
module: storage
lanes: facade-e2e, pg
status: closed
fix-commit: e4883644
```

内核改造时登记的 OOS-95。

## Escaped defect

- 症状：`atomic_increment` 把 `Int` 列加到 64 位之外，SQLite 存成浮点数，不报错；PostgreSQL 报错。`Float` 列加到无穷大，也是 SQLite 存下、PostgreSQL 报错。字典的键相同。
- 证据（`cb308808`）：列里是 9223372036854775807，加 1，SQLite 上得到 `Float(9223372036854776000)`，列里也是它。
- 层：storage。
- 根因：SQLite 的整数加法溢出时改用浮点数，不是错误；语句只写了 `held + ?`。
- 最近的现有测试：`src/storage/atomic_test.mbt` 与 `src/action_atomic_write_events_test.mbt`，在 `cb308808` 上通过，都没有靠近边界的数。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是「结果超出列的范围」这一维。

## 修复

在语句里就拒绝，所以一行都不写，动作接住了错误再提交也一样：SQLite 上，和不再是整数（或成了无穷大）时，语句取 `abs(-9223372036854775808)`，它必定以「integer overflow」失败。两种库的错误都报成 `InvalidRecord("the sum overflows '…'")`，不带值。`sum_sql` 一处，列与字典共用。

**测试**：`src/increment_out_of_range_test.mbt`：两种库，列与字典，两头的边界，刚好放得下与多 1，`Float` 的无穷大；接住错误之后提交，行没有变。

**red-first 证明**

命令是 `bash scripts/escape-proof.sh --target <t> src <ref> "increment:*"`，修复前 `cb308808`，修复后是本分支改完的代码；native 与 js 结果相同。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `increment: beyond the range…` | red：`Sqlite, case 0 on Plain gave Some(Float(9223372036854776000))` | green |
| `increment: a refused statement…` | red | green |

**类别普查**

| 位置 | 状态 |
|---|---|
| `atomic_delta_in_tx` 的 `Int`、`Float` 列 | covered |
| `atomic_increment_global_in_tx`（字典、计算自己的状态） | covered |
| `Decimal` 列 | 原来就核对精度并报错。SQLite 上是写完再核对：派发里有保存点，会撤销；直接用 storage 的事务接住错误再提交，那一行会留下。没有改 |
| 序列的计数器、外部过程的围栏、出错次数 | 序列的计数器在内存里算并核对；其余每次加 1，走不到边界 |
| 大整数在别的地方（JSON 比较、序列的作用域、`rec_` 编号） | 不在这里，另有一项 |
