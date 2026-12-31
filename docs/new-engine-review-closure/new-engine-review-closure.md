# 设计文档：新内核深审 7 项收口（方案 1A + 方案 2A + 并发/语义/作用域/裁判与台账全量闭环）

```text
status: 已完成
design-round: 0/3
cycle: 7/6
current-milestone: M-03
milestones: 3/3
risks: 7/7
progress: M03-未闭环台账条目数(down): 4, 3, 0 || 3, 2, 0 || 11, 6, 2, 0
reentries: 0
next-step: 已完成：全部里程碑（M-01..M-03）与风险（R-01..R-07）已闭环，交主 agent 补充终止总结并报告用户
```

## 1. 背景与基线

- **任务起点 Git 版本**：`340202c502bb422b1c0f258ef35857562d6877aa`（`main`，位于 `8940475b` 之后 11 个提交，即 Issue `#78` 步骤 0+1+2 首轮编排交付基线）。
- **起点工作树状态**（`evidence/d0/e1_baseline_static.log`）：
  - `M docs/agent-project-profile.md`（用户更新好的项目画像，已逐字嵌入任务文件；严禁改动或提交）。
  - `?? docs/architecture/new-engine-refactor-paradigm-audit.md`、`?? docs/new-engine-concurrency-and-oracle/`、`?? docs/target-owned-sql-engine/`（用户保留未跟踪路径；严禁改动、删除或提交）。
  - `?? docs/new-engine-review-closure/`（本任务运行目录，保持未跟踪不混入产品代码提交）。
- **基线静态门禁与实测切片（`d0`）**：
  - `E1`（`evidence/d0/e1_baseline_static.log`，墙钟 `3s`）：`moon fmt --check`、`moon check --deny-warn --target native`、`moon check --deny-warn --target js`、`moon test --target wasm-gc ./src/ontology ./src/plan ./src/sql_compiler`（`178/178` 通过）、`bash scripts/must-not-compile.sh`（`27/27` + 4 内部包）、`python3 scripts/every-bound-is-needed.py`（`frozen_v2=21/21` 零 diff 零未跟踪、`shared_infra=3/3`、`bounds_verified=5`、`sql_plan_op_bijection=active(OK)`）全绿。
  - `E2`（`evidence/d0/e2_structural_census.log`）：全仓结构普查确认 `InteractionDecl::new` `1250` 处（0 结构体字面量，`scripts/must-not-compile/` 0 引用）；`settle_external_receipt` `interaction_name=Some(...)` 共 6 处调用、精确对应 3 个测试交互声明（`verify_profile_note`、`on_pay_ok`、`pay_order`）；`src/engine` 19 处重试 `continue` 中 18 处已带 `sleep_retry_backoff`、仅 `outbox_timer.mbt:2656` 缺失；`2026-12-30-issue-64..74-*.md` 11 篇样本 `git cat-file -e` 11/11 通过。
  - `E3`（`evidence/d0/e3_contract_slices.log`）：契约 1 真实切片 22 个测试（`m03_s1` 10 + `m03_s32` 4 + `m03_s1_vertical_slices_listing` 1 + `m03_s2_01/06/09` 7）22/22 通过（`2s`）；契约 2 真实切片（`m02_s1` + `issue_65` SQL/PG + `m02_s3` 10 种子双目标 `264` 步）7/7 通过（`native 2s`、`js 2s`，单位成本 `0.20s/seed`）。
  - `E4`（`evidence/d0/e4_vertical_slices_projected.log`）：核实三条生产竖切的 `OutcomeSpec::Projected` 实体（`bk_booking` 0 策略、`pay_ledger_entry` 0 策略、`deact_profile_note` 仅同表 `pol_note_owner` 且位于已 `Serializable` 的 Group 1），确认接入 `Projected` 策略读集对既有 21/30 `ReadCommitted` 零退化。

## 2. 目标与完成定义

| 要求编号 | 对应核心目标 | 性质与确立方式 | 归属里程碑 / 步 |
|---|---|---|---|
| `REQ-01` | 核心目标 1 | A（编译期/运行期拒绝测试 + `.mbti` + `wasm-gc`）+ B-1（全仓 34 处调用点与 1250 处构造点普查） | `M-01` / `M-01-S1` |
| `REQ-02` | 核心目标 1 | A（`plan` 单测 + PG 18 16/40 轮对抗并发 0 Write Skew/0 死锁 + 未声明 `NoGate` 保留）+ C-2（全局锁序无环复核） | `M-01` / `M-01-S1` |
| `REQ-03` | 核心目标 2 | A（`plan`/`sql_compiler` 单测 + PG 18 4 维读写正反回归）+ B-1（4 处 `PolicyExpr` 写者全同步）+ C-2（方案 2A 边界语义复核） | `M-02` / `M-02-S1` |
| `REQ-04` | 核心目标 1 | A（`plan` 单测 + PG 18 双表 `Projected` 跨表策略线性化与 `_Gate_Erasure_` 挂载）+ B-1（冲突图/擦除/Layer-1/Layer-2 全入口闭合） | `M-01` / `M-01-S2` |
| `REQ-05` | 核心目标 2 | A（PG 18 平局 `SharedTransition` 级联汇聚与同层多声明同时 `Refuse` 差分回归，含 `on_zero_match_refuse` 非短路） | `M-02` / `M-02-S2` |
| `REQ-06` | 核心目标 1 | A（`EXPLAIN` 零子表全表扫描 + PG 18 有/无物理 FK 根锚 `MatchBorn` 与混合 `MatchByColEq+MatchBorn` 并发验证） | `M-01` / `M-01-S2` |
| `REQ-07` | 核心目标 1 | A（`plan` 单测 `native`/`js`/`wasm-gc`）+ B-1（`src/engine` 19/19 重试分支全查、`concurrency_plan.mbt` 5/5 `parent_ref_col != "id"` 全查） | `M-01` / `M-01-S2` |
| `REQ-08` | 核心目标 2 | A（`D-10` 下界故障注入红绿、`CountAll`/`InParam` 单测）+ B-2（随机差分 100 CI `< 30s`/目标、`500` + `501..550` 双目标 0 失败且新增维度命中 `> 0`） | `M-02` / `M-02-S2` |
| `REQ-09` | 核心目标 3 | B-1（11 篇台账封闭词表与 `git cat-file -e` 100% 校验）+ C-1（逐篇全查根因、逃逸证明、普查表与 red-first 证据） | `M-03` / `M-03-S1`–`S2` |
| `REQ-10` | 核心目标 3 | A（干净隔离克隆完整 `bash scripts/ci.sh` 0..6 阶段 exit `0`）+ B-1（21/21 冻结 v2、56/56 双射、工作树保留文件零污染） | `M-03` / `M-03-S2` |

**完成定义**：全部 3 份核心目标验收契约通过，风险清单 `R-01..R-07` 全部退休，里程碑 `M-01..M-03` 全部由独立验收者判定为 `已完成`，且最终干净隔离克隆完整 `bash scripts/ci.sh` + `AXIOM_DIFF_SEEDS=500` + 样本外 `501..550`（`native` + `js`）零失败。

## 3. 决定登记

