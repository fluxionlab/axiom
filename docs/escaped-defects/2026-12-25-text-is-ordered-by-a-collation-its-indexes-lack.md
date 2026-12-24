# Text was ordered by a collation that its indexes did not have, so PostgreSQL read whole tables

```escaped-defect
issue: #23
tier: lightweight
mechanism: ddl-generation
module: storage, migration
lanes: pg
status: closed
fix-commit: bb2384dc882c365f4b00c0af68cbabc54c65caba
```

登记表里的编号是 OOS-106（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。结果一直是对的，慢的是查询：文字列的范围、排序、按 id 翻页写着 `COLLATE "C"`，索引与主键却是库的默认规则，不是 C 时用不上。只在索引上写 `"C"` 会让相等的查询用不上索引（用 `EXPLAIN` 试过），所以规则写在列上。默认规则的列与 `"C"` 的列比较时，默认那一侧的索引也用不上，所以新旧列不能混着用：规则是 PostgreSQL 上我们的文字列全部明写 `"C"`，框架自己的表也一样，只有一处定义（`src/storage/text_collation.mbt`）。

第一次修（`8a4b3149`）只管新建的列，核对目录时只比类型，旧列不报。第二次（上面的提交）补上：`setup`、只接上库的 `attach` 与补基线一次列全不符的列并给出语句；`diff` 把它列成一步，由迁移改。不符与否看库里实际的列，不看清单。第三次（`25f6b6950d0ffcebd2804e6d282cf8d582153463`）收窄范围：自定义类型的列，类型是应用写的，由应用负责，不建成 `"C"`，不核对，也不改；这种列在两种库上的次序可能不同，写在升级说明第 8 节。

- 回归测试：`src/text_index_collation_test.mbt` 的 `a query of text by its order uses the index (PostgreSQL)`、`a column that a migration adds is ordered by its index (PostgreSQL)` 与下面两个；`src/migration/text_collation_wbtest.mbt`（新装、旧库的每个入口、经迁移改、改到一半中断）
- red-first（`escape-proof.sh`，连 PostgreSQL，native 与 js 都是 `red [test-failure]`）：
  - 新建的列：上面两个测试，参照 `7c54ace9`，计划是整表扫描。
  - 已建的库：`a database whose columns have the collation of the database is not attached to in silence (PostgreSQL)`、`a migration gives the columns that are there the collation of text (PostgreSQL)`，参照 `e7106123`（第二次修之前）：三种接上库的办法都不报错；迁移之后列不变，计划仍是整表扫描。
