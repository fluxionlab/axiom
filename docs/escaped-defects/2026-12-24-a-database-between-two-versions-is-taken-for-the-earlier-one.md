# A database between two versions is taken for the earlier one

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration
lanes: wbtest, pg
status: closed
fix-commit: b6ac1f0c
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
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/between_two_versions_wbtest.mbt`，两库。停在哪里（换过列类型、只重建没有换类型、只加了东西、算了一部分、什么都没算、全部算完）× 停下之后做什么（旧版接上、放弃、续跑）。期望只有两种：库仍属于旧版本，三样都行，值不变；库在两个版本之间，前两样报 `UnfinishedMigration`，续跑之后值对。
- 类别普查（修复后；C）：没有做完的迁移已经提交的东西。

  | 已提交的 | 旧版应用会不会读错 | 处理 |
  |---|---|---|
  | 列的类型换过，数也换过 | 会 | 拒绝，covered |
  | 计算已写的值与状态（分批，或阶段已过 `ComputationApplied`） | 会 | 拒绝，covered |
  | 重建了表，列的类型没有变（可空、检查约束） | 不会 | 照旧可以放弃，covered |
  | 新加的表、列、索引 | 不会 | 照旧可以放弃，covered |
  | 清单已换，只差最后一条记号 | 库已属于新版本，旧版本来就接不上 | 不变，covered |
  | 几张表要换，第二张换不了 | 以前第一张已经提交 | 所有表在一个事务里换，covered |

- 持久化的旧数据：
  - 以前已经放弃过的，运行记录与日志都没有了，框架认不出来，要从备份恢复。
  - 停在半路、还没有放弃的，日志里没有「类型没有变」的记号，一律按换过处理：`setup` 与放弃都拒绝，续跑照旧。这样的库升级之后应用会起不来，要先把迁移做完。
- red-first 证明：@RED93@
- 最小 schema 复现（下游报告时必填）：不适用（检查第一批时查出）。
- 依赖缺陷（仅 C2）：不适用。
