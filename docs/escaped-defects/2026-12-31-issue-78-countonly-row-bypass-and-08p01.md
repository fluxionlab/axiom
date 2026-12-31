# `PolicyMode::CountOnly` 绕过行级策略并因未引用参数槽触发 PostgreSQL `08P01` 协议错误

```escaped-defect
issue: #78
tier: full
mechanism: admission-policy
module: sql_compiler, engine
lanes: contract, pg, fuzz
status: closed
fix-commit: 3a6925ff16473c201b6d119a4315e0fe94c0be3c
```

同机制既有条目：`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md` 在新增本批条目前共命中 41 篇既有条目（含新内核条目 `2026-12-30-issue-65-policy-expr-not-kleene-3vl.md`、`2026-12-30-issue-67-self-ref-subject-erasure.md`、`2026-12-30-issue-68-derived-filter-privacy-flow.md`），归入 `#78` 策略编译与参数槽同源治理。

## Escaped defect

- 症状：当实体同时声明行级策略（如 `Allow(owner_id == CallerId)` 或 `Allow(is_public == true)`）与 `PolicyMode::CountOnly(AllowAll)`（或同时声明带参 `Allow` 与无条件 `Allow(AllowAll)`）时：
  1. **安全绕过**：`compile_entity_policies_sql` 未区分标量 `CountAll` 查询与返回行的查询/投影，将 `CountOnly(AllowAll)` 误判为 `has_unconditional_allow = true`，导致行查询、`LEFT JOIN`、`RelFilter` 与 `OutcomeSpec::Projected` 静默丢弃全部 `Allow` / `OnlyBy` 约束，直接泄漏非授权行；
  2. **协议崩溃（`08P01`）**：由于被丢弃的 `Allow(owner_id == CallerId)` 仍预先分配并绑定了 `$1`/`$2` 参数槽，生成的 SQL 中不再引用该参数槽，PostgreSQL 18 在扩展查询协议下报错 `QueryFailed(08P01): bind message supplies 2 parameters, but prepared statement "" requires 1`。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `f9ab6f9dd959e497c0e492839f299fb9ea408c2a` 的 `src/sql_compiler/query_sql.mbt:2243-2258` 中，`@ontology.PolicyMode::CountOnly` 无条件将谓词推入 `allow_parts` 或直接置 `has_unconditional_allow = true`，且 `compile_read_query`（`:2850-2895`）与 `src/engine/dispatch.mbt:5423-5446`（`OutcomeSpec::Projected`）对全部策略无条件分配/绑定参数槽。
  - 在修复前父提交 `f9ab6f9d` 上复现（`native` 与 `js` 双目标一致）：
    - 覆盖 `3a6925ff` 的 `m02_s3_02_r05_engine_findings_regression_pg`：`ConnectionLost(QueryFailed(08P01): bind message supplies 2 parameters, but prepared statement "" requires 1)`；
    - 无参数对照探针（`Allow(is_public == true)` + `CountOnly(AllowAll)`，写入 `is_public = false` 的私密行后执行行查询 `q_rows`）：`FAILED: 1 != 0`（私密行被直接泄漏返回）。
- 层：`sql_compiler`（`src/sql_compiler/query_sql.mbt`）与 `engine`（`src/engine/dispatch.mbt` `OutcomeSpec::Projected`）。
- 根因（机制，而不是看得见的失败）：
  1. `compile_entity_policies_sql` 缺少 `is_count_query` 语义区分，把仅适用于纯标量 `CountAll` 的 `PolicyMode::CountOnly` 混入行级正向放行逻辑，且在仅剩 `CountOnly` 而无行级放行策略时未 fail-closed 输出 `FALSE`；
  2. 参数槽分配（`compile_read_query` 与 `OutcomeSpec::Projected` 的 `ParamBinder`）与 `WHERE` 子句生成各自遍历策略数组，缺少单一权威过滤函数，导致被 `has_unconditional_allow` 或 `is_count_query=false` 裁剪掉的策略产生孤儿参数槽并触发 PostgreSQL `08P01`。
  - 修复（`3a6925ff`）：在 `src/sql_compiler/query_sql.mbt` 引入单一权威函数 `query_is_scalar_count_all`、`pub fn effective_where_policies(policies, is_count_query~)` 与 `effective_policies_for_query_slots`，为 `compile_entity_policies_sql` 新增 `is_count_query~ : Bool = false`（仅 `is_count_query=true` 时允许 `CountOnly` 贡献正向可见性，若 `has_positive_policy && !has_unconditional_allow && allow_parts.is_empty()` 则 fail-closed 输出 `"FALSE"`）；`compile_read_query` 与 `src/engine/dispatch.mbt` 的 `OutcomeSpec::Projected` 统一通过 `effective_where_policies` / `effective_policies_for_query_slots` 分配/绑定参数槽并传递精确的 `is_count_query`。
