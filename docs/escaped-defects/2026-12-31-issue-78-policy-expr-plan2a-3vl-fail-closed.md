# `PolicyExpr` 中 `Not(IsLive*/Has/OnlyToExclude)` 匿名绕过、可空外键读泄漏与 `OnlyToExclude` 写侧漏拒（方案 2A）

```escaped-defect
issue: #78
tier: full
mechanism: admission-policy
module: plan, sql_compiler, engine
lanes: compile, contract, pg, fuzz
status: closed
fix-commit: 7c6e12c1c08d951c336bbab5b9f6ae1492d59048
```

同机制既有条目：`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md` 在新增本批（`M-03-S2`）条目前共命中 43 篇既有条目（含新内核条目 `2026-12-30-issue-65-policy-expr-not-kleene-3vl.md`、`2026-12-30-issue-67-self-ref-subject-erasure.md`、`2026-12-30-issue-68-derived-filter-privacy-flow.md`、`2026-12-31-issue-78-not-onlyby-kleene-3vl-fail-open.md`、`2026-12-31-issue-78-countonly-row-bypass-and-08p01.md`），归入 `#78` 策略 3VL 语义与四写者一致性治理。

## Escaped defect

- 症状：在 `7c6e12c1` 之前，当策略表达式在 `PolicyExpr::Not(...)` 下组合 `IsLive` / `IsLiveEntity` / `Has` / `OnlyToExclude` 时出现三类 Fail-Open 越权与泄漏：
  1. 匿名调用者（`caller_id = None`）在 `Not(IsLive(CallerId))`、`Not(IsLiveEntity(..., CallerId))` 或 `Not(Has("ban_list", user_id == CallerId))` 下均被错误放行（读查询返回受保护行 `["d1"]`、写操作绕过 `caller_policy`）；
  2. 读侧策略 `Not(IsLive(TargetCol("owner_id")))` 在行的可空外键 `owner_id` 为 `NULL` 时，因 `EXISTS (... WHERE id = NULL)` 返回 `FALSE`、`NOT FALSE = TRUE` 而泄漏 `NULL` 外键行 `a_null_fk`；
  3. `PolicyExpr::OnlyToExclude` 可在 `InteractionDecl.caller_policy`、`InteractionDecl.caller_guards` 及 `PolicyMode::OnlyToExclude` 谓词内通过编译，且在 `compile_policy_expr_sql` 与 Q12 pre-SQL 中兜底为 2VL `"FALSE"` / `TriFalse`，被 `Not(...)` 取反后翻转为 `TRUE`（Fail-Open）。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `6854a55f1d76b487bebef8bc48802f73bd6d7d81` 上：
    - `src/plan/query_plan.mbt:1778, 1826` 对 `PolicyMode::OnlyToExclude` 谓词、`inter.caller_policy`、`inter.caller_guards` 均未调用 `policy_expr_contains_only_to_exclude`；
    - `src/sql_compiler/query_sql.mbt:1957` `compile_is_live_exists_sql` 直接输出裸 `EXISTS (SELECT 1 FROM ... WHERE _lv."id" = (<subj_sql>) ...)`（无 `IS NULL THEN NULL::boolean` 保护），`:2030` 将 `PolicyExpr::OnlyToExclude` 编译为 `"FALSE"`，`:2112` 将 `PolicyExpr::Has` 编译为无匿名保护的裸 `EXISTS (...)`，且 `IsLive` 异常兜底分支返回 `"FALSE"`；
    - `src/engine/query.mbt:1190, 1196` `eval_policy_branch_for_caller_pre_sql` 将 `OnlyToExclude` 求值为 `TriFalse` 且未对匿名 `IsLive*`/`Has` 输出 `TriUnknown`；`src/engine/m02_s2_oracle_ref_test.mbt:1838` `RefEvalCtx::eval_policy_expr` 存在同源 2VL 折叠。
  - 在 `6854a55f` 上运行 `bash scripts/escape-proof.sh`：
    - `plan`: `m02_s1_plan_2a_only_to_exclude` 失败 `FAILED: false is not true`（`red [test-failure]`）；
    - `sql_compiler`: `m02_s1_sql` 与 `m02_s1_sql_plan2a` 2/2 失败（实际产出裸 `EXISTS (...)` 无 `CASE WHEN ... IS NULL THEN NULL::boolean` 包裹，`red [test-failure]`）；
    - `engine`（`native` + `js`）: `m02_s1_plan2a_01` 失败 `["d1"] != []`（匿名放行）、`m02_s1_plan2a_02` 失败 `["a_erased", "a_null_fk"] != ["a_erased"]`（可空 FK 泄漏）、`m02_s1_plan2a_03` 失败 `["dd1"] != []`（3/3 `red [test-failure]`）。
