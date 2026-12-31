```text
status: 实现中
design-round: 0/3
cycle: 0/2
current-milestone: M-01
milestones: 0/1
risks: 0/3
progress: F02b-未闭环交付项(down): 6
reentries: 0
next-step: M-01-S1（单源惰性槽位修复、assert_contiguous_used_slots、f3abd691 先红后绿、PG 18+RefOracleDb 对账、m02_s3 扩展与受影响包多目标验证）
```

# 新内核只读查询 SQL 表达式参数槽位单源同构闭合（F-02b）设计文档

## 1. 背景与基线

- **起始 Git 基线**：`f3abd691241483ac4e3dbff3ccf203ab6b7c0874`（分支 `main`）。
- **主工作树保留路径（严禁改动或误提交）**：
  - `M docs/agent-project-profile.md`
  - `?? docs/architecture/new-engine-refactor-paradigm-audit.md`
  - `?? docs/new-engine-concurrency-and-oracle/`
  - `?? docs/new-engine-review-closure/`
  - `?? docs/new-engine-semantic-polish/`
  - `?? docs/target-owned-sql-engine/`
- **基线验证结果（`evidence/d0/`）**：
  - 静态架构门禁（`evidence/d0/e1_baseline_and_arch.log`）：`python3 scripts/every-bound-is-needed.py` 耗时 `2s` 通过：`frozen_v2=21/21 zero-diff+zero-untracked, shared_infra=3/3 locked, driver_core_allowlist=OK, text_json_allowlist=OK, new_public_pkgs=4, bounds_verified=5, sql_plan_op_bijection=active(OK)`（`PlanOpTag` 共 `56` 个变体）。
  - 既有测试切片（`evidence/d0/e3_contract_slices.log`）：
    - `moon test --target wasm-gc ./src/sql_compiler`：`55/55` 通过（`1s`）；
    - `moon test --target native ./src/sql_compiler`：`55/55` 通过（`<1s`）；
    - `moon test --target native ./src/engine -f '*m01_s1_f02*'`：`1/1` 通过（`<1s`）；
    - `AXIOM_DIFF_SEEDS=5 moon test --target native ./src/engine -f '*m02_s3_01*'`：`1/1`（`5` 种子 `144` 步，`f02_vo_sibling=16`，耗时 `1s`）。
  - 源码普查事实（`evidence/d0/e2_source_census.log`）：
    1. `src/sql_compiler/query_sql.mbt:279-325`（`alloc_expr_slots`）对 `Expr::VisibleOr(col_expr~, fallback~)`（`:311-314`）无条件双分支递归，而 `compile_query_expr_3vl_sql`（`:1417-1511`）在恒真分支（`:1445-1446`、`:1482-1483`）丢弃 `fallback`，在 `forced_false` 分支（`:1480-1481`）丢弃 `col_expr` 主体（仅当 `attach_witnesses && is_filter_context` 时于 `:1495-1511` 附加 `build_branch_aware_join_witness_sql(col_expr, ...)`）。
    2. 逐行核查 `build_branch_aware_join_witness_sql`（`:634-1105`）确认：对简单 `JoinCol` / 严格运算 / 相同子 witness（`wa == wb` / `wt == we`）输出零参数 `"j"."id" IS NOT NULL`，但在 `IfElse`（`:719`）、`And`（`:764, 779, 797, 809`）、`Or`（`:853, 868, 886, 898`）、`Coalesce`（`:943, 961`）分支 witness 不同时会调用 `compile_query_expr_3vl_sql` 发射真实参数槽位。因此手写第二套 AST 预分配器必然对 `wa == wb` 等局部化简持续漂移。
    3. `compile_read_query` 在 `:3514-3526` 用 `if !is_group_or_agg_query` 守卫了 `collect_active_visible_or_cols`，但 `:3650-3652` 无守卫对 `q.computed_projections` 调用 `alloc_expr_slots`（而 `ReadQueryGroupBy` 分支 `:3789-3940` 完全不发射 `q.computed_projections`，且 `src/plan/query_plan.mbt:2180-2190, 2306` 在非 `CountOnly` 下允许聚合查询携带 `computed_projections`）；同理 `build_row_projection_clauses`（`:3279-3298`）跳过重复 `out_alias`（已被 `seen_out` 占用），`compile_policy_expr_sql` 的 `IsLive`（`:2217-2247`）在退化 `"NULL::boolean"` 时丢弃 `subject_expr`，`PolicyExpr::Predicate`（`:2112`）在空 `visible_or_conds` 下会裁剪内部 `VisibleOr.col_expr`。
    4. `src/engine/m02_s2_oracle_ref_test.mbt:1780-1802` 中 `RefOracleDb` 对 `VisibleOr` 的可见性检查仅匹配裸 `TargetCol` / `JoinCol`，对复合 `col_expr`（如 `VO_INNER_B1` 的 `Binary(Add, TargetCol(...), Param(...))`）抛出 `UnsupportedFeature`。
  - 既有台账基线（`evidence/d0/e4_ledger_slice.log`）：`docs/escaped-defects/2026-12-31-issue-78-visible-or-unconditional-allow-08p01.md` 当前 `status: closed`、`fix-commit: 1e10bf0ed5db01b3fad2067c0af8c5e65d062601`（可解析）、`mechanism: sql-pushdown`、`module: sql_compiler`、`lanes: contract, pg, fuzz`。

