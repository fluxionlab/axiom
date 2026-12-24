# A migration that makes a SQLite table anew loses what the schema does not declare

```escaped-defect
issue: #23
tier: full
mechanism: ddl-generation
module: migration
lanes: wbtest, pg
status: closed
fix-commit: c6fa5f8a
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-62。跟踪去向是该登记表，不另开 issue。

## Escaped defect

- 症状：SQLite 上，迁移要改一列的类型或一条 `CheckConstraint` 时，表上不是由 schema 声明的列连同数据一起消失，迁移报成功，也不列进待批准的删除。同样的迁移在 PostgreSQL 上保留这些列。同时消失的还有手工加的约束、触发器、表选项（`STRICT`、`WITHOUT ROWID`）。
- 证据（数据库行）：修复前跑 `src/migration/undeclared_parts_kept_wbtest.mbt`，SQLite 的各行都报没有这一列，PostgreSQL 的各行都对；实体表与连接表相同，一次事务与分批相同。
- 层：migration。
- 根因：SQLite 不能就地改列与 CHECK，迁移按「建新表、拷贝、删旧表、改名」做。新表的建表语句与拷贝的列名单都只从声明得出，没有看库里现有的定义。
- 最近的现有测试（路径）：`src/migration/v2_column_promotion_and_takeover_wbtest.mbt` 的 `SQLite exact fixed-point shadow table rebuild …`：重建前后逐行比值，表里只有声明过的列。应负责的 lane：wbtest。
- 逃逸证明：`bash scripts/escape-proof.sh [--target js] src/migration 0e28eaad '*SQLite exact fixed-point*'` → `ESCAPE-PROOF: green`，native 与 js。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有测试枚举了列类型、约束、溢出与中断续跑，没有「表上有声明之外的东西」。
- 修法：新表以库里原来的 `CREATE TABLE` 原文为底，只替换要改的列的类型与 `NOT NULL`，以及框架自己写的检查约束，其余一字不动；复制时连 `rowid` 一起。旧表先改成影子名，新表直接用自己的名字建，所以指向它的外键、触发器与视图都不必改写。读不懂的定义，或含义会随换算而变的东西，在迁移的第一条语句之前拒绝，一次列出每张表的全部原因。名字按 SQLite 的规则比较。
- 第一版修法（`84ac6612`、`e64a9a42`）从声明拼出新表，再把 schema 之外的部分一项项搬过去。独立检查找出它漏掉的情形：表级主键、声明过的列上手工加的约束、列的次序、`rowid`、按位置写入的触发器、`SELECT *` 的视图、表达式索引、只差大小写的表名。逐项补没有尽头，所以换成现在的做法。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/undeclared_parts_kept_wbtest.mbt`。
  - 引起重建的三种改动（换成浮点、换成十进制、加检查约束）× 实体表与连接表 × 一次事务与分批 × 两库：手工加的列、它的值与默认值都在。
  - SQLite：默认值、排序规则、列上与表上的约束、生成列、触发器、视图、`STRICT`，重建之后仍起作用。
  - SQLite，三种改动 × 七种手工写的表：重建之后整个库的定义，除了要改的那一处，与原来逐字相同；每行的 `rowid` 相同。
  - SQLite，两种换算 × 十种用到换算列的东西，三种改动 × 三种带不走的定义：报 `rebuild-table`，写出每一样的名字，库的定义与数据不变。
  - SQLite：重建之前就有的、指向不存在的行的外键，不妨碍重建。
  - SQLite，600 张随机写成的表：带单个引号、括号与约束字样的注释，四种写名字的方式，列级与表级外键，生成列，三种改动，检查约束新加、换掉、去掉或不变。生成器自己知道哪些用到了换算的列，所以该拒绝的必须拒绝，其余重建之后的定义要与预期逐字相同。
