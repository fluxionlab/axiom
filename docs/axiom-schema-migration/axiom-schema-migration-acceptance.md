# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

当前里程碑 `M-02`（状态：`开放`；`Step 2.2` Cycle 8 复验结论：**`提请复评`**，触发原因：连续两圈未闭合且发生同「机制·模块」结构性复现 `多副本漂移 · src/migration/recompute_executor.mbt`、`StateMachine _isDeleted_` 存在绕过破坏性审计的静默删行路径、且累计圈数已达 `8/7` 超出原估算 `C=7`）共有 **`2` 项未闭合阻塞实现缺陷**（均在最后代码提交 `c5fb5d1de4253b0d24e038ca3dd76a6e41cfecec` 的干净克隆上于 SQLite 与真实 PostgreSQL、以及 `--target native` 与 `--target js` 双后端 100% 复现）：

### `DEF-C8-01`（**阻塞 · 未闭合** · `多副本漂移` · `src/migration/recompute_executor.mbt`）
- **现象**：当 `StateMachine` 挂载在硬删除属性 `_isDeleted_` 上（节点带 `compute_value` 返回 `Bool(true)`，如 `SmDoc._isDeleted_` 的 `"purged"` 状态）并在迁移中携带 `StateGraphMapping`（如 `legacy_hold -> Some("purged")`）时，存在两条绕过破坏性删除门禁与审计的静默数据销毁路径：
  1. **`StateOnly + StateGraphMapping` 路径（Probe D）**：无需任何 `DestructiveScope` 审批，`migrate` 直接成功并将存量 `SmDoc` 记录硬删除（`remaining SmDoc = 1 != 2`），且 `diff.mbt:3570` 传入 `include_deleting = false` 未将 `is_target_reliance` 子表标脏；
  2. **`Changed + StateGraphMapping + EventRebuildHandler` 路径（Probe D2）**：即使审批人明确批准 `DestructiveScope(ids = [])`（零删除）且注册的 `EventRebuildHandler` 对每条记录均返回 `Bool(false)`，`apply_state_graph_mapping_in_tx` 仍抢在 `EventRebuildHandler` 之前调用 `write_migration_scalar_value_in_tx` 硬删除了 `SmDoc2` 记录，并将 `remap_events` 直接推入 `emitted` 而完全绕过 `collect_audited_deletions`，导致 `EventRebuildHandler` 看不到被删记录、`enforce_audit` 误报 `0` 删除并通过 `assert_executed_deletions_approved`，静默提交未经批准的永久数据删除（`remaining SmDoc2 = 1 != 2`）。
