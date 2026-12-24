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

登记表里的编号是 OOS-106（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。结果一直是对的，慢的是查询：文字列的范围、排序、按 id 翻页写着 `COLLATE "C"`，索引与主键却是库的默认规则，不是 C 时用不上。只在索引上写 `"C"` 会让相等的查询用不上索引（用 `EXPLAIN` 试过），所以规则写在列上。

- 回归测试：`src/text_index_collation_test.mbt` 的 `a query of text by its order uses the index (PostgreSQL)`、`a column that a migration adds is ordered by its index (PostgreSQL)`
- red-first：@@RED-106@@
