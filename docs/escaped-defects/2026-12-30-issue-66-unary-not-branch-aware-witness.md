# UnaryOp::Not 在 3VL 读 SQL 中套用无条件 join witness 破坏 IfElse.cond 与 Coalesce 吸收一致性

```escaped-defect
issue: #66
tier: full
mechanism: sql-pushdown
module: sql_compiler
lanes: contract, pg
status: closed
fix-commit: c7fd9ff290e3b57fc4409d1f6c28e3ce096f79c4
```

同机制既有条目：`grep -l 'mechanism: sql-pushdown' docs/escaped-defects/*.md` 命中 2 条既有条目，将在 PR 描述中点出。

## Escaped defect

- 症状：在 `compile_query_expr_3vl_sql`（`src/sql_compiler/query_sql.mbt:1325`）中，`Expr::Unary(UnaryOp::Not, a)` 在外层套用 `build_unconditional_join_witness_sql(a, ...)`，把 `a` 中所有语法出现的 join alias（包含 `IfElse.cond`、`Coalesce` 右操作数、`And` 可吸收分支）强制提升为外层 `"<alias>"."id" IS NOT NULL` 守卫：
  - `Not(IfElse(And(t.kind = 'remote', r.tag = 'vip'), true, false))` 对 `kind = 'local'` 且可选 FK 为 NULL 的行误删（`NULL`），而等价的 `Eq(IfElse(...), false)` 保留该行（`TRUE`）；
  - `Not(Coalesce(t.local_flag, r.remote_flag))` 对 `local_flag = FALSE` 且 `r` 缺失的行误删，而 `Eq(Coalesce(...), false)` 保留该行。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在 `59d3dc40` 上运行 `bash scripts/escape-proof.sh engine 59d3dc40 'issue_66*'`：
    `e2_not` 返回 `["i7_rem_vis_std_f"]`，而 `e2_eq_false` 返回 `["i1_local_no_ref_f", "i2_local_hid_ref_f", "i3_local_no_ref_t", "i7_rem_vis_std_f"]`（3 条 local 行全部被误删）。
  - 在 `59d3dc40` 上 `issue_66_sql` 捕获到外层 `CASE WHEN ("r"."id" IS NOT NULL) THEN ((NOT (` 提升。
- 层：`sql_compiler`（`src/sql_compiler/query_sql.mbt` 的 `compile_query_expr_3vl_sql`）。
- 根因（机制，而不是看得见的失败）：`R3-D-01`（`66da0e9a`）引入了完整的 `build_branch_aware_join_witness_sql` 并嵌入所有非 NULL 包装子表达式中，但 `UnaryOp::Not` 仍残留旧的 `build_unconditional_join_witness_sql` 外层包装，而非直接委托给 `(NOT ({inner_sql}))`（SQL `NOT (NULL)` 本身即 `NULL`）。
- 最近的现有测试（路径）：
  - `src/sql_compiler/phase3_r2_c06_c07_test.mbt`（`phase3_r2_c06`）
  - `src/engine/phase4_s22_r3_d01_d02_d04_d05_pg_test.mbt`（`phase4_s22_r3_d01_pg`）
  - `src/engine/m02_s23_read_nearest_outcome_test.mbt`（`m02_s23_01`）
- 逃逸证明（escape-proof 命令与结果）：
  - `bash scripts/escape-proof.sh engine 59d3dc40 'phase4_s22_r3_d01_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 逃逸类别与子类：B1 缺维度（同时 `m02_s23_01` 存在 A6 夹具漂移：`Not(And(r.blocked = true, t.active_flag = false))` 在 `active_flag = true` 时按旧无条件 witness 排除了 `o4`/`o5`，与 `R3-D-01` Kleene 吸收及 `Eq(..., false)`/De Morgan 矛盾）。
- 类别依据：已有测试覆盖了 `Not(IfElse(local_cond, false, r.tier='gold'))`（仅 `else_expr` 含 join）和 `NotInParam(Coalesce(...))`，但未覆盖 `Not(IfElse(cond_with_kleene_and_join, ...))` 和 `Not(Coalesce(local_flag, r.remote_flag))` 与 `Eq(..., false)` 的对账；同时更新 `m02_s23_01` 既验证 `active_flag = true` 时的 Kleene 吸收（`o4`/`o5` 保留），又增补 `o4_inactive`/`o5_inactive`（`active_flag = false` 且缺失 1/2-hop）验证 3VL 排除。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/sql_compiler/issue_64_65_66_sql_test.mbt`（`issue_66_sql`，native / js / wasm-gc）：校验 `Not(IfElse(And(...)))` 与 `Not(Coalesce(...))` 不再提升外层无条件 join witness。
  - `src/engine/issue_64_65_66_pg_test.mbt`（`issue_66_pg`，PG 18.7 native + js）：成对验证 5 类表达式下 `Not(e)` 与 `Eq(e, LitBool(false))` 在缺失/隐藏/可见 hop 上完全一致（`IfElse` 分支、`IfElse.cond` Kleene `And`、`Coalesce` 吸收、`JsonObject` 比较、Kleene `And`）。
  - `src/engine/m02_s23_read_nearest_outcome_test.mbt`：更新 `m02_s23_01` 夹具以同时覆盖 Kleene `And` 吸收与非吸收缺失 hop 排除。
- 类别普查（修复后）：
  - 已完成 `compile_query_expr_3vl_sql` 全 24 个 `Expr` 变体普查（详见 `2026-12-30-issue-64-json-object-ifelse-3vl-witness.md`），确认移除 `build_unconditional_join_witness_sql` 及 `collect_unconditional_join_aliases` 后，所有非 NULL 包装子表达式（含 `#64` 修复后的 `JsonObject` 与 `IfElse`）在活跃 join hop 缺失/隐藏时均返回 SQL `NULL`，`NOT (NULL)` 严格保持 3VL `UNKNOWN`。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh sql_compiler 59d3dc40 'issue_66*'` → `ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh engine 59d3dc40 'issue_66*'` → `ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> sql_compiler HEAD 'issue_66*'` → `ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target <native|js> engine HEAD 'issue_66*'` → `ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（Round-4 内部对抗审计发现）。
- 依赖缺陷（仅 C2）：不适用。
