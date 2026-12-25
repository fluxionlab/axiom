# 迁移来的库比新建的库少几张框架自己的表

```escaped-defect
issue: #27
tier: full
mechanism: migration-state
module: storage, migration, async_computations
lanes: wbtest, pg
status: closed
fix-commit: 5afc1444
```

## Escaped defect

- 症状：同一个 schema，`setup` 新建的库与 `MigrationEngine` 从旧库迁移来的库，框架自己的表不一样。迁移成功，`setup` 返回 `Exact`，用到时才失败。
  - `_ExternalBlob_`、`_ExternalBlobPlace_`：迁移不建。此后写长内容报 `no such table`，后台那一步也报。
  - `_DispatchIdempotency_`：迁移不建。库里原来没有的，带幂等键的派发会失败。
  - `_RealDictionary_`：库里原来没有的，迁移建一张三列的表，新建的是六列，少了 `value_int`、`value_float`、`value_bytes`。原来就是三列的，迁移不补列。
  - 异步任务表：目标是一条记录的几列（`Properties`）时，迁移少建一个按宿主找任务的索引，只慢不错。
- 证据（测试输出，修复之前，native 与 js）：见下面的 red-first 证明。
- 层：migration（建框架表的两条路），migration（附着时查什么）。
- 根因（机制，而不是看得见的失败）：框架的表由四处各列一份：`ERStorage::setup`、迁移带操作日志的一条路、迁移在一个事务里的一条路、附着时查的名单。异步任务表的建表语句也抄了两份，注释写着「逐字相同」。加表、加列的人改了第一处，没有东西提醒他改别处。模型相同时附着只比清单的哈希，清单里不记框架的表，所以缺了也看不出。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/migration/external_blobs_wbtest.mbt`。它从新版本自己装的库起步，那两张表已经在了。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：迁移的测试没有「起步的库是哪个版本建的」这一维；都由当前版本建起步的库，再改 schema。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/framework_tables_wbtest.mbt`，两种库：
  - 同一个 schema 的四种库：挂着引擎 `setup`、迁移引擎安装、从一张框架表也没有的库迁移、从字典只有三列的库迁移。表、列、索引、检查约束、队列的登记、序列逐项相同。比的是库里实际有的，不是名单，所以以后只在一处加了表也会红。
  - 缺一张表或一列时附着：引擎的 `setup` 与控制器的钩子两条路，都拒绝并写明建表语句；照着执行之后附着成功。
  - 不用大对象的模型，缺那两张表照常附着；表在应用自己的 PostgreSQL schema 里的，照样找得到。
  - 从没有那两张表的库起步，迁移、写长内容、交给存储、删行、发件箱的条目办完、内容删掉，走完一遍。
- 类别普查（修复后）：谁会建或查框架的表。

  | 谁 | 状态 |
  |---|---|
  | `ERStorage::setup` | 用 `@storage.framework_tables` |
  | 迁移的两条路 | 用 `framework_table_steps`，它读 `framework_tables_of`：上一行的名单，加上 schema 用到的队列表。已有的表缺了可以加的列，也补上 |
  | 迁移引擎安装 | 用 `framework_tables_of` |
  | 附着与补基线时的检查 | 用 `framework_tables_of`；要的列从建表语句里读，不另列。按名字查得到的才算在，不限于 `public` |
  | 引擎的 `setup`（异步任务、发件箱、计时器） | 与 `framework_tables_of` 用同一组函数 |
  | 迁移自己的表（`_Migration…`） | 迁移引擎每次先建，不随模型变 |
  | `_InteractionEvent_` | 是一个实体的表，随清单走 |

- 现在的做法：每张框架表的建表语句只有一份，建表与检查都读它。附着时缺了就当场报 `SchemaSuperset`，写明要执行的语句，不替人建：附着向来不写库。
- 用弄坏代码的办法看测试会不会红：只在 `ERStorage::setup` 里多建一张表，别处不改，「迁移来的库与新建的库相同」失败，红在断言上（SQLite，js）。
- 补基线再附着的旧库还缺一样：队列表在，但没有记进 `_ExternalBlobPlace_`，附着照样成功，删行留下的内容却一直删不掉（报告里写明了）。只查了表和列，没有查表里该有的记录。现在给了大对象存储的，没有记过的队列表也算缺，错误里写明补记的语句，与缺的表一次补齐；迁移也把库里所有的队列表记下，schema 不再声明的也记，因为条目还在。
- 查不到的：列的类型不对、索引被人删了，附着时不报。
- red-first 证明：`bash scripts/escape-proof.sh --target native|js src/migration 7ef73654 'tables of the framework:*'`，连着 SQLite 与 PostgreSQL，两个目标都是 `Total tests: 5, passed: 2, failed: 3.`、`ESCAPE-PROOF: red [test-failure]`。失败的是「迁移来的库与新建的库相同」「缺一张就不附着」「旧库里的大对象」三条；「不用大对象的照常附着」与「在另一个 schema 里找得到」以前就对，防的是这次改过头。
- 没有记过的队列表，修在 `6df085c8`，证明：同一条命令，换成 `5d5be9b6`，native 与 js 都是 `Total tests: 7, passed: 4, failed: 3.`、`ESCAPE-PROOF: red [test-failure]`。失败的是「缺一张就不附着」「补基线再附着，内容删得掉」「迁移把不再声明的队列也记下」。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
