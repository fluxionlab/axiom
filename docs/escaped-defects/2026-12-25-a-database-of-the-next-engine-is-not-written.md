# 下一代引擎的库，这一代引擎不写

```escaped-defect
issue: #27
tier: capability
mechanism: capability-gap
module: core, runtime, migration
lanes: wbtest, pg
status: closed
fix-commit: d5129475
```

一个库只归一种引擎。库里有名为 `_Engine_` 的表，就是下一代引擎的库：那是它安装时建的第一张表，与别的表在同一个事务里，要么全有，要么全无，所以认一张就够。

- **行为。** 安装、附着（挂不挂迁移引擎都一样）、补基线、比较、核对差异、迁移与它的 `dry_run`，都在读清单、拿锁、建表之前先查这张表，有就报 `Storage(Unsupported(_))`，什么都不写。PostgreSQL 上只看应用自己的 schema，别的 schema 里有不影响。反过来的方向（那一代引擎见到这一代的表就拒绝）由它自己做。
- **新增公开接口。** core：`pub let next_engine_table_name : String`，表名只写在这一处。
- **兼容性。** `_Engine_`（不分大小写）不能再作实体、关系与任务表的表名，编译时报 `ConflictingDeclaration`。
- **覆盖。** `src/migration/a_database_of_the_next_engine_wbtest.mbt`（SQLite 与 PostgreSQL，native 与 js）：先建那张表，库里另有这一代的表或没有，十一种走法逐个拒绝，每次之后库里的表、索引与每一行都没有变；去掉那张表之后照常。表在旁边的 schema 里时，安装、附着、迁移照常。`src/core/table_names_test.mbt`：表名保留。
