# 读查询 `VisibleOr` 策略谓词与表达式/聚合投影参数槽位双写者漂移触发 PostgreSQL `08P01`（`F-02` / `F-02b` 单源惰性槽位闭合）

```escaped-defect
issue: #78
tier: full
mechanism: sql-pushdown
module: sql_compiler
lanes: contract, pg, fuzz
status: closed
fix-commit: 3d5efd836fa9febac4444728b344fe2c44701148
```

同机制既有条目：`grep -l 'mechanism: sql-pushdown' docs/escaped-defects/*.md` 共命中 6 篇（含本条目；此前 5 篇为 `2026-12-23-foreign-key-hosts-taken-from-other-inputs.md`、`2026-12-25-a-long-condition-ends-the-process.md`、`2026-12-30-issue-64-json-object-ifelse-3vl-witness.md`、`2026-12-30-issue-66-unary-not-branch-aware-witness.md`、`2026-12-30-issue-73-mode-a-cte-branch-valid-from-states.md`），归入 `#78` 参数化 SQL 槽位分配与生成器 1-to-1 同构治理。

## Escaped defect

- 症状：
  - **第一阶段（`F-02`，修复前基线 `59bfd281b526061363c2f0b38a30723fb554e196` → 提交 `1e10bf0ed5db01b3fad2067c0af8c5e65d062601`）**：当实体同时存在限制列集的兄弟 `Allow(shows_cols=[...], AllowAll)`（或 `CountOnly`）与带参数/调用者谓词的另一条 `Allow`/`OnlyBy` 策略时，若读查询中的 `Expr::VisibleOr` 仅引用已被前者无条件授权的列（或被 `forced_false` 短路、或位于 `COUNT(*)` 聚合查询的 `q.filter` 中、或位于 `LEFT JOIN` / `RelExists` / `RelCountCmp` 谓词中），`compile_read_query` 预分配的参数槽位与最终 SQL 实际引用的 `$k` 占位符不一致，在 PostgreSQL 18 上执行直接报错 `08P01: bind message supplies N parameters, but prepared statement "" requires M`（或在 `is_count_query=true` `q.filter` 场景下漏分配参数槽）。
  - **第二阶段（`F-02b`，修复前基线 `f3abd691241483ac4e3dbff3ccf203ab6b7c0874` → 提交 `3d5efd836fa9febac4444728b344fe2c44701148`）**：在 `1e10bf0e` 闭合了 `VisibleOr` 的**策略谓词槽位**漂移后，`compile_read_query` 中针对**查询表达式自身（`alloc_expr_slots`）**、聚合投影及裁剪子句的独立预分配第二写者仍与实际 SQL 发射路径漂移，继续在 PostgreSQL 18 上触发 `08P01`：
    1. `Expr::VisibleOr(col_expr~, fallback~)` 恒真化简时仅发射 `col_expr` 而完全丢弃 `fallback`，但 `alloc_expr_slots` 无条件递归双分支，当 `fallback` 含 `Param` / `CallerId` / `NowMs` / `InParam` / `NotInParam` 时分配悬空 `$k` 槽位（`VO_INNER_A1` / `VO_INNER_A2`）；
    2. `Expr::VisibleOr` `forced_false` 化简时仅发射 `fallback`（并在 `attach_witnesses && is_filter_context` 时附带 `build_branch_aware_join_witness_sql(col_expr, ...)`），但 `alloc_expr_slots` 无条件递归 `col_expr` 主体，当 `col_expr` 含 `Param` / `CallerId` / `NowMs` / `InParam` / `NotInParam`（含无 join、简单 `JoinCol` 零参 witness、以及 `And`/`Or`/`Coalesce`/`IfElse` 中 `wa == wb`/`wt == we` 折叠分支）时分配悬空 `$k` 槽位（`VO_INNER_B1`）；
    3. `is_group_or_agg_query == true`（`ReadQueryGroupBy`）在 `f3abd691` 仅守卫了 `collect_active_visible_or_cols` 却无守卫地对 `q.computed_projections` 调用 `alloc_expr_slots`（而 `ReadQueryGroupBy` 永不发射 `q.computed_projections`），且 `build_row_projection_clauses` 跳过已被 `seen_out` 占用的重复 `out_alias` 未与槽位分配对齐；
    4. `ReadQueryNearestHnsw` 跳过 `joins_sql`，以及 `compile_policy_expr_sql` 中 `IsLive` 退化 `"NULL::boolean"` 与 `PolicyExpr::Predicate` 在空 `visible_or_conds` 下裁剪内部 `VisibleOr.col_expr` 亦存在独立预分配漂移风险。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - **第一阶段（修复前基线 `59bfd281b526061363c2f0b38a30723fb554e196`）**：
    - `59bfd281:src/sql_compiler/query_sql.mbt:2368-2413`（`effective_policies_for_query_slots`）仅以粗粒度布尔值 `has_visible_or && !is_count_query` 判断，并在 `any_shows_restriction && !any_uncond_full_allow` 时无差别把该实体全部 `Allow`/`OnlyBy` 策略纳入槽位分配，完全忽略 `build_visible_or_conds`（`:2653-2855`，按列循环 `:2743-2855`）对具体列按 `Allow(shows_cols, AllowAll)` 化简为 `"TRUE"`/`excl_parts`（消费 0 个正向策略槽位）的逻辑，且将主表布尔值 `query_has_visible_or` 粗粒度传播到连接表，同时对 `is_count_query=true` 跳过了 `q.filter` 中实际发射的 `VisibleOr` 策略槽位。
    - 在 `59bfd281` 上运行 `bash scripts/escape-proof.sh`：
      - `sql_compiler`: `m01_s1_f02_visible_or_exact_slot_allocation_sql` 失败：`[root_pub_vo] slot mismatch: bindings=1, expected=0, sql_refs=[], sql=WITH "_base" AS (SELECT t."id" AS "id", ((t."pub_col")) AS "v_pub", t."id" AS "_ord_id" FROM "sp_vo_root" AS t WHERE TRUE) SELECT "id", "v_pub" FROM "_base" ORDER BY "_ord_id" COLLATE "C" ASC`（`red [test-failure]`）；
      - `engine`: `m01_s1_f02_visible_or_pg18_and_oracle_parity` 失败：`ConnectionLost(QueryFailed(08P01): bind message supplies 2 parameters, but prepared statement "" requires 1)`（`red [test-failure]`）。
  - **第二阶段（修复前基线 `f3abd691241483ac4e3dbff3ccf203ab6b7c0874`）**：
    - `f3abd691:src/sql_compiler/query_sql.mbt:279-325`（`alloc_expr_slots`，其中 `:311-314` 对 `Expr::VisibleOr(col_expr~, fallback~)` 无条件双分支递归）与 `:1417-1513`（`compile_query_expr_3vl_sql` 的 `VisibleOr`：恒真 `:1445-1446, 1482-1483` 丢弃 `fallback`，`forced_false` `:1480-1481, 1495-1511` 丢弃 `col_expr` 主体并仅在 `attach_witnesses && is_filter_context` 下附加 `build_branch_aware_join_witness_sql`）漂移；
    - `f3abd691:src/sql_compiler/query_sql.mbt:3514-3526` 用 `if !is_group_or_agg_query` 守卫了 `collect_active_visible_or_cols`，但 `:3650-3652` 无守卫执行 `for cp in q.computed_projections { alloc_expr_slots(alloc, cp.1) }`；`:3279-3299`（`build_row_projection_clauses`）跳过已被 `seen_out` 占用的重复 `out_alias`；`:2217-2250`（`compile_policy_expr_sql` `IsLive`）退化 `"NULL::boolean"` 时丢弃 `subject_expr`。
    - 在 `f3abd691` 上运行 `bash scripts/escape-proof.sh`：
      - `sql_compiler`: `m01_s1_f02b_single_source_lazy_slots_sql` 失败：`[f02b_vo_inner_a1] non-contiguous or dangling SQL slots: bindings=1, sql_refs=[], sql=WITH "_base" AS (SELECT t."id" AS "id", ((t."pub_col")) AS "v_a1", (('const_val')) AS "v_a1_lit", t."id" AS "_ord_id" FROM "f02b_root" AS t WHERE TRUE) SELECT "id", "v_a1", "v_a1_lit" FROM "_base" ORDER BY "_ord_id" COLLATE "C" ASC`（`red [test-failure]`）；
      - `engine`: `m01_s1_f02b_visible_or_inner_expr_and_group_slots_pg18` 失败：`ConnectionLost(QueryFailed(08P01): bind message supplies 1 parameters, but prepared statement "" requires 0)`（`red [test-failure]`）。
