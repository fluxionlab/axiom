# `PolicyExpr::IsLiveEntity` `(live_col, live_states)` 校验缺口与空状态列表 SQL Fail-Open

```escaped-defect
issue: #78
tier: full
mechanism: admission-policy
module: plan, sql_compiler
lanes: compile, contract
status: closed
fix-commit: 1e10bf0ed5db01b3fad2067c0af8c5e65d062601
```

同机制既有条目：`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md` 在新增本批（`M-02-S1`）条目前共命中 44 篇既有条目（含新内核条目 `2026-12-30-issue-65-policy-expr-not-kleene-3vl.md`、`2026-12-30-issue-67-self-ref-subject-erasure.md`、`2026-12-30-issue-68-derived-filter-privacy-flow.md`、`2026-12-31-issue-78-countonly-row-bypass-and-08p01.md`、`2026-12-31-issue-78-not-onlyby-kleene-3vl-fail-open.md`、`2026-12-31-issue-78-policy-expr-plan2a-3vl-fail-closed.md`），归入 `#78` 策略静态校验与 SQL 3VL Fail-Closed 一致性治理。

## Escaped defect

- 症状：在 `1e10bf0e` 之前，当 `PolicyExpr::IsLiveEntity` 声明不一致的 `(live_col, live_states)` 配对时出现编译期漏拒与 SQL 侧静默 Fail-Open：
  1. 当 `live_col = Some(lc)` 且 `live_states = []`（空允许状态集合）时，`@plan.compile_modules` 静默放行编译；`compile_is_live_exists_sql` 仅在 `live_states.length() > 0` 时追加状态过滤条件，导致空状态列表直接省略状态过滤（SQL 侧放行任意未擦除非存活状态主体，如 `status = "suspended"`），而独立参考裁判 `RefOracleDb` 遍历空数组返回 `TriFalse`（语义完全相反）；
  2. 当 `live_col = None` 且 `live_states` 非空时，`@plan.compile_modules` 同样未静态拒绝，导致声明的 `live_states` 在 SQL 编译期被静默忽略。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前基线 `59bfd281b526061363c2f0b38a30723fb554e196` 上：
    - `src/plan/privacy_flow.mbt:3647-3680`（`validate_is_live_in_policy_expr`）：`Some(lc)` 分支在 `:3676` 仅写 `let _ = live_states`，未拒绝 `live_states.length() == 0`；`None` 分支（`:3678`）未检查 `live_states.length() > 0`；
    - `src/sql_compiler/query_sql.mbt:2045-2072`（`compile_is_live_exists_sql`）：`:2056-2069` 仅在 `if live_states.length() > 0` 时追加 `AND _lv."<lc>" IN (...)`，对 `live_states = []` 省略整个条件；
    - `src/engine/m02_s2_oracle_ref_test.mbt:2022-2034`（`RefEvalCtx::eval_policy_expr`）：`Some(lc)` 分支遍历空 `live_states` 固定返回 `TriFalse`。
  - 在 `59bfd281` 上运行 `bash scripts/escape-proof.sh`：
    - `plan`: `m01_s1_f01_is_live_entity_pairing_plan` 失败：`FAILED: PolicySpec IsLiveEntity(live_col=Some, live_states=[]) must be rejected`（`red [test-failure]`）；
    - `sql_compiler`: `m01_s1_f01_is_live_entity_empty_states_sql` 失败：实际产出 `(CASE WHEN (t."owner_id") IS NULL THEN NULL::boolean ELSE EXISTS (SELECT 1 FROM "user" AS _lv WHERE _lv."id" = (t."owner_id") AND _lv."_erased" = FALSE) END)`，缺失 `AND FALSE`（`red [test-failure]`）。
- 层：`plan`（`src/plan/privacy_flow.mbt`）与 `sql_compiler`（`src/sql_compiler/query_sql.mbt`）。
- 根因（机制，而不是看得见的失败）：`PolicyExpr::IsLiveEntity` 以两个独立可选/列表字段 `(live_col : String?, live_states : ReadOnlyArray[String])` 表示“检查指定状态列属于某组存活态”与“仅检查 `_erased = FALSE`”，但编译期 Q5 校验仅消费了 `live_col` 并在 `:3676` 显式丢弃 `live_states`，未建立两者的配对不变量；下游 SQL 编译器又用 `if live_states.length() > 0` 规避空 `IN ()` 语法错误，无意将数学空集谓词 `col IN ∅`（恒假 `FALSE`）错误化简为省略条件（恒真 `TRUE`），产生 Fail-Open。
  - 修复（`1e10bf0e`）：
    1. `src/plan/privacy_flow.mbt:3649-3654, 3684-3689`（`validate_is_live_in_policy_expr`）：在 `Some(lc)` 且 `live_states.length() == 0` 时，以及 `None` 且 `live_states.length() > 0` 时，统一抛出既有 Q5 错误变体 `PlanError::CallerNamedSubjectLivenessForbidden(context~, reason=...)`，覆盖 `PolicySpec`、`InteractionDecl.caller_policy`、`InteractionDecl.caller_guards` 全部入口且零 `.mbti` 变动；
    2. `src/sql_compiler/query_sql.mbt:2067-2069`（`compile_is_live_exists_sql`）：作为纵深防御，当 `live_col is Some(_)` 且 `live_states.length() == 0` 时在 `EXISTS (...)` 子查询内追加 `" AND FALSE"`，保留外层 `(CASE WHEN (<subject_id_sql>) IS NULL THEN NULL::boolean ELSE EXISTS (...) END)`，使非空主体返回 `FALSE`、`NULL` 主体返回 `NULL::boolean`，与 `RefOracleDb` `TriFalse` / `TriUnknown` 严格一致。
