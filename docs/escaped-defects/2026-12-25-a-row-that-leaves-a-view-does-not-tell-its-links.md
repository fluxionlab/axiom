# A row that left a view did not tell what it was linked to, and stayed counted

```escaped-defect
issue: #23
tier: full
mechanism: plan-inference
module: core
lanes: facade-e2e, pg
status: closed
fix-commit: 281469f6b5edc687425bc3a8fc0b55588c87a62f
```

登记表里的编号是 OOS-114（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

## Escaped defect

- 症状：关系的一端声明在视图上，一对一或多对一，外键在视图的基表里。来源的一行离开视图时，对面那一侧的 `Count`、`Summation` 不减；回来时又加一次。此后一直是错的，没有报错。
- 证据：`src/count_of_links_from_a_view_test.mbt` 在 `c3e3e64b` 上失败：1、离开后仍是 1、回来后是 2，应为 1、0、1。多对多与一对多是对的。
- 层：core（`CompiledSchemaPlan` 第 3 遍，更新时要读旧行的哪些列）。
- 根因：第 3 遍为聚合要用的列找宿主时，按「宿主有没有这一列」过滤。外键列登记在宿主的基表上，而关系声明在视图上，视图的已知列里没有它，于是被滤掉。更新的旧行没有外键，离开事件说不出原来连着谁。同一张表上另有声明要读这一列时，旧行里才碰巧有它。
- 最近的现有测试：`src/computations/agg_differential_oracle_test.mbt` 的 `Aggregation Differential Full-Recompute Oracle Sweeper…on SQLite`。里面有端点是视图的关系，但要么视图在没有外键的一端，要么是多对多。应负责的 lane：fuzz、contract。
- 逃逸证明：`bash scripts/escape-proof.sh src/computations 7c54ace975467484f9965fb524c2738222b195c8 'Aggregation Differential Full-Recompute Oracle Sweeper*on SQLite'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：对照全量重算的机制正常，缺「外键在视图那一端」。
- 修复：已知列里补上每个内联外键的宿主与列（`inline_fk_map`），关系声明在视图上时宿主也认得它。
- 要补的覆盖：`src/count_of_links_from_a_view_test.mbt`，根包黑盒，两库。维度是四种基数 × 视图的基是不是合并的输入；步骤是连上、离开、回来，核对 `Count` 与 `Summation`。
- 类别普查（修复后）：第 3 遍凡是记一列都先查同一份已知列（`add_live_old_col`），外键补进这一份，经过它的都覆盖到。端点是实体的原来就对；端点是视图、视图的基是合并的输入，由测试覆盖。关系声明在合并实体或它的视图上的，当时以为也覆盖到了，其实没有，另记为 OOS-139（`2026-12-25-a-row-of-a-merged-entity-does-not-tell-its-links.md`）。直接读这种关系仍交回已离开视图的连接，是另一条，登记为 OOS-105。
- red-first 证明：修复前的参照是合入的 `7c54ace9`，在 `e9f5ab83`（并入 `6a3a44e2` 之前）的树上取；更新的测试树用到后来的接口，换到这个参照上编不过。native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`。

  | 命令（`bash scripts/escape-proof.sh --target <native\|js>` 之后） | 修复前失败 |
  |---|---|
  | `src 7c54ace975467484f9965fb524c2738222b195c8 'a record that leaves the view a relation is declared on is no longer counted (SQLite)'` | 来源离开视图后，`Count` 与 `Summation` 不减 |
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
