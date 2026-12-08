# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-01 / D-06 / M-01 Step 1.1（src/runtime/ 衔接层与 _isDeleted_ 硬删除语义） | 源码实测确认 src/runtime/scheduler.mbt:740-795（apply_computation_output）当前未实现 @core.hard_deletion_property_name（_isDeleted_）硬删除逻辑（全仓 grep 仅见 src/core/entity.mbt:3 与 src/core/schema.mbt:927，src/storage、src/runtime、src/computations 均为 0 命中），当 _isDeleted_ 计算返回 SqlValue::Bool(true) 时仅执行 update_in_tx 而不会删除宿主行。后果：(1) 直接违背 REQ-06（迁移结果与全新建库等价）与 REQ-07（migration_destructive_fuzz 的 hardDeletion / hardDeletionNewHost 变体及迁移后增量写入冒烟），即便 src/migration 内部实现硬删除，全新建库 Controller::setup 与迁移后 create_fact/update_fact/dispatch 仍不会硬删除宿主；(2) D-01 将 src/runtime/ 改动划归 M-01 Step 1.1 却遗漏该运行时契约，将在 M-02/M-03 迫使重开已完成里程碑 M-01 的 src/runtime/ 交付物（返工检验）。需在 D-01、D-06 与 M-01 中补齐 src/runtime/scheduler.mbt（apply_computation_output，纯内部兼容、.mbti 零删除）对 _isDeleted_==Bool(true) 的实体/关系宿主硬删除语义（含级联删除事件发出），与 MigrationScheduler 及 interaqt Controller.ts:1302/1338 对齐。 | closed | d1: 已修订 D-01(d)、D-06 与 M-01 Step 1.1：在 src/runtime/scheduler.mbt（apply_computation_output）补齐 @core.hard_deletion_property_name（_isDeleted_）实体/关系宿主硬删除语义（纯内部向后兼容，.mbti 零变更），并在独立 /tmp 克隆完成双后端真实实验证明（evidence/d1/b01_hard_deletion_runtime_probe.log：native 1/1、js 1/1、RUNTIME_MBTI_REMOVED=0） |
| N-01 | d0 | note | D-06 / §1 第 3 条（异步任务事务内作废路径） | src/async_computations/engine.mbt 中 AsyncComputationEngine::invalidate_unapplied_tasks 会开启独立事务（controller.run_in_retryable_framework_transaction），不能在 D-08 的单笔 SERIALIZABLE 事务 tx 内调用（SQLite 会因嵌套事务直接报 TransactionCapability，PG 会脱离外层事务导致模拟/回滚泄露）；AsyncTaskLifecycleHook::on_sync_output_produced 对 Property 且 host_id=None 直接返回。实现 D-06 时应直接在当前 tx 上结合公开的 @async_computations.resolve_task_table_name 与实时目录存在性检查执行 DELETE FROM <task_table> WHERE status IN ('pending', 'success')，切勿在 tx 内调用 invalidate_unapplied_tasks。 | note | |
| N-02 | d0 | note | D-07 / D-08（schema-applied 崩溃后重跑 generate_migration_diff 的目录幂等性） | D-08 将预重算增量 DDL（新表/新列）作为持久 phase=schema-applied 提交于主重算事务之前；若崩溃发生在 computation-applied 之后且调用方/模糊器从头重跑 generate_migration_diff → 审批 → migrate，D-07 的 simulate_cascade_deletion_scope 在回滚事务内执行预重算 DDL 时必须先查实时目录跳过已存在的表/列，否则会在已提交的新列上触发 duplicate column 失败。另 D-01 的 SetupAcceptanceHook.before_setup / after_setup 需显式声明为 async fn。 | note | |
| N-03 | d1 | note | D-01(d) / src/runtime/scheduler.mbt:110-189（_isDeleted_ 与视图拓扑边顺序） | src/runtime/scheduler.mbt 中 view_dep_matches_producer（lines 124-130、141-148、168-188）在 prop_opt == None 时未为 pp == @core.hard_deletion_property_name 建立到依赖 FilteredEntity/FilteredRelation/MergedEntity/MergedRelation 的下游计算的拓扑边；若下游消费者在 schema.entities 中声明于宿主实体之前，Kahn 排序可能使消费者排在 _isDeleted_ 之前，导致 propagate_with_async_hooks 单趟向后路由（rank + 1）漏接视图退出事件。因 M-01 Step 1.1 已归口修改 src/runtime/scheduler.mbt（D-01(d)），属 Step 1.1 内实现细节，不构成跨里程碑阻塞；已在验收记录「下一步要达成的结果」写明与声明顺序无关的视图退出传播不变量供 Step 1.1 一并验证闭合。 | note | |
| N-04 | c8 | note | D-06 / D-07 / M-02 Step 2.2（DEF-C8-01 与 DEF-C8-02 结构性收口边界） | 运行期复评核实：(1) DEF-C8-01 根因在于 apply_state_graph_mapping_in_tx 在 item.rebuild_output==true 时抢先写输出且直接 push 至 emitted 绕过 finalize_item_events，同时 collect_audited_deletions 对 !item.rebuild_output 直接返回；须在 src/migration/ 内统一单一受审计写汇点并按 rebuild_output 划分输出写归属，StateOnly+StateGraphMapping 对 v1 既有宿主 _isDeleted_ 触发硬删除时由单一审计汇点以 DestructiveComputedOutput fail-fast 回滚；(2) DEF-C8-02 根因在于 src/migration/ 并存三套依赖推导且以粗粒度 ComputationSourceMap（sm_reaches）强压 reliance 边，同时 collect_computation_output_reach 对普通属性写入粗粒度 record:E；须在 src/migration/ 内统一为唯一属性级权威依赖图（区分 lifecycle/prop/dict 三通道），禁止修改 src/runtime/scheduler.mbt 与 src/computations/**。 | note | |
| OOS-01 | c8 | out-of-scope | src/computations/deps_common.mbt & src/runtime/scheduler.mbt（粗粒度 Record 依赖键） | src/computations/deps_common.mbt 的 RootSubMode::FullRecord 对属性限定型 Transform（如 attribute_query=["code"]）与通配型 Transform（["*"]）均向上游发出同名裸记录键 "AOwner"，使 src/runtime/scheduler.mbt 无法仅凭 ComputationNode.data_dep_sources 区分属性限定读取与全记录读取，亦无法安全在运行时图补充 Entity reliance 边（会触发 CycleDetected 误报）。因 REQ-08 严禁修改 src/computations/** 且 M-01 已完成，此运行时静态图粒度局限登记为范围外事项（归属前序 Q-04/Q-01），迁移引擎在 src/migration/ 内基于完整 MigrationManifest 独立建立属性级权威依赖图完全闭合 Q-07 需求。 | note | |

## [Design Round 0] 独立评审结论：`需要修订`

- **四条件核验**：
  1. **无未反驳阻塞问题**：未通过（1 条 `open` 阻塞问题：`B-01`；2 条非阻塞注意事项：`N-01`、`N-02`）。
  2. **验收契约字段与全称要求确立方式**：通过（3 份核心目标契约字段齐全，残余容忍与 Task 价值判断一致均为 `0`；`REQ-01..REQ-10` 全部具备可执行判定器确立方式）。
  3. **真实切片运行、单位成本、估算与硬预算**：通过（独立复跑 `check_q07_gates.mjs` `11/11` 通过 `medianPkgMs=9.25 ms`、`0` 孤儿库；独立复跑 `check_q07_contracts.mjs --contract all --pkg src/core` `0/12` `unknown=0` `gatesExit=0` `unitMsPerCell=7.35 ms`；`C=7` 估算引用 `Q-06`/`Q-04` 实测值并标明假设与下一次核对点，硬预算独立列明）。
  4. **风险清单与立项期义务及首里程碑竖切**：通过（`R-01..R-03` 已以真实实验退休，`R-04..R-06` 有消除方式与预设分支，`M-01` 为竖切片）。
- **结论**：`需要修订`（`design-round` 已更新为 `1/3`）。请主 agent 针对 `B-01` 修订设计（`D-01`、`D-06`、`M-01 Step 1.1`），明确 `src/runtime/scheduler.mbt` 对 `_isDeleted_`（`@core.hard_deletion_property_name`）的向后兼容硬删除语义并用最小实验或代码验证闭环后重审。


## [Design Round 1] 独立评审结论：`通过`

- **上轮阻塞项复核（`diff design-d1`）**：
  - `B-01`（`closed`）复核**成立**：主 agent 已在 `D-01(d)`、`D-06` 与 `M-01`（含可观察结果、量反映不了的完成条件与 `M-01 Step 1.1`）完整纳入 `src/runtime/scheduler.mbt` 内部向后兼容的 `@core.hard_deletion_property_name`（`_isDeleted_`）实体/关系宿主硬删除及真实存储事件下游传播语义，并在独立 `/tmp` 克隆实测通过（`evidence/d1/b01_hard_deletion_runtime_probe.log`：`RUNTIME_MBTI_REMOVED=0, RUNTIME_MBTI_ADDED=0`，`native 1/1`、`js 1/1`）；同时 `D-01(a)` 已显式标注 `async fn before_setup` / `async fn after_setup` 签名。
  - 新增 1 条非阻塞注意事项 `N-03`（`src/runtime/scheduler.mbt:110-189` `view_dep_matches_producer` 对 `_isDeleted_` 驱动下游 `Filtered*`/`Merged*` 视图消费者的拓扑边顺序提醒，已以不变量形式写入 `axiom-schema-migration-acceptance.md`「下一步要达成的结果」供 `M-01 Step 1.1` 一并闭环，不阻塞立项通过）。
- **四条件核验**：
  1. **无未反驳阻塞问题**：通过（`open` 阻塞问题数 `0`；`B-01` 已以真实双后端实验闭环，注意事项 `N-01..N-03` 不阻塞）。
  2. **验收契约字段与全称要求确立方式**：通过（3 份核心目标契约字段齐全，残余容忍与 Task 价值判断一致均为 `0`；`REQ-01..REQ-10` 均具备可执行判定器确立方式）。
  3. **真实切片运行、单位成本、估算与硬预算**：通过（本轮独立复跑 `check_q07_gates.mjs .` 通过 `11/11`、`0` 失败、`0` 未知、`medianPkgMs = 8.43 ms`、写边界 `0` 违规、`src/runtime` `.mbti` `0` 删除、PG 隔离 `0` 孤儿库；`d0` 契约切片与 PG 模糊吞吐基线保持有效；`C = 7` 估算标明前序实测依据、假设与下一次核对点，硬预算独立列明）。
  4. **风险清单与立项期义务及首里程碑竖切**：通过（`R-01..R-03` 已以真实实验退休，`R-04..R-06` 均有明确消除里程碑与预设分支，`M-01` 为覆盖 `src/runtime` 衔接层 + `src/migration` 清单/验收/规划的端到端竖切片）。
- **结论**：`通过`。已将状态头更新为 `status: 实现中`、`next-step: M-01 Step 1.1`，并初始化 `docs/axiom-schema-migration/axiom-schema-migration-acceptance.md` 的「下一步要达成的结果」（含 `M-01 Step 1.1` 预期与预计投入）。

## [Cycle 8 / Runtime Review → Cycle 9] 独立评审结论：`继续`

- **触发来源与独立核验范围**：Cycle 8 独立验收者因 `M-02 Step 2.2` 连续两圈不接受、同「机制·模块」结构性复现（`多副本漂移 · src/migration/recompute_executor.mbt`：`DEF-C7-01`、`DEF-C8-01`、`DEF-C8-02`）及累计圈数达 `8/7` 超出原估算 `C = 7` 提请运行期复评。本轮亲自复核 `retro.md` Cycles 1–8 全部预期核对与偏离记录、直接审查 `src/migration/{recompute_executor,state_machine_migration,destructive_audit,diff,migrate,manifest}.mbt`、`src/runtime/scheduler.mbt`、`src/computations/deps_common.mbt` 及只读参考 `/Users/camus/Work/interqat/interaqt/src/runtime/migration.ts:4080-4295`，并在当前工作树实测 `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`（退出码 `0`、`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`）。
- **历次预期核对与偏离核验（Cycles 1–8）**：
  1. **门禁类预期（100% 命中，8/8 圈）**：`check_q07_gates.mjs`、写目录边界、`src/runtime/pkg.generated.mbti` 零删除、PG 零孤儿库与已完成里程碑 `M-01`（`4/4`）及 `M-02 Step 2.1`（`2/2`）全程零退化；
  2. **进度推进预期（100% 命中表层单元，8/12 单元已交付）**：`progress` 沿 `0 → 2 → 4 → 6 → 8` 单调推进，实测每步遵循「1 圈功能实现（约 19–28 min）+ 1 圈对抗缺陷修复（约 6–13 min）」的 2 圈/步节奏；
  3. **零对抗缺陷预期（首轮实现 0/4，修复轮 3/4）**：`c2`/`c4`/`c6` 修复轮均一次收敛，仅 `c8` 因局部补丁未消除 `recompute_executor.mbt` 的双写通道与三副本依赖图漂移而触发复现；
  4. **历史偏离核验（全部满足目的，无未处理决定）**：
     - Cycle 4 独立验收者沿用同名进度量 `q07-contract-cells-passing(up)` 执行 `progress append 4` 而非重复 `redefine`：同口径连续序列，满足「进度量」目的；
     - Cycle 7 工作者将 `apply_pre_recompute_ddl_in_tx` 移入主 `SERIALIZABLE` 事务：在 `Step 2.2` 无阶段表阶段保证验证/审计失败原子回滚 DDL，满足 `D-07`/`D-08` 目的；`Step 2.3` 实现 `_MigrationRunState_`/`_MigrationOpLog_` 与全阶段 kill-resume 时须按 `D-08` 与 `N-02` 完整落盘 `schema-applied` 及后续阶段并保证跨进程幂等续跑；
     - 历次无主 agent 回答工作者问题产生的新增决定。
- **「复评与停止」两问独立裁定**：
  1. **当前完成条件是否仍能以有界工作达成？——成立。** `DEF-C8-01` 与 `DEF-C8-02` 均是 `src/migration/` 内部边界清晰、100% 稳定复现的结构性多副本问题，现有架构决定 `D-01..D-08` 无需推翻再设计，可通过两项明确的结构性完成条件一次性根治（详见 `N-04` 与修订后的 `M-02` 完成条件）：
     - **结构性修改 1（闭合 `DEF-C8-01`）**：全包计算输出写与硬删除收口为唯一受审计汇点（`finalize_item_events` → `collect_audited_deletions`）；`item.rebuild_output == true` 时 `apply_state_graph_mapping_in_tx` 只迁移持久化 `__axiom_sm__` 状态而不抢先写输出/硬删除（对齐 `interaqt` `migration.ts:4095-4105`）；`collect_audited_deletions` 对作用于 `v1` 既有目标记录的实际 `Delete` 事件一律入账而不因 `!item.rebuild_output` 致盲，使 `StateOnly + StateGraphMapping` 映射至非删除状态保持零多余审批（满足 `REQ-06` 与 `DEF-C7-02`），而映射至会触发 `v1` 既有宿主 `_isDeleted_` 硬删除的状态时以 `MigrationError::DestructiveComputedOutput` fail-fast 回滚（闭合 Probe D & Probe D2）；
     - **结构性修改 2（闭合 `DEF-C8-02`）**：在 `src/migration/` 内建立唯一属性级权威依赖图并由 `diff.mbt` 脏传播与 `recompute_executor.mbt` 拓扑排序共同消费，区分 `lifecycle:<R>`、`prop:<R>.<P>`、`dict:<D>` 三通道与结构归属边，彻底移除粗粒度 `ComputationSourceMap`（`sm_reaches`）硬依赖边覆盖（仅可保留 `topo_rank` 作独立节点平局打破键）。**严禁修改 `src/runtime/scheduler.mbt` 或 `src/computations/**`**（源码核实 `src/computations/deps_common.mbt` 对属性限定与通配 `Transform` 均发出同名 `"AOwner"` 键，且 `REQ-08` 禁止修改 `src/computations/**`、`M-01` 已完成；在 `src/runtime/scheduler.mbt` 强加 `Entity` reliance 边会引发 `CycleDetected` 假环；该运行时粒度局限已单列为范围外条目 `OOS-01`）。
  2. **按它继续推进是否仍是合理投入？——成立。** 三项硬预算已用量均为 `0`；已完成 `8/12` 契约单元与 `M-01` 整段交付，且单位成本稳定可控；原 `C = 7` 低估主因未计入每步 1 圈对抗性审查修复与运行期复评。
- **计划与估算修正（已先存快照 `evidence/snapshots/review-c8`）**：
  - 保留旧值 `C = 7`，依据 Cycles 1–8 实测（每功能步约 2 圈）将预计总圈数修正为 **`C = 16`**（`M-01`: 实测 4 圈；`M-02`: 修正为 8 圈 [c5–c8 4 圈 + 本次复评 c9 + `Step 2.2` 结构闭合 c10 + `Step 2.3` 预计 2 圈 c11–c12]；`M-03`: 修正为 4 圈 [`Step 3.1` 预计 2 圈 c13–c14 + `Step 3.2` 预计 2 圈 c15–c16]）；下一次核对点：`M-02` 完成时核对 `Step 2.2`/`2.3` 实际圈数。
- **结论**：`继续`。已推进 `cycle: 9/16`、置 `next-step: M-02 Step 2.2（结构性闭合 DEF-C8-01 与 DEF-C8-02）`，并在 `axiom-schema-migration-acceptance.md` 写入两项结构性完成条件、Cycle 10 可二元判定预期（3 条）与预计投入。
