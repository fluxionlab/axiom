# Expr::JsonObject 漏挂 3VL join witness 且 Expr::IfElse 未在 WHEN (cs) 前对 w_cond fail-closed

```escaped-defect
issue: #64
tier: full
mechanism: sql-pushdown
module: sql_compiler
lanes: contract, pg
status: closed
fix-commit: c7fd9ff290e3b57fc4409d1f6c28e3ce096f79c4
```

同机制既有条目：`grep -l 'mechanism: sql-pushdown' docs/escaped-defects/*.md` 命中 2 条（`2026-12-23-foreign-key-hosts-taken-from-other-inputs.md`、`2026-12-25-a-long-condition-ends-the-process.md`），将在 PR 描述中点出。

## Escaped defect

- 症状：
  1. 在 `compile_query_expr_3vl_sql`（`src/sql_compiler/query_sql.mbt`）中，`Expr::JsonObject(fields)` 编译为裸 `jsonb_build_object(...)`，未用 `wrap_join_witness_3vl` 包裹。当字段子表达式引用被 target read policy 隐藏或缺失的 `QueryJoinHop`（`JoinCol`）时，PG `jsonb_build_object('t', NULL)` 返回非 NULL 的 `'{"t": null}'::jsonb`，导致 `Eq(JsonObject([("t", JoinCol("r", "secret_tag"))]), JsonObject([("t", LitNull)]))`、`Neq(...)` 误判为 `TRUE`/`FALSE` 而非 3VL `UNKNOWN (NULL)`，并在 `computed_projections` 中返回 `{"t": null}` 而非 `NULL`。
  2. `Expr::IfElse(cond, then_expr, else_expr)` 编译为 `CASE WHEN (cs) THEN (ts) WHEN ((NOT (cs)) OR (w_cond)) THEN (es) ELSE NULL END`，未在 `WHEN (cs)` 前拦截 `w_cond` 为 `FALSE` 的情况；当 `cond` 含非 NULL 包装器时可绕过 `w_cond` 落入 `then_expr` 或 `else_expr`，泄漏 1-bit 策略/存在性信号。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在 `59d3dc40` 上运行 `bash scripts/escape-proof.sh engine 59d3dc40 'issue_64*'`：
    `Eq(JsonObject([("t", JoinCol("r", "secret_tag"))]), JsonObject([("t", LitNull)]))` 返回 `["o1_local_no_c", "o2_rem_no_c", "o3_rem_hid", "o4_rem_vis_null"]`，而非仅返回可见 NULL 行 `["o4_rem_vis_null"]`（缺失 hop `o1`/`o2` 与策略隐藏 hop `o3_rem_hid` 全部泄漏）。
  - 在 `59d3dc40` 上 `issue_64_sql` 断言 `CASE WHEN ("c"."id" IS NOT NULL AND "r"."id" IS NOT NULL) THEN (jsonb_build_object(` 失败。
- 层：`sql_compiler`（`src/sql_compiler/query_sql.mbt` 的 `compile_query_expr_3vl_sql`）。
- 根因（机制，而不是看得见的失败）：
  - Phase 3 (`eddf1b58`) 引入 `Expr::JsonObject` 时，`build_branch_aware_join_witness_sql` 已包含 `JsonObject` 分支，但 `compile_query_expr_3vl_sql` 的 `JsonObject` 分支漏调 `wrap_join_witness_3vl`；
  - `Expr::IfElse` 在 `compile_query_expr_3vl_sql` 中将 `w_cond` 放在 `WHEN ((NOT (cs)) OR (w_cond))` 的次分支，而非前置 `WHEN ((w_cond) IS NOT TRUE) THEN NULL` 守卫（同时需保留 `w_cond = TRUE` 且 `cs = NULL` 时落入 `ELSE (es)` 的语义，与无 join `IfElse`、`eval.mbt` 及 `o5_rem_r_null` 保持一致）。
- 最近的现有测试（路径）：
  - `src/sql_compiler/phase3_f01_f05_f09_test.mbt`（`phase3_f09_sql`）
  - `src/engine/phase3_f01_f05_f09_pg_test.mbt`（`phase3_f09_pg`）
  - `src/engine/phase4_s22_r3_d01_d02_d04_d05_pg_test.mbt`（`phase4_s22_r3_d01_pg`）