- 层：`sql_compiler`（`src/sql_compiler/query_sql.mbt`）。
- 根因（机制，而不是看得见的失败）：只读查询长期维持“独立 AST 槽位预分配器（第一阶段 `effective_policies_for_query_slots` / 第二阶段 `alloc_expr_slots`、`alloc_policy_slots`、`collect_active_visible_or_*`）+ 独立 SQL 生成器（`compile_query_expr_3vl_sql`、`build_branch_aware_join_witness_sql`、`compile_policy_expr_sql`、`build_row_projection_clauses`、`compile_read_query`）”双写者架构。由于 SQL 生成器包含逐列策略化简、`forced_false` 短路、`build_branch_aware_join_witness_sql` 字符串等值折叠（`wa == wb` / `wt == we`）、聚合查询跳过 `computed_projections`、`seen_out` 重复别名遮蔽与 `HnswApprox` 跳过 `joins_sql` 等裁剪分支，任何外置预扫描器都会持续产生结构性漂移。
  - **第一阶段修复（`1e10bf0ed5db01b3fad2067c0af8c5e65d062601`）**：
    1. `1e10bf0e:src/sql_compiler/query_sql.mbt:2291-2772`：引入 `VisibleOrColStatus`（`:2291`）、`classify_entity_visible_or_cols`（`:2303`）、`collect_active_visible_or_cols`（`:2427`）、`collect_active_visible_or_in_witness`（`:2591`）与 `effective_policies_for_query_slots_by_cols`（`:2746`），闭合 `VisibleOr` 策略谓词层槽位对齐；
    2. `1e10bf0e:src/sql_compiler/query_sql.mbt:3477-3633`：对根表、各 `LEFT JOIN` 别名与 `RelExists`/`RelCountCmp` 独立按列分类分配策略槽位。
  - **第二阶段根因闭合修复（`3d5efd836fa9febac4444728b344fe2c44701148`）**：彻底删除全部独立预分配第二写者（移除 `alloc_expr_slots`、`alloc_policy_slots`、`collect_active_visible_or_cols`、`collect_active_visible_or_in_witness`、`effective_policies_for_query_slots_by_cols` 与急切全列编译的 `build_visible_or_conds`），在 `src/sql_compiler/query_sql.mbt` 内收敛为**发射即分配（Single-Source Lazy On-Demand Slot Interning）**，公开签名与 `.mbti` 100% 不变、纯值零闭包无 Perceus 引用环：
    1. `3d5efd83:src/sql_compiler/query_sql.mbt:279-311`：新增 `resolve_user_param_slot`（`:279-289`）、`resolve_caller_id_slot`（`:292-300`）、`resolve_now_ms_slot`（`:303-311`），在 `alloc=Some(a)` 时仅于实际写入 SQL 占位符瞬间分配并缓存 `$k`；
    2. `3d5efd83:src/sql_compiler/query_sql.mbt:2909-3244`：保留纯静态列分类 `VisibleOrColStatus`（`:2909`）与 `classify_entity_visible_or_cols`（`:2921-3030`），新增纯值环境 `LazyVisibleOrEntityEnv`（`:3037-3244`，含 `::new` `:3049`、`::peek_status` `:3078`、`::compile_excl_parts` `:3086`、`::resolve_col_cond` `:3119`），实现零槽位静态前瞻分类与按需缓存编译；
    3. `3d5efd83:src/sql_compiler/query_sql.mbt:575-2439`：`compile_query_expr_3vl_sql`（`:1246-2439`）与 `build_branch_aware_join_witness_sql`（`:575-1230`）共用同一 `alloc`：`VisibleOr`（`:1620-1959`）先零槽位静态判定 `forced_false` / `has_conds`，恒真仅编译 `col_expr`（`:1624-1643, 1694-1713`），`forced_false` 仅编译 `fallback`（`:1674-1693`）并在 `attach_witnesses && is_filter_context` 下以同一 `alloc` 调用 `build_branch_aware_join_witness_sql`（`IfElse` `:692-694`、`And` `:754, 774, 794-814`、`Or` `:873, 893, 913-933`、`Coalesce` `:993, 1013-1016` 仅在分支 witness 不等时编译含参子表达式，`wa == wb`/`wt == we` 折叠不产生孤立槽位），非化简 `CASE WHEN`（`:1714-1814`）才经 `resolve_col_cond` 惰性解析列策略并编译双分支；静态 map 回退路径（`:1816-1959`，如 `PolicyExpr::Predicate`）同样先判定裁剪再编译活跃分支；
    4. `3d5efd83:src/sql_compiler/query_sql.mbt:2627-2847, 3291-3445`：`compile_entity_policies_sql_impl`（`:3291-3445`）先从未过滤 `policies` 计算 `has_positive_policy`/`has_unconditional_allow`（`:3306-3325`，确保纯 `CountOnly` 行查询保持 fail-closed `Some("FALSE")`），再仅遍历 `effective_where_policies`（`:3329`）调用 `compile_policy_expr_sql_impl`（`:2627-2847`）；`IsLive`（`:2783-2824`）仅在非 `"NULL::boolean"` 退化分支编译 `subject_expr`/分配 `__caller_id`，`OnlyBy`（`:2656-2679`）与 `Has`（`:2755-2782`）仅在实际嵌入 `$k` 时分配槽位；
    5. `3d5efd83:src/sql_compiler/query_sql.mbt:3483-4547`：`build_left_joins_sql`（`:3483-3531`）、`build_row_projection_clauses`（`:3569-3666`，按 `seen_out` 跳过重复 `out_alias` `:3598-3649`）、`compile_rel_filter_sql`（`:3669-3788`，为 `_rel` 构造独立 `LazyVisibleOrEntityEnv` `:3724`）与 `compile_read_query`（`:3801-4547`）在 5 类 `SqlPlanOp` 分支内严格按实际发射子句分配槽位（`is_hnsw_approx` 跳过 `joins_sql` `:3896-3908`；`ReadQueryGroupBy` `:3971-4132` 提前返回永不调用 `build_row_projection_clauses`）。
