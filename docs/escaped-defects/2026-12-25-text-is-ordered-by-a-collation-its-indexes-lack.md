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

登记表里的编号是 OOS-106（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。结果一直是对的，慢的是查询：文字列的范围、排序、按 id 翻页写着 `COLLATE "C"`，索引与主键却是库的默认规则，不是 C 时用不上。只在索引上写 `"C"` 会让相等的查询用不上索引（用 `EXPLAIN` 试过），所以规则写在列上。默认规则的列与 `"C"` 的列比较时，默认那一侧的索引也用不上，所以新旧列不能混着用：规则是 PostgreSQL 上我们的文字列全部明写 `"C"`，框架自己的表也一样，只有一处定义（`src/storage/text_collation.mbt`）。

第一次修（上面的提交）只管新建的列，核对目录时只比类型，旧列不报。第二个提交补上：`setup`、只接上库的 `attach` 与补基线一次列全不符的列并给出语句；`diff` 把它列成一步，由迁移改。不符与否看库里实际的列，不看清单。

- 回归测试：`src/text_index_collation_test.mbt` 的 `a query of text by its order uses the index (PostgreSQL)`、`a column that a migration adds is ordered by its index (PostgreSQL)`；`src/migration/text_collation_wbtest.mbt`（新装、旧库的每个入口、经迁移改、改到一半中断）
- red-first：已建的库这一半的证明见下一次提交
