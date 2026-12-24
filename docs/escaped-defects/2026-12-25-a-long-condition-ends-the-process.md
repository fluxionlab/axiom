# A long condition ends the process

```escaped-defect
issue: #23
tier: full
mechanism: sql-pushdown
module: core, driver, storage, runtime, computations, async_computations, migration
lanes: contract, pg, facade-e2e
status: closed
fix-commit: 6c4899cb
```

写入模型评审发现，登记为 OOS-113。

## Escaped defect

- 症状：一个接一个的 `Or`（或 `And`）连到一百多项，js 上进程退出，捕获不到。条件可以由调用方随 `Get` 送来，所以一个请求就能让服务停掉。native 上 900 项仍正常。
- 证据：js 的 `RangeError: Maximum call stack size exceeded`，栈在 `ERStorage::compile_match_exp_with_alias`；`find_records` 的条件 100 项能过，200 项退出；筛选实体的定义 110 项能过，120 项退出。这是进程刚启动时：js 跑热之后每层用的栈变小，600 项也能过，先碰到的是 SQLite 的深度上限。native 上 5000 项是 SIGSEGV。
- 层：凡是逐层调用自己来走 `BoolExp`、`MatchExp`、`ScalarExpr`、`Conditions`、`HavingExp` 的地方，五个包里都有，加上编译器生成的 `==`。
- 根因：`a or b or c` 存成 `Or(Or(a, b), c)`，一项就是一层，而走它的代码每层调用自己一次。长度与嵌套在数据结构里分不开，两样都没有上限。
- 最近的现有测试：各种条件的契约测试，每条只有几项。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是长度与层数这两维。

## 修复

**长度与嵌套分开。** 连着的同一种 `And` 或 `Or` 是一张名单，算一层，多长都行；`Not`、`Exists`、关系、`And` 里的 `Or` 才是嵌套，有上限。

**名单不靠栈走**，都经过 `src/internal/joined` 的几个函数：`terms`（各项按次序）、`fold`（照原来的形状合起来）、`same`（比较）、`leveled`（超过 64 层就对半拼，项与次序不变，发给数据库的语句因此不深）。没有只把 `any`、`all` 改成对半拼：应用自己写的 `or_` 链仍然是一项一层。

**嵌套的上限**

| 什么 | 上限 | 超过时 |
|---|---|---|
| 声明里的条件（筛选、约束、索引、策略、准入、计算、触发器、外部过程） | 32 | `SchemaError::NestedTooDeep(owner~, part~, limit~)`，编译不过 |
| 声明里的算式（`CheckConstraint`、字段补丁） | 100 | 同上 |
| `Get` 送来的条件 | 32 | `RuntimeError::InvalidPayload`，在准入处 |
| `HAVING`；一次查询里关系套关系 | 32 | `StorageError::InvalidQuery` |
| 直接向存储层问的条件；编译成一条语句时，与它经过的各层视图的条件合在一起 | 64 层，其中从一个记录走到另一个记录的 16 次 | `StorageError::InvalidQuery` |

两个数的理由：SQLite 的表达式最深 1000 层，`EXISTS` 一个套一个，里面什么都没有时 29 个，有一点东西时 24 个。

**数据库自己的上限**

| | 上限 | 超过时 |
|---|---|---|
| SQLite 参数，Node 自带的 | 32766 | `DriverError::QueryFailed`，“too many SQL variables”，原来就是类型化的；试到一百万个，进程不退出 |
| SQLite 参数，macOS 系统的 | 500000 | 同上 |
| PostgreSQL 参数 | 65535 | 原来个数在协议里只有 16 位，多出来的绕回去；现在发送之前报 `QueryFailed(sqlstate=Some("54023"))` |

**清单。** 清单里的条件也是一项一层的 JSON，几百项就存不下、读不出。超过 4 层的名单现在平铺着存：`{"tag", "$terms": […], "$shape": "ttj…"}`。签名仍按原来的写法算，所以旧清单的哈希不变，旧清单照样读。更早的版本读不懂平铺的写法。

**约束与索引的核对。** 发给数据库的 DDL 现在可能是对半拼的，括号的位置与旧库里的不同。核对时，同一个词连着的条件不看括号，旧的索引与约束仍然认作相同，不会重建。