- 最近的现有测试（路径）：
  - **第一阶段（`59bfd281`）**：
    - `src/sql_compiler/sql_compiler_test.mbt`（`m04_s41 sql_compiler`、`m02_s3: compile_entity_policies_sql isolates CountOnly on row queries and effective_where_policies prevents unused slots`）
    - `src/engine/m02_s3_random_diff_oracle_test.mbt`（`m02_s3_01`、`m02_s3_02`）
  - **第二阶段（`f3abd691`）**：
    - `src/sql_compiler/semantic_polish_f01_f02_test.mbt`（`m01_s1_f02_visible_or_exact_slot_allocation_sql`）
    - `src/engine/semantic_polish_f02_f05_test.mbt`（`m01_s1_f02_visible_or_pg18_and_oracle_parity`）
    - `src/engine/m02_s3_random_diff_oracle_test.mbt`（`m02_s3_01`、`m02_s3_02`，含 `f02_vo_sibling` 维度）
- 逃逸证明（escape-proof 命令与结果）：
  - **第一阶段（在 `59bfd281` 独立检出上运行最近既有测试，完整输出落盘于 `docs/new-engine-semantic-polish/evidence/cycle-3/escape_proof_nearest_59bfd281.log`）**：
    - `moon test --target native ./src/sql_compiler -f '*m04_s41 sql_compiler*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/sql_compiler -f '*m02_s3: compile_entity_policies_sql*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `AXIOM_DIFF_SEEDS=5 moon test --target native ./src/engine -f '*m02_s3*'` → `Total tests: 2, passed: 2, failed: 0.`（green）
  - **第二阶段（在 `f3abd691241483ac4e3dbff3ccf203ab6b7c0874` 独立检出上运行最近既有测试，完整输出落盘于 `docs/new-engine-f02b-slot-closure/evidence/cycle-2/escape_proof_nearest_f3abd691.log`）**：
    - `moon test --target native ./src/sql_compiler -f '*m01_s1_f02_visible_or_exact_slot_allocation_sql*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*m01_s1_f02_visible_or_pg18_and_oracle_parity*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `AXIOM_DIFF_SEEDS=5 moon test --target native ./src/engine -f '*m02_s3*' -v` → `Total tests: 2, passed: 2, failed: 0.`（`f02_vo_sibling=16`，green）
