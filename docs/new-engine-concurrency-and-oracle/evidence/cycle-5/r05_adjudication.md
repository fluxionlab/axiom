# `M-02-S3` (`R-05`) 差分分歧全查裁定记录

在 `M-02-S3` 构建覆盖共识 C 全语法变体的随机 Schema/规则/操作/读查询生成器并实跑 100 / 500 种子双目标差分裁判期间，共捕获并 100% 清零 **6 项分歧**（其中 **3 项为被测引擎/SQL 编译器真实生产缺陷**，**3 项为参考求值器口径对齐修正**）。全部条目均按 GitHub Issue `#63` 定稿八条、Axiom 隐私/策略规范及 PostgreSQL 18 语义逐例裁定、根因修复并回归锁定：

## 一、被测引擎真实生产缺陷（3 项，均已根因修复并锁定回归）

### 1. `PolicyMode::CountOnly` 绕过行级策略 + 未引用参数槽 `08P01` 协议崩溃（`seed=4 step=10`）
- **现象**：当实体同时声明 `Allow(owner == CallerId)` 与 `CountOnly(AllowAll)` 时，`OutcomeSpec::Projected`（及行查询 / `LEFT JOIN` / `rel_filters`）在 PG 18 上触发 `08P01: bind message supplies 3 parameters, but prepared statement "" requires 1`，且 `compile_entity_policies_sql` 将 `CountOnly(AllowAll)` 误判为 `has_unconditional_allow = true`，导致所有 `Allow`/`OnlyBy` 行级策略被静默丢弃（安全绕过）。同理，当实体同时声明带参 `Allow` 与 `Allow(AllowAll)` 时，提前绑定参数槽也会在短路的 `WHERE` 下触发 `08P01`。
- **权威裁定**：按 Axiom Q8/Q9 策略规范，`PolicyMode::CountOnly` 仅授权纯标量 `CountAll` 查询，严禁对返回行的 `OutcomeSpec::Projected`、`SELECT`、`LEFT JOIN`、`rel_filters` 放行；且仅当实体仅有 `CountOnly` 策略而运行行查询时必须 Fail-Closed 返回 `FALSE`。参数槽分配必须与实际发出的 SQL 策略严格同源一致。
- **根因修复**：
  - `src/sql_compiler/query_sql.mbt`：为 `compile_entity_policies_sql` 增加 `is_count_query~ : Bool = false`，仅当 `is_count_query=true` 时才让 `CountOnly` 贡献正向可见性，且无正向放行时 Fail-Closed 输出 `FALSE`；新增单一权威辅助函数 `effective_where_policies` 与 `effective_policies_for_query_slots`，在 `compile_read_query` 中按实际发出的策略（与 `VisibleOr` 需求）精确分配参数槽。
  - `src/engine/dispatch.mbt`：`OutcomeSpec::Projected` 改为经 `@sql_compiler.effective_where_policies(..., is_count_query=false)` 绑定参数并调用 `compile_entity_policies_sql(..., is_count_query=false)`。
- **回归与红绿证据**：`src/sql_compiler/sql_compiler_test.mbt` 新增单测（含 `wasm-gc`）；`src/engine/m02_s3_random_diff_oracle_test.mbt` 新增 `m02_s3_02_r05_engine_findings_regression_pg`；预修基线 `f9ab6f9d` 双目标 `RED (08P01)` vs 当前 `GREEN (1/1 passed)`，日志见 `evidence/cycle-5/r05_engine_fixes_red_green.log`。

### 2. Mode C 内联增量 CTE 漏检 `SameRowScalar` 对 `Lookup` 的传递依赖导致 `42703`（`seed=4 step=24`）
- **现象**：当 `r_parent.amt_sum = GroupAggregate(Sum(r_item.eff_amt))` 且 `r_item.eff_amt = SameRowScalar(Coalesce(amt, 0) + Coalesce(target_bonus, 0))` 依赖 `r_item.target_bonus = Lookup(...)` 时，若修改或删除 `r_item` 而未触碰 `pointer_fk`（`target_id`），Mode C 放行了 `compile_merged_host_multi_ivm_delta_cte`，在 `u`（仅含非派生基础列）上发出 `u."target_bonus"` 导致 PG 报错 `42703: column u.target_bonus does not exist`。
- **权威裁定**：按 `#63` Rule 5 与 Graph 1 语义，内联 `u._old_i`/`u._new_i` 增量 CTE 只能展开纯基础列及**传递闭合仅依赖基础列**的 `SameRowScalar`；凡直接或传递依赖跨表派生列（`Lookup`/`GroupAggregate`/`Extremum`/`KeyedProjection`）的表达式必须安全回退至 Mode D / 后置刷新。
- **根因修复**：`src/engine/set_pushdown.mbt` 中 `expr_safe_for_set_ivm` 改为对 `DerivedDef::SameRowScalar(expr=sub_expr)` 递归检查（同时覆盖 `GroupAggregate` 与 `KeyedProjection`）。
- **回归锁定**：`m02_s3_02_r05_engine_findings_regression_pg` 第 2 段（`upd_itm_amt_only` 与 `del_itm`）及 500 种子偶数种子池全量覆盖。