### `D-01`：方案 1A — `InteractionDecl.allow_external_receipt` 闭合声明、组门锁禁 `NoGate` 与快照前 `EXCLUSIVE` 锁序
- **结论**：
  1. `src/ontology/schema.mbt`：`InteractionDecl` 新增不可变公开字段 `allow_external_receipt : Bool`，`InteractionDecl::new` 新增可选参数 `allow_external_receipt~ : Bool = false`。运行 `moon info && moon fmt` 同步 `src/ontology/pkg.generated.mbti`（零分叉、通过 `wasm-gc`）。仅将既有调用 `settle_external_receipt(interaction_name=Some(...))` 的 3 个测试交互（`deactivation_vertical_slice_test.mbt:679` `verify_profile_note`、`m03_s32_causal_root_receipt_external_process_test.mbt:473` `on_pay_ok`、`m05_s51_c1_c6_deep_water_test.mbt:2121` `pay_order`）显式标注 `allow_external_receipt=true`。
  2. `src/plan/concurrency_plan.mbt`：不将 `allow_external_receipt` 混入 `inter_is_blocking_sys`（避免把可并发的单锚树整组打死回 `Serializable`），而是精确实施两层规则：
     - Layer-1（`whole_group_rc == true`）：统计组内 `group_has_external_receipt`；将 `use_no_gate` 收紧为 `is_single_anchor_tree && exclusive_count == 0 && !group_has_child_reverse_lookup && !group_has_external_receipt && (!group_has_root_birth || is_trivial_single_birth)`，强制含外部回执交互的冲突组分配 `"_Gate_Group_<gid>"` 走 `Shared(gid)` / `Exclusive(gid)`，同时 **100% 保留未声明单锚树的 `NoGate` 零表锁快路径**；
     - Layer-2（`whole_group_rc == false`）：在 `in_core` 初始化（`:3299`）将 `ctx.all_interactions[node_regular_idx[u]].allow_external_receipt` 强制留在 `in_core[ci] = true`（禁止 Layer-2 救为无门锁 `NoGate` `ReadCommitted`）；
     - 构造后静态不变量守卫（`:3580-3620`）追加断言：`allow_external_receipt ==> !(isolation == ReadCommitted && group_gate_mode == NoGate)`，违者 Fail-Closed 回退 `Serializable`。
  3. `src/engine/causal_external_process.mbt` & `src/engine/dispatch.mbt`：
     - 在 `Engine::settle_external_receipt` 入口解析 `bound_inter` 时，若 `!idecl.allow_external_receipt`，立即抛出 `EngineError::InvalidParam(name="interaction_name", reason=...)` Fail-Closed 拒绝；
     - 在事务 Step 0（紧接 `acquire_erasure_gates_in_tx(tx, rcpt_eg_arr, exclusive=false)` 之后、严格在 Step 1 `"_CausalRoot_"` UPSERT 触发 `GetTransactionSnapshot()` 之前），当 `bound_inter` 存在且 `cip.isolation == @plan.IsolationLevel::ReadCommitted` 时：匹配 `cip.group_gate_mode` 的 `Shared(gate_id~)` / `Exclusive(gate_id~)` 立即执行 `self.acquire_table_gates_in_tx(tx, [@sql_compiler.group_gate_table_name(gate_id)], exclusive=true)`（若意外遇到 `NoGate` 抛出 `EngineError::SafetyViolation`）；
     - 为 `execute_dispatch_body_in_tx` / `execute_dispatch_attempt_in_tx` 新增内部参数 `preacquired_exclusive_group_gate~ : Bool = false`：当为 `true` 时，Step 1 跳过重复的 `_Gate_Group_<gid>` 加锁且直接置 `effective_exclusive_group_gate = true`（从而避免重复 `LOCK TABLE` 与 Step 1b+ 冗余预锁/升格）；
     - 当 `cip.isolation == @plan.IsolationLevel::Serializable` 时，Step 0 不碰 `_Gate_Group_`，Step 4 保持 `preacquired_exclusive_group_gate=false`，严守既有全局锁序 `ErasureGates < "_CausalRoot_" < "_ExternalReceipt_" < SCC Gates`。
- **理由与全局锁序无环证明**：普通 `dispatch` 锁序为 `_Gate_Erasure_ (SHARE) < _Gate_Group_ (SHARE/EXCL) < 业务行`（从不碰 `"_CausalRoot_"`）；`erase_subject` 为 `_Gate_Erasure_ (EXCL) < 业务行`；`fire_due_timer` / `settle_external_process` 目标交互属于 `inter_is_blocking_sys` 恒走 `Serializable`（从不碰 `_Gate_Group_`），锁序为 `_Gate_Erasure_ < "_CausalRoot_" < _Gate_Scc_`；`settle_external_receipt` 对 `ReadCommitted` 交互走 `_Gate_Erasure_ < _Gate_Group_ (EXCL) < "_CausalRoot_" < "_ExternalReceipt_" < 业务行`，对 `Serializable` 交互走 `_Gate_Erasure_ < "_CausalRoot_" < "_ExternalReceipt_" < _Gate_Scc_`。全系统无任何事务在持有 `"_CausalRoot_"` 后再申请 `_Gate_Group_`，锁序严格无环且快照 $S_0$ 必在 `_Gate_Group_` 排他锁之后冻结，彻底消灭陈旧快照 Write Skew。
- **证据**：用户拍板方案 1A；`evidence/d0/e2_structural_census.log`；`src/plan/concurrency_plan.mbt:3180-3620`、`src/engine/causal_external_process.mbt:745-1010`、`src/engine/dispatch.mbt:4614-4705`。
- **被否替代方案**：方案 1B（留存运行期跨组组合拒绝口子）、方案 1C（取消所有单锚树 `NoGate` 牺牲热路径性能）、把 `allow_external_receipt` 粗暴加入 `inter_is_blocking_sys`（牺牲普通 `dispatch` `ReadCommitted` 并发性）。
- **返工后果**：若锁序或 `preacquired_exclusive_group_gate` 有误会导致 PG 18 死锁或重复预锁，局限于 `M-01-S1` 返工。

