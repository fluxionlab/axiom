# Text was ordered by a collation that its indexes did not have, so PostgreSQL read whole tables

```escaped-defect
issue: #23
tier: lightweight
mechanism: ddl-generation
module: storage, migration
lanes: pg
status: closed
fix-commit: 8a4b3149cae98b16159699b4d4318c6c71d73fc8
```

登记表里的编号是 OOS-106（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。结果一直是对的，慢的是查询：文字列的范围、排序、按 id 翻页写着 `COLLATE "C"`，索引与主键却是库的默认规则，不是 C 时用不上。只在索引上写 `"C"` 会让相等的查询用不上索引（用 `EXPLAIN` 试过），所以规则写在列上。同样的道理，默认规则的列与 `"C"` 的列比较时，默认那一侧的索引用不上：内核没有这样的语句，框架自己的表（仍是默认规则）只与参数或自己比较，实体、连接表之间的联接两边都是新规则（逐条看过拼 SQL 的地方）；从旧版本升上来的库会有，升级说明第 8 节写了要一次改完。`setup` 与迁移核对目录时只比类型，认不出规则不同的旧列，不报。

- 回归测试：`src/text_index_collation_test.mbt` 的 `a query of text by its order uses the index (PostgreSQL)`、`a column that a migration adds is ordered by its index (PostgreSQL)`
- red-first：`escape-proof.sh` 待补（要连 PostgreSQL，还在排队）。去掉修复跑过一次：两个测试都失败，计划是整表扫描。
