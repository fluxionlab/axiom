# `ReadCommitted + Shared` 根锚 `MatchBorn` Mode D 因空预锁表与晚求值退化为子表全表加锁

```escaped-defect
issue: #78
tier: full
mechanism: concurrency-race
module: engine
lanes: wbtest, pg, concurrency
status: closed
fix-commit: 6854a55f1d76b487bebef8bc48802f73bd6d7d81
```

同机制既有条目：`grep -l 'mechanism: concurrency-race' docs/escaped-defects/*.md` 在新增本批（`M-03-S2`）条目前共命中 6 篇既有条目（`2026-12-23-cleanup-acts-on-a-definition-it-did-not-admit.md`、`2026-12-24-a-due-trigger-dispatches-after-it-was-taken-away.md`、`2026-12-24-a-list-changed-during-the-call-changes-what-the-call-does.md`、`2026-12-24-a-task-that-has-been-applied-takes-another-result.md`、`2026-12-30-issue-71-ep-same-pk-recreate-fence-collision.md`、`2026-12-31-issue-78-mode-c-ivm-lookup-anchor-overlock.md`），归入 `#78` `ReadCommitted + Shared` Mode D 局部行锁作用域与零全表锁治理。

## Escaped defect

- 症状：在 `6854a55f` 之前，当冲突组运行在 `ReadCommitted + Shared` 下，交互包含根锚实体的 `MatchBorn`（纯新生，或 `MatchByColEq + MatchBorn` 混合），且根实体挂载了由子表驱动的 `Extremum`、不可差值 `GroupAggregate` 或无物理 FK 反向 `DerivedDef::Lookup` 而进入 Mode D 逐行折叠时：
  1. 纯根锚 `MatchBorn` 合法拥有 0 条 `unified_prelocks`，`execute_dispatch_attempt_in_tx` 将 `active_prelocked_pks` 置为 `None`，导致 `compute_fold_entity_scopes` 退回无 `WHERE` 过滤的全表 `SELECT "id", "_version", "root_id", "score" FROM "<child>" ORDER BY "id" COLLATE "C" ASC FOR NO KEY UPDATE`，在 5,000 行表上退化为 `Seq Scan` 全表行锁，破坏 `ReadCommitted + Shared` 并发隔离并制造死锁与延迟悬崖；
  2. 混合 `MatchByColEq + MatchBorn` 或反向 `DerivedDef::Lookup` 场景下，`MatchBorn` 根锚 PK 直到 `try_scope_agg_or_ext_by_prelock` 之后才求值，同样导致子表无法按锚点集合索引过滤而回退全表锁（或在无物理 FK 孤儿行场景下漏载匹配子行）。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `2c9aafda2e8086854f1df19277d46cba42471bca` 上：
    - `src/engine/dispatch.mbt:4699` 写作 `if is_rc_tx && !effective_exclusive_group_gate && prelocked_pks_by_ent.length() > 0 { Some(prelocked_pks_by_ent) } else { None }`，使纯 `MatchBorn`（空 `prelocked_pks_by_ent`）恒走 `None`；
    - `src/engine/set_pushdown.mbt:6455, 6873, 6972, 6993` 的 `compute_fold_entity_scopes` 直接用原始 `prelocked_pks_by_ent` 调用 `try_scope_agg_or_ext_by_prelock`（及后续 `DerivedDef::Lookup` 分支），未预先合并 `active_decls` 中的静态可求值 `MatchBorn` / `MatchKeyOrBorn` PK。
  - 在 `2c9aafda` 上运行 `bash scripts/escape-proof.sh`：
    - `m01_s2_engine_req06_fk` 失败：`born_root MUST NEVER issue unscoped full-table lock on s2e_child_fk: SELECT "id", "_version", "root_id", "score" FROM "s2e_child_fk" ORDER BY "id" COLLATE "C" ASC FOR NO KEY UPDATE`；
    - `m01_s2_engine_req06_nofk_and_mixed` 失败：`pure MatchBorn MUST NOT full-table lock s2e_child_nf: SELECT "id", "_version", "root_id", "score" FROM "s2e_child_nf" ORDER BY "id" COLLATE "C" ASC FOR NO KEY UPDATE`；
    - `m01_s2_engine_wb_req06_n03` 失败：`N-03: s2wb_child MUST be indexed-scoped via MatchBorn scope_anchor_pks, not full-table loaded`。