## 2. 目标与完成定义

| 目标 / 要求 | 确立方式与证据位置 |
|---|---|
| 核心目标 1 + `REQ-01` | `D-01` 单源惰性按需槽位分配（彻底消除 `compile_read_query` 预分配第二写者，覆盖 5 种 `SqlPlanOp`、25 个 `Expr`、11 个 `PolicyExpr` 与 `build_branch_aware_join_witness_sql` 全分支）+ 契约 `C-01` |
| 核心目标 1 + `REQ-02` | `D-02` 通用不变量断言 `assert_contiguous_used_slots(label, crq)` 覆盖全部新增 `F-02b` 变体与 5 类 `SqlPlanOp` 查询形态 + 契约 `C-01` |
| 核心目标 2 + `REQ-03` | `f3abd691` 上 `bash scripts/escape-proof.sh` 对 `sql_compiler` 与 `engine` 留存真实 `ESCAPE-PROOF: red [test-failure]`（含 `VO_INNER_A1/A2/B1`、简单/分支感知 witness、`NowMs`/`InParam`/`NotInParam`、`GROUP BY + computed_projections`、重复 `out_alias`），修复后三目标 `green` + 契约 `C-02` |
| 核心目标 2 + `REQ-04` | `D-03` PostgreSQL 18 端到端对账 + `RefOracleDb` 复合 `VisibleOr` 支持 + `m02_s3_random_diff_oracle_test.mbt` 新增 `f02b_vo_inner_slot_hits > 0` 覆盖，双目标 `500 + 60` 种子全绿 + 契约 `C-02` |
| 核心目标 3 + `REQ-05` | `D-04` 原位更新 `docs/escaped-defects/2026-12-31-issue-78-visible-or-unconditional-allow-08p01.md`（单篇 100% 逐行全查）+ 契约 `C-03` |
| 核心目标 3 + `REQ-06` + `REQ-07` | 最终提交独立干净克隆上完整 `bash scripts/ci.sh`（0..6 全阶段 exit `0`、`0 #skip`、`frozen_v2=21/21`、`sql_plan_op_bijection=active(OK)`）+ `.mbti` / `scripts/` / 主工作树保留路径零漂移核验 + 契约 `C-01`/`C-03` |

**完成定义**：契约 `C-01`、`C-02`、`C-03` 全部通过，风险 `R-01..R-03` 全部退休，里程碑 `M-01` 经独立验收者判定 `已完成`。

## 3. 决定登记

### D-01：在 `src/sql_compiler/query_sql.mbt` 内实施单源惰性按需槽位分配（彻底消除双写者）

