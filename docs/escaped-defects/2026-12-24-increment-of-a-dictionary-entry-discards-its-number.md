# An increment of a dictionary entry discards a number of another kind

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: storage
lanes: facade-e2e, pg, contract
status: closed
fix-commit: ac74abbd19d056958c23530038416ca6f4dfe663
```

复核 `2026-12-20-action-context-atomic-writes-skip-derived-guard.md` 的修复时发现，是更早就有的缺陷，在同一个 PR 里修复。不另开 issue。

## Escaped defect

- 症状：全局键里存着浮点数时，整数增量丢掉原来的值：4.5 加 4 得 4。键里存着十进制数、文本或字节时，两种增量都从零加起，把原值覆盖；存着布尔值时当成 0 或 1。
- 证据（`0c3593a7`，SQLite 与 PostgreSQL、native 与 js 相同；事件里的后值同样是错的）：

  | 键里原来是 | 加整数 4 | 加浮点数 0.25 |
  |---|---|---|
  | `Float(4.5)` | 4 | 4.75 |
  | `Decimal(4.50)` | 4 | 0.25 |
  | `Text("4")`、`Bytes` | 4 | 0.25 |
  | `Bool(true)` | 5 | 1.25 |

- 层：storage。
- 根因：字典的一行按类型分几列存放。整数增量只在 `value_int` 上加，把别的列清空，不看 `value_type`；浮点数增量只多看了 `value_int`。
- 最近的现有测试：`src/storage/atomic_test.mbt`，每个键从头到尾只用一种类型。应负责的 lane：contract。
- 逃逸证明：它在 `0c3593a7` 上通过（该提交的 `bash scripts/ci.sh` 退出码 0）。结论是「green：测试跑了，但看不见」。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是「键里原有的值是另一种类型」这一维。

## 修复

- 整数加整数得整数，其余的数相加得浮点数，与 `Float` 列收整数增量一致。
- 空值与不存在的键照旧从零加起。
- 键里存的是别的类型，报 `InvalidRecord`，原值不动，没有事件。十进制数也在其中：两种增量都不是十进制数，加上去会丢精度。
- 仍是一条 `UPDATE`，由数据库相加；类型写在它的条件里，所以并发时看的是最新的一行。整数与浮点数两份几乎相同的代码并成一份。

**内部调用者**：`atomic_increment_global_in_tx` 只经 `ComputationContext::atomic_increment_internal_state` 使用。框架自己只有 `ScopedSequence` 用它，那个键由比较设置写成整数，再加整数，不受影响。自定义计算若对自己存的非数值状态做增量，以前会悄悄覆盖，现在报错。

**改了的现有测试**：`src/storage/internal_state_key_test.mbt` 的 `isk_accesses` 依次试每一种访问，「写文本」原来排在两种增量之前，等于对文本做增量。现在排在它们之后；断言都没有变。

**测试**：`src/action_atomic_write_events_test.mbt` 的 `an atomic write of an action adds to the number a dictionary entry holds, or is refused`：8 种原值 × 2 种增量，核对结果、事件与库里的值，两种库。

**red-first 证明**（修复前 `0c3593a7`，修复后 `ac74abbd`，native 与 js）

| 命令（`bash scripts/escape-proof.sh --target <t>` 之后） | 目标 | `0c3593a7` | `ac74abbd` |
|---|---|---|---|
| `src <ref> "*adds to the number a dictionary entry*"` | native | red（0 过 / 1 败） | green（1 过 / 0 败） |
| `src <ref> "*adds to the number a dictionary entry*"` | js | red（0 过 / 1 败） | green（1 过 / 0 败） |

**类别普查。** 由数据库相加的全部位置：

| 位置 | 状态 |
|---|---|
| `ERStorage::increment_global_row`（字典的键） | covered |
| `ERStorage::encode_delta_assignment_sql`（列） | 不适用：列只有一种类型，增量的类型先核对 |

**没有修**：SQLite 上，`Int` 列的增量超出 64 位时，SQLite 把结果存成浮点数，不报错（PostgreSQL 报 `22003`）。这是更早就有的缺陷，影响列的增量与计算的增量写入；字典的键不受影响，会报错。
