# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-01 / D-06 / M-01 Step 1.1（src/runtime/ 衔接层与 _isDeleted_ 硬删除语义） | 源码实测确认 src/runtime/scheduler.mbt:740-795（apply_computation_output）当前未实现 @core.hard_deletion_property_name（_isDeleted_）硬删除逻辑（全仓 grep 仅见 src/core/entity.mbt:3 与 src/core/schema.mbt:927，src/storage、src/runtime、src/computations 均为 0 命中），当 _isDeleted_ 计算返回 SqlValue::Bool(true) 时仅执行 update_in_tx 而不会删除宿主行。后果：(1) 直接违背 REQ-06（迁移结果与全新建库等价）与 REQ-07（migration_destructive_fuzz 的 hardDeletion / hardDeletionNewHost 变体及迁移后增量写入冒烟），即便 src/migration 内部实现硬删除，全新建库 Controller::setup 与迁移后 create_fact/update_fact/dispatch 仍不会硬删除宿主；(2) D-01 将 src/runtime/ 改动划归 M-01 Step 1.1 却遗漏该运行时契约，将在 M-02/M-03 迫使重开已完成里程碑 M-01 的 src/runtime/ 交付物（返工检验）。需在 D-01、D-06 与 M-01 中补齐 src/runtime/scheduler.mbt（apply_computation_output，纯内部兼容、.mbti 零删除）对 _isDeleted_==Bool(true) 的实体/关系宿主硬删除语义（含级联删除事件发出），与 MigrationScheduler 及 interaqt Controller.ts:1302/1338 对齐。 | closed | d1: 已修订 D-01(d)、D-06 与 M-01 Step 1.1：在 src/runtime/scheduler.mbt（apply_computation_output）补齐 @core.hard_deletion_property_name（_isDeleted_）实体/关系宿主硬删除语义（纯内部向后兼容，.mbti 零变更），并在独立 /tmp 克隆完成双后端真实实验证明（evidence/d1/b01_hard_deletion_runtime_probe.log：native 1/1、js 1/1、RUNTIME_MBTI_REMOVED=0） |
| N-01 | d0 | note | D-06 / §1 第 3 条（异步任务事务内作废路径） | src/async_computations/engine.mbt 中 AsyncComputationEngine::invalidate_unapplied_tasks 会开启独立事务（controller.run_in_retryable_framework_transaction），不能在 D-08 的单笔 SERIALIZABLE 事务 tx 内调用（SQLite 会因嵌套事务直接报 TransactionCapability，PG 会脱离外层事务导致模拟/回滚泄露）；AsyncTaskLifecycleHook::on_sync_output_produced 对 Property 且 host_id=None 直接返回。实现 D-06 时应直接在当前 tx 上结合公开的 @async_computations.resolve_task_table_name 与实时目录存在性检查执行 DELETE FROM <task_table> WHERE status IN ('pending', 'success')，切勿在 tx 内调用 invalidate_unapplied_tasks。 | note | |
| N-02 | d0 | note | D-07 / D-08（schema-applied 崩溃后重跑 generate_migration_diff 的目录幂等性） | D-08 将预重算增量 DDL（新表/新列）作为持久 phase=schema-applied 提交于主重算事务之前；若崩溃发生在 computation-applied 之后且调用方/模糊器从头重跑 generate_migration_diff → 审批 → migrate，D-07 的 simulate_cascade_deletion_scope 在回滚事务内执行预重算 DDL 时必须先查实时目录跳过已存在的表/列，否则会在已提交的新列上触发 duplicate column 失败。另 D-01 的 SetupAcceptanceHook.before_setup / after_setup 需显式声明为 async fn。 | note | |
| N-03 | d1 | note | D-01(d) / src/runtime/scheduler.mbt:110-189（_isDeleted_ 与视图拓扑边顺序） | src/runtime/scheduler.mbt 中 view_dep_matches_producer（lines 124-130、141-148、168-188）在 prop_opt == None 时未为 pp == @core.hard_deletion_property_name 建立到依赖 FilteredEntity/FilteredRelation/MergedEntity/MergedRelation 的下游计算的拓扑边；若下游消费者在 schema.entities 中声明于宿主实体之前，Kahn 排序可能使消费者排在 _isDeleted_ 之前，导致 propagate_with_async_hooks 单趟向后路由（rank + 1）漏接视图退出事件。因 M-01 Step 1.1 已归口修改 src/runtime/scheduler.mbt（D-01(d)），属 Step 1.1 内实现细节，不构成跨里程碑阻塞；已在验收记录「下一步要达成的结果」写明与声明顺序无关的视图退出传播不变量供 Step 1.1 一并验证闭合。 | note | |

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
