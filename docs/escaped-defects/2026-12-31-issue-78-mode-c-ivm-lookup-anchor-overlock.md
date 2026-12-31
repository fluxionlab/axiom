# Mode C `IvmLookupTargetAnchor` / `IvmLookupRefresh` 未按实际变更行过滤导致未预锁旧目标行过锁（`H-M03-S2-01`）

```escaped-defect
issue: #78
tier: full
mechanism: concurrency-race
module: engine
lanes: pg, concurrency
status: closed
fix-commit: d885645eedf8b1ce9d3f262f18b7694e458ddbd1
```

同机制既有条目：`grep -l 'mechanism: concurrency-race' docs/escaped-defects/*.md` 在新增本批条目前共命中 5 篇既有条目（`2026-12-23-cleanup-acts-on-a-definition-it-did-not-admit.md`、`2026-12-24-a-due-trigger-dispatches-after-it-was-taken-away.md`、`2026-12-24-a-list-changed-during-the-call-changes-what-the-call-does.md`、`2026-12-24-a-task-that-has-been-applied-takes-another-result.md`、`2026-12-30-issue-71-ep-same-pk-recreate-fence-collision.md`），归入 `#78` 锁序与按实变行精确加锁治理。

## Escaped defect

- 症状：在 `ReadCommitted + Shared` 冲突组中，当宿主实体（含 `Lookup(pointer_fk -> target.col)`）通过 `Branch` 条件分支或多动作更新（部分分支改写 `pointer_fk`，另一分支仅改写普通列如 `note`）走 Mode C 集合更新路径时，即便运行时命中的是**不改写 `pointer_fk`** 的分支（例如 `flag = false` 仅更新 `h1.note`，`h1.tid` 仍为 `t_old`），`run_flat_post_dml_refreshes_in_tx` 仍将全部 `ret_ids` 无条件传入 `IvmLookupTargetAnchor` 与 `IvmLookupRefresh`，在事务后段对未经预锁的旧目标行 `t_old` 执行 `UPDATE ... SET "_version" = "_version" + 1`（获取行排他锁并无故递增 `t_old._version`），在并发下违反全局 `(G_tbl, id)` 锁序并制造死锁与虚假版本冲突风险。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `12cdd1b7fcf7a3ffe87e53bdfb756c04ac89b22b` 的 `src/engine/set_pushdown.mbt:4205-4264` 中，`run_flat_post_dml_refreshes_in_tx` 对 `lookup_host_anchors` 和 `dir_groups` 一律绑定全量 `touched_ids`（即 DML 返回的全部 `ret_ids`），完全未过滤实际变更 `pointer_fk` 的行。
  - 在修复前父提交 `12cdd1b7` 上单文件覆盖 `src/engine/m03_s2_adversarial_concurrency_test.mbt` 运行 `m03_s2_07_extremum_lookup_epq_and_h_m03_s2_01_branch_partial_lookup`（`native` 与 `js` 一致）：
    `src/engine/m03_s2_adversarial_concurrency_test.mbt:2292:5-2296:6 FAILED: true is not false`（在 `flag = false` 仅修改 `h1.note` 时，引擎仍错误发出了 `PlanOpTag::IvmLookupTargetAnchorTag` 并锁定/递增了未预锁的 `t_old` 行）。
- 层：`engine`（`src/engine/set_pushdown.mbt` `prepare_flat_update_plan`、`execute_flat_entity_plans_in_tx`、`run_flat_post_dml_refreshes_in_tx`）。
- 根因（机制，而不是看得见的失败）：Mode C 平面更新在规划期只要任一分支声明了 `pointer_fk` 写集，就会把该 `Lookup` 注册进 `ivm_res.lookup_host_anchors` 与 `lookup_direct_refreshes`；但执行期 `run_flat_post_dml_refreshes_in_tx` 将静态「可能改写 `pointer_fk`」误当成运行时「全部返回行 `ret_ids` 都改写了 `pointer_fk`」，从而在 `Branch` 未走改写分支或多动作中仅部分行改写 `pointer_fk` 时对未改写行的旧目标 `old_tid` 盲目发锚定锁与刷新。
  - 修复（`d885645e`）：在 `prepare_flat_update_plan` 中，凡 `Lookup` 的 `pointer_fk` 仅被部分更新分支写入（`!all_branches_write_fk`），在主 `UPDATE` 同一条 SQL 内追加零额外往返 CTE `SELECT u._row_id FROM upd AS u WHERE u._old_<fk_ci> IS DISTINCT FROM u._new_<fk_ci>` 并以 `_lkp_fk:<col>` 标签回传；`execute_flat_entity_plans_in_tx` 收集 `lookup_changed_ids_by_fk` 传给 `run_flat_post_dml_refreshes_in_tx`，后者严格按 `anc_ids` / `ref_ids` 过滤执行（为空直接跳过），彻底杜绝未改写 `pointer_fk` 行触发 `IvmLookupTargetAnchor` / `IvmLookupRefresh` 过锁，同时在全分支均赋值 `pointer_fk` 时保持既有 $O(1)$ SQL 契约不变。
