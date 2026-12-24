# A declared integer beyond 2^53 becomes another one in defaults, constraints and conditions

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: core, storage, runtime, migration, async_computations
lanes: facade-e2e, pg, contract
status: closed
fix-commit: ded86954
```

登记行 `OOS-75`（`docs/write-surface-closure/write-surface-closure-review.md`）里列默认值、检查约束、条件的部分。不另开 issue。

## Escaped defect

- 症状（两库、native 与 js）：
  1. 列默认值 `9007199254740993` 存成 `9007199254740992`；给已有的行补默认值的迁移也一样。`1.5` 给 `Int` 列存成 `1`。给文本列的 `7`，在 SQLite 上存成 `7.0`；同一个默认值由迁移补上则是 `7`。
  2. 条件 `n == 9007199254740993` 漏掉这一行，却匹配到 `…992`；`ne`、`gt`、`gte`、`lt`、`lte`、`in`、`not_in` 都有错的格。读策略、准入时按条件加的锁、过滤视图走的是同一处转换或它的抄本。外部过程的 `trigger_match` 与 `settle_host_match` 只涉及本行的列时，在内存里按浮点数比：`n == 9007199254740993` 让 `…992` 那一行也启动、也结算。计时器的条件以前也从同一处转换得来。`Decimal(18, 2)` 的 `1234567890123456.78` 找不到它自己。
  3. 部分唯一约束的条件写进建索引的语句时舍入：该拦的重复没有拦，不该拦的拦了。SQLite 上一张表的同几列有两条部分唯一约束时，报出来的可能是另一条，或哪一条都不是。
  4. 检查约束里的浮点数 2^60 写进建表语句时成了 `1152921504606847000`，是另一个整数。写入前在内存里先算的一遍，整数加减乘越界时回绕：`n + 1 > 0` 拒绝 `9223372036854775807`。
  5. 从载荷的 JSON 里按路径取出的整数也一样：锁的是 `…992` 那一行；幂等键是 `…993` 的请求被当成 `…992` 的重放，动作没有执行，也不报错；提交时自动抹除的主体是 `…992`。
- 证据：存下的值、找到的行、被拦下的行、两库的索引定义。
- 层：storage 的转换有四份，runtime、migration、async_computations 各有抄本；core 漏拒。
- 根因：`Json` 的数是一个 `Double`，另带可有可无的原文。这几处只看 `Double`，或先转成 `Double` 的最短文本再读。另外，源码里直接写 `let j : Json = 9007199254740993`，编译之后就已经是 `…992`，没有原文：在这里没有哪一层还能知道写的是什么，只能拒绝。
- 最近的现有测试：`src/merged_default_precedence_test.mbt`、`src/get_data_policy_test.mbt`、约束的契约测试；里面的数都很小。应负责的 lane：contract。
- 逃逸证明：它们在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有枚举浮点数分不清的相邻整数。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- 由声明里的数得到列的值，只有 `src/internal/exact_int` 一处：`literal_from_json_number`（整数按原文，浮点数放不下的小数是 `Decimal`）、`compare`（`Int`、`Float`、`Decimal` 之间按数本身比较，不先变成浮点数）、`compare_with_json`。各包的抄本都改用它（`ea76029b`；外部过程的一份在 `ded86954`，第一次漏了，由评审指出）。
- 检查约束在内存里先算的一遍，越界的整数按十进制继续算，不回绕。
- `Schema::compile` 拒绝两种数（`src/core/declared_numbers.mbt`）：
  - 没有原文而绝对值超过 2^53-1，用作 `HierarchyMatch` 的 `root_id`，给 `Int`、`Timestamp`、`Decimal`、文本、id 列作默认值，或与它们比较。`Float` 与 JSON 列不受影响。
  - 不是 64 位整数的数，给 `Int`、`Timestamp` 列作默认值，或让数据库拿它与这样的列比较。以前 PostgreSQL 执行时才报错，SQLite 不报。载荷的条件在内存里算，小数照收。
- 公开接口没有变。

**普查。** 数由声明进到列或比较的位置：

| 位置 | 状态 |
|---|---|
| `table_map.mbt` 的默认值：单条、成批、合并实体的自有列与公共列 | covered |
| `recompute_executor.mbt` 的 `json_literal_to_sql_value`：两处回填默认值 | covered |
| `table_map.mbt` 的 `bool_exp_to_match_exp`：读策略、过滤视图、计时器，八种运算；`HierarchyMatch` 的 `root_id` | covered（`root_id` 只有编译期拒绝的测试） |
| `async_computations/outbox.mbt` 在内存里的比较：外部过程的两个条件，八种运算 | covered（SQLite 与 PostgreSQL 各一条端到端的测试）；outbox 声明的条件用同一份，`Int`、`Float` 列随之改对，没有单独测 |
| `admission_snapshot.mbt`：按条件加的锁；载荷 JSON 里的行号、幂等键、要抹除的主体（同一个函数） | covered |
| `controller.mbt` 的载荷条件 | 带原文的以前就对；改用同一处，covered |
| `schema_dialect.mbt`：部分唯一约束的建索引语句，以及在内存里判断是哪一条 | covered |
| `managed_constraints.mbt`：建表语句里的 `IntLit`、`FloatLit`、`DecimalLit`，内存里的比较与加减乘、取负、绝对值 | covered |
| `rich_queries.mbt` 的键集游标 | 应用拿到的游标以前就对（整数写成字符串），covered；手写成 JSON 数的改用同一处 |
| `data_policy.mbt` 的 `fits_decimal` | covered |
| `rsm_init.mbt`、`outbox.mbt` 里按路径取 `Json` 列内的数、`expr_eval.mbt`、`lookup.mbt`、`ddl.mbt` 的 `json_value_as_freshness_key`、`recompute_executor.mbt` 里读重建处理器结果的一处 | 没有改：属于状态机、outbox 声明、派生值与异步计算，随这些机制收回 |
| 旧的求和，JSON 里的数比较并写入 | 不在本项：`OOS-116`、`OOS-91` |
| `Int` 列与 `Float` 列互相比较（`FieldRef`） | 没有改：SQLite 按数本身比，PostgreSQL 先把整数变成浮点数，两库不同 |

**red-first 证明**

修复前 `6a3a44e2`，在本分支上运行 `bash scripts/escape-proof.sh --target <t> src 6a3a44e2 "*(SQLite)*"`，PostgreSQL 的换成 `"*(PostgreSQL)*"`。每条测试两库各一条，名字末尾注明是哪一种。

| `src/big_integer_declared_test.mbt` 的测试 | 修复前，SQLite（native 与 js） | 修复前，PostgreSQL（native 与 js） | 修复后 |
|---|---|---|---|
| `a condition finds the rows of the integer it writes` | red | red | green |
| `a condition on a decimal keeps the digits it writes` | red | red | green |
| `a row gets the number that the default of a column writes` | red | red | green |
| `a migration gives the rows the number that a default writes` | red | red | green |
| `a unique constraint holds for the rows its condition writes` | red | red | green |
| `the unique constraint that a row violates is the one named` | red | red | green |
| `a check constraint compares with the number it writes` | red | red | green |
| `an interaction asks for the integer that its conditions write` | red | red | green |
| `the row that an integer of the payload names is the one locked` | red | red | green |
| `requests and subjects that integers of the payload name are told apart` | red | red | green |
| `a timer and a process ask for the integer that their conditions write` | red | red | green |
| `pages by an integer leave none out and repeat none` | green | green | green |

最后一条在修复前就是 green，留着守住键集游标。

`src/core/declared_numbers_test.mbt` 的 6 条（`… src/core 6a3a44e2`，native 与 js）修复前都是 red：那时都编译得过。`src/internal/exact_int`、`src/internal/text` 的表格用到新增的函数，在旧代码上编译不过，不作红证明。