### `D-02`：方案 2A — `PolicyExpr` 主体空值 Fail-Closed、`Has` 抗空值投毒与 `OnlyToExclude` 静态封口
- **结论**：四处写者（`src/plan/query_plan.mbt`、`src/sql_compiler/query_sql.mbt`、`src/engine/query.mbt`、`src/engine/m02_s2_oracle_ref_test.mbt`）严格对齐：
  1. `IsLive` / `IsLiveEntity`：`compile_is_live_exists_sql` 统一输出 `(CASE WHEN (\{subject_id_sql}) IS NULL THEN NULL::boolean ELSE EXISTS (SELECT 1 FROM \{tbl} AS _lv WHERE _lv."id" = (\{subject_id_sql}) AND _lv."_erased" = FALSE ...) END)`；`IsLive` 的未映射外键目标 / 多主体实体 / 非法主体表达式兜底统一返回 `"NULL::boolean"`（取代 `"FALSE"`）。
  2. `Has(entity, predicate)`：保持标准关系代数 `EXISTS (SELECT 1 FROM \{tbl} AS _hp WHERE (\{inner}) IS TRUE)`（彻底免疫表内无关行可空列造成的 `NOT IN` 空值投毒）。新增递归辅助函数 `policy_expr_references_caller(pol, onlyby_param_map~, strict_onlyby_map~) -> Bool`，检查 `pol` 及其任意层嵌套子表达式（`Predicate` / `IsLive` / `IsLiveEntity` / `And` / `Or` / `Not` / `Has` / `OnlyBy`）是否引用 `Expr::CallerId` 或解析后映射到 `"__caller_id"` 的 `PolicyExpr::OnlyBy`；当返回 `true` 时，为严格保留 Kleene 3VL `TRUE OR UNKNOWN = TRUE`（避免误杀 `Has(..., Or(Not(OnlyBy(...)), owner_id == CallerId))` 在 `caller_id = None` 下已由另一分支证真的合法放行，同时对 `Not(Has(..., user_id == CallerId))` 等所有无证真行的匿名调用 100% 返回 `NULL::boolean` Fail-Closed），查 `param_slots.get("__caller_id")`：
     - 已映射槽位：`"(CASE WHEN EXISTS (SELECT 1 FROM \{tbl} AS _hp WHERE (\{inner}) IS TRUE) THEN TRUE WHEN (\{caller_slot}) IS NULL THEN NULL::boolean ELSE FALSE END)"`；
     - 未映射槽位：`"(CASE WHEN EXISTS (SELECT 1 FROM \{tbl} AS _hp WHERE (\{inner}) IS TRUE) THEN TRUE ELSE NULL::boolean END)"`。
     同步在 `src/engine/query.mbt`（pre-SQL）与 `RefEvalCtx::eval_policy_expr` 保持完全一致语义（先判断是否存在证真行返回 `TRUE`/`TriTrue`；无证真行且未认证且引用调用者时返回 `NULL::boolean`/`TriUnknown`；其余返回 `FALSE`/`TriFalse`；pre-SQL 仅在 `inner` 确定不可能为真即 `TriFalse | TriUnknown | TriNotTrue` 且 `caller_id is None` 时定判 `Has` 为 `TriUnknown`，否则返 `TriIndeterminate`）。
  3. `OnlyToExclude`：
     - `src/plan/query_plan.mbt`：对 `InteractionDecl.caller_policy`、`InteractionDecl.caller_guards` 以及 `PolicyMode::OnlyToExclude` 自身的 `pol.predicate` 均执行 `policy_expr_contains_only_to_exclude` 校验，命中即抛出 `PlanError::OnlyToExcludeCannotGrantAccess`（从而涵盖所有 `PolicyMode` 下 `Not(OnlyToExclude)` 与写侧误用，保持 Q7 与 `must-not-compile.sh` 全绿）；
     - `src/sql_compiler/query_sql.mbt`：`compile_policy_expr_sql` 的 `PolicyExpr::OnlyToExclude` 改为 `"NULL::boolean"`；`src/engine/query.mbt:1194` 的 `eval_policy_branch_for_caller_pre_sql` 将 `OnlyToExclude` 改为 `TriUnknown`；`compile_entity_policies_sql`（`:2387`）与 `build_visible_or_conds`（`:2586`）对顶层 `PolicyMode::OnlyToExclude` 的 `(NOT COALESCE(({ex}), FALSE))` 保持 100% 不变。
  4. `src/engine/m02_s2_oracle_ref_test.mbt`：`RefEvalCtx::eval_policy_expr` 同步以上全部 3 条语义（`IsLive*` `Null` -> `TriUnknown`；`Has` 递归引用调用者身份且 `caller_id == None` -> `TriUnknown`，否则沿用抗投毒 `EXISTS`；`OnlyToExclude` -> `TriUnknown`）。
- **理由**：彻底封堵匿名 `caller_id = None` 绕过与可空外键读泄漏，同时保护已登录用户不被目标表无关 `NULL` 行锁死。
- **证据**：用户拍板方案 2A；`src/sql_compiler/query_sql.mbt:1954-2160`、`src/plan/query_plan.mbt:1714-1870`、`src/engine/query.mbt:1190-1217`、`src/engine/m02_s2_oracle_ref_test.mbt:1838-1977`。
- **被否替代方案**：方案 2B（严格 Kleene $\bigvee$ 存在量词，会触发 `NOT IN` 空值投毒锁死正常已登录用户）。
- **返工后果**：若 `m02_s1` 或既有策略测试存在字面 SQL 预期需更新，局限于 `M-02-S1`。

### `D-03`：`OutcomeSpec::Projected` 行级可见性 `PolicySpec` 读集接入规划器全链路
- **结论**：
  - 在 `src/plan/concurrency_plan.mbt` 定义内部函数 `effective_projected_policies(all_policies, entity)`，与 `src/sql_compiler/query_sql.mbt:2225-2258` 的 `effective_where_policies(..., is_count_query=false)` 保持严格一对一语义（若存在 `Allow(AllowAll)` 则仅保留全部 `OnlyToExclude`；否则保留全部 `Allow` / `OnlyBy` / `OnlyToExclude`；始终忽略 `CountOnly`）。
  - 将 `all_policies : Array[@ontology.PolicySpec]` 传入 `collect_full_rw_sets`（`src/plan/compile.mbt:3233, 3272`）与 `derive_concurrency_and_isolation_plan`（`src/plan/compile.mbt:3328`）。
  - 对 `OutcomeSpec::Projected(entity~, cols~)`：
    1. 在 `collect_full_rw_sets` 中，对每条有效策略调用 `collect_policy_reads_into(ctx, subject_entities, pol.predicate, Some(entity), reads)`，且对 `PolicyMode::OnlyBy(col~)` 追加 `reads[ColRef::new(entity, col)] = true`（自动同步闭合 `WW ∪ RW ∪ WR` 冲突图、`required_erasure_gates`、`verify_erasure_gate_isolation_for_nodes` 与 Layer-2 `G_SDG`）；
    2. 在 `scan_policy_has_anchors`（`:1717`）同步扫描 `OutcomeSpec::Projected` 的有效策略；
    3. 在 Layer-1 `can_be_shared`（`:2689`）对每条有效策略执行 `check_policy_shared`（含 `PolicyMode::OnlyBy(col~)` 的本表列与跨表 `Has`/`IsLive`/`IsLiveEntity`/`EntityCol` 锚定校验，未锚定则 `can_be_shared = false` 降级 `Exclusive(gid)` / `Serializable`）；
    4. 在 Layer-2 `outcome_foreign`（`:3415`）检查每条有效策略是否存在跨行或跨表读（`policy_has_cross_row_or_entity_read` 或 `cp_reads` 含 `cr.entity != ent`），命中则 `outcome_foreign = true` 留 `in_core`。
- **理由**：运行期 `dispatch.mbt:5890-5967` 对 `OutcomeSpec::Projected` 实际执行 `compile_entity_policies_sql(..., is_count_query=false)`，编译期必须看到完全等价的读集与锚点约束。
- **证据**：`evidence/d0/e4_vertical_slices_projected.log`（三条竖切 0 退化）；`src/plan/compile.mbt:3217-3335`、`src/plan/concurrency_plan.mbt:455-486, 1714-1745, 2655-2728, 3410-3438`、`src/engine/dispatch.mbt:5890-5967`。
- **被否替代方案**：在 `src/plan` 直接依赖 `src/sql_compiler`（违反分层依赖红线）；仅在 `collect_full_rw_sets` 补读集而不补 Layer-1/Layer-2 校验（会漏掉跨表未锚定 `Has` 写偏序）。
- **返工后果**：局限于 `M-01-S2`。

