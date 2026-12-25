# Two declarations, or a declaration and the framework, have one name in the database

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core, storage, migration, async_computations
lanes: compile, wbtest, pg
status: closed
fix-commit: 515f4dc2
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-24。跟踪去向是该登记表，不另开 issue。修复前的逐例事实见 `docs/write-surface-closure/evidence/reserved-names/report.md`。

## Escaped defect

- 症状：两个声明，或一个声明与框架自己的一张表，在库里得出同一个名字，建库与迁移都不报，事后数据混在一起或丢掉。实测过的有：
  1. 只差大小写的两个实体在 SQLite 上共用一张表；长名截断后与另一个实体共用一张表，两库都是。
  2. 实体名等于关系的连接表名，关联行写进实体的表；实体名等于框架的表名，框架的行写进实体的表。
  3. 实体名等于别的实体唯一索引的名字，PostgreSQL 上唯一约束不会建，不报错。
  4. 实体名带迁移影子表的前缀，SQLite 上重建另一张表时把它整张删掉。
  5. 属性与外键列同名，经迁移加上时报成功，两者共用一列、互相覆盖。
  6. 迁移要建的表库里已经有了，而且不是这个 schema 的，迁移不建，直接用它。
- 证据（数据库行与测试输出）：上面的报告；修复前跑 `src/core/table_names_test.mbt`、`src/migration/one_owner_per_name_wbtest.mbt`、`src/migration/new_table_not_taken_wbtest.mbt`。
- 层：core、storage、migration。
- 根因：物理名在 storage、async_computations、migration 三个包里各自拼出，没有一处要求它们两两不同；建表与建索引一律用 `IF NOT EXISTS`，撞上的名字不报错，直接当成已经建好。`Schema::compile` 只按原文比较实体名与关系名。
- 最近的现有测试（路径）：`src/core/core_test.mbt` 的 `rejects duplicate entity and property names and reserved property names`：两个实体原文同名。应负责的 lane：compile 与 wbtest。
- 逃逸证明：`bash scripts/escape-proof.sh src/core 4d6d85e1 'rejects duplicate entity and property names*'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有测试只有原文相同的名字；没有枚举「声明的名字 × 由声明推出的名字 × 框架的名字」，也没有大小写与截断。
- 修法，分三段，能早拒绝的都早拒绝：
  1. **编译时**（`Schema::compile`、`Schema::new`）：每个有自己的表的实体与关系，表名两两不同，也不与框架的十个名字相同；`__axiom_` 与 `sqlite_` 开头的留给框架与 SQLite。报错写出两个声明与那张表。
  2. **建库与迁移动第一条语句之前**：表、索引、约束、序列、每张表的列与检查约束，名字两两不同。名字从将要执行的语句里取，不另写一份规则。PostgreSQL 自己取的名字（主键、唯一约束、序列）彼此相同时它会编号，不算重名，与声明出来的名字相同才拒绝。库不支持的类型或索引方法不在这里报，仍由建它的那一步报原来的错误（`0e88bcd1`）；这样的表，它与它的索引的名字照样比较。
  3. **迁移比较差异时**：要新建的表，库里不能已经有别人的。上一次没有做完的迁移自己建的表仍然认得。放弃了的迁移建的表，日志里连同建它的语句的摘要一起记着：这一次会用完全相同的语句建它，而且表里没有行，才接着用，否则拒绝并说明哪一列不同；第一版只查缺列，会沿用类型不对的表（`c6fa5f8a`）。摘要包括它的索引，以及要等别的表建好才加的外键（`686e486e`）。约束与清单在同一个事务里提交，所以放弃的迁移不会留下约束。留着的表上要新加的列，库里已经有而类型不同或不许空的，也拒绝；是放弃的迁移加的，还要语句相同、列里没有值。放弃之后又被人手工改过的，日志里的语句仍相同，所以还要拿库里现有的表（或列）与那些语句会建出的比：SQLite 比原文，PostgreSQL 比列、可空、默认值、约束、索引、触发器；换成同名视图的也拒绝（`abd0f06d`）。只有少了索引不算不同，迁移会补建。
- 比较用同一个键：不分大小写，只看前 63 个字节。PostgreSQL 分大小写，也照这个键拒绝：同一份 schema 两种库上都能用。
- SQLite 重建表时不再先 `DROP TABLE IF EXISTS` 影子表；库里已经有这个名字的，在动手之前拒绝。
- 建表与它在操作日志里的一行现在同在一个事务里。以前分两个事务，断在中间就认不出那张表是谁建的。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/core/table_names_test.mbt`：实体对实体、实体对连接表、实体对框架的每一张表、保留的前缀；大小写与截断；只是相像的名字照旧通过；没有自己的表的声明（过滤的、并进合并表的、存成外键列的关系）不占名字，第一版误拒了它们（`c6fa5f8a`）。
  - `src/migration/one_owner_per_name_wbtest.mbt`：表与唯一索引、主键、连接表的唯一约束、列与外键列、只差大小写的两列；两库 × `setup`、安装、迁移，都在动第一条语句之前拒绝。另有一条不靠手写名单：先建库，再从库的目录里取出每一个名字，逐个拿来作实体名，都要拒绝；由 `setup` 建的与由迁移建的各做一次，两者给连接表索引取的名字不同。
  - `src/migration/new_table_not_taken_wbtest.mbt`：别人的表、视图、索引；上一版某实体的表；在每一条语句之后中断再续跑；放弃之后另做一次，新版本相同、类型不同、精度不同、必填、检查约束不同或没有、关系的基数不同；放弃之后表里有行；互相引用的两个实体换了引用的对象；新加的列类型不同、换了引用的对象、基数不同、有值、不许空；别人的影子表；放弃之后手工改过的：多一列、少检查约束、换成视图、多索引、多触发器、多默认值、多约束，新加的列上多检查约束，两库。
