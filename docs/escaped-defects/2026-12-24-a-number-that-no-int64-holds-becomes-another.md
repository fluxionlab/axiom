# A number that no Int64 holds is stored, or looked up, as another number

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: computations, async_computations, runtime, storage
lanes: facade-e2e, pg, contract
status: closed
fix-commit: 4603e093
```

登记行 `OOS-73`、`OOS-74`（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

## Escaped defect

- 症状：
  1. 状态迁移的补丁把过大的十进制数写进 `Int` 列：`Decimal(6,2)` 的 9876.54 乘 10^16，存成 6531679631452241920，不报错。整数相加越界、小数写进 `Int` 列也照存成别的数。计时器到期的补丁相同。
  2. `Controller::erase_subject` 的主体列是 `Int` 时，主体号 `18446744073709551617`（2^64+1）抹掉主体 1 的行。
  3. 应用给一行的 id 是 `rec_9223372036854775807`，之后自动给的 id 是 `rec_-9223372036854775808`。
- 证据：存下的值、被抹掉的行、给出的 id（两库、native 与 js）。
- 层：computations、async_computations、runtime、storage 各有一份。
- 根因：手写的十进制解析逐位乘十再加，不查溢出；`Int64` 的加减乘溢出时也不报错。同样的几行抄在九个文件里。
- 最近的现有测试：`src/computations/v2_record_state_machine_contract_test.mbt`，补丁里的数都很小。应负责的 lane：contract。
- 逃逸证明：它在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有枚举边界上与边界外的数。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- `src/internal/exact_int` 是解析与运算的唯一一处，放不下就没有结果；调用者据此报错。
- 补丁算出的不是整数，或超出 `Int64`，报错，整个事务回滚。以前有的写法里小数被截去，有的越界停在最大值。
- 主体列是 `Int` 时，只认规范写法（`7`，不认 `+7`、`07`）；别的写法不是任何一行的主体。
- 自动编号不跟在没有后一个数的号后面。

**类别普查。** 把文本或浮点数读成 `Int64`、或在 `Int64` 上算的位置：

| 位置 | 状态 |
|---|---|
| `patch_eval.mbt`、`field_patch_eval.mbt`（两处补丁求值） | covered |
| `extremum.mbt`、`scoped_sequence.mbt` | 改用同一处 |
| `compliance.mbt` 的主体号 | covered |
| `er_storage.mbt` 的自动编号 | covered |
| `idempotency.mbt`、`controller.mbt`、`external_process.mbt` 的解析 | 改用同一处 |
| `src/migration/set_backfill.mbt`、`run_state.mbt` | 不归本项，只读了码；已交给迁移一项 |
| 其余由浮点数转整数（`expr_eval.mbt`、`lookup.mbt`、`table_map.mbt`、`managed_constraints.mbt` 等） | 没有改，只读了码；登记行 `OOS-75` |

**red-first 证明**（修复前 `5a4e483b`，修复后 `4603e093`，native 与 js）

在 `5a4e483b` 的检出里放上 `4603e093` 的这个测试文件，运行 `bash scripts/escape-proof.sh --target <t> src 5a4e483b`。整个包不能一起放过去：别的测试文件用到这次新增的接口，旧代码上编译不过。

| `src/patched_int_kept_or_refused_test.mbt` 的测试 | `5a4e483b` | `4603e093` |
|---|---|---|
| `a transfer stores the integer its patch comes to or is refused` | red | green |
| `a trigger stores the integer its patch comes to or is refused` | red | green |
| `an erasure touches the rows of its own subject only` | red | green |
| `an id with a number none can follow leaves the ids given out as they were` | red | green |
