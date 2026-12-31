# `OutcomeSpec::Projected` 行级可见性 `PolicySpec` 读集漏接入并发冲突图、擦除门锁与白名单校验

```escaped-defect
issue: #78
tier: full
mechanism: plan-inference
module: plan
lanes: compile, pg, concurrency, fuzz
status: closed
fix-commit: 6854a55f1d76b487bebef8bc48802f73bd6d7d81
```

同机制既有条目：`grep -l 'mechanism: plan-inference' docs/escaped-defects/*.md` 在新增本批（`M-03-S2`）条目前共命中 6 篇既有条目（`2026-12-20-business-transaction-dispatch-isolation.md`、`2026-12-20-handler-dispatch-isolation.md`、`2026-12-23-binding-id-hides-a-view-in-the-plan.md`、`2026-12-24-a-computation-that-needs-serializable-is-run-at-less.md`、`2026-12-25-a-row-of-a-merged-entity-does-not-tell-its-links.md`、`2026-12-25-a-row-that-leaves-a-view-does-not-tell-its-links.md`），归入 `#78` 静态读写集完备性与冲突图闭合治理。

## Escaped defect

- 症状：在 `6854a55f` 之前，当交互声明 `OutcomeSpec::Projected(entity, cols)` 且目标实体 `entity` 挂载了行级可见性 `PolicySpec`（尤其是跨表 `Has(...)`、跨表 `EntityCol` 或引用主体表的 `IsLive(CallerId)`）时，规划器仅把投影列 `cols` 加入 `reads`，完全遗漏了运行期 `OutcomeSpec::Projected` 实际求值的行级 `PolicySpec` 读集，导致：
  1. 双表交叉读写的 `Projected` 跨表 `Has` 策略交互未被并入同一冲突组且错误分类为 `ReadCommitted`，在真实 PG 18 并发下破坏可线性化（24 轮对抗并发产生非可线性化结果）；
  2. `Projected` 实体策略引用主体实体 `IsLive(CallerId)` 时，交互的 `required_erasure_gates` 漏挂 `_Gate_Erasure_`；
  3. `Projected` 策略包含未锚定跨表 `EntityCol` 时，在 Layer-1 Check (d) 与 Layer-2 `outcome_foreign` 均漏检并错误放行 `ReadCommitted`。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `2c9aafda2e8086854f1df19277d46cba42471bca` 上：
    - 运行期 `src/engine/dispatch.mbt:5945` 对 `OutcomeSpec::Projected` 实际调用 `@sql_compiler.compile_entity_policies_sql(..., is_count_query=false)`（按 `src/sql_compiler/query_sql.mbt:2225` `effective_where_policies` 求值实体行级策略）；
    - 但规划期 `src/plan/compile.mbt:3232, 3282, 3332` 未将 `all_policies` 传入 `collect_full_rw_sets` 与 `derive_concurrency_and_isolation_plan`，`src/plan/concurrency_plan.mbt:482, 2704, 3432` 对 `OutcomeSpec::Projected` 仅记录 `cols` 读集，未采集实体有效策略读集、未扫描 `Has` 锚点、未执行 Layer-1 `check_policy_shared` 也未纳入 Layer-2 `outcome_foreign`。
  - 在 `2c9aafda` 上运行 `bash scripts/escape-proof.sh`：
    - `plan`: `*m01_s2_plan_req04*` 4/4 失败（跨表 `Has` 冲突组未合并 `0 != 1`、有效策略 `OnlyToExclude` 未收集 `0 != 1`、`required_erasure_gates` 漏挂主体擦除门、非锚定 `EntityCol` 错分 `ReadCommitted != Serializable`，`red [test-failure]`）；
    - `engine`: `m01_s2_engine_req04` 失败 `dual-table Projected cross-table policy MUST preserve linearizability (0 violations across 24 rounds)`（`red [test-failure]`）。
- 层：`plan`（`src/plan/compile.mbt`、`src/plan/concurrency_plan.mbt`）。
- 根因（机制，而不是看得见的失败）：运行期 `OutcomeSpec::Projected` 复用实体读策略过滤返回行，而编译期并发分析假设交互的全部策略读集仅来自 `caller_policy` / `caller_guards`，遗漏了 `OutcomeSpec::Projected` 隐式触发的实体 `PolicySpec` 读边，导致读写依赖图（`WW ∪ RW ∪ WR`）、擦除门锁图（`required_erasure_gates`）、Layer-1 锚定校验和 Layer-2 `outcome_foreign` 出现静态/动态读集失配。
  - 修复（`6854a55f`）：
    1. 在 `src/plan/concurrency_plan.mbt:238`（`6854a55f`）定义 `effective_projected_policies(all_policies, entity)`，严格镜像 `@sql_compiler.effective_where_policies(..., is_count_query=false)`（`Allow(AllowAll)` 短路 `Allow`/`OnlyBy`、保留全部 `OnlyToExclude`、忽略 `CountOnly`）；
    2. 将 `all_policies` 传入 `collect_full_rw_sets`（`src/plan/compile.mbt:3237, 3288`）与 `derive_concurrency_and_isolation_plan`（`src/plan/compile.mbt:3334`）；
    3. 在 `src/plan/concurrency_plan.mbt:601`（`collect_full_rw_sets`，同步闭合 `WW ∪ RW ∪ WR` 与 `required_erasure_gates`）、`:1884`（`scan_policy_has_anchors`）、`:2816-2845`（Layer-1 Check (d)，置于 `for ec in ec_reads` 之前以覆盖 `EntityCol`）、`:3234-3245, 3371-3383, 3450-3461`（`skip_redundant_prelock` / `is_trivial_single_birth` / `is_legacy_single_row_atomic` 跨行策略防护）及 `:3632-3642`（Layer-2 `outcome_foreign`）全入口闭合。
