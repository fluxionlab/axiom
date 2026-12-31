# `populate_lookup_edge_activity` 单遍漏传无物理 FK 反向 `Lookup` 链且 `unanchorable_ents` 漏标非主键 `Lookup`

```escaped-defect
issue: #78
tier: full
mechanism: plan-inference
module: plan
lanes: compile
status: closed
fix-commit: 6854a55f1d76b487bebef8bc48802f73bd6d7d81
```

同机制既有条目：`grep -l 'mechanism: plan-inference' docs/escaped-defects/*.md` 在新增本批（`M-03-S2`）条目前共命中 6 篇既有条目（`2026-12-20-business-transaction-dispatch-isolation.md`、`2026-12-20-handler-dispatch-isolation.md`、`2026-12-23-binding-id-hides-a-view-in-the-plan.md`、`2026-12-24-a-computation-that-needs-serializable-is-run-at-less.md`、`2026-12-25-a-row-of-a-merged-entity-does-not-tell-its-links.md`、`2026-12-25-a-row-that-leaves-a-view-does-not-tell-its-links.md`），归入 `#78` 并发锚定图静态推导完备性治理。

## Escaped defect

- 症状：在 `6854a55f` 之前，`src/plan/concurrency_plan.mbt` 在构建并发锁锚定图时存在两处同源静态推导缺口：
  1. 当存在多跳链式反向 `DerivedDef::Lookup`（`A <- B <- C`，其中 `A <- B` 无物理外键且 `A` 可诞生 `MatchBorn`，`B` 与 `A` 之间因此激活反向回填，并经 `B` 的派生列传给 `C`）时，`populate_lookup_edge_activity` 仅单遍遍历 `ctx.derived_defs`，未将无物理 FK 反向回填 `Lookup` 输出列写回 `post_birth_changed_cols`，导致下游 `B <- C` 的 `lookup_reverse_active` 被错判为 `false`，`C` 脱离 `A -> B -> C` 锚定树而被错标为独立根锚；
  2. 当宿主实体 `host_ent` 存在活跃反向 `DerivedDef::Lookup` 且指向目标表的非主键列（`pointer_fk.parent_ref_col != "id"`）时，锚定图构建代码缺少 `else` 分支标记 `unanchorable_ents[host_ent] = true`，导致无法按 PK 锚定的宿主实体漏过不可锚定检查并被误当成根锚。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `2c9aafda2e8086854f1df19277d46cba42471bca` 的 `src/plan/concurrency_plan.mbt` 中：
    - `:84-196`（具体 `:193`）的 `populate_lookup_edge_activity` 对 `ctx.derived_defs` 仅执行单次 `for col_ref, def in ctx.derived_defs`，判定 `rev = ... || (tgt_can_birth && !has_fk)` 后直接写 `ctx.lookup_reverse_active[col_ref] = rev`，从不把 `col_ref` 及其 `closure_map` 下游列回填到 `post_birth_changed_cols`；
    - `:1654` 仅处理 `} else if pointer_fk.parent_ref_col == "id" { ... }`，缺少 `else` 分支对 `parent_ref_col != "id" && rev_act` 置 `unanchorable_ents[host_ent] = true`（而同一文件中其余 4 处 `parent_ref_col != "id"` 检查均显式标记了 `unanchorable_ents`）。
  - 在 `2c9aafda` 上运行 `bash scripts/escape-proof.sh`（`native` 与 `wasm-gc` 一致）：
    - `m01_s2_plan_req07: populate_lookup_edge_activity fixed-point propagates multi-hop unguarded reverse Lookup A <- B <- C` 失败：`s2_lkp_c MUST be anchored under s2_lkp_b -> s2_lkp_a, not a bogus root anchor`；
    - `m01_s2_plan_req07: active reverse Lookup with parent_ref_col != id marks host in unanchorable_ents` 失败：`s2_nid_host with active non-id reverse Lookup MUST be unanchorable, not a root anchor`。
