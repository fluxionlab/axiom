# 读查询 `VisibleOr` 引用已被兄弟 `Allow(shows_cols, AllowAll)` 无条件授权列时过分配参数槽触发 PostgreSQL `08P01`

```escaped-defect
issue: #78
tier: full
mechanism: sql-pushdown
module: sql_compiler
lanes: contract, pg, fuzz
status: closed
fix-commit: 1e10bf0ed5db01b3fad2067c0af8c5e65d062601
```

同机制既有条目：`grep -l 'mechanism: sql-pushdown' docs/escaped-defects/*.md` 在新增本批（`M-02-S1`）条目前共命中 5 篇既有条目（`2026-12-23-foreign-key-hosts-taken-from-other-inputs.md`、`2026-12-25-a-long-condition-ends-the-process.md`、`2026-12-30-issue-64-json-object-ifelse-3vl-witness.md`、`2026-12-30-issue-66-unary-not-branch-aware-witness.md`、`2026-12-30-issue-73-mode-a-cte-branch-valid-from-states.md`），归入 `#78` 参数化 SQL 槽位分配与生成器 1-to-1 同构治理。

## Escaped defect

- 症状：在 `1e10bf0e` 之前，当实体同时存在限制列集的兄弟 `Allow(shows_cols=[...], AllowAll)`（或 `CountOnly`）与带参数/调用者谓词的另一条 `Allow`/`OnlyBy` 策略时，若读查询中的 `Expr::VisibleOr` 仅引用已被前者无条件授权的列（或被 `forced_false` 短路、或位于 `COUNT(*)` 聚合查询的 `q.filter` 中、或位于 `LEFT JOIN` / `RelExists` / `RelCountCmp` 谓词中），`compile_read_query` 预分配的参数槽位与最终 SQL 实际引用的 `$k` 占位符不一致，在 PostgreSQL 18 上执行直接报错 `08P01: bind message supplies N parameters, but prepared statement "" requires M`（或在 `is_count_query=true` `q.filter` 场景下漏分配参数槽）。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前基线 `59bfd281b526061363c2f0b38a30723fb554e196` 上：
    - `src/sql_compiler/query_sql.mbt:2368-2413`（`effective_policies_for_query_slots`）仅以粗粒度布尔值 `has_visible_or && !is_count_query` 判断，并在 `any_shows_restriction && !any_uncond_full_allow` 时无差别把该实体全部 `Allow`/`OnlyBy` 策略纳入槽位分配，完全忽略 `build_visible_or_conds`（`:2653-2855`，按列循环 `:2743-2855`）对具体列按 `Allow(shows_cols, AllowAll)` 化简为 `"TRUE"`/`excl_parts`（消费 0 个正向策略槽位）的逻辑，且将主表布尔值 `query_has_visible_or` 粗粒度传播到连接表，同时对 `is_count_query=true` 跳过了 `q.filter` 中实际发射的 `VisibleOr` 策略槽位。
  - 在 `59bfd281` 上运行 `bash scripts/escape-proof.sh`：
    - `sql_compiler`: `m01_s1_f02_visible_or_exact_slot_allocation_sql` 失败：`[root_pub_vo] slot mismatch: bindings=1, expected=0, sql_refs=[], sql=WITH "_base" AS (SELECT t."id" AS "id", ((t."pub_col")) AS "v_pub", t."id" AS "_ord_id" FROM "sp_vo_root" AS t WHERE TRUE) SELECT "id", "v_pub" FROM "_base" ORDER BY "_ord_id" COLLATE "C" ASC`（`red [test-failure]`）；
    - `engine`: `m01_s1_f02_visible_or_pg18_and_oracle_parity` 失败：`ConnectionLost(QueryFailed(08P01): bind message supplies 2 parameters, but prepared statement "" requires 1)`（`red [test-failure]`）。
- 层：`sql_compiler`（`src/sql_compiler/query_sql.mbt`）。
- 根因（机制，而不是看得见的失败）：参数槽位预分配器 `effective_policies_for_query_slots` 与列级条件生成器 `build_visible_or_conds` 各自维护了一套不同粒度的“是否需要发射策略谓词”判定逻辑：前者是实体级粗粒度布尔判断，后者是按 `(entity/alias, col)` + 表达式 `forced_false` 短路逐列裁剪后的精确发射，导致两写者发生结构性漂移。
  - 修复（`1e10bf0e`）：
    1. `src/sql_compiler/query_sql.mbt:2291-2772`：新增 `VisibleOrColStatus`（`:2291`）与 `classify_entity_visible_or_cols`（`:2303`，与 `build_visible_or_conds` 保持 1-to-1 同构，精确区分无条件放行、`ExclOnly`、`AlwaysFalse` 与实际触发正向谓词的 `PositivePolicies(pols)`）；新增 `collect_active_visible_or_cols`（`:2427`）与 `collect_active_visible_or_in_witness`（`:2591`，同步镜像 `compile_expr_sql` 的 `forced_false` 短路语义，包括单策略 `Allow(DenyAll)` 产生字面 `"FALSE"` 及多列混合引用）；新增 `effective_policies_for_query_slots_by_cols`（`:2746`），仅合并 `effective_where_policies` 与 `active_visible_or_cols` 实际命中的 `PositivePolicies`；
    2. `src/sql_compiler/query_sql.mbt:3477-3633`（`compile_read_query`）：对根表（含 `q.filter`、`q.computed_projections`、`RelCountCmp.rhs`，且涵盖 `is_count_query=true` 场景）、每个 `LEFT JOIN` 连接别名（`JoinCol`）以及每个 `RelExists`/`RelCountCmp` 谓词（`_rel`）分别按实际活跃列独立计算并分配参数槽位，彻底消除多分配（`08P01`）与少分配（`42P02`）。