- 逃逸类别与子类：B1 缺维度（叠加“独立预分配器 vs SQL 生成器”双写者结构漂移）。
- 类别依据：
  - 第一阶段既有 `CountOnly` 与 `VisibleOr` 测试未组合“兄弟 `Allow(shows_cols, AllowAll)` + 带参 `Allow`/`OnlyBy`”在根表 `TargetCol`、`LEFT JOIN` `JoinCol`、`RelExists`/`RelCountCmp`、多列 `forced_false` 及 `is_count_query=true` `q.filter` 上的槽位 1-to-1 校验；
  - 第二阶段 `1e10bf0e` 新增的 `m01_s1_f02_*` 与 `f02_vo_sibling` 随机查询仅在 `VisibleOr` 的**策略谓词**上放参数、而 `VisibleOr` 的 `col_expr`/`fallback` 内部仅为无参裸列/字面量，且未组合 `GROUP BY + computed_projections`、重复 `out_alias` 遮蔽及分支感知 witness 含参/`wa == wb` 折叠维度，故未能拦截 `alloc_expr_slots` 第二写者残留。
- 要补的覆盖（层、推导方法、目标文件）：
  - **第一阶段（`1e10bf0e` / `63053493`）**：
    - `src/sql_compiler/semantic_polish_f01_f02_test.mbt`（`m01_s1_f02_visible_or_exact_slot_allocation_sql`，`native`/`js`/`wasm-gc`）：14 组 `VisibleOr` 策略谓词查询形态的 `$1..$N` 严格 1-to-1 校验；
    - `src/engine/semantic_polish_f02_f05_test.mbt`（`m01_s1_f02_visible_or_pg18_and_oracle_parity`，PG 18 `native` + `js`）：6 组 PG 18 查询与 `RefOracleDb` 对账；
    - `src/engine/m02_s3_random_diff_oracle_test.mbt`：扩展 `f02_vo_sibling` 随机查询维度。
  - **第二阶段（`3d5efd83`）**：
    - `src/sql_compiler/semantic_polish_f01_f02_test.mbt`：新增通用静态不变量校验器 `assert_contiguous_used_slots`（`:103-117`，词法跳过单引号字面量校验 `refs == [1..bindings.length()]`，由 `assert_sql_slots_exact_1_to_1` `:120-132` 复用）及回归测试 `m01_s1_f02b_single_source_lazy_slots_sql`（`:734`，19 组断言覆盖 `VO_INNER_A1`/`VO_INNER_A2`/`VO_INNER_B1` 无 join/简单 join witness/`And`·`Or`·`Coalesce`·`IfElse` 分支感知 witness 含参及 `wa == wb`/`wt == we` 折叠、`NowMs`/`InParam`/`NotInParam`、`ReadQueryGroupBy + computed_projections`、重复 `out_alias` 遮蔽、`ReadQueryNearestExact`/`ReadQueryNearestHnsw`/`ReadQuerySeekCursor`、`PolicyExpr::Predicate` 内嵌 `VisibleOr`、`IsLive` 退化/活跃对照）；
    - `src/engine/m02_s2_oracle_ref_test.mbt`：扩展 `RefOracleDb` 对复合 `VisibleOr(col_expr)` 的递归列可见性求值（`ref_collect_visible_or_refs` `:6010`，`VisibleOr` `:1785-1834`）及行投影 `seen_out` 重复别名去重（`:5938-5985`）；
    - `src/engine/semantic_polish_f02_f05_test.mbt`：新增 `m01_s1_f02b_visible_or_inner_expr_and_group_slots_pg18`（`:987`，PG 18 `native` + `js` 与 `RefOracleDb` 13 组端到端查询全量数值对账）；
    - `src/engine/m02_s3_random_diff_oracle_test.mbt`：新增 `F-02b` 随机查询变体（`VisibleOr` 内嵌 `Param`/`CallerId` 及含参 `computed_projections` 的聚合查询，`:2156-2215`）与覆盖计数断言 `f02b_vo_inner_slot_hits > 0`（`:3708, 3765-3767, 4505, 4567`），在 `AXIOM_DIFF_SEEDS=500` 与 `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60` 双目标终验持续对账。
