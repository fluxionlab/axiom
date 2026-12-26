# A number that no Int64 holds is stored, or looked up, as another number

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: computations, async_computations, runtime, storage
lanes: facade-e2e, pg, contract
status: closed
fix-commit: ffe7c8d7
```

登记行 `OOS-73`、`OOS-74`（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

## Escaped defect

- 症状：
  1. 状态迁移的补丁把过大的十进制数写进 `Int` 列：`Decimal(6,2)` 的 9876.54 乘 10^16，存成 6531679631452241920，不报错。整数相加越界、小数写进 `Int` 列也照存成别的数。计时器到期的补丁相同。
  2. `Controller::erase_subject` 的主体列是 `Int` 时，主体号 `18446744073709551617`（2^64+1）抹掉主体 1 的行。
  3. 应用给一行的 id 是 `rec_9223372036854775807`，之后自动给的 id 是 `rec_-9223372036854775808`。
  4. 第一次修复（`4603e093`）之后仍有：补丁里的 JSON 数 `-9223372036854775809` 存成 `-9223372036854775808`，`9007199254740992.5` 存成 `9007199254740992`，`9007199254740993.0` 存成 `9007199254740992`；`Int` 与 `Float` 混算的结果写进 `Int` 列时也会差几。反过来，`9223372036854775807.0` 这样放得下的却报错。
  5. 第一次修复之后，SQLite 上先给 `rec_9223372036854775805`，自动给的 id 依次是 `…806`、`…807`、`rec_-9223372036854775808`；重启之后接着建行，头两次报 `UniqueViolation`。
  6. 第二次修复之后，行里的整数经过 JSON 变成别的数：宿主的 `Int` 列 1152921504606846976 进触发器的载荷，`on_due_patches` 写 `Int` 列与文本列、`target_interaction`、`target_event_source` 得到的都是 1152921504606847000。这是第二次修复引入的。同样的数经交互的载荷进状态机，以前就错。外部过程的补丁把 `9007199254740992.5` 写进文本列仍存成 `9007199254740992`，`1e400` 加进 `Float` 列存成 0 或无穷。
- 证据：存下的值、被抹掉的行、给出的 id（两库、native 与 js）。
- 层：computations、async_computations、runtime、storage 各有一份。
- 根因：手写的十进制解析逐位乘十再加，不查溢出；`Int64` 的加减乘溢出时也不报错。同样的几行抄在九个文件里。第 4 项：精确解析失败之后退回已经舍入的浮点数；带小数点或指数的数，默认的 JSON 解析又不留原文。第 5 项：只拦住了应用给的号，没有拦住自己加一。第 6 项：写的一侧先变成浮点数，再写浮点数的最短文本，那是另一个整数；读的一侧已经改成按文本精确读，把它当真。只改读的一侧，两侧就不对称。
- 最近的现有测试：`src/computations/v2_record_state_machine_contract_test.mbt`，补丁里的数都很小。应负责的 lane：contract。
- 逃逸证明：它在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有枚举边界上与边界外的数。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- `src/internal/exact_int` 是解析与运算的唯一一处，放不下就没有结果；调用者据此报错。
- 补丁算出的不是整数，或超出 `Int64`，报错，整个事务回滚。以前有的写法里小数被截去，有的越界停在最大值。
- 主体列是 `Int` 时，只认规范写法（`7`，不认 `+7`、`07`）；别的写法不是任何一行的主体。
- 自动编号不跟在没有后一个数的号后面。最后一个自动编号是 `rec_9223372036854775806`，之后报 `InvalidRecord("no automatic id is left…")`，成批建行时一行也不建，重启前后一致（`c1d37674`）。SQLite 到头时按库里现有的行重新数一次，所以最后那一行删掉或回滚之后还能接着给；PostgreSQL 的序列只增不减。后来 SQLite 的计数也存进库里（`2026-12-24-an-id-of-a-deleted-record-is-given-again-on-sqlite.md`）：回滚之后照样能再给，提交过的删了也不再给，与 PostgreSQL 相同。
- JSON 数有原文就只看原文，按十进制精确判断，是整数且放得下才收：`9007199254740993.0`、`9223372036854775807e0` 收，`9007199254740992.5`、`1e-400` 报错，不退回浮点数。没有原文（应用直接用浮点数造的 `Json::number`）而绝对值超过 2^53-1 的，报错：不同的整数到这里已经是同一个浮点数。
- 写进文本列、加进 `Decimal` 列的 JSON 数也不再先舍入（计时器一路，`b7a3ae17`）；写进 `Float` 列的照旧取最近的浮点数。
- 两处补丁求值用同一处判断（`written_number.mbt`）。`AddInt`、`SubInt` 的增量可以超出 `Int64`，和放得下就收，两路相同。`Int` 与 `Float` 混算、结果写进 `Int` 列时，能精确就精确，不能就报错。

**文本与 `Json` 之间，数的写与读各只有一处**（`ffe7c8d7`；合并主线时 `f9addfa9` 并进 `src/internal/text` 的 `json_text` 与 `parse_json`，规则在 `json_number.mbt`）。只到 `Json` 为止：`Json` 里的数再变成 `SqlValue`、行的 id 或用来比较的值时，还有几处各自先读成浮点数，没有改，见登记行 `OOS-75`：

- 写：`Int64` 只经 `json_of_int` 变成 JSON 数，超过 2^53 的带上原文；`json_text` 写浮点数时，最短文本是另一个整数的，写它本身。
- 读：`parse_json` 解析并留住每个数的值，数的写法归一（最多 512 层）：`1.0`、`1e0` 是 `1`。所以把读到的再存回去，普通的数与以前一个字节也不差。
- `canonical_json_stringify` 写出的文本由数的值决定，一个数只有一种写法。`src/core/json_number_test.mbt` 用固定种子的随机数在 native、js、wasm-gc 上与旧规则逐字节对照：6 万个浮点数里，变了的都是超过 2^53、旧文本是另一个整数的；2 万个数各用 6 到 8 种写法，文本都相同，不同的数文本都不同。

代价：解析要先留住原文再归一。不超过 15 位、没有指数的数，浮点数一定能原样表示，直接放过。与合并前的主线相比（release，机器上同时有别的测试在跑），90 字节的小对象每次由约 0.4 微秒变成 0.7 微秒；两万个整数的数组，native 由 21 毫秒每 60 次变成 51 毫秒，js 由 83 变成 133；两万个文本的数组在 native 上差不多，js 由 39 变成 60。写没有明显变化。

由整数造 JSON 数的地方，`src/` 里不算测试：

| 位置 | 是什么 | 状态 |
|---|---|---|
| `controller.mbt` 的 `sql_value_to_json`（事件的 `payload_json`、按长度外存的项） | 行与载荷里的值 | covered |
| `outbox.mbt` 的 `outbox_sql_value_to_json`（outbox、触发器、外部过程的载荷，旧行） | 行里的值 | covered |
| `outbox.mbt`、`scheduled_trigger.mbt`、`ddl.mbt`、`compliance.mbt`、`idempotency.mbt` 里读出 JSON 再存回去的（去密、抹除、整理载荷、异步任务的参数与结果） | 应用的值 | 改用 `parse_json` |
| `outbox.mbt` 的 `failed_at_ms`，`external_process.mbt` 的 `attempt_fence`、`timeout_ms` | 框架的时刻与围栏 | 改用 `json_of_int` |
| `schema_codec.mbt` 的 `encode_int64_to_json` | 应用选的写法 | 不改：超出 2^53 时写成字符串，或应用自己选了 `LossyNumber` |
| `agg_common.mbt`、`transform.mbt`、`outbox.mbt` 的 `attempt`、`idempotency.mbt` 的序号与 `$scale`、`blob_store.mbt` 的 `byte_length`、各处的字节数组 | 框架的计数、序号、长度 | 不改：到不了 2^53 |
| `extremum.mbt`、`idempotency.mbt` 的整数 | 应用的值 | 不需要改：本来就写成字符串 |
| `scoped_sequence.mbt` 的 `Float` 作用域（收到 `Int` 的也是） | 计数器的键，存在库里 | 取值没有改，仍按浮点数。写法随 `json_text` 变了（`f9addfa9`）：2^53 与 2^65 之间、最短文本是另一个整数的，键与旧版本不同，升级后不改键就从起始值重新发号。不保留旧键；受影响的范围与改键的办法见升级说明第 1.3 节。后来改成从旧键的计数器接着发，不用改键（`OOS-167`） |
| `scoped_sequence.mbt` 的 `Json` 作用域 | 计数器的键，存在库里 | 写法的变化与上一行相同。取值没有改：先变成浮点数，过大的数会混同，登记行 `OOS-91`；后来修了（`OOS-167`） |
| `storage/atomic.mbt` 比较 JSON | 只用来比较，不存 | 没有改，只读了码；过大的数会混同，登记行 `OOS-91`；后来修了（`OOS-166`） |
| `src/migration/` 的 `initial_value`、`step` | 清单 | 没有改：造的是浮点数；超过 2^53 的，写出的文本随上面的规则变，见升级说明 |
| `src/migration/` 其余 | 框架的版本号、计数 | 没有改，只读了码 |

**类别普查。** 把文本或浮点数读成 `Int64`、或在 `Int64` 上算的位置：

| 位置 | 状态 |
|---|---|
| `patch_eval.mbt`、`field_patch_eval.mbt`（两处补丁求值） | covered |
| `extremum.mbt`、`scoped_sequence.mbt` 里读 JSON 数的几处 | 改用同一处（`02b6a39c`） |
| `compliance.mbt` 的主体号 | covered |
| `er_storage.mbt` 的自动编号：应用给的号、逐个给、成批给 | covered（后两处 `c1d37674`） |
| `idempotency.mbt`（`02b6a39c`）、`controller.mbt`、`external_process.mbt` 的解析 | 改用同一处 |
| `scheduled_trigger.mbt` 的触发器载荷：补丁、`target_interaction`、`target_event_source` | covered（`ffe7c8d7`）。事件源按列的种类读；交互的载荷里，`Int64` 与浮点数都不能表示的数是 `Decimal`，声明为 `Float` 的照旧 |
| `src/migration/set_backfill.mbt`、`run_state.mbt` | 不归本项，只读了码；已交给迁移一项 |
| 其余由浮点数转整数（`expr_eval.mbt` 的条件与取值、`lookup.mbt`、`table_map.mbt`、`managed_constraints.mbt` 等） | 这一项没有改；`table_map.mbt`、`managed_constraints.mbt` 等处后来修了，见 [`2026-12-25-a-declared-integer-beyond-2-53-becomes-another.md`](2026-12-25-a-declared-integer-beyond-2-53-becomes-another.md)，其余见登记行 `OOS-75` |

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

第三次修复（修复前 `97e6e948`，修复后 `ffe7c8d7`，native 与 js），做法相同。第 6 项由检查者用探针查出：上一次的测试直接给出 JSON 文本，没有一个数是从行里的 `Int` 列写出去再读回来的。

| `src/number_kept_through_json_test.mbt` 的测试 | `97e6e948` | `ffe7c8d7` |
|---|---|---|
| `an integer of a row is the same after the payload of a trigger` | red | green |
| `an integer is the same after the payload of an interaction` | red | green |
| `a patch stores the number it was given in a column of text or JSON, whichever way it runs` | red | green |
| `a patch gives a Float column no number beyond those it holds, whichever way it runs` | red | green |
| `a number of a trigger that no Float is reaches its target with its digits` | red | green |
| `an integer has its digits in an outbox message, also after a subject is erased` | red | green |

`src/core/json_number_test.mbt` 与 `src/internal/exact_int/exact_int_test.mbt` 用表格守住读数的规则；它们用到新增的函数，在旧代码上编译不过，不作红证明。
