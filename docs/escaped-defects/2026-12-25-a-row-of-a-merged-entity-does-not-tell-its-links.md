# A row of a merged entity that left a view did not tell what it was linked to

```escaped-defect
issue: #23
tier: full
mechanism: plan-inference
module: core
lanes: facade-e2e, pg
status: closed
fix-commit: 0e54c9401c9b5f0e81af9ac750008ff202afff70
```

登记表里的编号是 OOS-139（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。与 OOS-114（`2026-12-25-a-row-that-leaves-a-view-does-not-tell-its-links.md`）是同一种错的另一半：那一次只修好了声明在实体或它的视图上的关系。由独立检查查出。

## Escaped defect

- 症状：关系声明在合并实体或它的视图上，外键在各输入共用的表里，对面聚合的是一个视图。来源的一行离开视图时，对面的值不减；回来时又加一次。十种聚合都是，没有报错。
- 证据：`src/links_of_a_merged_entity_test.mbt` 在 `f7e60650` 上失败，逐例列出每一步的值与应有的值。
- 层：core（`CompiledSchemaPlan` 第 3 遍，更新时要读旧行的哪些列）。
- 根因：两处都漏了合并。登记内联外键时按「宿主归到哪个实体」找表，宿主是合并实体的没有答案，这种关系的外键根本没有登记；登记了的，也只补给宿主自己，而行是按输入的名字写入的。于是输入的已知列里没有外键，旧行不读它，离开事件说不出原来连着谁。
- 最近的现有测试：`src/count_of_links_from_a_view_test.mbt`（OOS-114 的回归测试），关系只声明在实体与视图上；`src/relation_of_merged_entity_test.mbt` 有声明在合并实体上的关系，但同一个 schema 里还有按引用筛选的视图，写之前会读出整行，把这个错盖住。应负责的 lane：facade-e2e。
- 逃逸证明：`bash scripts/escape-proof.sh src f7e60650e1e57529aef0e42847c7b420a070713d 'a record that leaves the view a relation is declared on is no longer counted (SQLite)'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺「关系声明在合并者上」这一维；有这一维的那个测试，同一个 schema 里别的声明使旧行碰巧有外键。
- 修复：第 3 遍自己列出每个外键的宿主（`foreign_key_hosts`），合并实体作宿主的也在内，再把外键补给同一张表的每一个记录。
- 要补的覆盖：`src/links_of_a_merged_entity_test.mbt`，根包黑盒。10 种聚合 × 8 种（关系声明在哪里、聚合哪个视图）× 4 种基数 × 外键的两端，共 640 例（SQLite）；PostgreSQL 上跑计数。每例的 schema 里只有这一个聚合，视图只按自己的列筛选，不会有别的声明替它读旧行。
- 类别普查（修复后）：关系能声明在哪里，只有实体、实体的视图、合并实体、合并实体的视图、合并的输入与输入的视图。前两种由 OOS-114 的测试覆盖，后几种由这里的测试覆盖。没有覆盖、也没有修的：关系声明在合并实体的视图 `OpenPaper` 上，而聚合的是它的输入 `Doc`（不是视图）时，行离开 `OpenPaper` 之后仍然计着；修前修后一样，与 OOS-105 是一类。合并实体上的外键仍没有推断出的索引，结果不受影响，没有改。
- 既有测试：没有改。
- red-first 证明：参照是并入 `main` 之后、修复之前的 `f7e60650`。native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`。

  | 命令（`bash scripts/escape-proof.sh --target <native\|js>` 之后） | 修复前失败 |
  |---|---|
  | `src f7e60650e1e57529aef0e42847c7b420a070713d 'a row that leaves a view takes along its link by a relation of a merged entity (SQLite)'` | 来源离开视图后，对面的聚合不减 |
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