- 最近的现有测试（路径）：
  - `src/plan/plan_test.mbt`（`m04_s41 plan: Q1..Q13`）
  - `src/sql_compiler/m02_s1_policy_expr_sql_test.mbt`（`m02_s1_sql_plan2a`）
  - `src/engine/m02_s1_plan2a_policy_pg_test.mbt`（`m02_s1_plan2a_02`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前基线 `59bfd281` 独立检出上运行最近既有测试（完整输出落盘于 `docs/new-engine-semantic-polish/evidence/cycle-3/escape_proof_nearest_59bfd281.log`）：
    - `moon test --target native ./src/plan -f '*m04_s41 plan: Q1..Q13*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/sql_compiler -f '*m02_s1_sql_plan2a*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*m02_s1_plan2a_02*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有 Q5 与方案 2A 测试仅覆盖了合法配对 `(Some("status"), ["active"])` 与 `(None, [])`，从未测试非法配对 `(Some(lc), [])` 与 `(None, [non-empty])` 在 `PolicySpec`、`caller_policy`、`caller_guards` 及 `compile_is_live_exists_sql` 边界上的行为。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/plan/semantic_polish_f01_f05_test.mbt`（`m01_s1_f01_is_live_entity_pairing_plan`，`native`/`js`/`wasm-gc`）：覆盖 `(Some("status"), [])` 在 `PolicySpec`/`caller_policy`/`caller_guards` 三入口与 `(None, ["active"])` 在 `PolicySpec`/`caller_policy` 入口的编译期拒绝，以及两组合法配对正对照。
  - `src/sql_compiler/semantic_polish_f01_f02_test.mbt`（`m01_s1_f01_is_live_entity_empty_states_sql`，`native`/`js`/`wasm-gc`）：直接检验 `compile_policy_expr_sql` 对 `IsLiveEntity(live_col=Some("status"), live_states=[])` 生成带 `AND FALSE` 且保留 `IS NULL THEN NULL::boolean` 的 SQL，以及合法非空列表与 `live_col=None` 正对照。
- 类别普查（修复后；全仓 `PolicyExpr::IsLiveEntity` 处理入口与构造调用普查）：

  | 位置 | 职责 | `(live_col, live_states)` 闭合状态 | 状态 |
  |---|---|---|---|
  | `src/plan/privacy_flow.mbt` (`validate_is_live_in_policy_expr`) | 全策略/交互 Q5 唯一静态校验入口（由 `src/plan/query_plan.mbt:1799, 1840, 1873` 统一调用覆盖 `PolicySpec`、`caller_policy`、`caller_guards`） | 静态拒绝 `(Some(_), [])` 与 `(None, 非空)` 并返回 `CallerNamedSubjectLivenessForbidden` | covered（`m01_s1_f01_is_live_entity_pairing_plan`） |
  | `src/sql_compiler/query_sql.mbt` (`compile_is_live_exists_sql`) | 读/写统一 `IsLiveEntity` SQL 编译器 | `Some(_)` + `[]` 输出 `AND FALSE`，保留外层 `IS NULL THEN NULL::boolean` 3VL 守卫 | covered（`m01_s1_f01_is_live_entity_empty_states_sql`） |
  | `src/engine/query.mbt` (`eval_policy_branch_for_caller_pre_sql`) | Q12 pre-SQL 预检 | 仅对匿名返回 `TriUnknown`，非匿名一律交 SQL 求值，无 Fail-Open 旁路 | covered（`m02_s1_plan2a_01/02`） |
  | `src/engine/m02_s2_oracle_ref_test.mbt` (`RefEvalCtx::eval_policy_expr`) | 独立内存参考裁判 | `NULL -> TriUnknown`、`Some(lc)` + `[] -> TriFalse`、`None -> TriTrue`，与 SQL 层严格同构 | covered（`m02_s1_plan2a_02` + `m02_s3` 560 种子） |
  | 全仓既有 `IsLiveEntity` 构造点（`59bfd281` `E4b` 扫描 `src/{plan,sql_compiler,engine,v2_comparison_test}`） | 33 处既有构造调用 | `0` 处非法 `(live_col, live_states)` 配对，零误伤 | covered（`evidence/d0/e4_ledger_and_schema_audit.log`） |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`59bfd281`）：
    - `bash scripts/escape-proof.sh --target native plan 59bfd281 '*m01_s1_f01*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target native sql_compiler 59bfd281 '*m01_s1_f01*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> plan HEAD '*m01_s1_f01*'` → 三目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> sql_compiler HEAD '*m01_s1_f01*'` → 三目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 形式化语义终审发现）。
- 依赖缺陷（仅 C2）：不适用。