- **结论**：在 `src/sql_compiler/query_sql.mbt` 中，将 `compile_read_query` 的参数槽位分配统一收敛为**发射即分配（Lazy On-Demand Slot Interning）**，彻底移除独立的只读查询预分配第二写者（`alloc_expr_slots`、`alloc_policy_slots`、`collect_active_visible_or_cols`、`collect_active_visible_or_in_witness`、`effective_policies_for_query_slots_by_cols` 与急切全列编译的 `build_visible_or_conds`）：
  1. 保留所有 `pub fn` 公开签名 100% 不变（`compile_read_query`、`compile_entity_policies_sql`、`compile_policy_expr_sql`、`effective_where_policies`、`compile_expr_sql`），零 `.mbti` 变动；
  2. 内部实现 `compile_entity_policies_sql_impl`（先经 `effective_where_policies` 过滤再编译，永不编译被 `has_unconditional_allow` 或 `!is_count_query` 丢弃的策略）、`compile_policy_expr_sql_impl`（`IsLive` 仅在实际嵌入 `s` 的分支编译 `subject_expr`；`OnlyBy` 仅在返回等式时分配；`Has` 仅在嵌入 `WHEN ($k) IS NULL` 时分配 `__caller_id`），两者接收 `alloc~ : QuerySlotAlloc? = None`；
  3. 内部私有值结构 `LazyVisibleOrEntityEnv`（纯值 + 映射，零闭包、零 Perceus 引用环）持有 `classify_entity_visible_or_cols` 产出的纯静态 `VisibleOrColStatus` 与 `excl_policies`；在 `compile_query_expr_3vl_sql` 处理 `Expr::VisibleOr(col_expr~, fallback~)` 时，**先仅用纯状态表判定 `forced_false` 与 `has_conds`（零槽位分配）**：
     - 恒真（无列/无 join，或 `!forced_false && !has_conds`）→ **仅编译 `col_expr`**，永不编译 `fallback`；
     - 恒假（`forced_false`）→ **仅编译 `fallback`**，永不编译 `col_expr` 主体；若 `attach_witnesses && is_filter_context`，以同一 `alloc` 调用 `build_branch_aware_join_witness_sql(col_expr, ...)`，仅对其实际嵌入 SQL 的子表达式分配槽位（`wa == wb` 折叠的两个字符串若相等必然引用完全相同的 `$k` 集合，数学上绝不产生孤立槽位）；
     - 非化简 `CASE WHEN` → 经 `LazyVisibleOrEntityEnv::resolve_col_cond` 惰性编译并缓存活跃列策略，再编译 `col_expr` 与 `fallback`。
  4. `compile_query_expr_3vl_sql` 在 `alloc=Some(a)` 时显式处理全部可分配槽位的 `@ontology.Expr` 节点（`Param`、`CallerId`、`NowMs`、`InParam`、`NotInParam`、`EntityCol`），其余无参叶节点沿用 `compile_expr_sql`；`expr_is_text_with_joins` / `expr_is_decimal_with_joins` 仅在左右子表达式已编译写入 `a.slots` 后调用，类型判定精确且只受活跃分支影响；
  5. `compile_read_query` 按 `where_parts`（根策略 → `q.filter` → `q.rel_filters` → `optional_eq_filters`）→ `joins_sql`（仅非 `HnswApprox` 分支调用）→ `build_row_projection_clauses`（仅 Case 2/3/4 调用，Case 1 `ReadQueryGroupBy` 永不调用，且跳过 `seen_out` 重复 `out_alias`）→ `nearest`/`cursor`/`limit`/`offset` 顺序编译。
- **理由**：任何独立的 AST 预扫描器都与 `compile_query_expr_3vl_sql` / `build_branch_aware_join_witness_sql`（特别是 `wa == wb` / `wt == we` 字符串去重裁剪）构成双写者漂移根因；发射即分配以结构归纳法保证“分配 `$k` ⇔ `$k` 必然出现在最终 SQL 字符串中”，从根本上消灭 `08P01` 与 `42P02`，且净代码更短（单文件 `src/sql_compiler/query_sql.mbt`）。
- **证据位置**：`evidence/d0/e2_source_census.log`；`src/sql_compiler/query_sql.mbt:279-365, 634-1511, 2087-2930, 3226-4369`。
- **被否替代方案**：仅在 `alloc_expr_slots` 中手工镜像 `VisibleOr` 裁剪并加 `if !is_group_or_agg_query`（被否原因：无法无漂移镜像 `build_branch_aware_join_witness_sql` 的 `wa == wb` 折叠、`build_row_projection_clauses` 的 `seen_out` 遮蔽及 `PolicyExpr::Predicate` 内嵌 `VisibleOr`，保留双写者结构债务）。
- **若错了的返工后果**：仅局限于 `M-01-S1` 单文件 `src/sql_compiler/query_sql.mbt` 与对应测试，无跨里程碑接口返工（若与个别既有 `$1/$2` 顺序断言冲突，可通过调整 `compile_read_query` 子句编译顺序在 `M-01-S1` 内消除，见 `R-01`）。

### D-02：通用槽位完备性静态不变量校验器 `assert_contiguous_used_slots`

- **结论**：在 `src/sql_compiler/semantic_polish_f01_f02_test.mbt` 中新增通用断言辅助函数 `assert_contiguous_used_slots(label : String, crq : @sql_compiler.CompiledReadQuery) -> Unit raise Error`（并让 `assert_sql_slots_exact_1_to_1` 复用它）：复用词法跳过单引号字面量（含 `''` 转义）的 `$k` 扫描器，断言对任意 `CompiledReadQuery`，实际引用的 `$k` 集合严格等于 `[1, 2, ..., crq.bindings.length()]`（覆盖“每个 `$i` 至少出现一次”与“不出现 `> bindings.length()` 的 `$k`”）。并在全部 `F-02b` 新增回归及 5 种 `SqlPlanOp`（`ReadQuerySelect`、`ReadQuerySeekCursor`、`ReadQueryGroupBy`、`ReadQueryNearestExact`、`ReadQueryNearestHnsw`）测试上调用。
- **理由**：直接满足核心目标 1 与 `REQ-02`，不依赖调用方手填 `expected_count` 也能捕获任何死槽位或越界槽位。
- **证据位置**：`src/sql_compiler/semantic_polish_f01_f02_test.mbt:31-114`。
- **被否替代方案**：在 `src/sql_compiler` 导出新的 `pub fn` 校验函数（被否原因：违反 `.mbti` 零改动硬红线）。
- **若错了的返工后果**：仅局限于 `src/sql_compiler/*_test.mbt` 测试文件。