### `D-04`：Issue `#63` Mode D `FoldSortKey` / `NormOrderKey` 声明序优先破平与 `RefOracleDb` `RefusalKey` 对齐
- **结论**：
  1. `src/engine/fold.mbt`：将 `FoldSortKey` 调整为 `(has_prio, prio, binding_ordinal, decl_ordinal, decl_name, payload_index, cause_pk, target_pk)`，且 `fold_sort_key` 将 `Some(p) => (0, p)`、`None => (1, 0L)`（使显式 `OrderSpec` 优先于未指定/NULL，与 SQL `NULLS LAST` 及 `RefOracleDb` 统一）；在 `instantiate_decl_against_s0`（`:621-635`）对 `TargetColOrder` / `CauseColOrder` / `ArgOrder` 直接保留 `sql_value_as_int64(ov)`（`Null` -> `None` 即 `has_prio=1` NULLS LAST，而非误压为 `Some(0L)`）；同步统一 `NormOrderKey` 字段顺序与 `FoldSortKey` 一致，防止 `direct_w_preds`（`:1515`）与 `order_indices`（`:1541`）排序分叉。
  2. `src/engine/m02_s2_oracle_ref_test.mbt`：
     - 将 `RefEvalEffect.refused` 与 `ref_better_refusal` 对齐引擎 `RefusalKey` 全序 `(decl_ordinal, decl_name, branch_ordinal, payload_index, code)`（为 `RefRuleSpec` 携带 `decl_name`、`payload_index` 并在 `RefOracleDb` 同层全量汇总后取最小 `RefusalKey`）；
     - 消除 `on_zero_match_refuse`（`:4190-4195`）在遍历规则时的提前 `raise`，改为按 `(rule.decl_ordinal, rule.decl_name, 0, rule.payload_index, code)` 纳入 `layer_refusal` 与同层其它声明竞争裁决（严格对齐 `dispatch.mbt:5407-5425, 5697-5699`）；
     - `ref_rule_app_sort_compare` 补充 `decl_name` 破平位于 `decl_ordinal` 之后、`payload_index` 之前，与 `FoldSortKey` 100% 同构。
- **理由**：严格满足 Issue `#63` 第 5 条「在声明次序并列时拼主键兜底」并消除引擎与参考裁判在平局汇聚及同层多拒绝上的双侧偏差。
- **证据**：`src/engine/fold.mbt:303-365, 617-644, 1508-1595`、`src/engine/m02_s2_oracle_ref_test.mbt:2331-2484, 4190-4222`。
- **被否替代方案**：仅改测试裁判迁就引擎错误键序（违反 Issue `#63` 形式语义与根因修复原则）。
- **返工后果**：局限于 `M-02-S2`。

### `D-05`：`ReadCommitted + Shared` 根锚 `MatchBorn` Mode D 局部作用域闭合
- **结论**：
  1. `src/engine/dispatch.mbt:4696-4702`：将 `active_prelocked_pks` 改为在 `is_rc_tx && !effective_exclusive_group_gate` 成立时始终传入 `Some(prelocked_pks_by_ent)`（不再要求 `prelocked_pks_by_ent.length() > 0`，因为纯根锚 `MatchBorn` 合法拥有 0 条 `unified_prelocks`）。
  2. `src/engine/set_pushdown.mbt`（`compute_fold_entity_scopes`, `:6866-7012`）：在 `try_scope_agg_or_ext_by_prelock` 执行**之前**，基于 `prelocked_pks_by_ent` 构建合并作用域键表 `scope_anchor_pks`，并预扫 `active_decls` 中全部根锚 `MatchBorn`（以及 `MatchKeyOrBorn`）且 `!expr_has_row_or_db_dep(id_expr)` 的静态可求值 PK（含 batch items），并入 `scope_anchor_pks[ent]`（同时记入 `pks_by_ent`）。`try_scope_agg_or_ext_by_prelock` 查 `scope_anchor_pks` 生成 `fk_col = ANY($arr)` 作用域条件：
     - 当子表**无物理 FK**时，精准索引加载并锁定所有预存匹配子行（`fk_col = born_pk`），杜绝漏载也杜绝全表锁；
     - 当子表**有物理 FK**时，PostgreSQL 走合成外键索引精确返回 0 行（零全表 `Seq Scan`、零子表全表加锁）；
     - 混合 `MatchByColEq + MatchBorn` 时，既有预锁 PK 与新生根锚 PK 一并进入 `scope_anchor_pks`，双方子行同时精确锁定。
- **理由**：同时闭合纯 `MatchBorn` 时 `active_prelocked_pks == None` 与混合场景下 `MatchBorn` PK 晚于 `try_scope_agg_or_ext_by_prelock` 求值这两处同源根因。
- **证据**：`src/engine/dispatch.mbt:4674-4703, 5330-5352`、`src/engine/set_pushdown.mbt:6655-6664, 6866-7012, 7291-7305`。
- **被否替代方案**：仅在物理 FK 存在时跳过子表加载（无法覆盖无物理 FK 孤儿行与混合 `MatchByColEq + MatchBorn`）。
- **返工后果**：局限于 `M-01-S2`。

### `D-06`：`fire_due_timer` 退避补齐与 `populate_lookup_edge_activity` / `unanchorable_ents` 不动点闭合
- **结论**：
  1. `src/engine/outbox_timer.mbt:2655-2656`：在 `if need_root_retry` 的 `if attempt < self.max_retries` 块内 `continue` 之前加入 `self.sleep_retry_backoff(retry_rng, attempt)`，达成全 `src/engine` 19/19 重试 `continue` 100% 退避覆盖。
  2. `src/plan/concurrency_plan.mbt`：
     - `populate_lookup_edge_activity`（`:84-196`）：将 `Lookup` 边活跃度推导改写为 `while changed` 不动点迭代：凡无物理 FK 反向回填 `Lookup` 判定 `rev = true`（或任意 `DerivedDef::Lookup` 输出列进入活跃变更集），将其宿主 `col_ref` 及 `closure_map.get(col_ref)` 写回 `post_birth_changed_cols` 继续迭代直至收敛，消除多跳链式无物理 FK 反向 `Lookup` 漏标；
     - `unanchorable_ents`（`:1649-1666`）：在 `DerivedDef::Lookup` 的 `else if pointer_fk.parent_ref_col == "id"` 之后补齐 `else { if rev_act { unanchorable_ents[host_ent] = true } }`，与其他 4 处 `parent_ref_col != "id"` 检查完全对齐。
- **理由**：消除 `fire_due_timer` 热自旋以及多跳/非主键反向 `Lookup` 的规划期静默漏检。
- **证据**：`evidence/d0/e2_structural_census.log`、`src/engine/outbox_timer.mbt:2651-2664`、`src/plan/concurrency_plan.mbt:84-196, 1649-1666`。
- **被否替代方案**：仅加单层特判而不做不动点循环（2 跳以上链式无物理 FK `Lookup` 仍漏传）。
- **返工后果**：局限于 `M-01-S2`。

### `D-07`：参考裁判收紧与随机差分生成器 4 维扩充
- **结论**：
  1. `src/engine/m02_s2_oracle_ref_test.mbt`：
     - `SameRowScalar` 值变化不调用 `mark_ivm_touched`（不置 `ivm_refreshed`，因 `SameRowScalar` 由写语句同条更新，不产生独立 IVM 刷新）；
     - 多层直写行的 `D-10` `_version` 下界收紧为 `ar.version >= pv + max(dir_layers, 1L)`（当 `dir_layers > 0L` 时至少递增 `dir_layers` 次而非仅 `> pv`），并在 `m02_s2_oracle_slice_test.mbt` 补充故障注入测试证明缺失中间直写层版本递增必然触发 `TABLE_ROWS_AND_VERSION` 失败；
     - `RefOracleDb::query` 的 `is_count_query`（`:5135-5139`）改为要求 `q.aggregates.length() > 0` 且所有 `agg in q.aggregates` 满足 `agg.op is @ontology.QueryAggOp::CountAll` 且 `q.nearest is None`（100% 对齐 `sql_compiler` 的 `query_is_scalar_count_all`）；
     - `InParam` 在 `self.array_params.get(param)` 为 `None`（未绑定数组参数）时返回 `@driver.SqlValue::Null`（而非 `Bool(false)`），从而 `NotInParam` 也经 `ref_tri_not` 正确传播 `Null`。
  2. `src/engine/m02_s3_random_diff_oracle_test.mbt`：
     - 在现有随机 schema / 交互 / 查询生成器中扩充 4 维特性（支持开关随机化，确保 100 种子与 500 种子全部维度命中 `> 0` 且常驻 CI 100 种子单目标 `< 30s`）：
       a. `Not(IsLive*/Has)`（读写双侧覆盖匿名 `caller_id = None`、合法认证用户面对目标表可空列 `NULL` 脏行零投毒，以及读侧可空 FK）；
       b. `OutcomeSpec::Projected` 跨表 `PolicySpec`；
       c. 同层多声明同时 `Refuse`（含 `on_zero_match_refuse` 与更早 `decl_ordinal` 声明竞争）；
       d. 平局 `SharedTransition` 级联汇聚（核验声明序优先破平后的最终值与因果归属）。
     - 支持可选环境变量 `AXIOM_DIFF_SEED_START`（默认 `1`），使终验既可跑 `AXIOM_DIFF_SEEDS=500`（`1..500`），又可无改代码跑样本外 `AXIOM_DIFF_SEED_START=501 AXIOM_DIFF_SEEDS=50`（`501..550`）。