- 层：`plan`（`src/plan/query_plan.mbt`）、`sql_compiler`（`src/sql_compiler/query_sql.mbt`）与 `engine`（`src/engine/query.mbt` 及参考裁判 `src/engine/m02_s2_oracle_ref_test.mbt`）。
- 根因（机制，而不是看得见的失败）：SQL `EXISTS (...)` 是严格二值（2VL）量词，当关联键（`CallerId` 或可空 `TargetCol`）为 `NULL` 时，内部 `=` 求值为 `UNKNOWN` 被 `EXISTS` 折叠为 `FALSE`；再经 `PolicyExpr::Not` 取反即翻转为 `TRUE`（Fail-Open）。同时，若粗暴改用 `NOT IN` 语义（严格 Kleene $\bigvee$）会引入「空值投毒」，使目标表内任意一条无关的 `NULL` 脏行锁死正常已登录用户；而 `PolicyExpr::OnlyToExclude` 作为排除语义标记未在所有写/读入口静态封口且兜底为 `"FALSE"`。
  - 修复（`7c6e12c1`，方案 2A，四写者全同步）：
    1. `src/plan/query_plan.mbt:1238, 1780-1785, 1834-1839, 1867-1872`（`7c6e12c1`）：在 `PolicyMode::OnlyToExclude`、`inter.caller_policy`、`inter.caller_guards` 全部补充 `policy_expr_contains_only_to_exclude` 静态校验，命中抛 `PlanError::OnlyToExcludeCannotGrantAccess`；
    2. `src/sql_compiler/query_sql.mbt:2006, 2051-2070, 2118, 2200-2214, 2232, 2244`（`7c6e12c1`）：`compile_is_live_exists_sql` 统一包裹 `(CASE WHEN (<subject_id_sql>) IS NULL THEN NULL::boolean ELSE EXISTS (...) END)` 且 `IsLive` 异常兜底改为 `"NULL::boolean"`；`Has(entity, predicate)` 保留抗 `NOT IN` 投毒的 `EXISTS (... WHERE (inner) IS TRUE)`，并通过递归 `policy_expr_references_caller` 在引用调用者身份时编译为 `(CASE WHEN EXISTS (... IS TRUE) THEN TRUE WHEN (<caller_slot>) IS NULL THEN NULL::boolean ELSE FALSE END)`（既保 Kleene `TRUE OR UNKNOWN = TRUE`，又保任意 `Not(Has)` 匿名调用 100% 返回 `NULL::boolean` Fail-Closed 且已登录用户面对目标表 `NULL` 脏行零投毒）；`PolicyExpr::OnlyToExclude` 兜底改为 `"NULL::boolean"`（保持顶层 `PolicyMode::OnlyToExclude` 行排除 `NOT COALESCE(..., FALSE)` 不变）；
    3. `src/engine/query.mbt:1285`（`7c6e12c1`）与 `src/engine/m02_s2_oracle_ref_test.mbt`（`7c6e12c1`）：Q12 pre-SQL 预检与独立参考裁判 `RefEvalCtx::eval_policy_expr` 严格同步以上全部三条方案 2A 语义。
- 最近的现有测试（路径）：
  - `src/plan/plan_test.mbt`（`m04_s41 plan: Q1..Q13`）
  - `src/sql_compiler/m02_s1_policy_expr_sql_test.mbt`（`m02_s1_sql`）
  - `src/engine/m02_s1_policy_3vl_test.mbt`（`m02_s1_01`、`m02_s1_02`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `6854a55f` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/plan -f '*m04_s41 plan: Q1..Q13*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/sql_compiler -f '*m02_s1_sql*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*m02_s1_0*'` → `Total tests: 3, passed: 3, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度（叠加四写者 2VL 折叠）。