### D-03：PG 18 + `RefOracleDb` 全量对账与 `m02_s3` 随机差分扩展

- **结论**：
  1. 在测试裁判 `src/engine/m02_s2_oracle_ref_test.mbt` 中扩展 `Expr::VisibleOr` 的 `col_expr` 可见性判断：递归收集 `col_expr` 内全部 `TargetCol` / `JoinCol` 引用（与 `collect_visible_or_refs` 同构），要求全部引用列均可见（无列引用时恒真）才求值 `col_expr`，否则求值 `fallback`；保持 `filter` 下的 `expr_join_witness_ok` 检查不变。
  2. 在 `src/engine/semantic_polish_f02_f05_test.mbt` 中新增 `m01_s1_f02b_visible_or_inner_expr_and_group_slots_pg18`（PG 18 + `RefOracleDb` 端到端对账），完整覆盖 `VO_INNER_A1`、`VO_INNER_A2`、`VO_INNER_B1`（无 join + 简单 join witness + 分支感知 witness 含参 / `wa == wb`）、`NowMs`/`InParam`/`NotInParam`、`is_group_or_agg_query + computed_projections`（含 `Param` 与 `VisibleOr`）及重复 `out_alias` 遮蔽。
  3. 在 `src/engine/m02_s3_random_diff_oracle_test.mbt` 中为 `r_pdoc` / 聚合随机查询加入 `F-02b` 变体（恒真 `VisibleOr` + 含 `Param`/`CallerId` `fallback`、`forced_false` `VisibleOr` + 含 `Param` 复合 `col_expr`、以及带含参 `computed_projections` 的 `GROUP BY`/聚合查询），新增命中计数 `f02b_vo_inner_slot_hits` 并断言 `> 0`。
- **理由**：保证 `F-02b` 的每一类分支都在真实 PG 18 与独立内存裁判 `RefOracleDb` 上做值级对账，并在 560 种子随机空间中持续回归守护。
- **证据位置**：`evidence/d0/e2_source_census.log`；`src/engine/m02_s2_oracle_ref_test.mbt:1774-1808`；`src/engine/m02_s3_random_diff_oracle_test.mbt:2213-2255, 3606, 4460`。
- **被否替代方案**：对 `VO_INNER_B1` 跳过 `RefOracleDb` 仅手工断言 PG 行值（被否原因：削弱独立裁判对账力度且无法在 `m02_s3` 随机查询中直接运行复合 `col_expr`）。
- **若错了的返工后果**：仅局限于 `src/engine/*_test.mbt`；需注意 `escape-proof.sh` 会覆盖 `*_test.mbt` 到 `f3abd691`，但 `RefOracleDb` 仅依赖既有公开接口，在 `f3abd691` 上编译零问题并让 PG 18 对 `F-02b` 真实报 `08P01`（`red [test-failure]`）。

### D-04：原位更新既有逃逸缺陷台账（单有效 `fix-commit` + 保留原 `1e10bf0e` 历史）