## 类别普查

| 走法 | 在哪里 | 现在 |
|---|---|---|
| 编译成语句：`MatchExp`、`HavingExp`、`ScalarExpr`（DDL 与原子写）、部分索引的谓词 | `storage`，`async_computations/field_patch_eval.mbt` | covered |
| 在内存里求值：`BoolExp`、`MatchExp`、`ScalarExpr` | `storage/local_match_eval.mbt`，`computations`，`async_computations` | covered |
| 校验、找出用到的列与依赖 | `core/compile.mbt`、`compiler_passes.mbt`、`data_policy.mbt`，`storage` | covered |
| 副本 | `storage/detached_request.mbt` | covered |
| 序列化与读回 | `migration` | covered |
| 合并，策略与视图展开 | `storage/filtered_views.mbt`、`table_map.mbt`，`runtime/admission_snapshot.mbt` | covered |
| 准入条件逐个判断 | `runtime/controller.mbt` | covered |
| 相等比较 | 五个类型 | covered：手写，经过 `same`；原来生成的 `==` 到 5000 项使 js 退出 |
| 调试输出 | 生成的 `Debug` | 不改：框架不输出整个条件；应用自己打印很长的条件时，走的是核心库 |

修完之后，除了 `joined` 的回调，没有别处把 `And`、`Or` 拆成两边。

**测试**

- `src/long_conditions_test.mbt`，十条，除两条纯编译的，都在 SQLite 与 PostgreSQL 上跑。长度 2、65、200、600（直接问的到几千），四种连法：从左、从右、对半、左右轮流；结果与逐项判断的相同。嵌套：刚好到上限的能编译、能算；多一层、100、5000、100000 层报类型化的错误。
- `src/migration/long_conditions_wbtest.mbt`，五条：清单的两种写法与签名；残缺的平铺写法被拒绝；应用自己的 JSON 长得像时不动；目录里的括号；有 3、100、600 项的库重新接管、加一项再迁移，包括旧写法的清单。
- `src/internal/joined/joined_test.mbt`，四条，到一百万项。

**red-first 证明**

修复前的提交叠上现在的测试文件，逐条跑；下表是 SQLite 上的结果，native 与 js 除注明的以外相同。修复前是 `931e425b`。命令是 `bash scripts/escape-proof.sh --target <t> src 931e425b "<名字>"`，它连 PostgreSQL；进程退出的，脚本读不到条数，不给判词，日志里是下面写的错误。十条都这样在两种目标上重做过，除表里注明的以外结果相同。每条测试先跑 SQLite 那一半，修复前红的或退出的就在那里，PostgreSQL 那一半没有走到；只有 `what a declaration has of them` 在 js 上过了 SQLite，到 PostgreSQL 那一半才退出。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `long conditions: the first that is asked for is long` | 进程退出：js `RangeError`，native SIGSEGV | green |
| `long conditions: more values than the database takes…` | 进程退出：同上 | green |
| `long conditions: a declaration of twenty thousand terms…` | js red：`RangeError`；native green | green |
| `long conditions: what is asked for…` | red：600 项时 SQLite 报 `Expression tree is too large` | green |
| `long conditions: a database with them is set up again` | red：600 项时 `InstallFailed` | green |
| `nested conditions: too many in a query…` | red：`Get, 65: taken` | green |
| `nested conditions: too many in a declaration…` | red：`33 unique: taken` | green |
| `nested conditions: how often from record to record` | red：17 次没有报 `InvalidQuery` | green |
| `long conditions: what a declaration has of them` | SQLite 与 native green；js 连 PostgreSQL 时进程退出：`RangeError` | green；守住结果与逐项判断的相同 |
| `nested conditions: what is taken…` | green | green；守住刚好到上限的能用 |

修复前是 green 的不是红证明，只说明这条行为没有变。

## 没有管到的

- 一次关系查询里，几个上级共用同一个下级节点时，核对按路径走，每多一层翻倍。节点是应用自己拼的，不能由调用方随意送来。没有改。
- 名单很长时，时间花在数据库里：SQLite 上一条 2400 项的 `Or` 比 1200 项的慢四倍多。