- **理由**：消灭参考裁判最后三处放宽口子，并用扩维随机差分验证本轮全部新增语义路径。
- **证据**：`src/engine/m02_s2_oracle_ref_test.mbt:1770-1818, 2654-2685, 5135-5139, 6063-6107`、`src/engine/m02_s3_random_diff_oracle_test.mbt:109-130, 3281-3383`。
- **被否替代方案**：大幅增加固定种子实体数量导致常驻 CI 100 种子超 `30s`。
- **返工后果**：局限于 `M-02-S2`。

### `D-08`：`docs/escaped-defects/` 11 篇合规模板分批校准与中间/终验分层门禁策略
- **结论**：
  1. 台账清单共 **11 篇**（全部 `issue: #78`，严格遵循 `docs/escaped-defects/README.md` 封闭词表与 `2026-12-30-issue-64..74-*.md` 新内核 `module` 惯例）：
     - **`M-03-S1`（5 篇基线微验收校准切片）**：① `29d865a6` `Not(OnlyBy)` Kleene 3VL fail-open（`full`, `admission-policy`, `sql_compiler, engine`）；② `3a6925ff` `PolicyMode::CountOnly` 行查询旁路 + `08P01`（`full`, `admission-policy`, `sql_compiler, engine`）；③ `3a6925ff` `SameRowScalar -> Lookup` 传递依赖 `42703`（`full`, `incremental-derivation`, `engine`）；④ `3a6925ff` Mode D 删除行漏载 `Lookup` 目标表（`full`, `incremental-derivation`, `engine`）；⑤ `d885645e` `H-M03-S2-01` Mode C `IvmLookupTargetAnchor` 未过滤实际变更行（`full`, `concurrency-race`, `engine`）。
     - **`M-03-S2`（6 篇本轮深审收口台账）**：⑥ 方案 1A `settle_external_receipt` 混合隔离级快照前漏门锁 Write Skew（`full`, `concurrency-race`, `ontology, plan, engine`）；⑦ 方案 2A `PolicyExpr` `Not(IsLive*/Has/OnlyToExclude)` 匿名绕过与空外键泄漏（`full`, `admission-policy`, `plan, sql_compiler, engine`）；⑧ `OutcomeSpec::Projected` 行级策略读集漏接入冲突图与擦除校验器（`full`, `plan-inference`, `plan`）；⑨ Mode D `FoldSortKey` 声明序破平错位与 `OrderSpec` 优先级反转（`full`, `event-folding`, `engine`）；⑩ `ReadCommitted + Shared` 根锚 `MatchBorn` Mode D 子表全表锁退化（`full`, `concurrency-race`, `engine`）；⑪ `fire_due_timer` `need_root_retry` 缺退避与 `populate_lookup_edge_activity` / `unanchorable_ents` 漏传（`lightweight` 或拆 2 篇视 `escape-proof` 归属，`concurrency-race` / `plan-inference`, `plan, engine` — 若拆分则为 12 篇，仍 ≤ 7 篇/步）。
  2. `red-first` 证明严格按 `.agents/skills/escaped-defect/SKILL.md` 第 4 节执行：对仅依赖旧公开接口的回归测试，优先在对应修复前紧邻提交运行 `bash scripts/escape-proof.sh`；若同包前序步新增了公开字段（如 `allow_external_receipt`）导致全包覆盖到更旧 ref 报 `red [compile-failure]`，则按 Task 降级分支使用临时 `git worktree` 单文件黑盒覆盖取得真实的 `red [test-failure]` 与 `green` 证明（绝不修改 `scripts/escape-proof.sh`）。
  3. 门禁分层：`M-01`、`M-02` 终验在干净克隆运行全部受影响新内核包 + 架构门禁（`fmt`、`.mbti` 零分叉、`check --deny-warn` `native`/`js`/`wasm-gc`、`test --target wasm-gc`、`must-not-compile.sh`、`every-bound-is-needed.py` 21/21 冻结 v2 零 diff、`native` + `js` 完整新内核四包 + `v2_comparison_test` 测试，约 `4–6m`）；`M-03-S1` 只改文档不跑 25m `ci.sh`；`M-03-S2` 在干净克隆运行完整 `bash scripts/ci.sh`（0..6 全阶段约 `25m`）+ `500` & `501..550` 双目标差分。
- **理由**：遵守「逐项语义裁定首步 4–6 条微验收校准口径」规范，同时避免在冻结包零改动前提下重复消耗 50+ 分钟无效重跑。
- **证据**：`.agents/skills/escaped-defect/SKILL.md`、`docs/escaped-defects/README.md`、`docs/new-engine-concurrency-and-oracle/retro.md`。
- **被否替代方案**：一次性在一步塞入 11 篇台账直接交审（违背高密度语义步 4–6 条首步校准经验）；或每个中间里程碑都重复跑 25m 冻结包全测。
- **返工后果**：局限于 `M-03`。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与分支 | 状态 |
|---|---|---|---|---|
| `R-01` | 方案 1A 新增 `allow_external_receipt~ : Bool = false` 是否破坏既有 1250 处 `InteractionDecl` 构造、`must-not-compile` 或漏掉既有 `settle_external_receipt` 调用点 | `D-01` | 立项期 `E2` 全仓 `rg` 普查证实 0 处结构体字面量、0 处 `must-not-compile` 引用、精确 3 个交互需标注 | **已退休（`d0`）** |
| `R-02` | `OutcomeSpec::Projected` 策略读集接入冲突图后是否导致三条生产竖切 21/30 `ReadCommitted` 分类退化 | `D-03` | 立项期 `E4` 核实 `bk_booking`/`pay_ledger_entry` 0 策略、`deact_profile_note` 仅同表 `pol_note_owner` 且已在 Group 1 (`Serializable`) | **已退休（`d0`）** |
| `R-03` | 方案 1A 在单锚树/多锚组及带 `external_process_settlement` 组合调用下是否存在锁序反转或误禁用非回执单锚树 `NoGate` | `D-01` | `M-01-S1` 通过 PG 18 16/40 轮对抗并发实测（0 Write Skew/0 死锁）+ `m03_s1` `NoGate` 回归消除；若发现跨组 EP 组合锁序反转则该组合 Fail-Closed 退回 `Serializable` | **已退休（`c=2` / `M-01`）** |
| `R-04` | `ReadCommitted + Shared` 根锚 `MatchBorn` 在无物理 FK 孤儿行与混合 `MatchByColEq + MatchBorn` 下是否出现漏载或子表全表扫描 | `D-05` | `M-01-S2` 通过 `EXPLAIN` 零 Seq Scan 验证 + 有/无物理 FK 并发回归消除；若某表达式不可静态求值则按既有路径保留全表兜底并验证无漏载 | **已退休（`c=2` / `M-01`）** |
| `R-05` | 方案 2A 将 `IsLive*` 空主体与兜底改为 `NULL::boolean` 后，除 `m02_s1_policy_expr_sql_test.mbt` 外是否影响其他既有测试 | `D-02` | `M-02-S1` 跑满 `sql_compiler`/`plan`/`engine` 双目标全量测试消除；若发现其他测试依赖旧 fail-open 行为则按规范逐条判定并归档 | **已退休（`c=4` / `M-02`）** |
| `R-06` | `FoldSortKey` 声明序优先 + `OrderSpec` `Some` 优先 + `D-10` 下界收紧 + 随机生成器 4 维扩充是否引发既有折叠分叉或 CI 100 种子超时（`> 30s`/目标） | `D-04`, `D-07` | `M-02-S2` 跑满全量折叠测试 + `100`/`500`/`501..550` 双目标计时消除；若 100 种子超 `30s` 则调优新增特性触发率同时保持所有算子计数 `> 0` | **已退休（`c=4` / `M-02`）** |
| `R-07` | 多步改动同包后整包 `escape-proof.sh` 对旧 ref 的编译兼容，以及干净克隆全仓 `ci.sh` 在重负载下的稳定性 | `D-08` | `M-03-S1/S2` 按 Task 降级分支使用紧邻 pre-fix ref 或临时 `git worktree` 单文件黑盒覆盖取真实 `red [test-failure]`，并在干净克隆完成完整 `bash scripts/ci.sh` | **已退休（`c=7` / `M-03`）** |

