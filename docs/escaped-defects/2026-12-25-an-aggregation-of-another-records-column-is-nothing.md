# An aggregation of a column of another record was nothing, and did not say so

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core
lanes: compile, facade-e2e, pg
status: closed
fix-commit: 99d3f7de4c1fb7a2d6536caf153c517cfdf0d45c
```

登记表里的编号是 OOS-142（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。由独立检查查出。

## Escaped defect

- 症状：聚合的 `value_field` 写经过关系的路径，例如 `owner.points`，编译通过。`Summation`、`WeightedSummation`、`Average` 恒为 0，`Min`、`Max`、`LatestBy` 恒为 null；带回调的，`attribute_query` 里这样的值回调看不到。都不报错。
- 证据：`src/core/aggregated_fields_test.mbt` 在 `f7e60650` 上失败，逐种聚合、逐个字段列出放过了哪些。
- 层：core（声明的检查）。
- 根因：聚合只读来源的行，来源是关系时再读两端的行，不再往外走；另一个记录改了，也没有事件告诉它。编译期只查路径的第一段存不存在（求和一类连这个也不查），没有查它是不是一条关系。
- 最近的现有测试：`src/core/condition_places_test.mbt` 的 `what a condition of an aggregation may ask depends on where its links are`，查的是聚合的条件，字段一律写自己的列。应负责的 lane：compile。
- 逃逸证明：`bash scripts/escape-proof.sh src/core f7e60650e1e57529aef0e42847c7b420a070713d 'what a condition of an aggregation may ask depends on where its links are'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺「字段在别的记录上」这一维。
- 修复：`src/core/aggregated_fields.mbt`，每一种聚合的每一个字段都经同一处判断，路径经过关系的拒绝，报 `InvalidComputation`，写明是哪个字段、哪个记录与改法；写的是 id 而外键在这一行上的，提示直接写那个引用。第一段是这一行自己的列的，按 JSON 路径处理，列名是 `source`、`target`、`link` 的也一样；`record.` 前缀运行时总是去掉，所以不在内（`dff2c3e2ca304dc6f46b8c4781a3ab4d15b4ba91`，第一版误拒了前者）。改法是在来源上写一个派生属性，再聚合它。
- 改法证明写得通：`src/value_of_another_record_test.mbt`，两库：那一头的值改了、换了 `owner`、行删除之后，和都跟着变。
- 要补的覆盖：`src/core/aggregated_fields_test.mbt`：每种聚合的每个字段；来源是实体与关系；自己的列、JSON 列里的路径、连接两端自己的列不拒绝。
- 类别普查（修复后）：在 SQLite 上逐格试过 8 种找到行的办法 × 7 种聚合 × 约 22 种路径，修前与修后逐格比：经过关系的路径，修前没有一格算对，现在都拒绝；其余各格没有变。没有变的里面还有三种原来就算错，没有修，写在升级说明第 7.4 节：求和一类写来源没有的属性，恒为 0；写 `record.<列>` 的，那一列改了不跟着变；来源是以外键存储的关系、又带 `property_name` 时，`source.<列>` 恒为 0 或 null。
- 既有测试：没有改。
- red-first 证明：参照是并入 `main` 之后、修复之前的 `f7e60650`。native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`。

  | 命令（`bash scripts/escape-proof.sh --target <native\|js>` 之后） | 修复前失败 |
  |---|---|
  | `src/core f7e60650e1e57529aef0e42847c7b420a070713d 'an aggregation of a column of another record is refused'` | 编译放过 |
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