- 类别普查（修复后；`3d5efd83:src/sql_compiler/query_sql.mbt` 全查询入口单源惰性槽位普查，覆盖 5 种 `SqlPlanOp`、25 个 `@ontology.Expr`、11 个 `@ontology.PolicyExpr`、`build_branch_aware_join_witness_sql` 与全部辅助子句）：

  | 入口类别与权威人口 | `3d5efd83:src/sql_compiler/query_sql.mbt` 单源实现 | 单源惰性槽位对齐状态 | 状态 |
  |---|---|---|---|
  | `SqlPlanOp`（5/5）：`ReadQueryGroupBy` | `compile_read_query` (`:3971-4132`) | 聚合路径提前返回，永不调用 `build_row_projection_clauses` / 不编译 `q.computed_projections`；`optional_eq_filters` 与 `LIMIT`/`OFFSET` 按发射瞬间绑定 | covered（`m01_s1_f02b_*` + `m02_s3` 560 种子） |
  | `SqlPlanOp`（5/5）：`ReadQueryNearestExact` | `compile_read_query` (`:4154-4200`, `:4136-4147`) | 发射 `joins_sql` 与 `build_row_projection_clauses`，再按需绑定 `nearest_vector`/`nearest_limit`/`offset` | covered（`m01_s1_f02b_single_source_lazy_slots_sql`） |
  | `SqlPlanOp`（5/5）：`ReadQueryNearestHnsw` | `compile_read_query` (`:3896-3908`, `:4201-4249`) | `is_hnsw_approx` 跳过 `build_left_joins_sql`（零死 join 策略槽位），按需绑定 `nearest_vector`/`ann_k`/`nearest_limit`/`offset` | covered（`m01_s1_f02b_single_source_lazy_slots_sql`） |
  | `SqlPlanOp`（5/5）：`ReadQuerySeekCursor` | `compile_read_query` (`:4362-4501`) | 仅对实际发射的 `_seek` 分支绑定 `cursor_col`/`cursor_anchor_id`/`limit` | covered（`m01_s1_f02b_single_source_lazy_slots_sql`） |
  | `SqlPlanOp`（5/5）：`ReadQuerySelect` | `compile_read_query` (`:4503-4547`) | 根策略 → `joins_sql` → `q.filter` → `q.rel_filters` → `build_row_projection_clauses` → `optional_eq_filters` → `limit`/`offset` 发射即分配 | covered（`m01_s1_f02_*` + `m01_s1_f02b_*` + `m02_s3` 560 种子） |
  | `@ontology.Expr`（25/25）：含参叶节点 `Param`、`CallerId`、`NowMs` | `compile_query_expr_3vl_sql` (`:1264-1268`) + `resolve_*_slot` (`:279-311`) | 仅在该叶节点被实际编译发射时调用 `QuerySlotAlloc::alloc_*` | covered（`m01_s1_f02b_*`） |
  | `@ontology.Expr`（25/25）：条件裁剪节点 `VisibleOr` | `compile_query_expr_3vl_sql` (`:1620-1959`) + `LazyVisibleOrEntityEnv` (`:3037-3244`) | 先纯静态判定 `forced_false`/`has_conds`：恒真仅编译 `col_expr`；`forced_false` 仅编译 `fallback`（filter 下附加 witness）；非化简才解析活跃列策略并编译双分支；静态 map 路径同构 | covered（`m01_s1_f02_*` + `m01_s1_f02b_*` + `m02_s3` 560 种子） |
  | `@ontology.Expr`（25/25）：递归组合节点 `EntityCol`、`Unary`、`Binary`、`IfElse`、`RoundDiv`、`JsonObject`、`InParam`、`NotInParam`、`StartsWith` | `compile_query_expr_3vl_sql` (`:1269-1619`, `:1960-2428`) | 所有子表达式经同一 `alloc` 递归编译；`InParam`/`NotInParam` 仅在发射 `= ANY($k)` / `<> ALL($k)` 时调用 `resolve_user_param_slot` | covered（`m01_s1_f02b_*` + `m02_s3` 560 种子） |
  | `@ontology.Expr`（25/25）：无参叶节点 `LitInt`、`LitDecimal`、`LitString`、`LitBool`、`LitNull`、`TargetCol`、`CauseCol`、`JoinCol`、`ArgField`、`TargetPk`、`TargetVersion`、`CausePk` | `compile_query_expr_3vl_sql` (`:2174-2181`, `:2429-2438` 委托 `compile_expr_sql`) | 零参数槽位消费，语义与类型推导保持一致 | covered（`sql_compiler` 全包 56 用例） |
  | `build_branch_aware_join_witness_sql` 全分支 | `query_sql.mbt` (`:575-1230`) | 简单 `JoinCol`/严格运算发射零参 `"j"."id" IS NOT NULL`；`IfElse` (`:692-694`)、`And` (`:754-814`)、`Or` (`:873-933`)、`Coalesce` (`:993-1016`) 仅在分支 witness 不等时经同一 `alloc` 递归编译子表达式，`wa == wb`/`wt == we` 折叠零孤立槽位 | covered（`m01_s1_f02b_*`） |
  | `@ontology.PolicyExpr`（11/11）：`AllowAll`、`DenyAll`、`OnlyToExclude`、`Predicate`、`OnlyBy`、`Has`、`IsLive`、`IsLiveEntity`、`And`、`Or`、`Not` | `compile_policy_expr_sql_impl` (`:2627-2847`) | 常量返回零槽位；`Predicate` 透传 `alloc`；`OnlyBy`/`Has` 仅在嵌入 `$k` 时分配；`IsLive` 仅非 `"NULL::boolean"` 退化分支编译 `subject_expr`/分配 `__caller_id`；`IsLiveEntity`/`And`/`Or`/`Not` 透传 `alloc` | covered（`m01_s1_f02b_*` + `sql_compiler` 全包） |
  | 周边子句：`compile_entity_policies_sql_impl`、`build_left_joins_sql`、`build_row_projection_clauses`、`compile_rel_filter_sql` | `query_sql.mbt` (`:3291-3445`, `:3483-3531`, `:3569-3666`, `:3669-3788`) | 先 `effective_where_policies` 过滤再编译；`seen_out` 跳过重复 `out_alias`（`:3598-3649`）不编译也不绑槽；`RelExists`/`RelCountCmp` 为 `_rel` 独立构造 `LazyVisibleOrEntityEnv`（`:3724`） | covered（`m01_s1_f02_*` + `m01_s1_f02b_*`） |