## 5. 验收契约

### 契约 1：并发隔离与静态分析闭合（对应核心目标 1：`REQ-01`、`REQ-02`、`REQ-04`、`REQ-06`、`REQ-07`）
- **适用条件、应有结果与结束依据**：涵盖所有 `InteractionDecl` 声明、`settle_external_receipt` 调用、`OutcomeSpec::Projected` 交互、`ReadCommitted + Shared` 根锚 `MatchBorn` Mode D、`src/engine` 全部重试分支与 `concurrency_plan.mbt` 全部 `Lookup` 边传播；全部 A 类回归/并发/EXPLAIN 用例通过、B-1 全集 0 漏项且 C-2 锁序复核无阻塞时结束。
- **人口的权威来源**：
  - B-1：`src/` 全部 `settle_external_receipt(` 调用（34 处）与 `InteractionDecl::new` 构造（1250 处）；`src/engine/` 全部重试循环 `continue` 分支（19 处）；`src/plan/concurrency_plan.mbt` 全部 `parent_ref_col != "id"` 检查（5 处）及 `OutcomeSpec::Projected` 4 处规划入口。
  - A：`src/plan` 并发规划单测、`src/engine` PG 18 对抗并发测试（16/40 轮单锚树与多锚组 `settle_external_receipt` vs `dispatch`、双表 `Projected` 跨表策略并发与 `_Gate_Erasure_`、Mode D `MatchBorn` `EXPLAIN` + 并发）以及既有 `m03_s1`/`m03_s2`/`m03_s3`/`m03_s32` 全套回归。
- **信任基**：MoonBit 1.0 编译器、PostgreSQL 18 真实 MVCC/锁管理器与 `EXPLAIN` 计划器（`127.0.0.1:55439`）、`scripts/every-bound-is-needed.py` 与 `scripts/must-not-compile.sh`。
- **未知即失败**：任何未归类的 `settle_external_receipt` 调用、未带退避的重试 `continue`、任何 Write Skew / 死锁 / `Seq Scan` 子表全表加锁、或非回执单锚树意外失去 `NoGate` 均判失败。
- **残余容忍**（抄录自 Task「价值判断」）：B-1 漏项残余 = `0`；PG 18 对抗并发（16/40 轮交错）Write Skew 与死锁残余 = `0`；A 类测试失败与 `#skip` = `0`；C-2 未闭合阻塞项 = `0`。
- **资格化方式**：对每项修复在修复前 ref（`340202c5` 或紧邻提交）运行对应回归/并发/EXPLAIN 测试证明可复现失败（`red [test-failure]`），修复后双目标/三目标 `green`；C-2 由验收者独立对照代码 diff 与 PG 18 实测复核锁序 DAG 无环。
- **一次真实切片上的运行（`d0`）**：
  - 清单位置：`evidence/d0/e2_structural_census.log`、`evidence/d0/e3_contract_slices.log`、`evidence/d0/e4_vertical_slices_projected.log`。
  - 实测计数：A 类现有并发测试切片 **22 通过 / 0 失败 / 0 未知**（`m03_s1` 10、`m03_s32` 4、`m03_s1_vertical_slices_listing` 1、`m03_s2_01/06/09` 7）；B-1 基线普查识别出当前待修缺口 4 处（`outbox_timer.mbt:2656` 1/19 重试缺退避、`Lookup` `parent_ref_col != "id"` 1/5 缺失、`settle_external_receipt` 6 处调用待显式声明、`Projected` 4 处规划入口待接入）。
  - 实际处理成员数：`22` 个测试 + `58` 个结构普查点；实测单位成本：`~0.09s / 测试`（22 测试总墙钟 `2s`）。

### 契约 2：`PolicyExpr` 方案 2A、Issue `#63` 形式语义与差分裁判加固（对应核心目标 2：`REQ-03`、`REQ-05`、`REQ-08`）
- **适用条件、应有结果与结束依据**：涵盖全仓 4 处 `PolicyExpr` 写者、Mode D `FoldSortKey`/`NormOrderKey` 与 `RefOracleDb` `RefusalKey`/`on_zero_match_refuse`、`D-10` 故障注入与 `m02_s3` 扩维随机差分（100 CI + `1..500` + `501..550` 双目标）；全部 A 类正反回归与故障注入通过、B-1 4/4 写者闭合、B-2 声明种子域 0 失败且新增算子命中 `> 0` 时结束。
- **人口的权威来源**：
  - B-1：`src/` 全部 `PolicyExpr::` 编译/求值/校验实现（`compile_policy_expr_sql`、`eval_policy_branch_for_caller_pre_sql`、`validate_vector_indexes_policies_and_outcomes`、`RefOracleDb::eval_policy_expr`）。
  - A：`src/plan` 编译期拒绝单测、`src/sql_compiler` SQL 单测（`native`/`js`/`wasm-gc`）、`src/engine` PG 18 4 维策略正反测试、平局 `SharedTransition` 与同层多声明同时 `Refuse` 差分测试、`D-10` `_version` 下界故障注入测试。
  - B-2：`src/engine/m02_s3_random_diff_oracle_test.mbt` 确定性随机种子域 `1..100`（CI）、`1..500`（全量验收）与 `501..550`（样本外），跨 `native` 与 `js` 双目标。