- 最近的现有测试（路径）：
  - `src/engine/def_c29_regression_test.mbt`（`def_c29_01`：Mode C `Lookup -> SameRowScalar` 刷新）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `12cdd1b7` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/engine -f '*def_c29_01*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有 `Lookup` Mode C 测试均采用无条件全分支改写 `pointer_fk` 的单一 `Patch` 更新，且只断言了最终派生列值，从未测试 `Branch` / 多动作仅部分行改写 `pointer_fk` 时对未改动行 `old_tid` 的 `IvmLookupTargetAnchorTag` 零触发、`_version` 零递增及并发零死锁维度。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/engine/m03_s2_adversarial_concurrency_test.mbt`（`m03_s2_07_extremum_lookup_epq_and_h_m03_s2_01_branch_partial_lookup`，PG 18 `native` + `js`）：覆盖① `Branch` 走 `flag = false` 仅改 `note` 时零 `IvmLookupTargetAnchorTag`、零 `IvmLookupRefreshTag`、且 `t_old._version` 严格不变；② 多动作同层 `h1` 改 `tid` + `h2` 仅改 `note` 时仅刷新 `h1` 且 `t_other._version` 严格不变；③ 并发 `repoint_or_note` 与目标表更新 0 死锁、0 EPQ 错写。
- 类别普查（修复后；全仓 `IvmLookupTargetAnchor` / `IvmLookupRefresh` 执行路径普查）：

  | 路径 / 位置 | DML 形态 | 目标锚定行集过滤 | 状态 |
  |---|---|---|---|
  | `src/engine/set_pushdown.mbt` (`FlatEntityExecPlan::Insert`) | Mode C 批量诞生 | 全部新生行均首次绑定 `pointer_fk`，传全量 `ret_ids` 正确 | covered |
  | `src/engine/set_pushdown.mbt` (`FlatEntityExecPlan::Update` 全分支写 `pointer_fk`) | Mode C 全分支改写指针 | 传全量 `ret_ids`，保持 $O(1)$ SQL 与 `m05_s51` 契约 | covered（`m05_s51` + `def_c29_01`） |
  | `src/engine/set_pushdown.mbt` (`FlatEntityExecPlan::Update` 部分分支/多动作写 `pointer_fk`) | Mode C `Branch` 或多动作部分改写 | 主 `UPDATE` CTE 按 `OLD.<fk> IS DISTINCT FROM NEW.<fk>` 精确过滤 `lookup_changed_ids_by_fk`，空集跳过锚定与刷新（本次修复） | covered（`m03_s2_07`） |
  | `src/engine/set_pushdown.mbt` (`FlatEntityExecPlan::Delete`) | Mode C 删除 | 删除不触发宿主锚定（`lookup_host_anchors` 为空） | covered |
  | `src/engine/dispatch.mbt:2364`（Mode D `execute_layer_in_tx`） | Mode D 逐行折叠 | 仅对内存折叠确认发生 `pointer_fk` 实际变更或诞生的宿主行集触发 `compile_lookup_target_anchor_op` | covered（`m03_s2_07` + 随机差分） |

- red-first 证明（修复后；命令与结果）：
  - 说明：直接运行 `bash scripts/escape-proof.sh engine 12cdd1b7 '*m03_s2_07*'` 会因工作树后续提交新增的测试/公开符号（`allow_external_receipt`、`m03_s2_mode_a_rc_guard_wbtest.mbt`、`m01_s2_scope_lookup_wbtest.mbt`）覆盖整包测试而报 `ESCAPE-PROOF: red [compile-failure]`；按协议在 `12cdd1b7` 独立分离检出上仅覆盖只使用既有公开接口的黑盒测试文件 `src/engine/m03_s2_adversarial_concurrency_test.mbt` 取得真实 `test-failure`：
  - 修复前 `12cdd1b7` 单文件覆盖 `src/engine/m03_s2_adversarial_concurrency_test.mbt`：
    - `moon test --target native ./src/engine -f '*m03_s2_07*'` → `m03_s2_07_extremum_lookup_epq_and_h_m03_s2_01_branch_partial_lookup` `FAILED: true is not false`（line 2292），`Total tests: 1, passed: 0, failed: 1.`（exit `2`，`red [test-failure]`）
    - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/engine -f '*m03_s2_07*'` → `Total tests: 1, passed: 0, failed: 1.`（exit `2`，`red [test-failure]`）
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target native engine HEAD '*m03_s2_07*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target js engine HEAD '*m03_s2_07*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` `M-03-S2` 并发锁序对抗审计 `H-M03-S2-01` 发现）。
- 依赖缺陷（仅 C2）：不适用。