- 最近的现有测试（路径）：
  - `src/plan/m03_s1_concurrency_plan_test.mbt`（`m03_s1_02`、`m03_s1_06`）
  - `src/engine/m03_s2_adversarial_concurrency_test.mbt`（`m03_s2_06`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `2c9aafda` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/plan -f '*m03_s1_02*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/plan -f '*m03_s1_06*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*m03_s2_06*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有 `m03_s1_02`、`m03_s1_06`、`m03_s2_06` 仅测试了交互 `caller_policy` 上的 `IsLive` 与 `Has`，而三条生产竖切中的 `OutcomeSpec::Projected` 实体（`bk_booking`/`pay_ledger_entry` 无策略、`deact_profile_note` 仅同表策略且本就在 `Serializable` 组）未覆盖 `Projected` 跨表策略与主体擦除门挂载维度。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/plan/m01_s2_projected_and_lookup_test.mbt`（4 项 `m01_s2_plan_req04*` 规划单测，`native`/`js`/`wasm-gc`）：覆盖双表 `Projected` 跨表 `Has` 冲突组合并与 `Serializable`、有效策略过滤（忽略 `CountOnly` / `AllowAll` 短路 / 保留 `OnlyToExclude`）、`Projected` `IsLive(CallerId)` 挂载 `_Gate_Erasure_` 及 `EntityCol` 指向非锚定子表在 Layer-1 Check (d) 与 Layer-2 `outcome_foreign` 拒绝。
  - `src/engine/m01_s2_projected_matchborn_backoff_test.mbt`（`m01_s2_engine_req04`，PG 18 `native` + `js`）：双表 `Projected` 跨表策略 24 轮并发可线性化与 `_Gate_Erasure_` 实测。
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`：随机差分生成器纳入 `OutcomeSpec::Projected` 跨表 `PolicySpec` 维度。
- 类别普查（修复后；全仓 `OutcomeSpec::Projected` 规划入口普查）：

  | 规划入口（`src/plan/concurrency_plan.mbt`, `6854a55f`） | 作用 | 状态 |
  |---|---|---|
  | `effective_projected_policies`（`:238`） | 严格镜像 `@sql_compiler.effective_where_policies(..., is_count_query=false)` | covered（`m01_s2_plan_req04`） |
  | `collect_full_rw_sets`（`:601`） | 采集有效策略谓词与 `OnlyBy(col)` 读集，自动闭合 `WW ∪ RW ∪ WR`、`required_erasure_gates`、`verify_erasure_gate_isolation_for_nodes` 与 Layer-2 `G_SDG` | covered（`m01_s2_plan_req04` + `m01_s2_engine_req04`） |
  | `scan_policy_has_anchors`（`:1884`） | 登记 `Projected` 策略内 `Has` 跨表锚点需求 | covered（`m01_s2_plan_req04`） |
  | Layer-1 Check (d)（`:2816`） | 在 `for ec in ec_reads` 前执行 `check_policy_shared`，未锚定跨表策略降级 `Exclusive` / `Serializable` | covered（`m01_s2_plan_req04_n01`） |
  | `skip_redundant_prelock` / `is_trivial_single_birth` / `is_legacy_single_row_atomic`（`:3234, 3371, 3450`） | 含跨行/跨表 `Projected` 策略时禁止跳过预锁或退回无门锁特判 | covered（`m01_s2_plan_req04*` + 三条竖切零退化） |
  | Layer-2 `outcome_foreign`（`:3632`） | 跨行/跨表 `Projected` 策略禁止被 Layer-2 救出 `in_core` | covered（`m01_s2_plan_req04_n01`） |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`2c9aafda`）：
    - `bash scripts/escape-proof.sh --target native plan 2c9aafda '*m01_s2_plan_req04*'` → `Total tests: 4, passed: 0, failed: 4. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target native engine 2c9aafda '*m01_s2_engine_req04*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> plan HEAD '*m01_s2_plan_req04*'` → 三目标均 `Total tests: 4, passed: 4, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m01_s2_engine_req04*'` → 双目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 深度并发静态分析审查发现）。
- 依赖缺陷（仅 C2）：不适用。
