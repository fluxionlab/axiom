# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

当前里程碑 `M-02`（状态：`开放`；`Step 2.2` Cycle 7 复验结论：**`不接受`**，保持 `next-step: M-02 Step 2.2` 续用同一工作者一次闭合）共有 **`2` 项未闭合阻塞实现缺陷**（均在最后代码提交 `7ce4a5f350d9087f2702945652610ed7ad9174f0` 的干净克隆上于 SQLite 与真实 PostgreSQL、以及 `--target native` 与 `--target js` 双后端 100% 复现）：

### `DEF-C7-01`（**阻塞 · 未闭合** · `多副本漂移` · `src/migration/recompute_executor.mbt`）
- **现象**：当 `Entity` 派生计算（`Transform`）缩容或 `_isDeleted_` 删除父记录并通过 `is_target_reliance` 级联删除子实体（`Child`）时，若下游计算通过视图（`FilteredEntity` / `MergedEntity` / `FilteredRelation` / `MergedRelation`，如 `ActiveChildEnt = FilteredEntity(ChildEnt)` → `Count(ActiveChildEnt)`）消费被级联删除的子实体，或位于被提升秩的下游计算之后（如 `ZParent1d`（rank 3）→ reliance `Child1d` → `AChildMirror1d`（原 rank 0，提升至 4）→ `aMirror1dCount`（原 rank 2）），这些下游计算仍先于父级联删除或先于上游派生重算执行，导致迁移后聚合/派生数据永久陈旧（`2 != 1`）、与全新建库真值失配，且若该路径上存在后续破坏性删除（如 `Transform` 收缩）会同步漏入模拟与执行期审计。
- **证据**：
  - 独立对抗探针 `verifier_c7_probe1b_entity_reliance_view_and_transitive_rank`（`ActiveChildEnt` 过滤视图上 `aActiveChildEntCount` 迁移后实测 `Some(Int(2)) != Some(Int(1))`）与 `verifier_c7_probe1d_transitive_rank_after_reliance_boost`（`aMirror1dCount` 在 `ZParent1d` rank 3、`AChildMirror1d` 0→4、`aMirror1dCount` 滞留 rank 2 时实测 `Some(Int(2)) != Some(Int(1))`）在 `native` 与 `js` 双后端及 SQLite + 真实 PG 均稳定失败，见 [verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-7/verifier_adversarial_probes.log)；
  - 代码定位：[recompute_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/recompute_executor.mbt#L1519-L1578) 另行手写了一份不完整的秩提升循环（与 [diff.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/diff.mbt#L3490-L3538) 依赖传播副本漂移）：(1) `desc` 仅收集 `"record:" + rel.target` / `"record:" + rel.name`，遗漏基于 `rel.target`/`rel.name` 的 `Filtered*`/`Merged*` 视图后代；(2) 仅处理 `ca.target_kind == "entity"`，未涵盖 `_isDeleted_` 属性计算；(3) 提升 `item_b` 秩后未沿常规计算依赖边（`ComputationSourceMap` / `extract_computation_dep_records`）向 `item_b` 的下游传递提升，导致 `item_b` 的下游反超 `item_b` 先执行。
- **能否在任务基线上复现**：否（`src/migration/` 为本任务新建包）。
- **逃逸证明**：在 `7ce4a5f` 干净克隆上运行工作者声称通过的 `check_q07_contracts.mjs . --contract 2 --pkg src/migration` 与 `[Q07-C2-E4]` 均通过（`8/8`），因 `[Q07-C2-E4]` 未构造“依赖级联子表经 `Filtered*`/`Merged*` 视图消费”以及“声明序导致下游原秩低于提升后秩”的拓扑，故无相关用例拦截。
- **逃逸类别与补救**：**B（用例不足）**。须在 `src/migration/` 补齐覆盖“父删除 → `is_target_reliance` → `Filtered*`/`Merged*` 视图 → 聚合/派生”及“多级级联后下游传递拓扑保序（含声明序反转场景与 `_isDeleted_` 级联源）”的双库双后端回归用例并纳入 `[Q07-C2-E4]`。
- **同类普查**：普查 `src/migration/recompute_executor.mbt`、`src/migration/diff.mbt` 与 `src/migration/destructive_audit.mbt` 的全部拓扑传播与排序点：`diff.mbt:3490-3538` 已覆盖 reliance + `view_edges` + `_isDeleted_` + 迭代不动点传播，唯独 `recompute_executor.mbt:1519-1578` 存在独立裁剪副本导致三类边漏传；需一次性保证全图拓扑排序覆盖全部 reliance 源（含 `Entity` 与 `_isDeleted_`）、多级视图后代（`Filtered*`/`Merged*`）与任意深度传递下游依赖。
- **阻塞判断与依据**：**阻塞（范围内）**。违反 `REQ-05`、`REQ-06`、`D-06`、`D-07` 与 `M-02 Step 2.2`“迁移后存量记录、过滤视图与下游聚合与全新建库真值逐字段一致”及级联破坏性范围完整性不变量，由本步新增代码引入。

### `DEF-C7-02`（**阻塞 · 未闭合** · `状态模型缺维度` · `src/migration/diff.mbt`）
- **现象**：当 `StateMachine`（如 `Task.status`）状态图变更并批准为 `ComputationDecisionKind::StateOnly` + `StateGraphMapping`（如 `approved -> None` 重置为初始态 `pending`）时，执行层 [state_machine_migration.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/state_machine_migration.mbt#L142-L167) 正确重写了持久化状态 `__axiom_sm__` 与属性列 `Task.status = "pending"`，但规划层把 `StateOnly` 视为“绝不改变可观测输出”而未将重映射产出的属性/全局键标脏，导致未直接变更的下游视图与数据计算（如 `PendingTask = FilteredEntity(Task, status == "pending")` → `Global.pendingCount = Count(PendingTask)`，以及可能依赖该属性的下游 `Transform` 或 `_isDeleted_`）未进入 `rebuild_plan`；迁移后 `Task.status == "pending"` 但 `pendingCount` 仍停留旧值 `0`（预期 `1`），且后续一次正常状态转移 `pending -> archived` 会触发增量扣减将 `pendingCount` 进一步破坏为 `-1`。
- **证据**：
  - 独立对抗探针 `verifier_c7_probe2_sm_state_only_downstream_consistency` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 均稳定失败：`t1.status` 已为 `"pending"`，但 `c2.storage.get_global_value(driver, "pendingCount")` 实测 `Some(Int(0)) != Some(Int(1))`，见 [verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-7/verifier_adversarial_probes.log)；
  - 代码定位：[diff.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/diff.mbt#L3476-L3486) 与 [diff_validation.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/diff_validation.mbt#L38-L142) 在 `seed_state_only` 分支一刀切跳过 `mark_comp_output_dirty(c)`，未区分“无状态图重映射的纯 `StateOnly`”与“携带 `StateGraphMapping` 且对齐改写属性/全局列的 `StateOnly`”（后者虽不重跑 `StateMachine` 自身 `EventRebuildHandler`，但其重映射列变更必须传播给全部下游 `Filtered*`/`Merged*` 视图、聚合、`Transform` 与 `_isDeleted_` 计算，并同步参与破坏性范围模拟与执行期审计）。
- **能否在任务基线上复现**：否（`src/migration/` 为本任务新建包）。
- **逃逸证明**：在 `7ce4a5f` 干净克隆上运行 `[Q07-C2-E3]` 与 `check_q07_contracts.mjs . --contract 2 --pkg src/migration` 均通过（`8/8`），因 `[Q07-C2-E3]` 的 `StateOnly + StateGraphMapping` 用例未挂载任何依赖该 `StateMachine` 属性/全局字典的下游 `FilteredEntity`/`Count`/`Transform`/`_isDeleted_` 计算，故无相关用例拦截。
- **逃逸类别与补救**：**B（用例不足）**。须在 `[Q07-C2-E3]` 补充 `StateOnly + StateGraphMapping` 触发下游 `FilteredEntity` → `Count`（含迁移后再次转移不产生负计数）以及 `Global` `StateMachine` 与破坏性下游（如依赖状态值的 `Transform`/`_isDeleted_`）的完整双库双后端对账用例，同时保持无映射 `StateOnly` 不多余重算下游的边界。
- **同类普查**：普查 `diff.mbt`、`diff_validation.mbt` 与 `state_machine_migration.mbt` 中 `StateMachine` 四类作用域（`Property`（实体/关系）、`Global`、`Entity`、`Relation`）在 `StateOnly + StateGraphMapping` 下的值改写与传播路径：`Property` 与 `Global` 作用域均会在 `apply_state_graph_mapping_in_tx` 改写输出列/字典值，需在 `build_provisional_rebuild_plan` 与 `build_approved_rebuild_plan`（及 `build_affected_rebuild_plan_from_seeds`）统一传播给下游视图与数据计算，并确保 `StateMachine` 在 `sorted_plan` 中严格先于受影响下游执行。
- **阻塞判断与依据**：**阻塞（范围内）**。违反 `REQ-05`、`D-06` 与 `M-02 Step 2.2`“迁移后状态对齐、过滤视图与下游聚合与全新建库真值一致及后续事件正常流转”不变量，由本步新增代码引入。

---

以下保留当前里程碑 `M-02` 已闭合缺陷卡片供历史追踪：

### `DEF-C5-01`（**已闭合 · Cycle 6** · `手工注册表遗漏` · `src/migration/ddl_executor.mbt`）
- **原现象**：SQLite 移除已通过 `EmptyFactRecordRemoval` 审批的带 `NonNullConstraint` 空事实表时误抛 `DialectCapability`。
- **闭合验证**：已于 Cycle 6 在提交 `36549b0` 干净克隆复验闭合。

### `DEF-C5-02`（**已闭合 · Cycle 6** · `多副本漂移` · `src/migration/ddl_executor.mbt`）
- **原现象**：已有实体新增/变更 `Entity.identity` 且同迁移内重算向该实体插入记录时，`ON CONFLICT` 因唯一索引滞后报错。
- **闭合验证**：已于 Cycle 6 在提交 `36549b0` 干净克隆复验闭合。

### `DEF-C5-03`（**已闭合 · Cycle 6** · `上游契约不符` · `src/migration/recompute_executor.mbt`）
- **原现象**：`clear_computation_internal_cache_in_tx` 使用未转义 SQL `LIKE` 误删无关计算内部缓存。
- **闭合验证**：已于 Cycle 6 在提交 `36549b0` 干净克隆复验闭合。

### `DEF-C5-04`（**已闭合 · Cycle 6** · `生命周期未闭合` · `src/migration`）
- **原现象**：新增异步计算未创建任务表，异步切同步/改名/移除未作废旧任务表未投递任务。
- **闭合验证**：已于 Cycle 6 在提交 `36549b0` 干净克隆复验闭合。

## 根因与范围

### Cycle 7 干净克隆复验结果（`7ce4a5f350d9087f2702945652610ed7ad9174f0`）
- **基础门禁与表层契约复验**（[verifier_clean_clone.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-7/verifier_clean_clone.log)）：
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src` 与 `--target js ./src` 全部退出码 `0`；
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`（`+25/-0`）、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`M-01` `4/4` 零退化；核实 `diff_contract_test.mbt` 两处测试数据调整系对齐真实级联模拟，未削弱 `M-01` 语义断言）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4` 在 `native`（`3210.24 ms`）与 `js`（`1775.91 ms`）双后端及 SQLite + 真实 PG 均通过、`unknownCount = 0`（实测 `q07ContractCellsPassing = 8`，已追加至 `progress`）；
  - `src/runtime` `native 15/15`、`js 15/15` 零回归；工作者 4 组双后端坏真值自查证据（[bad_truth_c7_self_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-7/bad_truth_c7_self_check.log)）真实有效（`4/4` 均在双后端以 `exit=2` 击杀）。
- **工作者偏离核对**：工作者在 `retro.md` 记录将 `apply_pre_recompute_ddl_in_tx` 纳入主 `SERIALIZABLE` 事务内执行以保证 `InvalidPersistedState` / `DestructiveComputedOutput` 中止时原子回滚 DDL 与数据（SQLite 与 PG 均在 `R-01` 实测支持事务性 DDL），经核对完全满足 `D-07`/`D-08` 原子回滚与幂等续跑目的。
- **独立对抗性审查与逃逸/复现判定**（[verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-7/verifier_adversarial_probes.log)）：
  - 8 组独立对抗探针在 SQLite 与真实 PG 的 `native`/`js` 双后端运行：5 组通过（含关系属性 `StateMachine` 重映射与 `P5` 成本边界、`Unchanged + StateGraphMapping` `dryRun` 拒斥、`InlineForeignKey` 关系 `Transform` 收缩模拟与审计、事件驱动 `_isDeleted_` 分析回退 → 空估算拒绝 → 精确 ID 放行 → `StateOnly` 边界、以及 `_isDeleted_` 基础级联）；**3 组稳定失败**（`probe1b`、`probe1d` 归并为 `DEF-C7-01`，`probe2` 归并为 `DEF-C7-02`）；
  - **逃逸类别**：2 项均为 **B（用例不足）**，无契约定义缺陷（无未知标签、无掩盖树中成员的判定器漏判）；
  - **复现判断**：当前里程碑 `M-02` 已有卡片的「机制·模块」分别为 `手工注册表遗漏 · ddl_executor.mbt`、`多副本漂移 · ddl_executor.mbt`、`上游契约不符 · recompute_executor.mbt`、`生命周期未闭合 · src/migration`，本圈 2 项卡片为 `多副本漂移 · recompute_executor.mbt` 与 `状态模型缺维度 · diff.mbt`，**零同「机制·模块」复现**，无需触发结构性复评；
  - **阻塞判断**：2 项缺陷均在 `M-02 Step 2.2` 核心不变量与本步改动代码内，判为阻塞，结论 **`不接受`**，保持 `M-02` 为 `开放` 与 `next-step: M-02 Step 2.2`。

## 下一步要达成的结果

- **当前步**：`M-02 Step 2.2`（续用同一工作者一次闭合 `DEF-C7-01` 与 `DEF-C7-02`；`M-02` 保持 **`开放`**，待接受后再推进 `Step 2.3`）
- **要成立的不变量与输入范围**：
  1. **闭合 `DEF-C7-01`（全图级联拓扑保序不变量）**：
     - 凡重算计划中可能删除父记录的计算（包括 `Entity` 派生计算、`Entity` 接管与 `_isDeleted_` 硬删除属性计算），若沿单跳或多跳 `is_target_reliance` 边级联删除子实体/关系，则所有直接或间接依赖这些子实体/关系、以及依赖其之上任意层级 `FilteredEntity` / `MergedEntity` / `FilteredRelation` / `MergedRelation` 视图的下游计算，**以及这些下游计算之后任意深度的传递消费者**，无论实体/字典在 `Schema` 中的声明顺序如何、也无论原 `ComputationSourceMap::topo_rank` 大小如何，在模拟（`simulate_cascade_deletion_scope`）与真实迁移（`run_migration_recomputations_in_tx`）中都必须严格排在父删除计算与全部上游计算之后执行；
     - 在 `[Q07-C2-E4]` 中补齐 SQLite 与真实 PostgreSQL 双后端回归用例，覆盖：(a) `Entity` 派生缩容 → `is_target_reliance` → `Child` → `FilteredEntity(ActiveChild)` → `Count(ActiveChild)`；(b) 声明序反转导致下游原秩小于提升后秩的链式传递拓扑（`Root → Parent(rank 3) → reliance Child → Mirror(原 rank 0) → Count(Mirror)(原 rank 2)`），验证 `simulate_cascade_deletion_scope` 精确采集全部级联删除 ID 且迁移后全部派生实体与计数与全新建库逐字段等价。
  2. **闭合 `DEF-C7-02`（`StateOnly + StateGraphMapping` 下游一致性不变量）**：
     - 当 `StateMachine`（覆盖 `Property`（实体/关系）与 `Global` 作用域）携带批准的 `StateGraphMapping` 且批准决策为 `StateOnly` 时：保持 `StateMachine` 自身 `rebuild_output = false`（不要求也不调用 `EventRebuildHandler`），但因其状态重映射会同步改写属性列/全局字典值，规划阶段（`generate_migration_diff`、`validate_approved_diff`、`build_approved_rebuild_plan`）必须将该输出键标脏并传播给全部下游 `Filtered*`/`Merged*` 视图、数据计算（聚合/`Transform`/`_isDeleted_` 等）及破坏性范围模拟/审计；执行阶段必须保证 `StateMachine` 映射严格先于受影响下游执行；
     - 无 `StateGraphMapping` 的纯 `StateOnly` 仍保持不触发多余下游重算与零输出改写；
     - 在 `[Q07-C2-E3]` 中补齐 SQLite 与真实 PostgreSQL 双后端回归用例，覆盖：(a) `Task.status` `StateMachine` 以 `StateOnly + StateGraphMapping(approved -> None = pending)` 重映射时，未变更的下游 `FilteredEntity(PendingTask)` → `Count(PendingTask)` 立即收敛为 `1`，且迁移后再次事件转移 `pending -> archived` 精准收敛为 `0`（绝不出现陈旧 `0` 或扣减成 `-1`）；(b) `StateOnly + StateGraphMapping` 触发依赖该状态值的下游 `Transform` / `_isDeleted_` 时，级联模拟与双向审计准确纳入并收敛至与全新建库一致。
  3. **坏真值自查与边界守则**：
     - 交付前至少针对 `DEF-C7-01` 与 `DEF-C7-02` 各执行 1 组双后端（`native` + `js`）坏真值自查并留证于 `docs/axiom-schema-migration/evidence/cycle-8/`；
     - 严守写目录边界（仅允许改动 `src/migration/**` 与 `docs/axiom-schema-migration/**`；零越界修改、`src/runtime/pkg.generated.mbti` 零行删除、PG 零孤儿库）。
- **判定标准与完成条件**：
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src` 与 `--target js ./src` 退出码 `0`；
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`（`12/12` 通过、`0` 失败、`0` 未知、`runtimeMbtiCompat.removedCount = 0`、`writeBoundary.violations = []`、`orphanDbsForWorktree = []`）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`4/4` 零退化）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 全部通过、`unknownCount = 0`；
  - `src/runtime` `native 15/15`、`js 15/15` 零回归；
  - 推送新代码检查点提交至 `origin axiom-schema-migration`（保持 `M-02` 为 `开放`），填写「工作者提案」并追加 `retro.md`。
- **下一圈可二元判定的预期（`cycle 8` / `M-02 Step 2.2` 缺陷修复）**：
  1. 在新代码检查点的干净克隆上，`DEF-C7-01`（级联子表经 `Filtered*`/`Merged*` 视图消费与声明序反转传递保序）与 `DEF-C7-02`（`StateOnly + StateGraphMapping` 下游视图/聚合/破坏性计算同步重算与后续转移无负漂移）对应双库双后端回归断言与独立探针全部通过；
  2. `check_q07_gates.mjs .` 退出码 `0`（`12/12`、`0` 越界、`0` 孤儿库），`Contract 1` 保持 `4/4` 退出码 `0`，`Contract 2` 中 `Q07-C2-E1..E4` 双后端双库全通、`unknownCount = 0`；
  3. 独立对抗性复查未发现新阻塞实现缺陷，可接受推进至 `M-02 Step 2.3`。
- **预计投入**：续用工作者活动墙钟 `10–15 分钟`；独立验收者活动墙钟 `6–10 分钟`。

## 门禁

- **当前应红（本步待闭合阻塞缺陷对应回归，修复后应全绿）**：
  - `DEF-C7-01` 对应回归用例（`is_target_reliance` → `Filtered*`/`Merged*` 视图下游与多级传递拓扑秩保序）
  - `DEF-C7-02` 对应回归用例（`StateOnly + StateGraphMapping` 触发下游视图/聚合/派生重算与迁移后增量转移收敛）
- **完成本步应绿**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration`（`Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4` 双后端双库全绿，`unknownCount = 0`）
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src`、`moon check --deny-warn --target js ./src`
- **不得退化**：
  - 已完成里程碑 `M-01` 全部 4 个单元（`Q07-C1-M1`、`Q07-C1-A1`、`Q07-C1-D1`、`Q07-C1-D2`）、`M-02 Step 2.1` 全部 2 个单元（`Q07-C2-E1`、`Q07-C2-E2` 及 `DEF-C5-01`..`DEF-C5-04` 回归）、`M-02 Step 2.2` 已有 `Q07-C2-E3`/`Q07-C2-E4` 全部场景、`src/runtime` `15/15`、`src/runtime/pkg.generated.mbti` 零行删除。

## 工作者提案

- **检查点代码提交**：`c5fb5d1de4253b0d24e038ca3dd76a6e41cfecec`（已推送至 `origin axiom-schema-migration`，工作树零未提交代码改动；`M-02` 保持 **`开放`**，待 Cycle 8 独立验收者复验后推进 `next-step` 至 `M-02 Step 2.3`）
- **本圈变更摘要（闭合 Cycle 7 阻塞实现缺陷 `DEF-C7-01` 与 `DEF-C7-02`）**：
  1. **闭合 `DEF-C7-01`（全图 Kahn 拓扑排序与完备输出可达闭包）**：
     - 在 `src/migration/diff.mbt` 新增 `collect_computation_output_reach`，统一计算任意计算的完整逻辑输出可达闭包（覆盖 `Entity` 派生、`Entity` 接管、`_isDeleted_` 硬删除源、单/多跳 `is_target_reliance` 级联目标与关联关系，以及任意嵌套层级的 `Filtered*`/`Merged*` 视图后代），并在 `build_affected_rebuild_plan_from_seeds` 中同步跨 `view_edges` 传递 `deleting_records`，同时在 `extract_computation_dep_records` 补齐 `attribute_query` / 单段 `PropertyDep` 的 `prop:<record>.<prop>` 依赖键；
     - 在 `src/migration/recompute_executor.mbt` 新增 `comp_spec_references_property` 与 `sort_rebuild_plan_topologically`，以全图确定性 Kahn 拓扑排序替代原局部 `rank_changed` 秩提升循环，统一融合 `ComputationSourceMap` 直接/传递边、`collect_computation_output_reach × extract_computation_dep_records`、同宿实体属性防假环依赖（含 `StateMachine` → 同表 `Transform`/`_isDeleted_`）与 `(orig_rank, data_context)` 确定性打破平局，确保模拟与真实迁移在任意声明序与原 `topo_rank` 下严格保序；
     - 在 `src/migration/state_machine_and_audit_contract_test.mbt` 的 `[Q07-C2-E4]` 新增 `run_c2_e4_def_c7_01_regressions`（SQLite + 真实 PG，`native` + `js`），覆盖 (a1) `Entity` `Transform` 收缩 → `is_target_reliance` → `FilteredEntity(ActiveRelChild)` → `Count` 收敛为 `1`，(a2) `_isDeleted_` 硬删除 → `is_target_reliance` → `FilteredEntity(ActiveHdChild)` → `Count` 收敛为 `1`，以及 (b) 声明序反转传递链 `Root1d → Mid1d → ZParent1d(rank 3) → is_target_reliance Child1d → AChildMirror1d(原 rank 0) → aMirror1dCount(原 rank 2)`（校验级联模拟同时捕获 `entity:ZParent1d` 与 `entity:AChildMirror1d` 精确删除 ID、`aMirror1dCount` 收敛为 `1` 且与全新建库等价）。
  2. **闭合 `DEF-C7-02`（`StateOnly + StateGraphMapping` 下游输出标脏传播与保序）**：
     - 在 `src/migration/diff.mbt` 的 `build_affected_rebuild_plan_from_seeds` 新增 `seed_state_remap_ids` 参数（并在 `build_provisional_rebuild_plan` 由 `detected.state_graph_changed` 注入，在 `src/migration/diff_validation.mbt` 的 `build_approved_rebuild_plan` 由批准的 `MigrationDecision::StateGraphMapping` 注入）：对携带批准 `StateGraphMapping` 且决策为 `StateOnly` 的 `StateMachine`（`Property` 实体/关系及 `Global`），保持其自身 `rebuild_output = false`（不要求也不调用 `EventRebuildHandler`，并在不动点循环中防自提升），但调用 `mark_comp_output_dirty(c, false)` 将其输出键标脏并传播至全部下游 `Filtered*`/`Merged*` 视图、聚合、`Transform`、`_isDeleted_` 及破坏性范围模拟/审计；无 `StateGraphMapping` 的纯 `StateOnly` 保持不触发任何多余下游重算；配合全图 Kahn 排序确保 `StateMachine` 映射严格先于受影响下游执行；
     - 在 `src/migration/state_machine_and_audit_contract_test.mbt` 的 `[Q07-C2-E3]` 新增 `run_c2_e3_def_c7_02_regressions`（SQLite + 真实 PG，`native` + `js`），覆盖 (a) `Task.status` `StateOnly + StateGraphMapping(approved -> None = pending)`（无 `EventRebuildHandler`）→ `FilteredEntity(PendingTask)` → `Count(PendingTask)` 立即收敛为 `1`、下游 `Transform(TaskCard)` 精确删除模拟与错 ID 回滚拒绝、迁移后事件转移 `pending -> archived` 收敛为 `0`（不变负）及全新建库等价；(b) `DelJob.status` `StateOnly + StateGraphMapping(legacy_bad -> Some("doomed"))` 触发下游 `DelJob._isDeleted_` → `is_target_reliance` `DelSub` → `Count(DelSub)` 的精确模拟、错 ID 回滚拒绝与收敛；(c) 关系属性 `Membership.role` → `FilteredRelation(LeadMembership)` → `Count` 与 `Global` `appMode` → `RealDictionary(DictionaryDep)`，以及无 `StateGraphMapping` 纯 `StateOnly` 零下游重算负向对照。
- **验证摘要与证据位置**：
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（`native`/`js` 零分歧）、`moon check --deny-warn --target native/js ./src` 与 `./src/migration` 全退出码 `0`：`docs/axiom-schema-migration/evidence/cycle-8/fmt_info_check.log`
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`（`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`）：`docs/axiom-schema-migration/evidence/cycle-8/check_q07_gates.log`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`4/4` 零退化，双后端双库）：`docs/axiom-schema-migration/evidence/cycle-8/check_q07_contracts_c1.log`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration`：`Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4` 在 `native`（`8/8`）与 `js`（`8/8`）双后端及 SQLite + 真实 PG 全部通过、`unknownCount = 0`、`q07ContractCellsPassing = 8`（仅 `Step 2.3` 单元 `Q07-C2-K1` 尚未实现）：`docs/axiom-schema-migration/evidence/cycle-8/check_q07_contracts_c2.log`
  - `src/runtime` `native 15/15`、`js 15/15` 零回归：`docs/axiom-schema-migration/evidence/cycle-8/runtime_tests.log`
  - 坏真值自查（2 组双后端变异体均精准 `exit=2` 击杀，还原后 `8/8` 双后端全绿）：`docs/axiom-schema-migration/evidence/cycle-8/bad_truth_def_c7_self_check.log`
    - 变异体 1（`DEF-C7-01`：旁路 `sort_rebuild_plan_topologically` 回退为按 `orig_rank` 排序）：`native exit=2`、`js exit=2`（`[Q07-C2-E4]` 失败）；
    - 变异体 2（`DEF-C7-02`：关闭 `StateOnly + StateGraphMapping` 的 `mark_comp_output_dirty` 传播）：`native exit=2`、`js exit=2`（`[Q07-C2-E3]` 失败）。
- **偏离说明**：无。
- **建议验收更新**：请 Cycle 8 独立验收者在代码提交 `c5fb5d1de4253b0d24e038ca3dd76a6e41cfecec` 的干净克隆上独立复验 `DEF-C7-01`/`DEF-C7-02` 闭合、`Q07-C2-E1..E4`、`Contract 1` `4/4`、`check_q07_gates.mjs` 与 `src/runtime` `15/15`，接受本步并推进 `next-step` 至 `M-02 Step 2.3`（保持 `M-02` 为 `开放`）。
