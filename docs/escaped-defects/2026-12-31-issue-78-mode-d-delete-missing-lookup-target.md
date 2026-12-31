# Mode D `compute_fold_entity_scopes` 遗漏 `d.deletes_row` 导致删除行漏载 `Lookup` 目标表并静默错算派生聚合

```escaped-defect
issue: #78
tier: full
mechanism: incremental-derivation
module: engine
lanes: pg, fuzz
status: closed
fix-commit: 3a6925ff16473c201b6d119a4315e0fe94c0be3c
```

同机制既有条目：`grep -l 'mechanism: incremental-derivation' docs/escaped-defects/*.md` 在新增本批条目前共命中 12 篇既有条目（含新内核条目 `2026-12-30-issue-70-kp-delete-zero-ghost-version.md`），归入 `#78` Mode D 快照加载与增量派生闭合治理。

## Escaped defect

- 症状：在 Mode D 折叠执行路径中删除一行包含 `Lookup -> SameRowScalar -> 父表 GroupAggregate(Sum)` 派生链的子记录（例如 `amt = 20.00`、`target_bonus = Lookup(t1.bonus = 5.00)`、`eff_amt = 25.00`、`parent.amt_sum = 25.00`）时，事务不报错但发生静默数据错误：删除增量只减去了基础列贡献 `20.00` 而漏减 `Lookup` 贡献 `5.00`，导致删除后父表 `amt_sum` 静默残留错误值 `5.00`（权威值应为 `0.00`）。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `f9ab6f9dd959e497c0e492839f299fb9ea408c2a` 的 `src/engine/set_pushdown.mbt` 中，`compute_needed_fold_entities`（`:6253`）正确处理了 `if d.deletes_row`，而被局部加载路径调用的 `compute_fold_entity_scopes`（`:6542-6550`）只遍历了 `d.w_cols`、`d.fact_init_cols` 与 `d.pure_born || d.key_or_born`，唯独漏掉了 `if d.deletes_row`。
  - 在修复前父提交 `f9ab6f9d` 上以未改动生产代码的最小 Mode D 删除黑盒探针（`Branch(do_del, Delete, Patch([]))` 删除 `amt=20.00, target_bonus=5.00` 的 `p4_itm` 行）实测（`native` 与 `js` 一致）：
    `FAILED: expected p4_par.amt_sum=0.00 after Mode D delete, got Decimal(5.00)`（exit `2`）。
- 层：`engine`（`src/engine/set_pushdown.mbt` `compute_fold_entity_scopes`）。
- 根因（机制，而不是看得见的失败）：`compute_fold_entity_scopes` 作为 `compute_needed_fold_entities` 的局部作用域副本（第二写者），在构造 `scope_written_cols` 时遗漏了 `d.deletes_row` 分支——删除动作的 `d.w_cols` 为空，导致 `scope_written_cols` 不含被删实体的 `"id"` 与非派生列，进而无法沿 `derived_graph` 闭包标出下游 `Lookup`（`target_bonus`）与 `SameRowScalar`（`eff_amt`）进入 `active_derived_cols`，`Lookup` 目标表 `reg_tgt` 未载入初始快照 `s0`，Mode D 求值被删行旧 `eff_amt` 时 `target_bonus` 退化为 `NULL`（`Coalesce(NULL, 0) = 0`），只扣减了 `20.00` 而静默遗留 `5.00`。
  - 修复（`3a6925ff`）：在 `src/engine/set_pushdown.mbt` 的 `compute_fold_entity_scopes` 补齐 `if d.deletes_row` 分支，将被删实体的 `"id"` 与全部非派生列纳入 `scope_written_cols`，与 `compute_needed_fold_entities` 保持严格一致。
- 最近的现有测试（路径）：
  - `src/engine/def_c29_regression_test.mbt`（`def_c29_04`：`KeyedProjection` 净零删除传播到 `Lookup -> SameRowScalar/GroupAggregate`）
  - `src/engine/def_c25_regression_test.mbt`（`def_c25_01`：`SameRowScalar -> GroupAggregate`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `f9ab6f9d` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/engine -f '*def_c29_04*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*def_c25_01*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度（叠加第二写者遗漏）。
- 类别依据：既有测试未覆盖「Mode D 删除分支 + 被删行自身携带 `Lookup -> SameRowScalar -> GroupAggregate` 链 + 局部作用域快照加载」组合，且 `compute_fold_entity_scopes` 与 `compute_needed_fold_entities` 并行维护了同一套受影响列收集逻辑，在补充作用域裁剪优化时遗漏了 `deletes_row` 分支。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`（`m02_s3_02_r05_engine_findings_regression_pg` `del_itm` 段及 100/500 种子随机差分生成器，PG 18 `native` + `js`）：显式验证 `del_itm` 后 `reg_par.amt_sum == 0.00`（而非 `5.00`），并由随机差分生成器在 Mode D 删除 + 跨表派生拓扑下与独立参考裁判逐行逐列对账。
- 类别普查（修复后；`compute_needed_fold_entities` 与 `compute_fold_entity_scopes` 对全部 4 类动作写集入口对照普查）：

  | 动作写集来源（`CompiledTransitionDecl`） | `compute_needed_fold_entities` (`set_pushdown.mbt:6225`) | `compute_fold_entity_scopes` (`set_pushdown.mbt:6455`) | 状态 |
  |---|---|---|---|
  | `d.w_cols`（显式更新列） | 纳入 `written_cols` | 纳入 `scope_written_cols` | covered |
  | `d.fact_init_cols`（诞生初始化列） | 纳入 `written_cols` | 纳入 `scope_written_cols` | covered |
  | `d.pure_born \|\| d.key_or_born`（诞生整行派生） | 纳入 `needed` 与列闭包 | 纳入 `"id"` 至 `scope_written_cols` 并将实体全部派生列纳入 `active_derived_cols` | covered |
  | `d.deletes_row`（行删除移除全列贡献） | 纳入 `"id"` 与全部非派生列至 `written_cols` | 纳入 `"id"` 与全部非派生列至 `scope_written_cols`（本次修复） | covered（`m02_s3_02` + 随机差分） |

- red-first 证明（修复后；命令与结果）：
  - 说明：直接运行 `bash scripts/escape-proof.sh engine f9ab6f9d '*m02_s3_02*'` 会因工作树后续提交新增的公开接口覆盖整包测试而报 `ESCAPE-PROOF: red [compile-failure]`，且在 `f9ab6f9d` 上 `m02_s3_02` 的前两段先触发 `08P01` 与 `42703`。在未改动的修复前父提交 `f9ab6f9d` 独立分离检出上运行强制走 Mode D 删除的最小黑盒探针（`Branch(do_del, Delete, Patch([]))`），并在修复提交 `3a6925ff` 与 `HEAD` 验证全绿：
  - 修复前 `f9ab6f9d`（未改动生产代码，`native` 与 `js` 一致）：
    - `probe_item4_mode_d_delete_lookup_missing_target` → `FAILED: expected p4_par.amt_sum=0.00 after Mode D delete, got Decimal(5.00)`（exit `2`，`red [test-failure]`）
  - 修复提交 `3a6925ff`（同一探针，`native` 与 `js` 一致）：`passed: 1, failed: 0`（green）
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target native engine HEAD '*m02_s3_02_r05_engine_findings_regression_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target js engine HEAD '*m02_s3_02_r05_engine_findings_regression_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` `M-02-S3` 编写 `m02_s3_02` 回归期间捕获）。
- 依赖缺陷（仅 C2）：不适用。