- 层：`plan`（`src/plan/concurrency_plan.mbt`）。
- 根因（机制，而不是看得见的失败）：
  1. `populate_lookup_edge_activity` 在构造 `post_birth_changed_cols` 时仅从显式 `TransitionStmt` 写列出发做一次 `closure_map` 闭包，遗漏了「无物理 FK 目标表诞生回填」这一隐式写入源，且对 `ctx.derived_defs` 仅跑单遍循环，因此在 2 跳及以上无物理 FK 反向 `Lookup` 链上丢失传递活跃性；
  2. 锚定边推导在 `DerivedDef::Lookup` 处遗漏了与其他 4 类衍生边一致的 `parent_ref_col != "id"` Fail-Closed `unanchorable_ents` 标记分支。
  - 修复（`6854a55f`）：
    1. `src/plan/concurrency_plan.mbt:178-231`（`6854a55f`）：将 `lookup_reverse_active` 计算改写为 `while changed` 不动点迭代，每当任意 `DerivedDef::Lookup` 判定 `rev == true` 时将 `col_ref` 及其 `closure_map` 下游列并入 `post_birth_changed_cols` 直至收敛；
    2. `src/plan/concurrency_plan.mbt:1797-1804`（`6854a55f`）：在 `DerivedDef::Lookup` 的 `else if pointer_fk.parent_ref_col == "id"` 之后补齐 `else { if rev_act { unanchorable_ents[host_ent] = true } }`。
- 最近的现有测试（路径）：
  - `src/plan/m03_s1_concurrency_plan_test.mbt`（`m03_s1_01`、`m03_s1_08`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `2c9aafda` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/plan -f '*m03_s1_01*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/plan -f '*m03_s1_08*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有 `m03_s1_01` 与 `m03_s1_08` 仅覆盖了单跳且引用目标 `"id"` 主键的 `Lookup` 边，从未覆盖 2 跳及以上无物理 FK 诞生触发的链式反向 `Lookup`（`A <- B <- C`）以及 `parent_ref_col != "id"` 的活跃反向 `Lookup` 不可锚定维度。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/plan/m01_s2_projected_and_lookup_test.mbt`（2 项 `m01_s2_plan_req07` 规划单测，`native` / `js` / `wasm-gc`）：覆盖三表多跳无物理 FK 反向 `Lookup` 链 `A <- B <- C` 的不动点传递锚定，以及 `parent_ref_col != "id"` 活跃反向 `Lookup` 将宿主标入 `unanchorable_ents`。
- 类别普查（修复后；`src/plan/concurrency_plan.mbt` 全部 `parent_ref_col != "id"` 与衍生边锚定校验普查）：

  | 锚定边来源（`src/plan/concurrency_plan.mbt`, `6854a55f`） | `parent_ref_col != "id"` 处理 | 多跳反向传播处理 | 状态 |
  |---|---|---|---|
  | `EntitySpec.fks` 物理外键边 | 仅对 `parent_ref_col == "id"` 建 PK 锚定边 | 物理 FK 阻止孤儿行提前存在 | covered（`m03_s1_01/04/08`） |
  | `DerivedDef::GroupAggregate` 锚定边 | `parent_ref_col != "id"` 标 `unanchorable_ents` | 经 `closure_map` 传递 | covered |
  | `DerivedDef::Extremum` 锚定边 | `parent_ref_col != "id"` 标 `unanchorable_ents` | 经 `closure_map` 传递 | covered |
  | `DerivedDef::KeyedProjection` 锚定边 | 整组 Fail-Closed（Layer-1 拒绝 `ReadCommitted`） | — | covered（`m03_s1_06`） |
  | `DerivedDef::Lookup` 锚定边（`:178-231, 1797-1804`） | 补齐 `parent_ref_col != "id" && rev_act` 标 `unanchorable_ents[host_ent] = true` | 改写为 `while changed` 不动点回填 `post_birth_changed_cols` + `closure_map` | covered（`m01_s2_plan_req07` × 2） |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`2c9aafda`）：
    - `bash scripts/escape-proof.sh --target native plan 2c9aafda '*m01_s2_plan_req07*'` → `Total tests: 2, passed: 0, failed: 2. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target wasm-gc plan 2c9aafda '*m01_s2_plan_req07*'` → `Total tests: 2, passed: 0, failed: 2. ESCAPE-PROOF: red [test-failure]`
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> plan HEAD '*m01_s2_plan_req07*'` → 三目标均 `Total tests: 2, passed: 2, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 深度规划器静态分析审查发现）。
- 依赖缺陷（仅 C2）：不适用。
