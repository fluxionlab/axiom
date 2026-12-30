# PolicyExpr::Not 在读侧 SQL 与 VisibleOr 中用 COALESCE(..., FALSE) 导致 Kleene UNKNOWN fail-open

```escaped-defect
issue: #65
tier: full
mechanism: admission-policy
module: sql_compiler
lanes: contract, pg
status: closed
fix-commit: c7fd9ff290e3b57fc4409d1f6c28e3ce096f79c4
```

同机制既有条目：`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md` 命中多条既有条目，将在 PR 描述中点出。

## Escaped defect

- 症状：在 `compile_policy_expr_sql`（`src/sql_compiler/query_sql.mbt:2186`）中，`PolicyExpr::Not(inner)` 编译为 `(NOT COALESCE(({si}), FALSE))`。当 `inner` 求值为 SQL `NULL`（如 `Predicate(Eq(TargetCol("blocked_caller"), CallerId))` 在匿名调用 `caller_id = None` 或 `blocked_caller IS NULL` 时），`COALESCE(NULL, FALSE)` 把 3VL `UNKNOWN` 转为 `FALSE`，再经 `NOT` 翻转为 `TRUE`（fail-open），导致：
  1. 顶层读策略与嵌套 `And`/`Or`/`Not` 对匿名调用者或 NULL 列放行整行；
  2. `Expr::VisibleOr` 策略条件 `(NOT COALESCE(NULL, FALSE)) IS TRUE` 为真，泄漏受保护列；
  3. 与 `eval_policy_branch_for_caller_pre_sql`（`src/engine/query.mbt:1132`，Q12 pre-SQL）、`PolicyExpr::Predicate(Unary(Not, ...))` 以及写侧门控 `eval_gate_policy_sql`（`src/engine/dispatch.mbt:5805`）三者语义矛盾。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在 `59d3dc40` 上运行 `bash scripts/escape-proof.sh engine 59d3dc40 'issue_65*'`：
    `caller_id = None` 查询受 `PolicyExpr::Not(Predicate(Eq(blocked_caller, CallerId)))` 保护的表返回 `["d1_alice_blk", "d2_bob_blk", "d3_null_blk"]` 而非 `[]`。
  - 在 `59d3dc40` 上运行 `bash scripts/escape-proof.sh sql_compiler 59d3dc40 'issue_65*'`：生成的 SQL 含 `NOT COALESCE((((t."blocked_caller") = ($1::text))), FALSE)`。
- 层：`sql_compiler`（`src/sql_compiler/query_sql.mbt` 的 `compile_policy_expr_sql`）。
- 根因（机制，而不是看得见的失败）：`compile_policy_expr_sql` 把策略组合子 `PolicyExpr::Not` 错按 2VL 补集语义用 `COALESCE(..., FALSE)` 包裹，而非 Kleene 3VL `(NOT ({si}))`；而 `PolicyMode::OnlyToExclude`（`query_sql.mbt:2341, 2540`）才是意图上的补集行隐藏语义。
- 最近的现有测试（路径）：`src/engine/phase4_s22_r3_d01_d02_d04_d05_pg_test.mbt`（`phase4_s22_r3_d05_pg`）。
- 逃逸证明（escape-proof 命令与结果）：
  - `bash scripts/escape-proof.sh engine 59d3dc40 'phase4_s22_r3_d05_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 逃逸类别与子类：B1 缺维度。
- 类别依据：`phase4_s22_r3_d05_pg` 只测试了带 `optional_filters` 的 Q12 pre-SQL 路径（`sql_count == 0` 提前拦截 `caller_id = None`），从未对无 `optional_filters` 的常规读 SQL、`VisibleOr` 策略条件、以及 `NULL` 列值与写侧 gate 做对账。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/sql_compiler/issue_64_65_66_sql_test.mbt`（`issue_65_sql`，native / js / wasm-gc）：验证 `PolicyExpr::Not` 生成 `(NOT (...))` 且无 `COALESCE`，同时验证 `PolicyMode::OnlyToExclude` 保留 `(NOT COALESCE(..., FALSE))` 与 `VisibleOr` 使用 `IS TRUE`。
  - `src/engine/issue_64_65_66_pg_test.mbt`（`issue_65_pg`，PG 18.7 native + js）：端到端覆盖顶层 `PolicyExpr::Not`、`VisibleOr`、复合 `Or(Not(...), ...)` + `OnlyToExclude`，以及与 Q12 pre-SQL 和写侧 `caller_guards` gate 的三方一致对账。
- 类别普查（修复后；全仓 `PolicyExpr::Not` 实现点 / 第二写者普查）：

  | 位置 | 角色 | `PolicyExpr::Not(UNKNOWN)` 语义 | 状态 |
  |---|---|---|---|
  | `src/sql_compiler/query_sql.mbt` (`compile_policy_expr_sql`) | 读 `WHERE`、`LEFT JOIN ON`、`VisibleOr`、`QueryRelFilter`、`OutcomeSpec::Projected` | `(NOT ({si}))` → `NULL`（fail-closed） | covered（本次修复） |
  | `src/engine/query.mbt:1132` (`eval_policy_branch_for_caller_pre_sql`) | Q12 pre-SQL 零 SQL 预检 | `TriUnknown -> TriUnknown`（fail-closed） | covered（对账一致） |
  | `src/engine/dispatch.mbt:5805` (`eval_gate_policy_sql`) | 写侧 `caller_policy`/`caller_guards` 门控 | `(NOT ({sa}))` → `NULL`（fail-closed） | covered（对账一致） |
  | `src/sql_compiler/query_sql.mbt:2341, 2540` (`PolicyMode::OnlyToExclude`) | 补集行隐藏（非 `PolicyExpr::Not`） | `(NOT COALESCE(({ex}), FALSE))`（保持不变） | covered（保留测试） |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh sql_compiler 59d3dc40 'issue_65*'` → `ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh engine 59d3dc40 'issue_65*'` → `ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> sql_compiler HEAD 'issue_65*'` → `ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target <native|js> engine HEAD 'issue_65*'` → `ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（Round-4 内部对抗审计发现）。
- 依赖缺陷（仅 C2）：不适用。