- 逃逸证明（escape-proof 命令与结果）：
  - `bash scripts/escape-proof.sh sql_compiler 59d3dc40 'phase3_f09_sql*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh engine 59d3dc40 'phase4_s22_r3_d01_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 逃逸类别与子类：B2 缺实例（同时 `phase3_f09_pg` 存在 A6 夹具漂移：`inv_d` 在缺失 `jr` hop 下断言了未包裹的 `{"ref_label":null}`）。
- 类别依据：`R3-D-01` 普查了 `InParam`/`NotInParam`/`IsNull`/`IsNotNull`/`Coalesce`/`Min`/`Max`/`StartsWith`，唯独遗漏了非 NULL 包装器 `Expr::JsonObject` 以及 `IfElse` `w_cond=FALSE` 遇非 NULL `cond` 的情形；同时更新 `phase3_f09_pg` 中 `inv_d` 的漂移夹具为 3VL `SqlValue::Null`。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/sql_compiler/issue_64_65_66_sql_test.mbt`（`issue_64_sql`，native / js / wasm-gc）：校验 `JsonObject` 的直接/分支感知/无 join 三种 SQL 输出与 `IfElse` 前置 `((w_cond) IS NOT TRUE) THEN NULL`。
  - `src/engine/issue_64_65_66_pg_test.mbt`（`issue_64_pg`，PG 18.7 native + js）：校验策略隐藏与缺失 2-hop join 下的 `Eq`/`Neq(JsonObject, ...)`、`IfElse(..., true, true)`、可见 NULL 行 `IfElse`、以及 `computed_projections` 中直接/分支/`VisibleOr` `JsonObject`。
  - `src/engine/phase3_f01_f05_f09_pg_test.mbt`：修正 `inv_d` 缺失 hop 的 A6 漂移预期为 `SqlValue::Null`。
- 类别普查（修复后；B 类全量 `Expr` 变体普查 `compile_query_expr_3vl_sql`）：

  | `Expr` 变体 | 是否非 NULL 包装器 | 3VL witness 机制 | 状态 |
  |---|---|---|---|
  | `LitInt`/`LitDecimal`/`LitString`/`LitBool`/`LitNull`/`TargetCol`/`CauseCol`/`Param`/`ArgField`/`TargetPk`/`TargetVersion`/`CausePk`/`CallerId`/`NowMs` | 否（无 join） | 无须包裹 | covered |
  | `EntityCol` | 否 | 读查询编译期禁止（`DEF-C41-01`） | covered |
  | `JoinCol` | 否（叶节点） | 全祖先链 `wrap_join_witness_3vl` | covered |
  | `Unary(Not)` | 否（`NOT NULL = NULL`） | 委托子节点（`#66`） | covered |
  | `Unary(Neg/Abs/Substring)` | 否（严格透传 NULL） | 委托子节点 | covered |
  | `Unary(IsNull/IsNotNull)` | 是 | `build_branch_aware_join_witness_sql`（显式 `JoinCol(col="id")` 例外） | covered |
  | `Binary(And/Or)` | 否（Kleene 3VL） | 委托子节点（Kleene 吸收） | covered |
  | `Binary(Eq/Neq/Lt/Lte/Gt/Gte/Add/Sub/Mul/Div/Mod)` | 否（严格透传 NULL） | 委托子节点 | covered |
  | `Binary(Coalesce/Min/Max)` | 是 | `build_branch_aware_join_witness_sql` | covered |
  | `IfElse` | 是（`cond` 决定分支） | 前置 `WHEN ((w_cond) IS NOT TRUE) THEN NULL`，分支独立 witness（`#64`） | covered |
  | `VisibleOr` | 是（投影故意回退，过滤需保护） | 过滤上下文挂 `build_branch_aware_join_witness_sql(col_expr)` | covered |
  | `RoundDiv` | 否（`_a IS NULL OR _b IS NULL THEN NULL`） | 委托子节点 | covered |
  | `JsonObject` | 是（`jsonb_build_object` 永不返回 NULL） | `build_branch_aware_join_witness_sql`（`#64`） | covered |
  | `InParam`/`NotInParam`/`StartsWith` | 是（空数组 `= ANY`/`<> ALL` 非 NULL） | `build_branch_aware_join_witness_sql` | covered |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh sql_compiler 59d3dc40 'issue_64*'` → `ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh engine 59d3dc40 'issue_64*'` → `ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> sql_compiler HEAD 'issue_64*'` → `ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target <native|js> engine HEAD 'issue_64*'` → `ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（Round-4 内部对抗审计发现）。
- 依赖缺陷（仅 C2）：不适用。
