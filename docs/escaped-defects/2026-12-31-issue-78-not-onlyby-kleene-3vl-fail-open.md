# `PolicyExpr::OnlyBy` 用 2VL `IS NOT NULL` / `FALSE` 编译导致 `Not(OnlyBy)` Kleene 3VL fail-open 与引擎重复写者漂移

```escaped-defect
issue: #78
tier: full
mechanism: admission-policy
module: sql_compiler, engine
lanes: contract, pg
status: closed
fix-commit: 29d865a6547b48c7f17f2bbc2046aa3ecafc5f9d
```

同机制既有条目：`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md` 在新增本批条目前共命中 41 篇既有条目（含新内核条目 `2026-12-30-issue-65-policy-expr-not-kleene-3vl.md`、`2026-12-30-issue-67-self-ref-subject-erasure.md`、`2026-12-30-issue-68-derived-filter-privacy-flow.md`），归入 `#78` 策略编译单一权威治理。

## Escaped defect

- 症状：在 `29d865a6` 之前，当实体读策略或写侧 `caller_policy` / `OutcomeSpec::Projected` 使用 `PolicyExpr::Not(PolicyExpr::OnlyBy(col))` 时：
  1. 在读查询中传入 `NULL` 凭据、省略可选凭据参数或查询未映射该参数且 `caller_id = None` 时，`NOT(OnlyBy(...))` 意外求值为 `TRUE`（fail-open），返回本应被拒绝的全部 3 行受保护记录；
  2. 在写侧 `OutcomeSpec::Projected` 中省略 `OnlyBy` 参数时，`bind_outcome_policy_params` 仍将其绑定为 `SqlValue::Null`，配合 `compile_policy_expr_sql` 的 2VL 包裹导致 `NOT(OnlyBy)` 同样放行整行；
  3. `src/engine/dispatch.mbt` 中存在独立的第二写者 `compile_policy_sql`（仅服务于 `enforce_caller_policy_in_tx`）与 `bind_outcome_policy_params`，与 `src/sql_compiler/query_sql.mbt` 的 `compile_policy_expr_sql` 并行维护且语义漂移。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `e4e1d5815aaf5b2c3c04841b202299d658844b8b` 的 `src/sql_compiler/query_sql.mbt:2011-2020` 中，`PolicyExpr::OnlyBy(col)` 在已绑定槽位时输出 `"((\{slot}) IS NOT NULL AND \{qual_col(table_alias, col)} = \{slot})"`，在未绑定/未映射槽位时输出 `"FALSE"`；外层 `PolicyExpr::Not` 施加 `(NOT (...))` 后，`NOT (FALSE)` 直接翻转为 `TRUE`。
  - 在修复前父提交 `e4e1d581` 上单文件覆盖 `src/engine/m02_s1_policy_3vl_test.mbt` 运行 PostgreSQL 18 回归测试（`native` 与 `js` 结果完全一致）：
    - `m02_s1_01_read_not_onlyby_3vl_fail_closed` 在 `access_token = Null` + `caller_id = None` 时失败：`FAILED: 3 != 0`（返回全部 3 行）；
    - `m02_s1_02_write_caller_policy_and_projected_not_onlyby_3vl_fail_closed` 在 `OutcomeSpec::Projected` 下失败：`FAILED: 1 != 0`（对未提供凭据的调用者返回受保护行）。
- 层：`sql_compiler`（`src/sql_compiler/query_sql.mbt` `compile_policy_expr_sql`）与 `engine`（`src/engine/dispatch.mbt` `enforce_caller_policy_in_tx` / `OutcomeSpec::Projected`、`src/engine/set_pushdown.mbt` `ParamBinder::bind_policy_expr_params`）。
- 根因（机制，而不是看得见的失败）：
  1. `compile_policy_expr_sql` 把 `PolicyExpr::OnlyBy(col)` 按 2VL 短路编译（`($slot) IS NOT NULL AND col = $slot`，缺失/未映射时返回 `"FALSE"`），破坏了 Kleene 三值逻辑：在 SQL 中 `col = NULL` 本身即求值为 `UNKNOWN`（顶层 `WHERE` / `IS TRUE` 仍 fail-closed），多余的 `IS NOT NULL` 与 `"FALSE"` 兜底仅把 `UNKNOWN` 折叠成 `FALSE`，一经外层 `PolicyExpr::Not` 取反即变成 `TRUE`（fail-open）；
  2. `src/engine/dispatch.mbt` 未复用 `sql_compiler` 的单一权威编译器，保留了内联副本 `compile_policy_sql` 与手工 `bind_outcome_policy_params`（对缺失 `OnlyBy` 参数强行绑定 `SqlValue::Null` 而非留空槽位）。
  - 修复（`29d865a6`）：将 `compile_policy_expr_sql` 提升为 `pub fn` 作为全仓唯一策略 SQL 编译器，使 `PolicyExpr::OnlyBy(col)` 严格输出 `(\{qual_col} = \{slot})`（缺失/未映射输出 `"NULL::boolean"`）；在 `src/engine/set_pushdown.mbt` 抽取单一 `ParamBinder::bind_policy_expr_params`（缺失 `OnlyBy` 参数不绑定槽位，由 `compile_policy_expr_sql` 产出 `NULL::boolean`），并彻底删除 `src/engine/dispatch.mbt` 中的重复 `compile_policy_sql` 与 `bind_outcome_policy_params`。
