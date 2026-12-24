# A database between two versions is taken for the earlier one

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration
lanes: wbtest, pg
status: closed
fix-commit: 90190abf
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-93。跟踪去向是该登记表，不另开 issue。

## Escaped defect

- 症状：迁移换过一张表的列类型之后停下（出错、进程被杀），数已经按新类型存了，清单还是旧的。
  1. `discard_unfinished_migration_run` 照样放弃它，报成功，数不换回来。SQLite 上把整数列换成 `Decimal(10,2)`，`7` 成了 `700`；按旧类型再迁移仍是 `700`，再换成 `Decimal` 成了 `70000`。
  2. 不放弃也一样：旧版应用的 `setup` 只看清单，报 `Exact`，读到 `700`。
  3. 分批的迁移停在批与批之间时，已经算过的行是新版本的值，`setup` 与放弃同样不拦。
- 证据（数据库行）：修复前停在第一阶段之后，旧版应用读到的：SQLite 上整数换成 `Decimal(10,2)`，`7` 读成 `700`；`Decimal(10,1)` 换成 `Decimal(14,3)`，`7.5` 读成 `750.0`。两种库上整数换成 `Float`，读到的是浮点数 `7`；PostgreSQL 上整数换成 `Decimal`，读到的是 `Decimal` 的 `7.00`，数对而种类不对。
- 层：migration。
- 根因：清单在最后才换，在那之前「库属于哪个版本」由没有做完的运行记录说明。`setup` 与放弃都不问这份记录改过什么；运行日志里也看不出一次重建有没有换算过数。
- 最近的现有测试（路径）：`src/migration/kill_resume_contract_wbtest.mbt` 在每个断点停下再续跑，断言续跑之后的值，不问停着的时候旧版应用读到什么；它放弃的那几次都没有换过列类型。应负责的 lane：wbtest。
- 逃逸证明：该文件在 `6a047deb` 上通过（那次提交单独跑 `scripts/ci.sh` 退出 0，它在其中）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：断点续跑的测试枚举了停在哪里，没有枚举停下之后做什么。停下之后能做的有三样：续跑、放弃、让旧版应用接上。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/between_two_versions_wbtest.mbt`，两库。停在哪里（换了列类型、只加了东西、算了一部分、什么都没算、全部算完）× 停下之后做什么（旧版接上、放弃、续跑）。期望只有两种：旧版读写的都没有变，三样都行；变了，前两样报 `UnfinishedMigration`，续跑之后值对。随机的见下面「返工」。
- 类别普查（修复后；C）：没有做完的迁移已经提交的东西，按旧版应用读不读、写不写它分。

  | 已提交的 | 旧版应用会不会读错、写错 | 处理 |
  |---|---|---|
  | 列的类型、可空性，重建的表，约束，关系的索引 | 会 | 不再单独提交：与其余的在一个事务里，停下就全部退回，covered |
  | 有约束的列重算到一半 | 会 | 同上，不分批，covered |
  | 分批：重算了已有的计算（值、状态、计时），清掉了不再要的计算留的状态与计时，删掉了没有生效的异步任务 | 会 | 每一步提交时写明改了什么；`setup` 与放弃都拒绝，报错逐样写出，covered |
  | 分批：填了新加的列，算了新的计算与新的全局值 | 不会 | 接得上，放弃得掉；放弃或接上时把填的取出来，续跑从头来，covered |
  | 新加的表、列、索引 | 不会 | 同上；放弃之后留在库里，是空的，covered |
  | 清单已换，只差最后一条记号 | 库已属于新版本，旧版本来就接不上 | 放弃拒绝，新版本接得上，covered |

- 持久化的旧数据：
  - 以前已经放弃过的，运行记录与日志都没有了，框架认不出来，要从备份恢复。
  - 旧版框架开始、停在半路的，日志里没有「逐步写明」的记号，`setup`、放弃与续跑都拒绝，要用原来的版本做完。
- 返工（独立检查在 `8d317a89` 上查出，两处都由第一次的修法带入或没有解决）：
  1. 完好的库被判成在两个版本之间。第一次的修法从「有没有检查点」「重建过没有」去推，所以只填了新列、分批的第 0 步什么也没做、PostgreSQL 上 `Decimal` 只加宽，都拒绝。改成按每一步实际写了什么来记。
  2. 换类型单独提交之后，才查出已有的行违反新规则，两个版本都打不开，也放弃不了。改成两样：现有数据能判的，第一条语句之前就查，按换算之后的值查，报 `RowsAgainstSchema`；算完才知道的，在同一个事务里查，全部退回。
  - 覆盖：`src/migration/between_two_versions_random_wbtest.mbt`，两库。随机取旧版、新版与每批的行数，在每条语句、每次提交前后停下，比较旧版读得到的每个值：与迁移前相同的，必须接得上、写得了、放弃得掉，之后再迁移的结果与从头造的库相同；有一个不同的，必须拒绝。`src/migration/rows_against_rules_wbtest.mbt`，两库：每种规则走完「批准、行变坏、拒绝、旧版照常、按给的语句找到行并改掉、同一份批准迁移成功」，单独一遍，与这次迁移还会删别的行时再一遍；后一遍在返工的第一版（`50ea56e2`）上失败：无关的计算会删行时，整库的检查都推迟到试算里，换算的检查没有做。
  - 改了的现有测试，都因为行为变了：
    - 期望 `UniqueViolation`、`NotNullViolation`、`CheckViolation`、`22003`、`overflow` 的改成 `RowsAgainstSchema`：`v2_column_promotion_and_takeover_wbtest.mbt`、`execution_contract_wbtest.mbt`、`v2_set_backfill_and_keyset_resume_wbtest.mbt`。拒绝之后不再手工删运行记录，改为断言没有运行。
    - `v2_set_backfill_and_keyset_resume_wbtest.mbt` 与 `migration_destructive_fuzz_wbtest.mbt` 里验证「整个退回」的两处，把唯一约束改到这次迁移写的列上：建在现有的列上时，还没有开始就拒绝了。
    - `migration_generative_fuzz_wbtest.mbt`：换类型的不再分批；双数的种子固定为分批并停在两批之间，40 个种子里有 20 个。
    - `relation_rules_kept_wbtest.mbt`：一端由计算重算的重复连接，现在开始之前就拒绝，没有运行。
  - 变异：让旧版接上之后续跑不从头来，随机测试报出旧值与漏填的值。
- red-first 证明：
  - 第一次：取 `6a047deb` 的整份代码，只换上当时的 `between_two_versions_wbtest.mbt`，native 与 js 结果相同，6 条里 5 条断言失败；在 `ed63ffda` 上 6 条都通过。
  - 返工：取 `f4bea3d1` 的整份代码，换上三个测试文件（另给它声明 `RowsAgainstSchema`，否则编译不过；它从不报这个错），native 与 js 结果相同。`between_two_versions` 7 条里 5 条失败（以前的版本留的运行、只清了状态、换类型、两张表、报错的文字），`rows_against_rules` 当时的 3 条都失败，随机测试第一轮就报「拒绝了，而旧版读到的值都没有变」。每条先跑 SQLite，断言在那里就失败；另去掉 SQLite 那一半在 PostgreSQL 上跑（native），失败的是同样的几条。
- 最小 schema 复现（下游报告时必填）：不适用（检查第一批时查出）。
- 依赖缺陷（仅 C2）：不适用。