- red-first 证明（修复后；命令与结果）：
  - **第一阶段（`59bfd281 -> 1e10bf0e`）**：
    - 修复前（`59bfd281`）：
      - `bash scripts/escape-proof.sh --target native sql_compiler 59bfd281 '*m01_s1_f02*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`（`[root_pub_vo] slot mismatch: bindings=1, expected=0, sql_refs=[]`）
      - `bash scripts/escape-proof.sh --target native engine 59bfd281 '*m01_s1_f02*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`（`QueryFailed(08P01): bind message supplies 2 parameters, but prepared statement "" requires 1`）
    - 修复后（`1e10bf0e`）：
      - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> sql_compiler HEAD '*m01_s1_f02*'` → 三目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
      - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m01_s1_f02*'` → 双目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
  - **第二阶段（`f3abd691 -> 3d5efd83`）**：
    - 修复前（`f3abd691`）：
      - `bash scripts/escape-proof.sh --target native sql_compiler f3abd691 '*f02b*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`（`[f02b_vo_inner_a1] non-contiguous or dangling SQL slots: bindings=1, sql_refs=[]`）
      - `bash scripts/escape-proof.sh --target native engine f3abd691 '*f02b*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`（`ConnectionLost(QueryFailed(08P01): bind message supplies 1 parameters, but prepared statement "" requires 0)`）
    - 修复后（`3d5efd83` / `HEAD`）：
      - `bash scripts/escape-proof.sh --target <wasm-gc|native|js> sql_compiler HEAD '*f02b*'` → 三目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
      - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*f02b*'` → 双目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 形式化语义终审发现）。
- 依赖缺陷（仅 C2）：不适用。