- **证据**：
  - 独立对抗探针 `verifier_c8_probe_d_sqlite` / `verifier_c8_probe_d_pg`（`PROBE_D_FAIL: migrate succeeded without DestructiveScope approval! remaining SmDoc=1`）与 `verifier_c8_probe_d2_sqlite` / `verifier_c8_probe_d2_pg`（`PROBE_D2_FAIL: approved ids=[] yet SmDoc2 lost rows (remaining=1) without DestructiveComputedOutput!`）在 `native` 与 `js` 双后端及 SQLite + 真实 PG 均 100% 失败，见 [verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-8/verifier_adversarial_probes.log)；
  - 代码定位：[recompute_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/recompute_executor.mbt#L2013-L2044) 在 `apply_state_graph_mapping_in_tx` 内部经 [state_machine_migration.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/state_machine_migration.mbt#L150-L167) 直接调用 `write_migration_scalar_value_in_tx`（该写入路径触发 `_isDeleted_` 硬删除 `storage.delete_in_tx`），随后第 2024 行直接 `emitted.push(rev)` 绕过了唯一审计汇点 `finalize_item_events`（`collect_audited_deletions`）与 Enforce 模式存在性门禁；同时 [destructive_audit.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/destructive_audit.mbt#L108) 对 `!item.rebuild_output` 一律返回 `None`、[diff.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/diff.mbt#L3570) 对 `StateOnly + StateGraphMapping` 一律传 `include_deleting = false`。
- **能否在任务基线上复现**：否（`src/migration/` 为本任务新建包）。
- **逃逸证明**：在 `c5fb5d1` 干净克隆上运行工作者声称通过的 `check_q07_contracts.mjs . --contract 2 --pkg src/migration` 与 `[Q07-C2-E3]`、`[Q07-C2-E4]` 均通过（`8/8`）；`[Q07-C2-E3]` 的 `StateMachine` 用例仅测了普通属性 `Task.status`/`DelJob.status` 驱动下游 `_isDeleted_`，未测试 `StateMachine` 直接挂载于 `_isDeleted_` 属性本身时的 `StateGraphMapping` 审计与 `EventRebuildHandler` 边界，故无相关用例拦截。
- **逃逸类别与补救**：**B（用例不足）+ 结构性缺陷（双输出写通道漂移）**。需在结构上收口为单一受审计输出写通道（`item.rebuild_output == true` 时 `StateGraphMapping` 仅迁移持久化状态 `__axiom_sm__` 而不抢先执行输出写/硬删除；所有 `_isDeleted_` 写入与删除无论来自 `StateGraphMapping` 还是输出重建均必须经单一 `finalize_item_events` → `collect_audited_deletions` 与 `DestructiveScope` 存在性/双向精确对账门禁，且若允许 `StateOnly + StateGraphMapping` 触发 `_isDeleted_` 硬删除则必须同步纳入 `get_destructive_scope_record_name`、`deleting_records` 与模拟审计，否则明确禁止无审批硬删除），并补齐 `[Q07-C2-E3]`/`[Q07-C2-E4]` 双库双后端回归。
- **同类普查**：普查 `src/migration/*.mbt` 全部 `write_migration_scalar_value_in_tx`、`delete_in_tx`、`delete_relation_in_tx` 调用点（共 12 处）：异步处理器（`recompute_executor.mbt:2141,2151,2171`）、事件重建处理器（`2265,2275,2306`）、接管清理与同步重算（`2377,2408,1392,1417`）全部汇入 `finalize_item_events`；唯独 `state_machine_migration.mbt:158`（属性）与 `199`（全局）绕过了 `finalize_item_events` 审计汇点与 `rebuild_output` 归属边界。
- **复现与结构性判断**：与 `DEF-C7-01`、`DEF-C8-02` 同属 **`多副本漂移 · src/migration/recompute_executor.mbt`**（`M-02` 内第 2/3 张同「机制·模块」卡片）。原因明确在结构上：`run_migration_recomputations_in_tx` 存在两条平行的输出写入/硬删除通道，只有主通道接入 `finalize_item_events` 审计与门禁。
- **阻塞判断与依据**：**阻塞（范围内）**。直接违背核心目标 2、`REQ-06`、`D-07`“任意未批准或偏差的破坏性删除必须抛出 `DestructiveComputedOutput` 并整笔事务回滚、绝不静默删行”的零残余容忍红线。

### `DEF-C8-02`（**阻塞 · 未闭合 · 同类复现** · `多副本漂移` · `src/migration/recompute_executor.mbt`）
- **现象**：当宿实体 `AOwner` 同时拥有事实属性 `code` 与派生属性 `AOwner.childCount = Count(AOwnerChildE)`，而 `Entity` 派生计算 `ZDerivedParent = Transform(record_name="AOwner", attribute_query=["code"])` 仅读取 `AOwner.code`（不依赖 `AOwner.childCount`）并通过 `is_target_reliance` 级联拥有 `ChildE` 时，若迁移中 `ZDerivedParent` 缩容删除 1 条父记录并级联删除 1 条 `ChildE`，`AOwner.childCount` 在迁移后仍永久停留在陈旧值 `2`（预期 `1`），与全新建库真值失配。
- **证据**：
  - 独立对抗探针 `verifier_c8_probe_e_sqlite` 与 `verifier_c8_probe_e_pg` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 均 100% 失败：`Some(Int(2)) != Some(Int(1))`，见 [verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-8/verifier_adversarial_probes.log)；
  - 代码定位：依赖图推导在三处存在多副本漂移：
    1. [scheduler.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/runtime/scheduler.mbt#L70-L76)（`dep_matches_producer`）将任意 `Property(AOwner, childCount)` 粗粒度连边到声明了 `"entity:AOwner"` 的 `Entity(ZDerivedParent)`（忽略 `ZDerivedParent` 仅读 `attribute_query=["code"]`），且 [scheduler.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/runtime/scheduler.mbt#L335-L344) 仅对 `_isDeleted_` 而未对 `Entity` 计算传播 `is_target_reliance` 级联边，导致 `ComputationSourceMap` 存在虚假边 `AOwner.childCount -> ZDerivedParent` 而缺失真实边 `ZDerivedParent -> AOwner.childCount`；
    2. [diff.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/diff.mbt#L3413-L3424)（`collect_computation_output_reach`）对普通非 `_isDeleted_` `Property` 计算仍将粗粒度 `"record:AOwner"` 写入 `reach`，导致其同样与 `ZDerivedParent` 的粗粒度 `"record:AOwner"` 形成反向虚假边；
    3. [recompute_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/recompute_executor.mbt#L1702-L1705)（`sort_rebuild_plan_topologically`）以 `if sm_reaches(i, j) { has_edge = true } else if !sm_reaches(j, i) { ... }` 无条件赋予粗糙 `sm_reaches` 最高优先级，使得虚假边 `AOwner.childCount -> ZDerivedParent` 彻底压制了真实级联边 `ZDerivedParent -> AOwner.childCount`，强制先算 `AOwner.childCount` 后删 `ChildE`。
- **能否在任务基线上复现**：否（`src/migration/` 为本任务新建包）。
- **逃逸证明**：在 `c5fb5d1` 干净克隆上运行工作者声称通过的 `check_q07_contracts.mjs . --contract 2 --pkg src/migration` 与 `[Q07-C2-E4]` 均通过（`8/8`），因 `[Q07-C2-E4]` 新增的 `DEF-C7-01` 用例中父级联消费者均为全局 `Count` 或独立 `Entity`，未覆盖“父 `Transform` 读取宿实体 `E.fact_prop`，而宿实体 `E.derived_prop` 消费被父 `Transform` reliance 级联删除的 `Child`”这一标准跨属性-实体星型拓扑，故无相关用例拦截。
- **逃逸类别与补救**：**B（用例不足）+ 结构性缺陷（三副本依赖图粒度漂移）**。需在结构上消除多副本依赖推导并统一属性级精确粒度，避免 `Property(E, P)`（非 `_isDeleted_`）向仅读 `E` 其它属性的 `Entity`/`Relation` 产生虚假反向边，同时保证 `Entity`/接管/`_isDeleted_` 的 `is_target_reliance` 级联边与视图边在唯一权威依赖图上统一推导、无优先级反转。
- **同类普查（覆盖本里程碑 `多副本漂移 · src/migration/recompute_executor.mbt` 全部卡片：`DEF-C7-01`、`DEF-C8-01`、`DEF-C8-02`）**：
  - `DEF-C7-01`（Cycle 7，原局部 `rank_changed` 循环遗漏视图后代与传递依赖，已在 Cycle 8 闭合其特定拓扑，但被 Kahn 混合三副本图引入 `DEF-C8-02` 复现）；
  - `DEF-C8-02`（Cycle 8，`ComputationSourceMap` 粗粒度 `Property -> Entity` 边、`collect_computation_output_reach` 粗粒度 `"record:E"` 与 `sort_rebuild_plan_topologically` 的 `sm_reaches` 压制逻辑三副本冲突）；
  - `DEF-C8-01`（Cycle 8，`apply_state_graph_mapping_in_tx` 与 `finalize_item_events` 两条平行写/删通道漂移）。
- **复现与结构性判断**：**确认为同「机制·模块」（`多副本漂移 · src/migration/recompute_executor.mbt`）结构性复现**。两类结构性根因（依赖图多副本粗粒度冲突 + 写入/删除审计双通道分叉）必须由独立评审确认处置口径（含是否允许零 `.mbti` 变更修订 `src/runtime/scheduler.mbt` 或完全以单一属性级迁移依赖图为准、以及 `_isDeleted_` `StateGraphMapping` 契约口径）后作为 `M-02` 结构性完成条件一次根治。
- **阻塞判断与依据**：**阻塞（范围内）**。违反 `REQ-05`、`REQ-06`、`D-06` 与 `M-02 Step 2.2`“迁移后全表/属性聚合与全新建库真值逐字段等价”不变量。

---

以下保留当前里程碑 `M-02` 已闭合缺陷卡片供历史追踪：

### `DEF-C7-01`（**原场景已闭合 · Cycle 8，同机制结构性复现为 `DEF-C8-02`** · `多副本漂移` · `src/migration/recompute_executor.mbt`）
- **原现象**：`is_target_reliance` 秩提升循环遗漏 `Filtered*`/`Merged*` 视图后代与声明序反转传递保序。
- **Cycle 8 核验**：原 Cycle 7 场景与 2-hop reliance + `MergedEntity` + `FilteredEntity` 探针（Probe A）均通过；但在星型跨属性-实体拓扑（Probe E）暴露结构性同机制复现 `DEF-C8-02`。

### `DEF-C7-02`（**原场景已闭合 · Cycle 8，同模块 `_isDeleted_` 延伸暴露 `DEF-C8-01`** · `状态模型缺维度` · `src/migration/diff.mbt`）
- **原现象**：`StateOnly + StateGraphMapping` 改写属性/全局列后未向下游视图与聚合传播标脏。
- **Cycle 8 核验**：普通属性 `Task.status`、`compute_value` 数值属性 `ScoreItem.score`（Probe B）、关系属性 `ZMembership.role` → 实体属性聚合 `AOrg.leadCount`（Probe C）及 `Global` 均双库双后端通过；但 `StateMachine` 直接挂载于 `_isDeleted_` 时暴露审计绕过缺陷 `DEF-C8-01`。

### `DEF-C5-01`..`DEF-C5-04`（**已闭合 · Cycle 6**）
- 均于 Cycle 6 在提交 `36549b0` 干净克隆复验闭合，Cycle 8 复验零退化。

## 根因与范围

### Cycle 8 干净克隆复验结果（`c5fb5d1de4253b0d24e038ca3dd76a6e41cfecec`）
- **基础门禁与表层契约复验**（[verifier_clean_clone.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-8/verifier_clean_clone.log)）：
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src` 与 `--target js ./src` 全部退出码 `0`；
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`（`+25/-0`）、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`M-01` `4/4` 零退化）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4` 在 `native`（`3713.47 ms`）与 `js`（`1965.98 ms`）双后端及 SQLite + 真实 PG 均通过、`unknownCount = 0`（实测 `q07ContractCellsPassing = 8`，已追加至 `progress`）；
  - `src/runtime` `native 15/15`、`js 15/15` 零回归；工作者 2 组双后端坏真值自查证据（[bad_truth_def_c7_self_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-8/bad_truth_def_c7_self_check.log)）真实有效（`2/2` 均在双后端以 `exit=2` 击杀）。
- **独立对抗性审查、复现判定与提请复评依据**（[verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-8/verifier_adversarial_probes.log)）：
  - 9 组独立对抗探针在 `native` 与 `js` 双后端运行：3 组双库探针通过（Probe A 2-hop reliance → `MergedEntity` → `FilteredEntity` → `AMirror` → `Count`；Probe B `StateOnly + StateGraphMapping` + `compute_value` Int → `FilteredEntity` + `Summation`；Probe C 关系属性 `ZMembership.role` → `FilteredRelation` → `AOrg.leadCount`）；**6 组稳定失败**（`probe_d_{sqlite,pg}`、`probe_d2_{sqlite,pg}` 归并为 `DEF-C8-01`；`probe_e_{sqlite,pg}` 归并为 `DEF-C8-02`）；
  - **逃逸类别**：2 项均为 **B（用例不足）叠加结构性多副本漂移**，无契约定义缺陷（`unknownCount = 0`）；
  - **触发「何时复评」全部三项核心条件**：
    1. **同「机制·模块」结构性复现**：`多副本漂移 · src/migration/recompute_executor.mbt` 在 `M-02` 内跨 Cycle 7（`DEF-C7-01`）与 Cycle 8（`DEF-C8-02`、`DEF-C8-01`）连续出现；
    2. **估算不再可信且反复返工**：本圈结束后 `cycle: 8/7` 已超过原估算 `C = 7`，而当前仍位于 `M-02 Step 2.2`（`Step 1.1`/`1.2`/`2.1` 各耗时 2 圈、`Step 2.2` 已连续 2 圈未接受，后续尚余 `M-02 Step 2.3`、`M-03 Step 3.1`、`M-03 Step 3.2`）；
    3. **需要独立评审裁定结构性修改边界与修正 `C`**：明确 (a) `DEF-C8-02` 单一属性级依赖图的权威归属（仅在 `src/migration/` 独立建立属性级权威图不信任粗糙 `sm_reaches`，还是同步在 `src/runtime/scheduler.mbt` 做零 `.mbti` 改动的属性粒度与 `Entity` reliance 补齐），(b) `DEF-C8-01` `StateMachine` `_isDeleted_` 在 `StateOnly`/`Changed` + `StateGraphMapping` 下的单一审计汇点与语义口径，以及 (c) 依据实测（平均 2 圈/步）修正 `C` 与剩余里程碑估算。
  - **结论**：**`提请复评`**（保持 `M-02` 为 `开放`；`next-step` 已设为复评触发说明与恢复点 `M-02（开放）Step 2.2`）。

## 下一步要达成的结果

> **Cycle 8 运行期复评（→ Cycle 9）裁定：`继续`**（估算修正 `C: 7 -> 16`，恢复点：`M-02` `开放` / `Step 2.2`）。本步由新工作者在 `src/migration/` 内一次完成以下两项结构性修改，彻底闭合 `DEF-C8-01` 与 `DEF-C8-02`（严禁修改 `src/runtime/**` 与 `src/computations/**`，保持 `M-01` 已完成闭环与 `REQ-08` 写边界；本步完成后保持 `M-02` 为 `开放` 交 Cycle 10 独立验收者复验）。

### 要成立的不变量与结构性完成条件

1. **结构性修改 1（闭合 `DEF-C8-01` — 单一受审计输出写与删除汇点）**：
   - **单一审计汇点**：`run_migration_recomputations_in_tx` 中全部计算输出写入与硬删除产生的 `RecordMutationEvent`（包括 `StateMachine` 重映射对齐事件、同步/异步/事件重建与接管事件）必须全部经由唯一审计汇点（`finalize_item_events` → `collect_audited_deletions`）进入 `MigrationDeletionAudit` 与下游事件流；全包零旁路直接向 `emitted` 推送未审计删除事件。
   - **`rebuild_output` 写入归属唯一**：当 `item.rebuild_output == true`（`Changed`）时，`apply_state_graph_mapping_in_tx` 仅迁移持久化状态 `__axiom_sm__`，不得抢先执行属性/全局输出写入或硬删除；输出写入与硬删除由且仅由随后的重建通道（如 `EventRebuildHandler`）执行，并在该通道受 `Enforce` 存在性门禁与 `assert_executed_deletions_approved` 双向对账约束。
   - **`StateOnly` 零未授权硬删除不变量**：`collect_audited_deletions` 对任何作用于 `v1` 既有实体/关系或 `_isDeleted_` 的计算，只要实际产生了对 `v1` 既有目标记录的 `Delete` 事件（排除同迁移新建行），无论 `item.rebuild_output` 真假均须记入 `MigrationDeletionAudit`：
     - `StateOnly + StateGraphMapping` 映射至普通非 `_isDeleted_` 属性（保留 `DEF-C7-02` 与 Probe B/C 语义）或映射至 `_isDeleted_` 的非删除状态时，零删行且不要求多余 `DestructiveScope` 审批（符合 `REQ-06`）；
     - `StateOnly + StateGraphMapping` 映射至会触发 `v1` 既有宿主 `_isDeleted_` 硬删除的状态（如 Probe D）不得静默删行，必须以 `MigrationError::DestructiveComputedOutput` fail-fast 并整笔 `SERIALIZABLE` 事务回滚（剩余行数零损失）；
     - `Changed + StateGraphMapping + EventRebuildHandler`（如 Probe D2）在审批 `DestructiveScope(ids=[])` 且 handler 全返回 `Bool(false)` 时零删行通过；在 handler 返回超出审批范围的 `Bool(true)` 时以 `MigrationError::DestructiveComputedOutput` 回滚。

2. **结构性修改 2（闭合 `DEF-C8-02` — `src/migration/` 单一属性级权威依赖图）**：
   - **单一权威推导**：`diff.mbt` 的受影响计算脏传播（`build_affected_rebuild_plan_from_seeds`）与 `recompute_executor.mbt` 的拓扑执行排序（`sort_rebuild_plan_topologically`）必须共享 `src/migration/` 内唯一一套属性级权威依赖推导（基于 `MigrationManifest`），彻底移除粗粒度 `ComputationSourceMap`（`sm_reaches`）硬依赖边覆盖（`topo_rank` 仅可用于无依赖节点间的确定性平局打破）；**禁止修改 `src/runtime/scheduler.mbt` 或 `src/computations/**`**（原因已登记为 `N-04` 与范围外条目 `OOS-01`）。
   - **三通道精确粒度语义**：唯一依赖图必须显式区分：
     - **记录生命周期通道（`lifecycle:<R>`）**：仅由 `Entity(R)`、`Relation(R)`、`Property(R, "_isDeleted_")`、多跳 `is_target_reliance` 级联目标与相关 `Filtered*`/`Merged*` 视图产生，被引用 `R` 或挂载于 `R`/其视图上的任意计算消费；
     - **属性级值通道（`prop:<R>.<P>`）**：由普通 `Property(R, P)` 产生，仅传播至筛选谓词（`match_exp`）引用 `P` 的 `Filtered*`/`Merged*` 视图生命周期、视图投影属性、以及显式引用 `P` 或通配/未限定列读 `R` 的计算；严禁向仅声明不相交属性集的消费者（如 `Transform(record_name="AOwner", attribute_query=["code"])`）产生虚假反向边；
     - **全局字典通道（`dict:<D>`）**：由 `Global(D)` 产生并流向引用 `dict:<D>` 的计算；
     - **结构归属边**：`Entity`/`Relation` 始终先于挂载其上（含其视图）的 `Property` 计算。

### 输入范围与判定标准

- **回归覆盖**：在 `[Q07-C2-E3]` 与 `[Q07-C2-E4]` 补齐 Probe D、Probe D2、Probe E 的 SQLite + 真实 PostgreSQL × `--target native` / `--target js` 回归断言及全新建库等价对账（保持 `DEF-C7-01`/`DEF-C7-02`、Probe A/B/C 及全部已有 `E1..E4` 与 `M-01` `4/4` 零退化）。
- **结构性自查（交验前必做）**：构造至少 1 组未列入上述 Probe D/D2/E 的独立变体（例如关系宿主 `_isDeleted_` 的 `StateMachine + StateGraphMapping`，以及两跳星型 reliance + 视图过滤属性与不相交 `Transform` 组合）与 2 组双后端坏真值注入（恢复旧旁路或粗粒度 `record:E` / `sm_reaches` 覆盖时双后端必红、还原后全绿），证据写入 `docs/axiom-schema-migration/evidence/cycle-10/`。
- **不变量边界**：`src/runtime/pkg.generated.mbti` 与 `src/runtime/` 零新增改动，`check_q07_gates.mjs .` 全绿（`12/12`、`0` 越界、`0` PG 孤儿库）。

### 下一圈（Cycle 10）可二元判定预期与预计投入

1. **预期 1（缺陷闭合与结构性变体）**：在最新代码检查点的干净克隆上，Probe D、Probe D2、Probe E 回归用例及 Cycle 10 独立验收者构造的未列名结构性拓扑变体在 SQLite + 真实 PG × `native`/`js` 双后端全部通过；
2. **预期 2（门禁与零退化）**：`check_q07_gates.mjs .` 退出码 `0`（`12/12`、`0` 越界、`src/runtime` 零改动、`0` 孤儿库），`Contract 1` 保持 `4/4`、`Contract 2` `Q07-C2-E1..E4` 双后端全绿（`unknownCount = 0`），`src/runtime` `15/15` 零回归，`moon fmt --check` / `moon info`（双后端零分歧）/ `moon check --deny-warn` 全绿；
3. **预期 3（验收推进）**：Cycle 10 独立验收无新增阻塞缺陷，判 `接受` 并将 `next-step` 推进至 `M-02 Step 2.3`；
- **预计投入**：新工作者活动墙钟 `15–22 分钟`，独立验收者活动墙钟 `8–12 分钟`。

## 门禁

- **当前应红（本步结构性修复后应全绿）**：
  - `DEF-C8-01` 对应回归用例（`StateMachine` 挂载于 `_isDeleted_` 时的 `StateOnly + StateGraphMapping` 零审批拒删与 `Changed + StateGraphMapping + EventRebuildHandler` 零删除审批下绝不静默删行）
  - `DEF-C8-02` 对应回归用例（`AOwner.childCount` ↔ `ZDerivedParent(attribute_query=["code"])` → `is_target_reliance ChildE` 跨属性-实体星型级联拓扑保序收敛）
- **恢复并完成本步应绿**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration`（`Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4` 双后端双库全绿，`unknownCount = 0`）
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src`、`moon check --deny-warn --target js ./src`
- **不得退化**：
  - 已完成里程碑 `M-01` 全部 4 个单元（`Q07-C1-M1`、`Q07-C1-A1`、`Q07-C1-D1`、`Q07-C1-D2`）、`M-02 Step 2.1` 全部 2 个单元（`Q07-C2-E1`、`Q07-C2-E2` 及 `DEF-C5-01`..`DEF-C5-04` 回归）、`M-02 Step 2.2` 已有 `Q07-C2-E3`/`Q07-C2-E4` 全部场景（含 `DEF-C7-01`/`DEF-C7-02` 已闭场景及 Probe A/B/C）、`src/runtime` `15/15`、`src/runtime/pkg.generated.mbti` 零行删除。

## 工作者提案

- **检查点提交**：`13a8b2758e513ac3f682d3203afe04cee12f46dc`（结构修复提交 `c14cb6caa423a8b0f9df3958be608997124927f3` + `moon fmt` 格式化补齐提交 `13a8b27`，已推送至 `origin axiom-schema-migration`）；`M-02` 按指示保持 `开放` 交 Cycle 10 独立验收者复验。
- **本步完成了什么**：
  1. **结构性修改 1（闭合 `DEF-C8-01` — 单一受审计输出写与硬删除汇点）**：
     - 在 [state_machine_migration.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/state_machine_migration.mbt) 为 `apply_state_graph_mapping_in_tx` 增加向后兼容可选参数 `align_output~ : Bool = true`（`src/migration/pkg.generated.mbti` 仅此 1 行可选参数增量，双后端零分歧）：当 `item.rebuild_output == true`（`Changed`）时由调用方传入 `align_output=false`，仅迁移持久化 `__axiom_sm__` 状态而不再抢先写输出/硬删除，输出写与硬删除唯一归属随后的 `EventRebuildHandler` 通道；
     - 在 [recompute_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/recompute_executor.mbt) 移除 `remap_events` 直接 `emitted.push` 旁路，将 `StateMachine` 重映射事件全部汇入唯一审计汇点 `finalize_item_events` → `collect_audited_deletions`（全包零旁路直推未审计删除事件）；
     - 在 [destructive_audit.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/destructive_audit.mbt) 拆分 `get_auditable_deletion_record_name`（不因 `!item.rebuild_output` 跳过，对任何作用于 `v1` 既有 `entity`/`relation`/`_isDeleted_` 的实际 `Delete` 事件一律入账 `MigrationDeletionAudit`）与 `get_destructive_scope_record_name`（仅 `item.rebuild_output == true` 合成 0 行预审项，保留 `REQ-06` 非删除 `StateOnly` 零多余审批语义），同时在 `get_cascade_aware_deletion_scope` 对带 `StateGraphMapping` 的既有 `_isDeleted_` 项触发回滚事务模拟以在 `validate_approved_diff`/`dry_run` 与执行期 `Enforce` 双向 fail-fast 拦截无审批删行（`MigrationError::DestructiveComputedOutput` + `SERIALIZABLE` 全量回滚）。
  2. **结构性修改 2（闭合 `DEF-C8-02` — `src/migration/` 唯一三通道属性级权威依赖图）**：
     - 新增 [dependency_graph.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/dependency_graph.mbt)（`MigrationDependencyGraph` + `ChannelClosure`），纯基于 `MigrationManifest` 显式区分 `lifecycle:<R>`、`prop:<R>.<P>` / `allprops:<R>`（通配/未限定列读）、`dict:<D>` 三通道以及结构归属边（`Entity`/`Relation` 始终先于挂载其上含视图与 reliance 目标的 `Property` 计算；跨记录 `_isDeleted_` 宿主生命周期边带反向数据边守卫防假环），完整解析全部 12 类 `ComputationSpec`（含 `BoolExp::Atom.key`、多段关系路径、`&.`/`link.` 关系属性、`Filtered*`/`Merged*` 视图触发与属性投影、多跳 `is_target_reliance` 与关联 unlink）；
     - 重构 [diff.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/diff.mbt)（`build_affected_rebuild_plan_from_seeds`，删去 `-419` 行旧分散推导函数，且 `StateOnly + StateGraphMapping` 复用 `seed_computation_output(..., include_deleting=true)`）与 [recompute_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/recompute_executor.mbt)（`sort_rebuild_plan_topologically`，彻底删除 `sm_reaches` / `ComputationSourceMap` 硬边覆盖与旧 `comp_spec_references_property`，`rank_by_ctx` 仅用于零入度独立节点平局打破），两者严格共享同一套 `MigrationDependencyGraph`；
     - 严格零修改 `src/runtime/**`、`src/computations/**` 及任何边界外目录。
  3. **回归覆盖与结构性自查（SQLite + 真实 PG × `native`/`js` 双后端）**：
     - 先红后绿复现：`docs/axiom-schema-migration/evidence/cycle-10/red_repro.log`（修复前 `[Q07-C2-E3]` 与 `[Q07-C2-E4]` 稳定失败 `exit=2`）；
     - 在 [state_machine_and_audit_contract_test.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/state_machine_and_audit_contract_test.mbt) 补齐 `run_c2_e3_def_c8_01_regressions`（Probe D 无审批拒删回滚 + 非删除 `StateOnly` 零多余审批、Probe D2 `Changed + StateGraphMapping + EventRebuildHandler` 零删/错删回滚/精确删、未列名变体：关系宿主 `SmTeamLink._isDeleted_` `StateOnly` 拒删与 `Changed` 删除 + 下游 `SmTeam.linkCount` 收敛）与 `run_c2_e4_def_c8_02_regressions`（Probe E + 全新建库双胞胎对账、未列名变体：2-hop 星型 reliance + `GoldGrandView` 过滤计算属性 `GrandNode2.tier` `StateOnly + StateGraphMapping` + 不相交 `ZParent2`、未列名变体：通配 `Transform(attribute_query=["*"])` 仍正确依赖并晚于 `WOwner.badge`）；
     - 2 组双后端坏真值注入自查（`docs/axiom-schema-migration/evidence/cycle-10/bad_truth_def_c8_self_check.log`）：(1) 恢复 `DEF-C8-01` 旧 `align_output=true` + 绕过 `finalize_item_events` 直推 `emitted` → `native exit=2`, `js exit=2`；(2) 恢复 `DEF-C8-02` 普通属性写粗粒度 `lifecycle:<R>` → `native exit=2`, `js exit=2`；还原后全绿。
- **实际投入**：活动墙钟约 `14 分钟`（对照预计 `15–22 分钟`）。
- **对照 Cycle 10 预期完成情况**：
  1. 预期 1（Probe D/D2/E 及未列名结构变体双库双后端全过）：本工作树实测 `[Q07-C2-E3]`、`[Q07-C2-E4]` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 全部通过（待独立验收者在干净克隆上复验及运行其独立变体）；
  2. 预期 2（门禁与零退化）：`docs/axiom-schema-migration/evidence/cycle-10/step_2_2_verification.log` 实测 `moon fmt --check` (`0`)、`moon info` + `moon info --target js` 零分歧 (`0`)、`moon check --deny-warn --target native/js` (`0`)、`check_q07_gates.mjs .` (`12/12`, `0` 越界, `src/runtime` `0` 新增改动, `runtimeMbtiRemoved=0`, `0` PG 孤儿库)、`Contract 1` `4/4` (`0`)、`Contract 2` `Q07-C2-E1..E4` 双后端全绿 (`unknownCount=0`, 仅 `Q07-C2-K1` 待 `Step 2.3`)、`src/runtime` `native 15/15` & `js 15/15` 零回归；
  3. 预期 3（验收推进）：待 Cycle 10 独立验收者判定。
- **进度量本步值及来源**：`q07-contract-cells-passing = 8`（`8/12`，来源：`node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration`，`Q07-C1-M1/A1/D1/D2` + `Q07-C2-E1/E2/E3/E4` 双后端全绿、`unknownCount = 0`；本步为结构性闭合 `DEF-C8-01` / `DEF-C8-02`，不新增单元数）。
- **下一步提案及理由**：待 Cycle 10 独立验收者复验接受后，推进至 `M-02 Step 2.3`（实现分阶段 `_MigrationRunState_` / `_MigrationOpLog_` 与全阶段/随机调用点故障注入 kill-resume 含跨全新 `Controller` 续跑，达成 `Q07-C2-K1` 并推进 `progress: 8 -> 9` 标 `M-02` `待审`）。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及回答**：无（本步无歧义或冻结项变更需求）。