- **信任基**：MoonBit 1.0 编译器、PostgreSQL 18 真实执行引擎、独立内存参考裁判 `RefOracleDb`（经 4 路故障注入 + 本轮 `D-10` 下界故障注入验证判别力）。
- **未知即失败**：任何匿名放行、任何正常已登录用户被 `NULL` 脏行投毒拒绝、任何差分引擎/裁判偏差、任何新增覆盖维度命中计数为 `0` 均判失败。
- **残余容忍**（抄录自 Task「价值判断」）：B-1 漏项 = `0`；B-2 在 `1..100`、`1..500` 与样本外 `501..550`（`native` + `js`）失败残余 = `0`（结论限于生成器可达语法空间与种子域）；A 类与 C-2 未闭合阻塞项 = `0`。
- **资格化方式**：方案 2A 与 Issue `#63` 修复均须在修复前 ref 拿 `red [test-failure]`、修复后双/三目标 `green`；`D-10` 下界收紧通过定向故障注入（模拟跳过一层直写 `_version` 递增）证明新裁判可检出而旧裁判放过；随机差分通过 `501..550` 样本外种子证明无过拟合。
- **一次真实切片上的运行（`d0`）**：
  - 清单位置：`evidence/d0/e3_contract_slices.log`。
  - 实测计数：`m02_s1`（1/1）、`issue_65` SQL（1/1）、`issue_65` PG（1/1）、`m02_s3` `AXIOM_DIFF_SEEDS=10` `native`（2/2，`264` 步）与 `js`（2/2，`264` 步），共 **7 通过 / 0 失败 / 0 未知**。
  - 实际处理成员数：`10` 种子（双目标共 `20` 次种子执行、`528` 步）+ `3` 专项测试；实测单位成本：**`0.20s / 种子 / 目标`**（10 种子 `native 2s`、`js 2s`；外推 100 种子约 `20s`/目标，500 种子约 `75–100s`/目标）。

### 契约 3：架构纯洁性、`escaped-defect` 台账闭环与全仓零退化终验（对应核心目标 3：`REQ-09`、`REQ-10`）
- **适用条件、应有结果与结束依据**：涵盖 21 个冻结 `v2` 包 + `README.mbt.md`、`scripts/`、全部 4 个新内核公开包 `.mbti` 与 `wasm-gc`、工作树保留文件、`docs/escaped-defects/` 本轮新增全部条目（11 篇）以及干净隔离克隆完整 `bash scripts/ci.sh`；全部静态与动态门禁 exit `0` 且 11 篇台账逐篇全查通过时结束。
- **人口的权威来源**：
  - B-1：`scripts/every-bound-is-needed.py` 冻结清单（21 包 + `README.mbt.md`）与 `SqlPlanOp` 56 变体双射；`scripts/must-not-compile.sh` 27 条负例 + 4 内部包；`docs/escaped-defects/` 本轮新增的全部条目文件（`M-03-S1` 5 篇基线 + `M-03-S2` 6 篇本轮深审）。
  - C-1（固定人口全查）：本轮新增全部 11 篇台账条目，对照 `.agents/skills/escaped-defect/SKILL.md` 与 `docs/escaped-defects/README.md` 逐篇独立裁定（不抽样），裁定记录写入 `new-engine-review-closure-acceptance.md`。
  - A：干净隔离克隆上完整 `bash scripts/ci.sh`（阶段 0..6）。
- **信任基**：`scripts/ci.sh`、`scripts/must-not-compile.sh`、`scripts/every-bound-is-needed.py`、`git cat-file -e`、`git status`/`git diff`。
- **未知即失败**：任何非封闭词表值、任何不可解析的 `fix-commit`、任何缺失的逃逸证明或 `red-first` 证据、任何冻结包 diff 或未跟踪文件、任何 `.mbti` 双目标分叉或 `ci.sh` 阶段非零退出均判失败。
- **残余容忍**（抄录自 Task「价值判断」）：B-1 漏项 = `0`；C-1 未闭合台账阻塞项 = `0`；`bash scripts/ci.sh` 失败与 `#skip` = `0`；工作树保留文件误改/误提交 = `0`。
- **资格化方式**：A/B-1 由既有确定性门禁脚本与 `git cat-file -e` 核验；C-1 在 `M-03-S1` 先以 5 篇微验收切片校准口径，再于 `M-03-S2` 全查剩余 6 篇。
- **一次真实切片上的运行（`d0`）**：
  - 清单位置：`evidence/d0/e1_baseline_static.log`、`evidence/d0/e2_structural_census.log`。
  - 实测计数：`E1` 静态 + `wasm-gc` **178 通过 / 0 失败 / 0 未知**（`21/21` 冻结 v2 零 diff、`27/27+4` 负例、`56/56` 双射，墙钟 `3s`）；`E2` 既有 `2026-12-30-issue-64..74-*.md` 11 篇样本元数据 + `git cat-file -e` **11 通过 / 0 失败 / 0 未知**（`<1s`）。
  - 实际处理成员数：`178` 个纯包测试 + `11` 篇台账样本；实测单位成本：静态门禁 `3s/次`，台账机器校验 `<0.1s/篇`，完整 `ci.sh` 引用上轮实测 `~25m/次`。

## 6. 圈计划

### `M-01`：高危并发与静态分析闭合（竖切，优先退休 `R-03`、`R-04`）
- **可观察结果**：方案 1A 全栈生效（声明 + 规划禁 `NoGate`/禁 Layer-2 救援 + 快照前排他组门锁 + 未声明拒绝 + 非回执 `NoGate` 保留）；`OutcomeSpec::Projected` 行级策略读集闭合进冲突图/擦除/白名单；`ReadCommitted + Shared` 根锚 `MatchBorn` Mode D 零子表全表加锁；`fire_due_timer` 19/19 退避闭环与 `Lookup` 不动点/非主键 `unanchorable_ents` 闭合。
- **覆盖要求**：`REQ-01`、`REQ-02`、`REQ-04`、`REQ-06`、`REQ-07`。
- **前置里程碑**：无（首个竖切里程碑）。
- **退休风险**：`R-03`、`R-04`。
- **进度量**：`M01-未闭环并发与静态分析项数(down)`，初值 `4`（① 方案 1A、② `Projected` 策略读集、③ Mode D `MatchBorn` 局部作用域、④ `fire_due_timer` 退避 + `Lookup` 传播）。
- **估算圈数**：`2` 圈（依据：`M-01-S1` 1 圈 + `M-01-S2` 1 圈）。
- **验收命令**（`M-01` `待审` 时执行）：
  - `moon fmt --check`、`moon info` + `.mbti` 双目标零分叉校验、`moon check --deny-warn --target native`、`moon check --deny-warn --target js`、`moon test --target wasm-gc ./src/ontology ./src/plan ./src/sql_compiler`、`bash scripts/must-not-compile.sh`、`python3 scripts/every-bound-is-needed.py`
  - `moon test --target native ./src/ontology ./src/plan ./src/sql_compiler ./src/engine ./src/v2_comparison_test`
  - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/ontology ./src/plan ./src/sql_compiler ./src/engine ./src/v2_comparison_test`
- **量反映不了的完成条件**：方案 1A 与 `Projected` / `MatchBorn` 均具真实先红后绿证据；PG 18 16/40 轮对抗并发 0 Write Skew / 0 死锁；非回执单锚树 `NoGate` 零退化；三条生产竖切 21/30 `ReadCommitted` 零退化；全局锁序无环复核通过。
- **初始步划分**：
  - **`M-01-S1`**（方案 1A 端到端竖切）：实现 `REQ-01` + `REQ-02`（`src/ontology/schema.mbt` + `.mbti`、3 处既有测试交互标注、`src/plan/concurrency_plan.mbt`、`src/engine/causal_external_process.mbt` + `src/engine/dispatch.mbt`、规划单测与 PG 18 单锚树/多锚组 16/40 轮对抗并发回归、先红后绿证据）。
  - **`M-01-S2`**（`Projected` 策略读集 + Mode D `MatchBorn` 作用域 + 退避与 Lookup 闭合）：实现 `REQ-04` + `REQ-06` + `REQ-07`（`src/plan/compile.mbt` + `concurrency_plan.mbt`、`src/engine/dispatch.mbt` + `set_pushdown.mbt` + `outbox_timer.mbt`、规划单测、PG 18 双表 `Projected` 策略并发与 `_Gate_Erasure_` 测试、`EXPLAIN` 零子表全表扫描与有/无物理 FK 并发测试、先红后绿证据、执行 `M-01` 完整受影响包双目标门禁并标 `M-01` `待审`）。

### `M-02`：`PolicyExpr` 方案 2A、Issue `#63` 形式语义与差分裁判加固（退休 `R-05`、`R-06`）
- **可观察结果**：方案 2A 在 `plan` / `sql_compiler` / `query.mbt` / `RefOracleDb` 全链路闭环（匿名 Fail-Closed + `Has` 抗 `NOT IN` 投毒 + `OnlyToExclude` 静态封口）；Mode D `FoldSortKey`/`NormOrderKey` 与 `RefOracleDb` `RefusalKey`/`on_zero_match_refuse` 严格对齐 Issue `#63`；参考裁判收紧并经故障注入验证；扩维随机差分在 CI 100 种子与终验 `500` + 样本外 `501..550` 双目标零失败。
- **覆盖要求**：`REQ-03`、`REQ-05`、`REQ-08`。
- **前置里程碑**：`M-01`。
- **退休风险**：`R-05`、`R-06`。
- **进度量**：`M02-未闭环语义与差分项数(down)`，初值 `3`（① 方案 2A 全链路、② Issue `#63` `FoldSortKey`/`RefusalKey` 对齐、③ 参考裁判收紧 + 随机差分扩维 500+50）。
- **估算圈数**：`2` 圈（`M-02-S1` 1 圈 + `M-02-S2` 1 圈）。
- **验收命令**（`M-02` `待审` 时执行）：
  - 同 `M-01` 受影响新内核全套门禁（`fmt` / `.mbti` / `check` / `wasm-gc` / `must-not-compile` / `every-bound-is-needed` / `native` + `js` 5 包全测）
  - `AXIOM_DIFF_SEEDS=100` 双目标耗时核验（`< 30s`/目标）
  - `AXIOM_DIFF_SEEDS=500` 与 `AXIOM_DIFF_SEED_START=501 AXIOM_DIFF_SEEDS=50`（`native` + `js` 双目标）0 失败且全部新增算子计数 `> 0`
