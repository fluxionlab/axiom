# A migration that makes a SQLite table anew loses what the schema does not declare

```escaped-defect
issue: #23
tier: full
mechanism: ddl-generation
module: migration
lanes: wbtest, pg
status: closed
fix-commit: 84ac6612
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
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/undeclared_parts_kept_wbtest.mbt`。
  - 引起重建的三种改动（换成浮点、换成十进制、加检查约束）× 实体表与连接表 × 一次事务与分批 × 两库：手工加的列、它的值与默认值都在。
  - SQLite：默认值、排序规则、列上与表上的约束、生成列、触发器（自己表上的与别的表上写到它的）、视图（含视图的视图）、`STRICT`，重建之后仍起作用。
  - SQLite：带不过去的五种情形，都在动手之前报 `DialectCapability`，库的定义与数据不变。
- 类别普查（修复后；B）：SQLite 里依附于一张表的东西，取自 `sqlite_master` 的种类与建表语句的组成。

  | 东西 | 重建之后 |
  |---|---|
  | 声明之外的列、它的约束与默认值 | 从现有定义原样带过去，covered |
  | 声明之外的生成列 | 带定义，不拷贝值，covered |
  | 声明之外的表约束 | 原样带过去，covered |
  | 表选项 | 原样带过去，covered |
  | 触发器 | 重建之后再建，covered |
  | 手工建的索引 | 重建之后再建（原来就有），covered |
  | 视图、别的表上的触发器 | 改名时用旧的改名规则，不动它们，covered |
  | 上面任何一种，表达式里用到要换算存储数值的列 | 开始之前拒绝，covered |
  | 声明过的列上另加的 `DEFAULT`、`CHECK`、`UNIQUE`、`COLLATE` | 开始之前拒绝，covered（`DEFAULT`） |

- 带不过去的不止一处时，报错一次列出全部的列、约束、索引、触发器与视图（`e64a9a42`）。
- 持久化的旧数据：以前的迁移已经丢掉的列，框架找不回来，要从备份取。
- red-first 证明（在提交 `4d6d85e1` 的工作区里跑，以后的测试用到新的接口，在修复前编译不过）：`bash scripts/escape-proof.sh [--target js] src/migration 0e28eaad '*nobody declares*'` 与 `'*undeclared*'` → 三条测试都是 `ESCAPE-PROOF: red [test-failure]`，native 与 js；同样的命令对 `84ac6612` → `green`。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的验收查出）。
- 依赖缺陷（仅 C2）：不适用。