- `PRAGMA legacy_alter_table` 是应用也在用的那条连接上的设置，不随事务回滚。打开与关上它的两句，任何一句失败，都再关一次；以前这两句自己失败时会留在打开的状态。测试让迁移的每一条语句各失败一次（执行之前与之后），每次都核对这个设置与外键，再把迁移做完。
- 同一原因的又一处（独立检查在 `564a50ba` 上查出）：重建之后读检查约束的，是另一段更早的手写扫描，只认单引号与双引号，把注释里的一个引号当成文字的开头，于是报约束不见了，而数值已经换算，重跑与放弃都出不来；去掉这样一张表的检查时，则报成功而约束还在。迁移包里所有读 SQL 文字的地方（列类型、检查约束、索引的列与条件、谓词比较、部分索引的改写）现在都用 `src/migration/sql_tokens.mbt` 这一个，旧扫描已删。
- 类别普查（修复后；B）：SQLite 里依附于一张表的东西，取自 `sqlite_master` 的种类与建表语句的组成。「用到」指写出换算列的名字，或经 `*`、`NATURAL`、不列列名的 `INSERT` 用到。

  | 东西 | 没有用到换算的列 | 用到 |
  |---|---|---|
  | 列的次序、注释、引号写法 | 原文不动，covered | 同左 |
  | 主键（列上或表级，`INTEGER PRIMARY KEY` 也在内） | 原文不动，covered | 开始之前拒绝（同表约束） |
  | 声明之外的列与它的约束、默认值；生成列 | 原文不动，covered | 开始之前拒绝，covered |
  | 不换算的声明列上另加的 `NOT NULL`、`REFERENCES`、`DEFAULT`、`COLLATE` | 原文不动，covered | 不适用 |
  | 换算的列上另加的东西 | 不适用 | `NOT NULL` 与 `REFERENCES 表(列)` 留下，其余拒绝，covered（`DEFAULT`）；存的数会乘上倍数时，`REFERENCES` 也拒绝，covered |
  | 声明之外的表约束 | 原文不动，covered | 开始之前拒绝，covered |
  | `STRICT`、`WITHOUT ROWID` | 原文不动，covered（`STRICT`） | 同左 |
  | 每行的 `rowid`，与按它对应的全文索引 | 照原值复制，covered | 全文索引含换算的列时拒绝，covered |
  | 触发器 | 自己表上的照原文再建，别的表上的不动，covered | 开始之前拒绝，covered |
  | 临时触发器 | 自己表上的，开始之前拒绝（SQLite 随表删去），covered | 同左 |
  | 手工建的索引 | 照原文再建，covered | 开始之前拒绝，covered |
  | 视图（含临时视图；视图的视图，中间改了列名的也在内） | 不动，covered | 开始之前拒绝，covered |
  | 别的表指向它的外键 | 不动，covered（框架的连接表） | 开始之前拒绝，covered |
  | `AUTOINCREMENT`、用自己的表名限定的列、三个行号名字都被列占用 | 开始之前拒绝，covered | 同左 |

- 持久化的旧数据：以前的迁移已经丢掉的列，框架找不回来，要从备份取。
- red-first 证明，都是 `ESCAPE-PROOF: red [test-failure]`，native 与 js：
  - 第一版（在提交 `4d6d85e1` 的工作区里跑，以后的测试用到新的接口，在修复前编译不过）：`bash scripts/escape-proof.sh [--target js] src/migration 0e28eaad '*nobody declares*'` 与 `'*undeclared*'`。
  - 现在的做法（在提交 `c6fa5f8a` 的工作区里跑，对第一版所在的 `285d803d`）：`'a table SQLite makes anew*'`、`'what would mean something else*'`、`'a definition that cannot be kept*'`、`'rows that referred to nothing*'`。
  - 引号、外键、临时对象与改名设置（对 `564a50ba`）：脚本把整个包的测试都换过去，别的测试文件用到新的参数，在修复前编译不过，所以这几条不用脚本：取 `564a50ba` 的整份代码，只换上这一个测试文件，再跑：`'a converted column that refers*'`、`'temporary triggers and views*'`、`'tables written at random*'`、`'whichever statement of a migration fails*'`，native 与 js 都是断言失败；修复后都通过。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的验收查出）。
- 依赖缺陷（仅 C2）：不适用。