- **结论**：原位更新 `docs/escaped-defects/2026-12-31-issue-78-visible-or-unconditional-allow-08p01.md`：元数据块 `fix-commit` 更新为 `M-01-S1` 的代码修复提交 SHA（保证 `git cat-file -e <sha>^{commit}` 单哈希可解析，符合 `docs/escaped-defects/README.md` 规范），其余元字段保持合法封闭词表（`issue: #78`、`tier: full`、`mechanism: sql-pushdown`、`module: sql_compiler`、`lanes: contract, pg, fuzz`、`status: closed`）；正文保留 `1e10bf0e`（第一阶段：`VisibleOr` 策略谓词槽位）事实与证明，并完整增补 `F-02b`（第二阶段：查询表达式与聚合投影单源惰性槽位闭合）的症状、精确源码行号（由 `git show <fix-commit>:src/sql_compiler/query_sql.mbt | nl -ba` 实取）、全查询入口普查表、逃逸证明与 `f3abd691 -> HEAD` `red-first` 证明。
- **理由**：遵守用户明确要求与 `escaped-defect/SKILL.md` 的单 SHA 可解析约束。
- **证据位置**：`evidence/d0/e4_ledger_slice.log`；`docs/escaped-defects/README.md:10-32`。
- **被否替代方案**：另建一篇独立台账文件（被否原因：用户明确要求更新既有 `2026-12-31-issue-78-visible-or-unconditional-allow-08p01.md`）。
- **若错了的返工后果**：仅涉及单篇 markdown 文档修订，无代码返工。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与分支 | 状态 |
|---|---|---|---|---|
| `R-01` | 惰性槽位分配是否会改变任一既有 `sql_compiler` / `engine` 测试所断言的 `$1/$2` 编号顺序或表达式类型推导（`expr_is_text_with_joins` / `expr_is_decimal_with_joins`） | `D-01` | 排入 `M-01-S1`：全量运行 `sql_compiler`（`wasm-gc`/`native`/`js`）与 `engine`（`native`/`js`）全部既有测试；若个别子句槽位顺序与既有测试断言不一致，按原有逻辑顺序调整 `compile_read_query` 中 `where_parts` / `joins_sql` / `build_row_projection_clauses` 编译顺序即可消除，不弱化任何断言 | 开放 |
| `R-02` | `RefOracleDb` 扩展复合 `VisibleOr(col_expr)` 后，在 `f3abd691` 上执行 `bash scripts/escape-proof.sh --target native engine f3abd691` 是否 100% 编译通过且真实命中 `08P01`（`red [test-failure]` 而非 `compile-failure`） | `D-03` | 排入 `M-01-S1`：先只落盘新增回归测试与 `RefOracleDb` 复合 `VisibleOr` 支持（不动生产代码），立即运行 `escape-proof.sh` 验证 `sql_compiler` 与 `engine` 均为 `red [test-failure]` 且错误为槽位失配 / `08P01`；若 `RefOracleDb` 出现兼容问题则就地修正测试代码直至红灯证据纯净后再改 `query_sql.mbt` | 开放 |
| `R-03` | `m02_s3_random_diff_oracle_test.mbt` 加入 `F-02b` 随机变体后，在 `500 + 60` 种子双目标与干净克隆完整 `bash scripts/ci.sh` 中是否出现隐藏边界回归或超预期时长 | `D-01`、`D-03` | 排入 `M-01-S1`（20 种子快验）与 `M-01-S2`（干净克隆完整 `bash scripts/ci.sh` + `500 + 60` 双目标终验）；若发现新合法 schema 触发静态拒收，按 Task 降级分支 ② 修正生成器使其符合 `query_plan.mbt` 规则；若暴露新真实现缺陷则当步根因闭环 | 开放 |

注：上述 3 条风险均不涉及跨里程碑架构改写、不可逆操作或立项期必须关闭的返工检验条件（单里程碑 `M-01` 内闭环）；立项期已通过 `E1..E4` 核实全部基线事实与源码入口。

## 5. 验收契约

### 契约 C-01（核心目标 1：单源同构零死槽位不变量 & 架构护栏，A 类 + B 类）

- **人口权威来源**：
  - `src/ontology/pkg.generated.mbti`（全部 `25` 个 `Expr` 构造子、`11` 个 `PolicyExpr` 构造子）；
  - `src/sql_compiler/query_sql.mbt`（`compile_read_query` 全部 `5` 种 `SqlPlanOp` 路径与 `build_branch_aware_join_witness_sql` 全分支）；
  - `src/**/pkg.generated.mbti`、`scripts/`、`scripts/every-bound-is-needed.py` 定义的 `21` 个冻结 `v2` 包与 `README.mbt.md`。
- **信任基**：MoonBit 1.0 编译器（`--deny-warn`）、`scripts/must-not-compile.sh`、`scripts/every-bound-is-needed.py`、以及仅词法扫描单引号字面量与 `$k` 词素的 `assert_contiguous_used_slots`。
- **未知即失败**：任一 `$k` 未绑定、任一绑定未在 SQL 中出现、任一 `every-bound-is-needed.py` 检查项非 `OK`、或任一 `.mbti`/冻结 `v2` 文件出现非空 diff 即失败。
- **残余容忍**：`0`（抄自 Task 价值判断）。
- **资格化方式**：`assert_contiguous_used_slots` 在修复前基线 `f3abd691` 上经 `escape-proof.sh` 对 `VO_INNER_A1/A2/B1` 与 `GROUP BY + computed_projections` 产出 `red [test-failure]`（证伪死槽位时必拒收），修复后全绿（正反对照成立）。
- **A 类门禁命令与预期**：
  - `moon test --target wasm-gc ./src/sql_compiler`（全部通过，`0 failed`）
  - `moon test --target native ./src/sql_compiler` 与 `NODE_PATH="$PWD/node_modules" moon test --target js ./src/sql_compiler`（全部通过）
  - `python3 scripts/every-bound-is-needed.py`（`frozen_v2=21/21 zero-diff+zero-untracked`, `sql_plan_op_bijection=active(OK)`）
  - `git diff --stat f3abd691..HEAD -- 'src/**/pkg.generated.mbti' scripts/ README.mbt.md`（必须为空）