- 最近的现有测试（路径）：
  - `src/sql_compiler/sql_compiler_test.mbt`（`m04_s41 sql_compiler`、`m02_s3: compile_entity_policies_sql isolates CountOnly on row queries and effective_where_policies prevents unused slots`）
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`（`m02_s3_01`、`m02_s3_02`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前基线 `59bfd281` 独立检出上运行最近既有测试（完整输出落盘于 `docs/new-engine-semantic-polish/evidence/cycle-3/escape_proof_nearest_59bfd281.log`）：
    - `moon test --target native ./src/sql_compiler -f '*m04_s41 sql_compiler*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/sql_compiler -f '*m02_s3: compile_entity_policies_sql*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `AXIOM_DIFF_SEEDS=5 moon test --target native ./src/engine -f '*m02_s3*'` → `Total tests: 2, passed: 2, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度（叠加槽位分配器与生成器双逻辑漂移）。
- 类别依据：既有 `CountOnly` 与 `VisibleOr` 测试仅覆盖了实体级单一策略或 `Allow(AllowAll)` 全列放行场景，未组合“兄弟 `Allow(shows_cols, AllowAll)` + 带参 `Allow`/`OnlyBy`”在根表 `TargetCol`、`LEFT JOIN` `JoinCol`、`RelExists`/`RelCountCmp` 谓词、多列 `forced_false` 及 `is_count_query=true` `q.filter` 维度上的槽位 1-to-1 精确校验。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/sql_compiler/semantic_polish_f01_f02_test.mbt`（`m01_s1_f02_visible_or_exact_slot_allocation_sql`，`native`/`js`/`wasm-gc`）：以 `assert_sql_slots_exact_1_to_1` 断言 14 组 `VisibleOr` 查询形态的绑定参数列表与最终 SQL `$1..$N` 引用集合严格 1-to-1 相等（覆盖 `TargetCol`、`JoinCol`、`RelExists`/`RelCountCmp`、`CountOnly`、`OnlyToExclude`、嵌套 `VisibleOr`、`forced_false` 及 `is_count_query=true`）。
  - `src/engine/semantic_polish_f02_f05_test.mbt`（`m01_s1_f02_visible_or_pg18_and_oracle_parity`，PG 18 `native` + `js`）：端到端执行 6 组 PG 18 查询（根表兄弟 `Allow(shows_cols, AllowAll)` + `OnlyToExclude`、`Param`-gated `priv_col`、多列 `forced_false`、`COUNT(*)` `q.filter`、`LEFT JOIN` `JoinCol`、`RelExists` 谓词）并与 `RefOracleDb` 对账零 `08P01`/`42P02`。
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`（随 `63053493ef44754976bd012f55796c5ee366933f` 扩展 `f02_vo_sibling` 维度，100 种子 CI / `500+60` 种子双目标终验持续对账）。
- 类别普查（修复后；`compile_read_query` 全查询区域 `VisibleOr` 槽位分配入口普查）：

  | 查询区域与入口 | `src/sql_compiler/query_sql.mbt` 实现 | 槽位与生成 1-to-1 对齐状态 | 状态 |
  |---|---|---|---|
  | 根表 `q.filter` / `q.computed_projections` / `RelCountCmp.rhs`（含 `is_count_query=true`） | `classify_entity_visible_or_cols` (`:3477`) + `collect_active_visible_or_cols` (`:3503, 3516, 3530`) + `effective_policies_for_query_slots_by_cols` (`:3547`) | 仅对实际发射且未被无条件 `AllowAll` / `forced_false` 短路的列分配正向策略槽位 | covered（`m01_s1_f02_*` + `m02_s3` 560 种子） |
  | `LEFT JOIN` 连接表 `JoinCol(alias, col)`（多跳 witness 与 `forced_false` 短路） | `classify_entity_visible_or_cols` (`:3493`) + `collect_active_visible_or_in_witness` (`:2591`) + `effective_policies_for_query_slots_by_cols` (`:3582`) | 每跳别名独立统计实际引用列，不再错误继承根表 `has_visible_or` | covered（`m01_s1_f02_*`） |
  | `RelExists` / `RelCountCmp` 谓词目标表 `_rel` | `classify_entity_visible_or_cols` (`:3613`) + `collect_active_visible_or_cols` (`:3621`) + `effective_policies_for_query_slots_by_cols` (`:3633`) | 仅分配 `_rel` 谓词实际引用的正向策略槽位，保持空 `onlyby_param_map` | covered（`m01_s1_f02_*`） |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`59bfd281`）：
    - `bash scripts/escape-proof.sh --target native sql_compiler 59bfd281 '*m01_s1_f02*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`（`[root_pub_vo] slot mismatch: bindings=1, expected=0, sql_refs=[]`）
    - `bash scripts/escape-proof.sh --target native engine 59bfd281 '*m01_s1_f02*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`（`QueryFailed(08P01): bind message supplies 2 parameters, but prepared statement "" requires 1`）
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> sql_compiler HEAD '*m01_s1_f02*'` → 三目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m01_s1_f02*'` → 双目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 形式化语义终审发现）。
- 依赖缺陷（仅 C2）：不适用。
