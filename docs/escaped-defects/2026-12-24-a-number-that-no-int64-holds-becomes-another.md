# A number that no Int64 holds is stored, or looked up, as another number

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: computations, async_computations, runtime, storage
lanes: facade-e2e, pg, contract
status: closed
fix-commit: c1d37674
```

登记行 `OOS-73`、`OOS-74`（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

## Escaped defect

- 症状：
  1. 状态迁移的补丁把过大的十进制数写进 `Int` 列：`Decimal(6,2)` 的 9876.54 乘 10^16，存成 6531679631452241920，不报错。整数相加越界、小数写进 `Int` 列也照存成别的数。计时器到期的补丁相同。
  2. `Controller::erase_subject` 的主体列是 `Int` 时，主体号 `18446744073709551617`（2^64+1）抹掉主体 1 的行。
  3. 应用给一行的 id 是 `rec_9223372036854775807`，之后自动给的 id 是 `rec_-9223372036854775808`。
  4. 第一次修复（`4603e093`）之后仍有：补丁里的 JSON 数 `-9223372036854775809` 存成 `-9223372036854775808`，`9007199254740992.5` 存成 `9007199254740992`，`9007199254740993.0` 存成 `9007199254740992`；`Int` 与 `Float` 混算的结果写进 `Int` 列时也会差几。反过来，`9223372036854775807.0` 这样放得下的却报错。
  5. 第一次修复之后，SQLite 上先给 `rec_9223372036854775805`，自动给的 id 依次是 `…806`、`…807`、`rec_-9223372036854775808`；重启之后接着建行，头两次报 `UniqueViolation`。
- 证据：存下的值、被抹掉的行、给出的 id（两库、native 与 js）。
- 层：computations、async_computations、runtime、storage 各有一份。
- 根因：手写的十进制解析逐位乘十再加，不查溢出；`Int64` 的加减乘溢出时也不报错。同样的几行抄在九个文件里。第 4 项：精确解析失败之后退回已经舍入的浮点数；带小数点或指数的数，默认的 JSON 解析又不留原文。第 5 项：只拦住了应用给的号，没有拦住自己加一。
- 最近的现有测试：`src/computations/v2_record_state_machine_contract_test.mbt`，补丁里的数都很小。应负责的 lane：contract。
- 逃逸证明：它在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有枚举边界上与边界外的数。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- `src/internal/exact_int` 是解析与运算的唯一一处，放不下就没有结果；调用者据此报错。
- 补丁算出的不是整数，或超出 `Int64`，报错，整个事务回滚。以前有的写法里小数被截去，有的越界停在最大值。
- 主体列是 `Int` 时，只认规范写法（`7`，不认 `+7`、`07`）；别的写法不是任何一行的主体。
- 自动编号不跟在没有后一个数的号后面。最后一个自动编号是 `rec_9223372036854775806`，之后报 `InvalidRecord("no automatic id is left…")`，成批建行时一行也不建，重启前后一致（`c1d37674`）。SQLite 到头时按库里现有的行重新数一次，所以最后那一行删掉或回滚之后还能接着给；PostgreSQL 的序列只增不减。
- JSON 数有原文就只看原文，按十进制精确判断，是整数且放得下才收：`9007199254740993.0`、`9223372036854775807e0` 收，`9007199254740992.5`、`1e-400` 报错，不退回浮点数。没有原文（应用直接用浮点数造的 `Json::number`）而绝对值超过 2^53-1 的，报错：不同的整数到这里已经是同一个浮点数。
- 写进文本列、加进 `Decimal` 列的 JSON 数也不再先舍入（计时器一路，`b7a3ae17`）；写进 `Float` 列的照旧取最近的浮点数。
- 两处补丁求值用同一处判断（`written_number.mbt`）。`AddInt`、`SubInt` 的增量可以超出 `Int64`，和放得下就收，两路相同。`Int` 与 `Float` 混算、结果写进 `Int` 列时，能精确就精确，不能就报错。

**类别普查。** 把文本或浮点数读成 `Int64`、或在 `Int64` 上算的位置：

| 位置 | 状态 |
|---|---|
| `patch_eval.mbt`、`field_patch_eval.mbt`（两处补丁求值） | covered |
| `extremum.mbt`、`scoped_sequence.mbt` 里读 JSON 数的几处 | 改用同一处（`02b6a39c`） |
| `compliance.mbt` 的主体号 | covered |
| `er_storage.mbt` 的自动编号：应用给的号、逐个给、成批给 | covered（后两处 `c1d37674`） |
| `idempotency.mbt`（`02b6a39c`）、`controller.mbt`、`external_process.mbt` 的解析 | 改用同一处 |
| `scheduled_trigger.mbt` 的 `payload_json_to_sql_map` 与触发器载荷的解析 | 没有改，只读了码：载荷里带小数点的大数在存进触发器时已经没有原文，补丁按「没有原文」处理，大的报错，不存成别的数 |
| `src/migration/set_backfill.mbt`、`run_state.mbt` | 不归本项，只读了码；已交给迁移一项 |
| 其余由浮点数转整数（`expr_eval.mbt` 的条件与取值、`lookup.mbt`、`table_map.mbt`、`managed_constraints.mbt` 等） | 没有改；检查时已构造出错的例子，登记行 `OOS-75` |

**red-first 证明**（修复前 `5a4e483b`，修复后 `4603e093`，native 与 js）

在 `5a4e483b` 的检出里放上 `4603e093` 的这个测试文件，运行 `bash scripts/escape-proof.sh --target <t> src 5a4e483b`。整个包不能一起放过去：别的测试文件用到这次新增的接口，旧代码上编译不过。

| `src/patched_int_kept_or_refused_test.mbt` 的测试 | `5a4e483b` | `4603e093` |
|---|---|---|
| `a transfer stores the integer its patch comes to or is refused` | red | green |
| `a trigger stores the integer its patch comes to or is refused` | red | green |
| `an erasure touches the rows of its own subject only` | red | green |
| `an id with a number none can follow leaves the ids given out as they were` | red | green |

第二次修复（修复前 `818eca55`，修复后 `02b6a39c`、`c1d37674`，native 与 js），做法相同。测试文件里原有的测试加了新的数，所以同名的测试再红一次。

| `src/patched_int_kept_or_refused_test.mbt` 的测试 | `818eca55` | 修复后 |
|---|---|---|
| `a transfer stores the integer its patch comes to or is refused` | red | green |
| `a trigger stores the integer its patch comes to or is refused` | red | green |
| `a transfer stores the number an event has in its JSON or is refused` | red | green |
| `automatic ids end where no number is left, before a restart and after it` | red | green |
| `a batch gets an automatic id for every row or makes none` | red | green |

`src/internal/exact_int/exact_int_test.mbt` 用表格守住读数的规则；它用到新增的函数，在旧代码上编译不过，不作红证明。