### 3. Mode D `compute_fold_entity_scopes` 遗漏 `d.deletes_row` 导致删除增量静默错算（`m02_s3_02` 回归捕获）
- **现象**：在 `reg_itm`（含 `Lookup -> SameRowScalar -> reg_par.amt_sum`）上执行 Mode D 删除 `del_itm` 时，`compute_fold_entity_scopes` 未像 `compute_needed_fold_entities` 那样将 `d.deletes_row` 的被删表非派生列纳入 `scope_written_cols`，导致 `active_derived_cols` 与 `full_load_ents` 为空、`Lookup` 目标表 `reg_tgt` 未载入 `s0`，删除增量错减 `20.00` 而非 `25.00`，使 `reg_par.amt_sum` 静默残留错误值 `5.00`（应为 `0.00`）。
- **权威裁定**：按 `#63` Rule 5，删除行移除了该行的全部列贡献，派生受影响闭包与 `s0` 快照加载必须完整覆盖被删行及其传递依赖的 `Lookup` 目标表。
- **根因修复**：`src/engine/set_pushdown.mbt` 中 `compute_fold_entity_scopes` 补齐 `if d.deletes_row` 对 `scope_written_cols` 的填充，与 `compute_needed_fold_entities` 保持严格一致。
- **回归锁定**：`m02_s3_02_r05_engine_findings_regression_pg` 校验 `del_itm` 后 `reg_par.amt_sum == 0.00`，500 种子全量双目标通过。

---

## 二、参考求值器口径对齐修正（3 项，均按权威规范对齐）

1. **`RefOracleDb` 数组参数与 `PolicyExpr::IsLive` / `CALLER_UNAUTHENTICATED` 对齐**（`src/engine/m02_s2_oracle_ref_test.mbt`）：
   - 对齐 `c=4` 验收备忘：`PolicyExpr::IsLive` 改按独立收集的 `fk_targets` 解析 `TargetCol`、按单主体 Fail-Closed 解析 `CallerId`（对齐 `query_sql.mbt:2125-2142`）；
   - `dispatch`/`query` 参数校验增加 `TextArray`/`IntArray` 经 `array_params` 校验（对齐 `query.mbt:980-1043`）；
   - `reverify_caller_in_tx && caller_id is None` 返回 `CALLER_UNAUTHENTICATED`（对齐 `dispatch.mbt:5601`）。
2. **`UnaryOp::Substring` 0-indexed 语义对齐**（`seed=1 step=24`）：
   - 核查 `src/sql_compiler/expr_sql.mbt:404-408`、`query_sql.mbt:1345-1349`、`src/engine/eval.mbt:1420-1435`，确认 Axiom 规范中 `UnaryOp::Substring(start~, length~)` 的 `start` 为 0-indexed；修正 `ref_pg_substring` 从 1-indexed 改为 0-indexed。
3. **3VL `LEFT JOIN` 路径存在见证（`D-07.2` / `DEF-C31-04`）与 `D-10` 依赖列触发精度**（`seed=4 step=15`、`seed=179 step=25`）：
   - 在 `RefEvalCtx::eval_expr` 补齐 `D-07.2` / `DEF-C31-04` 3VL `LEFT JOIN` 存在见证（`JoinCol(alias, non_id)` 在 `IsNull`/`IsNotNull`/`Coalesce`/`Min`/`Max`/`JsonObject`/`InParam`/`NotInParam`/`StartsWith`/过滤上下文 `VisibleOr` 中，当关联跳缺失或被策略隐藏时求值为 `NULL`）；
   - 在 `RefOracleDb::group_has_changed_source_row` 中按 `DerivedColumnDecl` 实际依赖列与本层实际写入列过滤触发条件（避免无过滤 `Extremum` 对无关列更新误报刷新，进一步收紧 `D-10` 未触碰行精确 `_version` 核验）。