- **真实切片试运行（`evidence/d0/e1_baseline_and_arch.log`、`evidence/d0/e3_contract_slices.log`）**：
  - 在 `f3abd691` 上运行 `sql_compiler` 全包 `55` 个既有测试（`wasm-gc` `55 passed / 0 failed / 0 unknown`，`1s`；`native` `55 passed / 0 failed / 0 unknown`，`<1s`）与 `every-bound-is-needed.py`（`21/21` + `56/56` 通过，`2s`）；实测单位成本 ≈ `0.02s / 测试`，未验证的新 `F-02b` 变体与双目标全量回归列于 `R-01` / `R-03`。

### 契约 C-02（核心目标 2：先红后绿、PG 18 + `RefOracleDb` 对账与随机差分，A 类 + B 类）

- **人口权威来源**：Task `REQ-03`/`REQ-04` 枚举的 `F-02b` 退化矩阵（`VO_INNER_A1`、`VO_INNER_A2`、`VO_INNER_B1` 无 join / 简单 join witness / 分支感知 witness 含参 / `wa == wb`、`NowMs`/`InParam`/`NotInParam`、`is_group_or_agg_query + computed_projections`、重复 `out_alias` 遮蔽）+ `m02_s3_random_diff_oracle_test.mbt` 随机种子空间（`seed=1..500` + `seed=30001..30060`）。
- **信任基**：真实 PostgreSQL 18（`127.0.0.1:55439`，`axiom-pg-test`）、独立内存参考实现 `RefOracleDb`、`scripts/escape-proof.sh`。
- **未知即失败**：任一 `escape-proof.sh` 返回 `compile-failure` 或 `green`（修复前预期红）即失败；任一 PG 18 `08P01`/`42P02`、值对账失配或 `f02b_vo_inner_slot_hits == 0` 即失败。
- **残余容忍**：`0`（抄自 Task 价值判断）。
- **资格化方式**：修复前在 `f3abd691` 上 `bash scripts/escape-proof.sh --target native sql_compiler f3abd691 '*f02b*'` 与 `bash scripts/escape-proof.sh --target native engine f3abd691 '*f02b*'` 均产出 `ESCAPE-PROOF: red [test-failure]`（含悬空槽位与 `08P01` 原始错误），修复后三目标/双目标均为 `ESCAPE-PROOF: green`。
- **A 类门禁命令与预期**：
  - `bash scripts/escape-proof.sh --target native sql_compiler f3abd691 '*f02b*'` → `ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh --target native engine f3abd691 '*f02b*'` → `ESCAPE-PROOF: red [test-failure]`（`08P01`）
  - `bash scripts/escape-proof.sh --target <wasm-gc|native|js> sql_compiler HEAD '*f02b*'` → `ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*f02b*'` → `ESCAPE-PROOF: green`
  - `AXIOM_DIFF_SEEDS=500 moon test --target native ./src/engine -f '*m02_s3*'` 及 `NODE_PATH="$PWD/node_modules" AXIOM_DIFF_SEEDS=500 moon test --target js ./src/engine -f '*m02_s3*'`（均 `2/2` 全绿且 `f02b_vo_inner_slot_hits > 0`）
  - `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60 moon test --target <native|js> ./src/engine -f '*m02_s3*'`（双目标均 `2/2` 全绿且 `f02b_vo_inner_slot_hits > 0`）
- **真实切片试运行（`evidence/d0/e3_contract_slices.log`）**：
  - 在 `f3abd691` 上运行 `m01_s1_f02` PG 18 回归（`1 passed / 0 failed / 0 unknown`，`<1s`）与 `AXIOM_DIFF_SEEDS=5` `m02_s3_01` 切片（`5` 种子 `144` 步，`1 passed / 0 failed / 0 unknown`，`1s`；单位成本 ≈ `0.20s / 种子`，据此推算 `500` 种子单目标约 `100s–140s`、`60` 种子约 `15s–20s`，与上个任务实测一致）；未验证的 `F-02b` 新变体与 `500+60` 全池列于 `R-02` / `R-03`。