- 类别普查（修复后；B）：一个名字在库里从哪里来。

  | 来源 | 结论 |
  |---|---|
  | 实体、关系的表 | 编译时拒绝，covered |
  | 框架的表与序列 | 编译时拒绝，covered |
  | 索引、主键与唯一约束、`id` 的序列 | 建库与迁移之前拒绝，covered（从库的目录取名） |
  | 每张表的列、外键列 | 建库与迁移之前拒绝，covered |
  | 异步计算的任务表 | 原来就拒绝，covered；带保留前缀的现在也拒绝 |
  | 库里已有的表、视图、索引 | 迁移之前拒绝，covered；用 `setup` 安装时仍直接用同名的表，与修复前相同，登记为 OOS-84 |
  | 迁移给一对一关系建的索引，名字被库里别的东西占了 | 当时索引不会建，不报错，并入 OOS-81；`df5384c2` 起在动手之前拒绝，covered |

- 持久化的旧数据：已经共用一张表或一列的库，行分不出是谁的，框架不能替应用分开。升级之后这样的 schema 编译不过，要改名，再从旧表里把行挑出来。
- red-first 证明：在提交 `515f4dc2` 的工作区里（脚本用工作区里的测试；以后的测试用到新的裁定类型，在修复前编译不过），对 `4d6d85e1` 跑 `bash scripts/escape-proof.sh`，都是 `ESCAPE-PROOF: red [test-failure]`：`src/core` 的 `'a schema in which two declarations*'`；`src/migration` 的 `'two things of a schema*'`、`'a migration does not take a table*'`、`'making a table anew does not drop*'`（native 与 js）、`'a new record does not take over the table of one that goes*'`、`'no entity can have the name of*'`（native）。修复后都是绿的，native 与 js。第一版的两处不足，在提交 `c6fa5f8a` 的工作区里对 `285d803d` 跑：`src/core` 与 `src/migration` 的 `'a declaration without a table*'`，`src/migration` 的 `'a table or a column a discarded*'`，都是 `red [test-failure]`，native 与 js。外键、索引与列里的值，在提交 `686e486e` 的工作区里对 `c6fa5f8a` 跑 `src/migration` 的 `'what a discarded migration made with other*'` 与 `'a new column that is there already takes*'` → `red [test-failure]`（native）。
- 放弃之后手工改过的（对 `564a50ba`）：脚本把整个包的测试都换过去，别的测试文件用到新的参数，在修复前编译不过，所以这几条不用脚本：取 `564a50ba` 的整份代码，只换上这一个测试文件，再跑：`'a table or a column a discarded migration made is not used once*'`，native 与 js 都是断言失败（测试两种库都跑）；修复后都通过。
- 最小 schema 复现（下游报告时必填）：不适用（内部调查查出）。
- 依赖缺陷（仅 C2）：不适用。