- 最近的现有测试（路径）：
  - `src/sql_compiler/issue_64_65_66_sql_test.mbt`（`issue_65_sql`）
  - `src/engine/issue_64_65_66_pg_test.mbt`（`issue_65_pg`）
  - `src/engine/def_c40_regression_test.mbt`（`def_c40_04`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `e4e1d581` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/sql_compiler -f '*issue_65_sql*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*issue_65_pg*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*def_c40_04*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度（叠加第二写者漂移）。
- 类别依据：`issue_65_sql` / `issue_65_pg` 仅验证了 `PolicyExpr::Not(Predicate(...))` 的 Kleene 3VL，`def_c40_04` 仅验证了正向 `PolicyMode::OnlyBy` 与 `Allow` 析取，从未覆盖 `PolicyExpr::Not(PolicyExpr::OnlyBy(...))` 在绑定 `NULL`、省略参数、未映射参数、可空列以及写侧 `caller_policy` / `OutcomeSpec::Projected` 上的组合维度。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/sql_compiler/m02_s1_policy_expr_sql_test.mbt`（`m02_s1_sql`，`native` / `js` / `wasm-gc`）：直接针对唯一公开入口 `@sql_compiler.compile_policy_expr_sql` 覆盖 `OnlyBy` 与 `Not(OnlyBy)` 的已绑定、缺失、严格未映射、别名映射、空表别名与嵌套 `Has` 六种组合。
  - `src/engine/m02_s1_policy_3vl_test.mbt`（`m02_s1_01_read_not_onlyby_3vl_fail_closed`、`m02_s1_02_write_caller_policy_and_projected_not_onlyby_3vl_fail_closed`，PG 18 `native` + `js`）：端到端验证读侧查询与写侧 `caller_policy`（单/多 guard `CASE`）+ `OutcomeSpec::Projected` 的 `Not(OnlyBy)` fail-closed 与正向对照。
- 类别普查（修复后；全仓 `PolicyExpr::OnlyBy` 编译与求值入口 / 第二写者普查）：

  | 位置 | 角色 | `PolicyExpr::OnlyBy` 缺失/`NULL` 语义 | 状态 |
  |---|---|---|---|
  | `src/sql_compiler/query_sql.mbt` (`compile_policy_expr_sql`) | 全仓唯一策略 SQL 编译器（读 `WHERE`、`LEFT JOIN ON`、`VisibleOr`、`RelFilter`、写 `caller_policy`/`caller_guards`、`OutcomeSpec::Projected`） | 已绑定 `(col = slot)`（`NULL` 传参自然产 `UNKNOWN`）；未绑定/未映射产 `NULL::boolean` | covered（`m02_s1_sql` + `m02_s1_01/02`） |
  | `src/engine/dispatch.mbt`（原内联 `compile_policy_sql` & `bind_outcome_policy_params`） | 原写侧第二写者 | 已彻底删除，统一经 `ParamBinder::bind_policy_expr_params` + `@sql_compiler.compile_policy_expr_sql` | covered（0 残留副本，`m02_s1_02`） |
  | `src/engine/set_pushdown.mbt` (`ParamBinder::bind_policy_expr_params`) | 写侧参数绑定器 | 缺失 `OnlyBy` 参数跳过绑定，交由 `compile_policy_expr_sql` 产出 `NULL::boolean` | covered（`m02_s1_02`） |
  | `src/engine/query.mbt` (`eval_policy_branch_for_caller_pre_sql`) | Q12 pre-SQL 预检 | 返回 `TriIndeterminate`（交由 SQL 层 3VL 判定，不提前误放行） | covered（`m02_s1_01`） |

- red-first 证明（修复后；命令与结果）：
  - 说明：直接运行 `bash scripts/escape-proof.sh engine e4e1d581 '*m02_s1_01*'` 会因工作树后续提交新增的公开接口（`GroupGateMode`、`allow_external_receipt` 等）覆盖整包 84 个测试文件而报 `ESCAPE-PROOF: red [compile-failure]`；按协议在 `e4e1d581` 独立分离检出上仅覆盖只使用既有公开接口的黑盒测试文件 `src/engine/m02_s1_policy_3vl_test.mbt` 取得真实 `test-failure`：
  - 修复前 `e4e1d581` 单文件覆盖 `src/engine/m02_s1_policy_3vl_test.mbt`：
    - `moon test --target native ./src/engine -f '*m02_s1_0*'` → `m02_s1_01` `FAILED: 3 != 0`、`m02_s1_02` `FAILED: 1 != 0`，`Total tests: 2, passed: 0, failed: 2.`（exit `2`，`red [test-failure]`）
    - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/engine -f '*m02_s1_0*'` → `Total tests: 2, passed: 0, failed: 2.`（exit `2`，`red [test-failure]`）
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target native engine HEAD '*m02_s1_0[12]*'` → `Total tests: 2, passed: 2, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target js engine HEAD '*m02_s1_0[12]*'` → `Total tests: 2, passed: 2, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> sql_compiler HEAD '*m02_s1_sql:*'` → 三目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 内部架构与随机差分前置审查发现）。
- 依赖缺陷（仅 C2）：不适用。