### 契约 C-03（核心目标 3：台账全查 + 独立干净克隆完整 `bash scripts/ci.sh`，A 类 + C 类）

- **人口权威来源**：固定人口 = `1` 篇台账（`docs/escaped-defects/2026-12-31-issue-78-visible-or-unconditional-allow-08p01.md`），对照权威 `docs/escaped-defects/README.md` 封闭词表、最终代码提交 `git show <sha>:src/sql_compiler/query_sql.mbt | nl -ba` 与原始 `escape-proof.sh` 日志。
- **全查策略与吞吐估算**：`1/1` 篇 **100% 全查**（预计独立验收人工逐行核对耗时 `3–5m`）。
- **独立裁定依据与通过标准**：元数据块 7 字段全部合法且 `git cat-file -e <fix-commit>^{commit}` 成功；正文精准覆盖 `1e10bf0e` 与 `F-02b` 两个阶段；源码行号、机制归因、全查询入口普查表、逃逸证明与 `red-first` 命令输出与原始输出零出入。裁定记录写入 `docs/new-engine-f02b-slot-closure/new-engine-f02b-slot-closure-acceptance.md`。
- **A 类全仓门禁命令与预期（独立干净克隆）**：
  - `bash scripts/ci.sh`（0..6 全阶段 exit `0`、`0 #skip`、`frozen_v2=21/21`、`sql_plan_op_bijection=active(OK)`）
  - 主工作树 `git status --short` 仅含原有 6 处保留路径与 `docs/new-engine-f02b-slot-closure/`。
- **残余容忍**：`0`（抄自 Task 价值判断）。
- **真实切片试运行（`evidence/d0/e4_ledger_slice.log`）**：
  - 在 `f3abd691` 上核验 `1/1` 篇现存台账：`1 passed / 0 failed / 0 unknown`（`<1s` 机检 + 约 `2m` 逐行核对）；未验证的 `F-02b` 增补段落与干净克隆全量 `ci.sh` 排入 `M-01-S2` 与 `R-03`。

## 6. 圈计划

仅设 **1 个竖切里程碑 `M-01`**（共 `2` 步、估算 `C = 2` 圈）：

### 里程碑 `M-01`（状态：`开放`）：`F-02b` 单源槽位根因闭合、PG 18/随机差分验证与台账全仓终验