- 最近的现有测试（路径）：
  - `src/engine/m04_s41_privacy_erasure_test.mbt`（`m04_s41_03_q7_q8_q9_q10`）
  - `src/engine/def_c40_regression_test.mbt`（`def_c40_03`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `f9ab6f9d` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/engine -f '*m04_s41_03_q7_q8_q9_q10*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*def_c40_03*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度。
- 类别依据：`m04_s41_03_q7_q8_q9_q10` 与 `def_c40_03` 只测试了**单独声明** `CountOnly` 的实体（编译期已拒绝该实体上的行投影/游标与 `CreatedIds`），从未组合测试同一实体上同时并存 `Allow(...)` + `CountOnly(AllowAll)` 或 `Allow(param)` + `Allow(AllowAll)` 在行查询与 `OutcomeSpec::Projected` 下的编译、参数槽与运行期行过滤。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/sql_compiler/sql_compiler_test.mbt`（`m02_s3: compile_entity_policies_sql isolates CountOnly on row queries and effective_where_policies prevents unused slots`，`native` / `js` / `wasm-gc`）：直接验证 `Allow + CountOnly(AllowAll)`、纯 `CountOnly`、以及 `Allow(param) + Allow(AllowAll)` 下 `compile_entity_policies_sql` 与 `effective_where_policies` 的输出与槽位一致性。
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`（`m02_s3_02_r05_engine_findings_regression_pg` 与随机差分生成器，PG 18 `native` + `js`）：端到端验证 `OutcomeSpec::Projected`、行查询、`CountAll` 标量查询及 `Allow + AllowAll` 组合，并由 100/500 种子随机差分持续生成多策略组合与参考裁判对账。
- 类别普查（修复后；全仓 `PolicyMode::CountOnly` 与 `compile_entity_policies_sql` 调用点普查）：

  | 位置 | 角色 | `is_count_query` 与参数槽同源处置 | 状态 |
  |---|---|---|---|
  | `src/sql_compiler/query_sql.mbt` (`compile_read_query` 主表 `WHERE`) | 读查询主表策略 | 经 `query_is_scalar_count_all(q)` 计算 `is_count_query`，槽位经 `effective_policies_for_query_slots` | covered（`sql_compiler_test` + `m02_s3_02` + 随机差分） |
  | `src/sql_compiler/query_sql.mbt` (`compile_read_query` `LEFT JOIN ON`) | 关联跳策略 | 固定 `is_count_query=false`，槽位经 `effective_policies_for_query_slots(..., is_count_query=false)` | covered（随机差分） |
  | `src/sql_compiler/query_sql.mbt` (`compile_rel_filter_sql`) | `RelExists`/`RelCountCmp` 策略 | 固定 `is_count_query=false`，槽位经 `effective_policies_for_query_slots(..., is_count_query=false)` | covered（随机差分） |
  | `src/sql_compiler/query_sql.mbt` (`build_visible_or_conds`) | `Expr::VisibleOr` 策略分支 | 显式忽略 `PolicyMode::CountOnly`（不授列可见性） | covered（`m04_s41` + 随机差分） |
  | `src/engine/dispatch.mbt` (`OutcomeSpec::Projected`) | 写后行投影 | 经 `@sql_compiler.effective_where_policies(..., is_count_query=false)` 绑定参数并传 `is_count_query=false` | covered（`m02_s3_02` + 随机差分） |

- red-first 证明（修复后；命令与结果）：
  - 说明：直接运行 `bash scripts/escape-proof.sh engine f9ab6f9d '*m02_s3_02*'` 会因工作树后续提交新增的公开接口（`GroupGateMode`、`allow_external_receipt`）覆盖整包测试而报 `ESCAPE-PROOF: red [compile-failure]`；按协议在 `f9ab6f9d` 独立分离检出上仅覆盖 `3a6925ff` 的黑盒回归文件（及无参数绕过探针）取得真实 `test-failure`：
  - 修复前 `f9ab6f9d`（`native` 与 `js` 一致）：
    - 覆盖 `3a6925ff` 的 `m02_s2_oracle_ref_test.mbt` + `m02_s3_random_diff_oracle_test.mbt` 运行 `m02_s3_02_r05_engine_findings_regression_pg` → `ConnectionLost(QueryFailed(08P01): bind message supplies 2 parameters, but prepared statement "" requires 1)`，`Total tests: 1, passed: 0, failed: 1.`（exit `2`，`red [test-failure]`）
    - 无参数 `Allow(is_public == true)` + `CountOnly(AllowAll)` 行查询探针 → `FAILED: 1 != 0`（exit `2`，`red [test-failure]`）；同一探针在修复提交 `3a6925ff` 上 `native`/`js` 均通过（`passed: 1, failed: 0`）。
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target native engine HEAD '*m02_s3_02_r05_engine_findings_regression_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target js engine HEAD '*m02_s3_02_r05_engine_findings_regression_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> sql_compiler HEAD '*m02_s3: compile_entity_policies_sql*'` → 三目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 随机差分裁判 `seed=4 step=10` 捕获）。
- 依赖缺陷（仅 C2）：不适用。