- 类别依据：既有测试仅覆盖了 `Not(Predicate)`、`Not(OnlyBy)` 与 `Allow` 模式下顶层 `OnlyToExclude`，从未系统覆盖 `Not(IsLive/IsLiveEntity)` 匿名与可空 FK、`Not(Has(..., CallerId))` 匿名与可空脏行抗投毒、`Has(Or(TRUE, CallerId))` Kleene 析取以及写侧 `caller_policy`/`caller_guards`/`PolicyMode::OnlyToExclude` 嵌套 `OnlyToExclude` 维度。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/plan/m02_s1_plan2a_only_to_exclude_test.mbt`（`native`/`js`/`wasm-gc`）：覆盖 `caller_policy`、`caller_guards`、`PolicyMode::OnlyToExclude` 及 `Not(...)` 嵌套 `PolicyExpr::OnlyToExclude` 的 7 路编译期静态拒绝。
  - `src/sql_compiler/m02_s1_policy_expr_sql_test.mbt`（`m02_s1_sql` + `m02_s1_sql_plan2a`，`native`/`js`/`wasm-gc`）：覆盖 `IsLive`/`IsLiveEntity` NULL 守卫、`Has` 抗投毒 + 调用者守卫与 `OnlyToExclude` 3VL SQL 输出。
  - `src/engine/m02_s1_plan2a_policy_pg_test.mbt`（3 项 PG 18 读写正反回归，`native` + `js`）：覆盖匿名 Fail-Closed、已登录用户面对 `NULL` 脏行零投毒、可空 FK `Not(IsLive)` 零泄漏、Q12 pre-SQL 与 `RefOracleDb` 对齐及 `Has(Or(...))` Kleene 析取。
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`（固定种子 100 / 终验 500 + 样本外 501..550 双目标）：将 `Not(IsLive*/Has)`（含匿名与可空脏行、可空 FK）纳入随机差分生成器持续对账。
- 类别普查（修复后；全仓 `PolicyExpr` 四写者普查）：

  | 写者位置 | 职责 | 方案 2A 闭合状态 | 状态 |
  |---|---|---|---|
  | `src/plan/query_plan.mbt` (`validate_vector_indexes_policies_and_outcomes`) | 静态编译期校验 | 全部 `PolicyMode`、`caller_policy`、`caller_guards` 静态禁止嵌套 `PolicyExpr::OnlyToExclude` | covered（`m02_s1_plan_2a_only_to_exclude`） |
  | `src/sql_compiler/query_sql.mbt` (`compile_policy_expr_sql` / `compile_is_live_exists_sql` / `alloc_policy_slots`) | 唯一策略 SQL 编译器（读 + 写） | `IsLive*` NULL 守卫 + `NULL::boolean` 兜底；`Has` 保留 `EXISTS (... IS TRUE)` 抗投毒并按 `policy_expr_references_caller` 补匿名 `NULL::boolean`；`OnlyToExclude` 返 `NULL::boolean` | covered（`m02_s1_sql*` + `m02_s1_plan2a_*`） |
  | `src/engine/query.mbt` (`eval_policy_branch_for_caller_pre_sql` / `authorize_optional_query_col_pre_sql`) | Q12 pre-SQL 预检 | `OnlyToExclude => TriUnknown`；匿名 `IsLive*` 返 `TriUnknown`；匿名 `Has` 仅当 `inner` 确定不可能为真时返 `TriUnknown`，否则交 SQL | covered（`m02_s1_plan2a_01/03`） |
  | `src/engine/m02_s2_oracle_ref_test.mbt` (`RefEvalCtx::eval_policy_expr`) | 独立内存参考裁判 | 与 SQL 层 100% 同构（`IsLive*` NULL→`TriUnknown`、`Has` 先查证真行再查匿名 `TriUnknown`、`OnlyToExclude`→`TriUnknown`） | covered（`m02_s1_plan2a_01/02/03` + `m02_s3` 550 种子） |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`6854a55f`）：
    - `bash scripts/escape-proof.sh --target <native|wasm-gc> plan 6854a55f '*m02_s1_plan_2a*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target <native|wasm-gc> sql_compiler 6854a55f '*m02_s1_sql*'` → `Total tests: 2, passed: 0, failed: 2. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target <native|js> engine 6854a55f '*m02_s1_plan2a*'` → `Total tests: 3, passed: 0, failed: 3. ESCAPE-PROOF: red [test-failure]`（`["d1"] != []`、`["a_erased", "a_null_fk"] != ["a_erased"]`、`["dd1"] != []`）
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> plan HEAD '*m02_s1_plan_2a*'` → 三目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> sql_compiler HEAD '*m02_s1_sql*'` → 三目标均 `Total tests: 2, passed: 2, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m02_s1_plan2a*'` → 双目标均 `Total tests: 3, passed: 3, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 深度语义安全审查发现）。
- 依赖缺陷（仅 C2）：不适用。
