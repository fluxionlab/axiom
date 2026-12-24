# A declared integer beyond 2^53 becomes another one in defaults, constraints and conditions

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: core, storage, runtime, migration, async_computations
lanes: facade-e2e, pg, contract
status: closed
fix-commit: 00e90b49
```

登记行 `OOS-75`（`docs/write-surface-closure/write-surface-closure-review.md`）里列默认值、检查约束、条件的部分。不另开 issue。

## Escaped defect

- 症状（两库、native 与 js）：
  1. 列默认值 `9007199254740993` 存成 `9007199254740992`；给已有的行补默认值的迁移也一样。`1.5` 给 `Int` 列存成 `1`。给文本列的 `7`，在 SQLite 上存成 `7.0`；同一个默认值由迁移补上则是 `7`。
  2. 条件 `n == 9007199254740993` 漏掉这一行，却匹配到 `…992`；`ne`、`gt`、`gte`、`lt`、`lte`、`in`、`not_in` 都有错的格。读策略、准入时按条件加的锁、过滤视图走的是同一处转换或它的抄本。外部过程的 `trigger_match` 与 `settle_host_match` 只涉及本行的列时，在内存里按浮点数比：`n == 9007199254740993` 让 `…992` 那一行也启动、也结算。计时器的条件以前也从同一处转换得来。`Decimal(18, 2)` 的 `1234567890123456.78` 找不到它自己。
  3. 部分唯一约束的条件写进建索引的语句时舍入：该拦的重复没有拦，不该拦的拦了。SQLite 上一张表的同几列有两条部分唯一约束时，报出来的可能是另一条，或哪一条都不是。
  4. 检查约束里的浮点数 2^60 写进建表语句时成了 `1152921504606847000`，是另一个整数。写入前在内存里先算的一遍，整数加减乘越界时回绕，按错的符号判断。
  5. 从载荷的 JSON 里按路径取出的整数也一样：锁的是 `…992` 那一行；幂等键是 `…993` 的请求被当成 `…992` 的重放，动作没有执行，也不报错；提交时自动抹除的主体是 `…992`。
  6. 自定义类型（`INTEGER`／`BIGINT`）的列，默认值 `9007199254740993` 在新建的行里是 `…992`，迁移补给旧行的是 `…993`。
  7. 带条件的唯一索引（`IndexSpec`）：旧版本把舍入过的条件写进了库，换上新版本之后 `setup()` 通过，差异里没有它，两行 `…993` 都收。约束没有这个问题：它们与库里实际的比，二级索引只比新旧两份清单。
  8. 计算与状态机的条件：`Count` 的 `n == 9007199254740993` 数出 2 行，应是 1 行；迁移重算时条件交给库，又是另一个数。状态机的初始状态、触发条件、宿主条件也错。`Lookup` 的缺省值 `…993` 存成 `…992`。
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
- 检查约束在内存里先算的一遍，越出 64 位就是违反约束，两种库相同（整数列乘以写成 `4.0` 或 `Decimal` 4 的除外，登记为 `OOS-152`）；右边不必算时不算（`fdafd370`）。中间一版按十进制接着算，放过之后 PostgreSQL 自己报 22003，由检查者查出。
- `Float` 列上部分索引的条件按浮点数写出（`fdafd370`）。这是本修复带进来的退步，由检查者查出：语句里写了整数的原文，SQLite 拿整数与浮点数精确比较，该拦的重复没有拦。
- 计算与状态机的条件、`Lookup` 的缺省值（`9dc0a637`；`Json` 列的漏了，建行存浮点数而迁移写原数，`2e60860d`），outbox 里 JSON 内的数（`6201e89d`）。只查没有原文的还不够：作者照报错补上原文，算出来仍是错的。
- 自定义类型的列，新建的行与迁移都把写下的整数交给编解码器（`7908256b`）。
- 差异里的二级索引与库里实际的比，缺了的也列；唯一索引的重建与迁移的其余部分在同一个事务里（`e107a3fb`）。
- `Schema::compile` 拒绝三种数（`src/core/declared_numbers.mbt`）：
  - 没有原文而绝对值超过 2^53-1，用作 `HierarchyMatch` 的 `root_id`，给 `Int`、`Timestamp`、`Decimal`、文本、id 列与自定义类型的列作默认值、作补丁，或与它们比较；看不出是哪种列的（事件里、JSON 里的路径）、`Json` 列里任何一层的也拒绝：那里的数可能是整数。规则是：按整数存或按整数比的都要原文；目标是 `Float` 列的不查，那里处处先读成浮点数。
  - 不是 64 位整数的数，给 `Int`、`Timestamp` 列作默认值（`Lookup` 的缺省值也是），或让数据库拿它与这样的列比较。以前 PostgreSQL 执行时才报错，SQLite 不报。载荷的条件在内存里算，小数照收。
  - 自定义类型的列的默认值，既不是 64 位整数、浮点数也不能精确表示。
- **要查的位置由编译器守住（`9eb20cbd`）。** 第一次写的检查是逐处想起来的，漏了 outbox（由检查者查出：没有原文的条件编译得过，内存里的比较又已改成精确的，该发的 `…993` 那一行不发，也不报错），也漏了计算、补丁、字典与 `Lookup` 的缺省值。现在 `Schema::written_numbers` 把每个声明连同全部字段解构开，每个字段要么列出来、要么写明不管；`src/core/moon.pkg` 把「模式里漏写字段」从警告升为错误，所以解构到的类型以后新加字段或变体，不归进来就编译不过。只管解构到的这一层：整个略过的内层类型（如 `identity`、`idempotency`、`record_guard`）现在没有 `Json` 数，以后给它们加，编译器不会提醒。不查的只有原样交给回调或编解码器的 JSON（`Custom` 计算的 `config`、自定义类型的 `args`）与读策略的 `modifier`（条数与次序）。
- 公开接口没有变。

**普查。** 数由声明进到列或比较的位置：

| 位置 | 状态 |
|---|---|
| `table_map.mbt` 的默认值：单条、成批、合并实体的自有列与公共列 | covered |
| `recompute_executor.mbt` 的 `json_literal_to_sql_value`：两处回填默认值 | covered |
| 上面两处遇到自定义类型的列 | covered |
| `diff.mbt` 比较二级索引：条件不同的、缺了的 | covered（条件不同的：唯一与不唯一、已有重复行；缺了的） |
| `declared_numbers.mbt`：schema 里能写数的每一处，没有原文的都拒绝 | covered，每处一例 |
| `table_map.mbt` 的 `bool_exp_to_match_exp`：读策略、过滤视图、计时器，八种运算；`HierarchyMatch` 的 `root_id` | covered（`root_id` 只有编译期拒绝的测试） |
| `async_computations/outbox.mbt` 在内存里的比较：外部过程的两个条件，八种运算 | covered（SQLite 与 PostgreSQL 各一条端到端的测试），outbox 声明的条件也在同一条里 |
| `admission_snapshot.mbt`：按条件加的锁；载荷 JSON 里的行号、幂等键、要抹除的主体（同一个函数） | covered |
| `controller.mbt` 的载荷条件 | 带原文的以前就对；改用同一处，covered |
| `schema_dialect.mbt`：部分唯一约束的建索引语句，以及在内存里判断是哪一条 | covered |
| `managed_constraints.mbt`：建表语句里的 `IntLit`、`FloatLit`、`DecimalLit`，内存里的比较与加减乘、取负、绝对值 | covered |
| `rich_queries.mbt` 的键集游标 | 应用拿到的游标以前就对（整数写成字符串），covered；手写成 JSON 数的改用同一处 |
| `data_policy.mbt` 的 `fits_decimal` | covered |
| `expr_eval.mbt`、`rsm_init.mbt`：聚合、投影、序列、状态机的条件在内存里的比较，按列与按 JSON 里的数 | covered：`Count` 按列、按 JSON、经连接，逐行更新与迁移重算各比一遍；状态机的初始状态、触发条件、宿主条件 |
| `outbox.mbt`：按路径取 `Json` 列内的数 | covered |
| `lookup.mbt`、`set_backfill.mbt`：`Lookup` 的缺省值，建行与迁移 | covered |
| `extremum.mbt` 读字典缺省值的一处 | covered（`00e90b49`）：字典自己的 `computation` 不能与缺省值并存，由 `computation_bindings` 绑的可以；整数、时间、文本、JSON、十进制五种都曾算错 |
| 交互条件取载荷 JSON 里面的（`payload.doc.n`） | 没有改：求值只按整个键取，从来取不到，`eq` 总不成立、`ne` 总成立。`c12b4831` 上相同 |
| 计时器、外部过程条件取本行 `Json` 列里面的（`j.n`） | 没有改：交给库的条件把 `j` 当关系，写行时报 `UnknownRelation`（OOS-109 之后这样的声明编译不过）。`c12b4831` 上相同 |
| `RealDictionary.default_value`，没有计算的字典 | 没有改：没有一处读它，`get_global_value` 是空。`c12b4831` 上相同 |
| `ddl.mbt` 的 `json_value_as_freshness_key`、`expr_eval.mbt` 的 `json_to_id_strings`、`recompute_executor.mbt` 里读重建处理器结果的一处、`scoped_sequence.mbt` 按数据里的 JSON 分组的两处（引用里的 `id`、十进制的小数） | 没有改：不是声明里的数，属于异步计算与状态机，随这些机制收回 |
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
| `timers, messages and processes ask for the integer that their conditions write` | red | red | green |
| `pages by an integer leave none out and repeat none` | green | green | green |

最后一条在修复前就是 green，留着守住键集游标。

并入带幂等摘要的主干之后加了 `a key with another integer in the payload is another request`：同一个键，载荷 JSON 里是相邻的两个大整数，算两个请求。摘要里的数带着原文，JSON 里有机密项、要去掉再写的也是，所以本来就分得开，没有红证明，留着守住。

后来补的三处，修复前取 `dafb2c49`（本分支上第一次修完的提交），native 与 js 相同：

| 测试 | 修复前，SQLite | 修复前，PostgreSQL | 修复后 |
|---|---|---|---|
| `a row gets the number that the default of a column writes`（加了自定义类型的列） | red | red | green |
| `a migration makes an index anew whose condition is another one` | red | red | green |
| `rows that the condition of an index refuses stop the migration` | red | red | green |
| `src/core`：`no place of a schema takes a number that may be another one than was written` | red | 不连库 | green |
| `src/core`：`a default of a custom type is one that its codec can be given` | red | 不连库 | green |

再补的几处，修复前取 `3e8fe50f`，native 与 js 相同：

| 测试 | 修复前，SQLite | 修复前，PostgreSQL | 修复后 |
|---|---|---|---|
| `a condition on a float asks for the float that its number is read as` | red | green（只有 SQLite 有这个缺陷） | green |
| `a check constraint compares with the number it writes`（加了越界的几格） | red | red | green |
| `a computation counts the rows of the integer that its condition writes` | red | red | green |
| `a state machine asks for the integer that its conditions write` | red | red | green |
| `a computation with nothing to compute from gives the number that is written` | red | red（写入时报 `StorageError`） | green |
| `a message is sent for the integer inside JSON that its condition writes` | red | red | green |
| `a dictionary with no row to compute from gives the number that its default writes` | red | red | green |
| `src/core`：`a default that may be another number …`（加了范围与 JSON 里层）、`a condition of a payload …`（加了整个 JSON 值） | red | 不连库 | green |

`a computation with nothing …` 修复后第一次在 PostgreSQL 上跑，存下的数都对，只是它把 JSON 写成 `{"n": …}`，多一个空格，与测试写定的文本不同；测试改成不计这个空格，改后在 PostgreSQL 上也是 green（native 与 js）。

复查时看出的一处：浮点列的条件写 `1e25`、`1e-7`，PostgreSQL 存回来的是 `10000000000000000000000000`、`0.0000001`，比较时不认指数，判成不同，刚建好的部分唯一约束、检查约束就列为 `Changed`；`diff.mbt` 改为与库里实际的比之后，二级索引也一样。PostgreSQL 上有这种二级索引的库，`dafb2c49` 与 `e90caffc` 上做一次不相干的迁移都报 `SchemaSuperset`（检查者实测）：`migrate` 末尾的核对用的是同一个比较。现在按数比：`catalog.mbt` 把指数读成数的一部分，一个数不论怎么写都换成同一种文本。修复前取 `e90caffc`，native 与 js 相同：

| 测试 | 修复前，SQLite | 修复前，PostgreSQL | 修复后 |
|---|---|---|---|
| `what was just made with a number is not listed as changed`：三样、九个数，刚建好与 `migrate` 之后各比一次 | green（SQLite 原样存下语句） | red：带指数的 6 个数，三样共 24 处列为改过 | green |
| `src/migration`：`a number of a condition is the same however it is written` | red | 不连库 | green |
| `src/migration`：`what follows a number is not a part of it` | red | 不连库 | green |

加进 outbox 之后的 `timers, messages and processes …` 一条，修复前取合入过的主干 `c12b4831`：测试文件里别的测试用到主干后来的接口，在 `6a3a44e2` 上已编译不过。两种库、native 与 js 都是 red。

`src/core/declared_numbers_test.mbt` 的 6 条（`… src/core 6a3a44e2`，native 与 js）修复前都是 red：那时都编译得过。`src/internal/exact_int`、`src/internal/text` 的表格用到新增的函数，在旧代码上编译不过，不作红证明。