- **量反映不了的完成条件**：方案 2A 4 维读写回归（含可空脏行零投毒）与 Issue `#63` 平局/多拒绝差分均具先红后绿证据；`D-10` 下界收紧有故障注入红绿证据；`issue_64_65_66_*` 顶层 `PolicyMode::OnlyToExclude` 零退化。
- **初始步划分**：
  - **`M-02-S1`**（方案 2A 全栈闭合）：实现 `REQ-03`（`src/plan/query_plan.mbt`、`src/sql_compiler/query_sql.mbt`、`src/engine/query.mbt`、`src/engine/m02_s2_oracle_ref_test.mbt`、`m02_s1_policy_expr_sql_test.mbt` 更新 + `plan`/`sql_compiler`/PG 18 四维正反回归 + 先红后绿证明）。
  - **`M-02-S2`**（Issue `#63` 对齐 + 裁判收紧 + 随机差分扩维）：实现 `REQ-05` + `REQ-08`（`src/engine/fold.mbt`、`m02_s2_oracle_ref_test.mbt`、`m02_s2_oracle_slice_test.mbt` 故障注入与平局/多拒绝回归、`m02_s3_random_diff_oracle_test.mbt` 4 维扩充 + `AXIOM_DIFF_SEED_START`、跑满 `100`/`500`/`501..550` 双目标与 `M-02` 全部受影响包门禁并标 `M-02` `待审`）。

### `M-03`：`docs/escaped-defects/` 合规台账闭环与全仓干净克隆终验（退休 `R-07`）
- **可观察结果**：步骤 0/1/2 基线 5 篇 + 本轮深审 6 篇（共 11 篇）合规 `docs/escaped-defects/` 条目全部落库且每条 `fix-commit` 可解析、证据完整；干净隔离克隆完整 `bash scripts/ci.sh`（0..6 全阶段）+ `500` & `501..550` 双目标差分 0 失败；冻结包与工作树保留文件 100% 洁净。
- **覆盖要求**：`REQ-09`、`REQ-10`。
- **前置里程碑**：`M-02`。
- **退休风险**：`R-07`。
- **进度量**：`M03-未闭环台账条目数(down)`，初值 `11`（5 篇基线 + 6 篇本轮深审）。
- **估算圈数**：`2` 圈（`M-03-S1` 微验收 5 篇 + `M-03-S2` 剩余 6 篇与全仓终验）。
- **验收命令**（`M-03` `待审` 时执行）：
  - 全部 11 篇新增 `docs/escaped-defects/` 条目封闭词表 + `git cat-file -e` 全检 + 逐篇语义全查
  - 干净隔离克隆上完整 `bash scripts/ci.sh`（0..6 全阶段 exit `0`）
  - 干净隔离克隆上 `AXIOM_DIFF_SEEDS=500` 与 `AXIOM_DIFF_SEED_START=501 AXIOM_DIFF_SEEDS=50`（`native` + `js` 双目标）exit `0`
  - 工作树保留文件与 `21/21` 冻结 `v2` 包零污染终检
- **量反映不了的完成条件**：每篇台账的逃逸证明、`red-first` 命令与输出、同类普查表与同 `mechanism` 历史检索均真实可复跑；无任何 `git add -A` 误提交。
- **初始步划分**：
  - **`M-03-S1`**（5 篇基线逃逸缺陷台账微验收校准切片）：为步骤 0/1/2 已修复的 5 项基线缺陷（`29d865a6`、`3a6925ff` x3、`d885645e`）跑实逃逸证明与 `red-first` 证据并提交 5 篇合规条目（只改 `docs/escaped-defects/`，免跑 25m `ci.sh`，校准台账口径）。
  - **`M-03-S2`**（6 篇本轮深审台账 + 全仓干净克隆终验）：按已校准口径提交本轮 6 篇深审逃逸缺陷台账，运行完整 `bash scripts/ci.sh`（0..6 阶段）+ `500` & `501..550` 双目标差分与工作树终检，标 `M-03` `待审`。

## 7. 估算与硬预算

- **预计总圈数 `C = 6`**（`M-01`: 2 圈、`M-02`: 2 圈、`M-03`: 2 圈；若含 1–2 次局部返工预计实际落点 `6–8` 圈，下一次核对点为 `M-01` 结束 `c=2`）。
- **单位成本与假设**：
  - 引用上一轮同仓库实测（`docs/new-engine-concurrency-and-oracle/retro.md`）+ 本轮 `d0` 实测（`evidence/d0/e1..e3`）：
    - 常规代码步工作者墙钟中位 `~21m/步`（4 步约 `84m`）；常规验收圈墙钟中位 `~8m/圈`（5 圈约 `40m`）；
    - `M-03-S1` 文档微验收步约 `~12m` + 验收 `~6m`；
    - `M-03-S2` 全仓终验步（含完整 `25m` `ci.sh` + `3m` 550 种子双目标）约 `~40m` + 干净克隆终验 `~32m`；
    - 独立评审 `~5m/次`。
  - 假设：无须修改冻结 `v2` 包或 `scripts/`，本地 Docker PostgreSQL 18（`127.0.0.1:55439`）持续就绪，无外部网络依赖。
- **用户硬预算（独立于估算，不随估算上调）**：
  - 外部付费 API 费用限额：**`0`**（来源：Task「价值判断」第 3 条）；当前已用量：**`0`**。
  - 模型放置硬约束：主 agent `Gemini Neon (XHigh)`，独立评审 / 工作者 / 验收者均为 `Gemini Neon (High)`（来源：用户指令与 Task「模型放置」）。