- **可观察结果**：`compile_read_query` 以单源惰性槽位分配消除所有表达/witness/聚合投影死槽位；`F-02b` 全变体在 `f3abd691` 上 `red [test-failure]`、修复后 `wasm-gc`/`native`/`js` + PG 18 + `RefOracleDb` + `500+60` 随机差分全绿；台账原位更新精确无误；独立干净克隆 `bash scripts/ci.sh` 全阶段 exit `0` 且 `.mbti`/冻结 `v2`/保留路径零漂移。
- **覆盖要求**：核心目标 1、2、3；`REQ-01..REQ-07`。
- **前置里程碑**：无（首且唯一竖切里程碑）。
- **退休风险**：`R-01`、`R-02`（于 `M-01-S1` 退休），`R-03`（于 `M-01-S2` 退休）。
- **进度量**：`F02b-未闭环交付项(down)`（初值 `6`，对应 6 项可二元计数交付项：① `query_sql.mbt` 单源惰性槽位实现；② `assert_contiguous_used_slots` + `sql_compiler` `F-02b` 回归与 `f3abd691` 红/绿证明；③ `RefOracleDb` 复合 `VisibleOr` 支持 + PG 18 端到端对账与 `f3abd691` `08P01` 红/绿证明；④ `m02_s3_random_diff_oracle_test.mbt` 扩展与 `500+60` 双目标全绿；⑤ 原位更新台账 `1/1` 全查零误差；⑥ 最终提交独立干净克隆完整 `bash scripts/ci.sh` 全阶段 exit `0` + 零护栏漂移）。
- **量反映不了的完成条件**：`query_sql.mbt` Perceus 零引用环与零绕过写法审查；台账封闭词表与行号 100% 精准。
- **完整验收命令**：`bash scripts/ci.sh` + `bash scripts/escape-proof.sh`（`f3abd691` 红、`HEAD` 绿）+ `AXIOM_DIFF_SEEDS=500` & `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60`（`native` + `js`）+ 台账 `1/1` 全查 + 零 `.mbti`/冻结 `v2`/保留路径核对。
- **估算圈数及依据**：`2` 圈（`M-01-S1` 代码实现与受影响包验证 `1` 圈 + `M-01-S2` 台账更新与全仓干净克隆终验 `1` 圈）。
- **初始步划分**：
  - **`M-01-S1`（代码实现、先红后绿、PG 18/随机差分扩展与受影响包验证）**：
    1. **先写测试留红灯**：新增 `assert_contiguous_used_slots` 与 `F-02b` 完整回归矩阵（`VO_INNER_A1/A2/B1`、简单/分支感知 witness、`NowMs`/`InParam`/`NotInParam`、`GROUP BY + computed_projections`、重复 `out_alias` 遮蔽）到 `src/sql_compiler/semantic_polish_f01_f02_test.mbt`，并在 `src/engine/` 扩展 `RefOracleDb` 复合 `VisibleOr` 支持及新增 PG 18 端到端测试 `m01_s1_f02b_*`（暂不改 `query_sql.mbt`）；运行 `bash scripts/escape-proof.sh --target native sql_compiler f3abd691 '*f02b*'` 与 `bash scripts/escape-proof.sh --target native engine f3abd691 '*f02b*'`，将真实 `ESCAPE-PROOF: red [test-failure]`（含槽位失配与 `08P01`）原始输出落盘至 `evidence/cycle-1/`；
    2. **单源根因修复**：按 `D-01` 重构 `src/sql_compiler/query_sql.mbt` 实现发射即分配（单文件修改，零 `.mbti` 变动）；
    3. **扩展随机差分与多目标自验**：按 `D-03` 扩展 `src/engine/m02_s3_random_diff_oracle_test.mbt`（含 `f02b_vo_inner_slot_hits > 0`），运行 `moon fmt --check`、`moon info`（确认 `.mbti` 零 diff）、`python3 scripts/every-bound-is-needed.py`、`bash scripts/must-not-compile.sh`、`sql_compiler`（`wasm-gc`/`native`/`js`）、`engine`（`native`/`js` 含 `AXIOM_DIFF_SEEDS=20` 快验）及 `escape-proof.sh HEAD` 三目标/双目标全绿；
    4. **显式路径提交代码检查点**（不含 `docs/` 流程文件、不含保留路径、严禁 `git add -A/.`），保持里程碑 `开放`，写「工作者提案」交 `c=1` 独立验收（目标进度量 `6 -> 3`，退休 `R-01`、`R-02`）。
  - **`M-01-S2`（原位更新台账与全仓干净克隆终验）**：
    1. 基于 `M-01-S1` 已验收提交的精确 SHA 与 `git show <sha>:src/sql_compiler/query_sql.mbt | nl -ba` 实取行号，原位更新 `docs/escaped-defects/2026-12-31-issue-78-visible-or-unconditional-allow-08p01.md`（满足 `REQ-05`、`D-04` 与 `C-03`）；
    2. 显式路径提交台账更新（`git add docs/escaped-defects/2026-12-31-issue-78-visible-or-unconditional-allow-08p01.md`）；
    3. 在最终提交的独立干净隔离克隆上跑通完整 `bash scripts/ci.sh`（0..6 全阶段 exit `0`、`0 #skip`）+ `AXIOM_DIFF_SEEDS=500` 与 `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60`（`native` + `js` 双目标全绿）+ `escape-proof.sh`（`f3abd691` 红 / `HEAD` 绿），证据落盘 `evidence/cycle-2/` 并彻底清理临时克隆；
    4. 核对全部护栏零漂移，标 `M-01` 为 `待审`，写「工作者提案」交 `c=2` 独立验收（目标进度量 `3 -> 0`，退休 `R-03`，达成 `已完成`）。

## 7. 估算与硬预算

- **预计总圈数 `C = 2`**：
  - 单位成本取自本仓库最近同类任务（`docs/new-engine-semantic-polish/retro.md` 终止总结）与本次 `E1..E4` 实测：
    - 代码实现步工作者均值 `~27m`（本次仅单文件 `query_sql.mbt` + 3 个测试文件，预计 `M-01-S1` 工作者 `15–25m`、受影响包 `c=1` 独立验收 `6–10m`）；
    - 台账 + 干净克隆完整 `ci.sh` + `500+60` 双目标终验步实测 `~35m`（单篇台账更轻，预计 `M-01-S2` 工作者 `28–36m`、独立验收 `c=2` `28–34m`）；
    - 独立评审 `1` 次约 `3–5m`（历史复评比 `0.00`）。
  - 下一次核对点：`c=1` 验收完成后核对 `M-01-S1` 实测用时与 `R-01`/`R-02` 退休状态。
- **用户硬预算**：
  - 外部付费 API 费用硬上限：`0`（来源：Task 价值判断；当前已用量：`0`）。
  - 时间/圈数硬限额：未设置硬上限（`C = 2` 为估算参照，非硬预算）。