- 层：`engine`（`src/engine/dispatch.mbt`、`src/engine/set_pushdown.mbt`）。
- 根因（机制，而不是看得见的失败）：Mode D 局部作用域分析把「`prelocked_pks_by_ent` 非空」误当作「存在可用锚点主键集」的必要条件，同时把 `MatchBorn` / `MatchKeyOrBorn` 静态主键提取放在 `try_scope_agg_or_ext_by_prelock` 与反向 `DerivedDef::Lookup` 作用域构建之后，导致 `MatchBorn` 根锚在 `ReadCommitted + Shared` 下无法生成 `fk_col = ANY($arr)` 索引过滤谓词，被迫退回无 `WHERE` 的全表 `FOR NO KEY UPDATE`。
  - 修复（`6854a55f`）：
    1. `src/engine/dispatch.mbt:4699-4706`（`6854a55f`）：在 `is_rc_tx && !effective_exclusive_group_gate` 成立时始终传入 `Some(prelocked_pks_by_ent)`（即使为空 Map 也不再退为 `None`）；
    2. `src/engine/set_pushdown.mbt:6877-7140`（`6854a55f`）：在 `try_scope_agg_or_ext_by_prelock` 与 `DerivedDef::Lookup` 分支之前构建合并锚点主键表 `scope_anchor_pks_opt`，将 `prelocked_pks_by_ent` 与 `active_decls` 中全部静态可求值（`!expr_has_row_or_db_dep`）的 `MatchBorn` / `MatchKeyOrBorn` PK（含 batch items）合并（不可静态求值的实体按 Fail-Closed 移除，保底不漏载），并由 `GroupAggregate`、`Extremum` 及 `DerivedDef::Lookup` 分支统一消费 `scope_anchor_pks_opt` 生成精确 `fk_col = ANY($arr)` 索引查询。
- 最近的现有测试（路径）：
  - `src/plan/m03_s1_concurrency_plan_test.mbt`（`m03_s1_08`）
  - `src/engine/m03_s2_adversarial_concurrency_test.mbt`（`m03_s2_07`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `2c9aafda` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/plan -f '*m03_s1_08*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*m03_s2_07*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有 `m03_s1_08` 仅测规划期静态标记、`m03_s2_07` 仅覆盖已存在行的 `MatchById` 预锁更新路径，从未测试 `ReadCommitted + Shared` 下纯根锚 `MatchBorn`（0 预锁行）与混合 `MatchByColEq + MatchBorn` 进入 Mode D 时的子表 `EXPLAIN` 零 `Seq Scan` 及无物理 FK 孤儿行回填维度。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/engine/m01_s2_projected_matchborn_backoff_test.mbt`（`m01_s2_engine_req06_fk`、`m01_s2_engine_req06_nofk_and_mixed`，PG 18 `native` + `js`）：覆盖有物理 FK 与无物理 FK 的纯根锚 `MatchBorn` 及混合 `MatchByColEq + MatchBorn`，在 5,000 行子表上拦截全部 SQL 并执行 `EXPLAIN (COSTS OFF)` 断言零 `Seq Scan`、零无 `WHERE` 全表锁，同时验证无物理 FK 预存孤儿行被精确索引回填与并发一致。
  - `src/engine/m01_s2_scope_lookup_wbtest.mbt`（`m01_s2_engine_wb_req06_n03`，`native` + `js`）：白盒验证 `compute_fold_entity_scopes` 在无物理 FK 反向 `DerivedDef::Lookup` 分支消费 `scope_anchor_pks_opt` 生成精确索引过滤而非全表加载。
- 类别普查（修复后；`compute_fold_entity_scopes` 全部衍生依赖消费 `scope_anchor_pks_opt` 入口普查）：

  | `compute_fold_entity_scopes` 分支（`src/engine/set_pushdown.mbt`, `6854a55f`） | 作用域来源 | 无物理 FK / 有物理 FK 行为 | 状态 |
  |---|---|---|---|
  | `DerivedDef::GroupAggregate`（`:7085`） | `scope_anchor_pks_opt`（预锁 PK ∪ 静态 `MatchBorn`/`MatchKeyOrBorn` PK） | 生成 `fk_col = ANY($arr)` 索引加载（有 FK 返回 0 行零全表锁；无 FK 精确锁定并聚合匹配孤儿行） | covered（`m01_s2_engine_req06_fk` / `_nofk_and_mixed`） |
  | `DerivedDef::Extremum`（`:7106`） | `scope_anchor_pks_opt` | 生成 `fk_col = ANY($arr)` 索引加载，5,000 行 `EXPLAIN` 零 `Seq Scan` | covered（`m01_s2_engine_req06_fk` / `_nofk_and_mixed`） |
  | `DerivedDef::Lookup` 反向边（`:7137`） | `scope_anchor_pks_opt` | 生成 `fk_col = ANY($arr)` 索引加载，避免无物理 FK 根锚新生触发反向 `Lookup` 全表锁 | covered（`m01_s2_engine_wb_req06_n03`） |
  | 不可静态求值 `MatchBorn` 实体（`set_pushdown.mbt:6916` 防御性 Fail-Closed） | 从 `merged` 中移除该实体键，不误用空集合漏载 | 规划期 `src/plan/concurrency_plan.mbt:2432`（`expr_has_dynamic_row_dep`）已将含动态行依赖的根 `MatchBorn` 静态排除出 `ReadCommitted + Shared`；`set_pushdown.mbt:6916` 为防御性 Fail-Closed 兜底 | 防御性兜底（规划期 `concurrency_plan.mbt:2432` 静态不可达 `ReadCommitted + Shared`） |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`2c9aafda`）：
    - `bash scripts/escape-proof.sh --target native engine 2c9aafda '*m01_s2_engine_req06*'` → `Total tests: 2, passed: 0, failed: 2. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target native engine 2c9aafda '*m01_s2_engine_wb_req06_n03*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m01_s2_engine_req06*'` → 双目标均 `Total tests: 2, passed: 2, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m01_s2_engine_wb_req06_n03*'` → 双目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 深度并发与执行计划审查发现）。
- 依赖缺陷（仅 C2）：不适用。
