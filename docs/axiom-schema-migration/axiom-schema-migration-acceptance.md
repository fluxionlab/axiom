# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

当前里程碑 `M-02`（状态：`开放`；`Step 2.1` Cycle 6 复验结论：**`接受`**，已推进至 `M-02 Step 2.2`）共有 **`0` 项未闭合阻塞实现缺陷**。以下保留当前里程碑 `M-02` 全部已闭合缺陷卡片供历史追踪：

### `DEF-C5-01`（**已闭合 · Cycle 6** · `手工注册表遗漏` · `src/migration/ddl_executor.mbt`）
- **原现象**：在 SQLite 上移除已通过 `EmptyFactRecordRemoval` 审批的空事实表且该表声明了 `NonNullConstraint` 时，误抛 `MigrationError::DialectCapability`。
- **闭合验证**：提交 `36549b0` 新增 `collect_approved_dropped_tables` 并在 `assert_dialect_capabilities_for_schema_plan` / `apply_pre_recompute_constraint_cleanup_in_tx` 排除已审批待 `DROP TABLE` 的移除 `Check` 约束；Cycle 6 干净克隆 `[Q07-C2-E1]` 与独立探针 `verifier_c6_probe1_empty_drop_and_retained_non_null` 在 SQLite 与真实 PG 的 `native`/`js` 双后端均通过（同时确认保留表删/改 `NonNullConstraint` 在 SQLite 仍严格抛 `DialectCapability`），见 [verifier_clean_clone.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-6/verifier_clean_clone.log) 与 [verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-6/verifier_adversarial_probes.log)。

### `DEF-C5-02`（**已闭合 · Cycle 6** · `多副本漂移` · `src/migration/ddl_executor.mbt`）
- **原现象**：已有实体新增或变更 `Entity.identity` 且同迁移内重算向该实体插入记录时，`ON CONFLICT` 因 `EntityIdentity` 唯一索引推迟至重算后创建而报错。
- **闭合验证**：提交 `36549b0` 新增 `ensure_entity_identity_index_for_entity_in_tx` / `ensure_entity_identity_indexes_in_tx`，并在 `run_migration_recomputations_in_tx` 对 `Entity` 接管及 `Entity.identity` 变更的同步 `Entity` 重算先删旧行/旧跟踪状态再建索引后运行 `compute_full`；Cycle 6 干净克隆 `[Q07-C2-E1]` 与独立探针 `verifier_c6_probe2_entity_identity_narrowing_and_takeover`（含 `["code", "scope"] -> ["code"]` 窄化、旧重复行接管、下游 `Count` 与增量写入）在 SQLite 与真实 PG 的 `native`/`js` 均通过。

### `DEF-C5-03`（**已闭合 · Cycle 6** · `上游契约不符` · `src/migration/recompute_executor.mbt`）
- **原现象**：`clear_computation_internal_cache_in_tx` 使用未转义的 SQL `LIKE`，含 `_` 的 `handle_id` 误删无关计算在 `_RealDictionary_` 中的内部增量缓存。
- **闭合验证**：提交 `36549b0` 新增 `escape_sql_like_literal` 并改用 `LIKE $1 ESCAPE '\'`（全包普查确认为唯一动态 `LIKE` 点）；Cycle 6 干净克隆 `[Q07-C2-E2]` 与独立探针 `verifier_c6_probe3_like_wildcards_percent_and_underscore` 在 SQLite 与真实 PG 的 `native`/`js` 均验证 `Bucket.avgX1` 缓存毫发无损且后续增量精准收敛。

### `DEF-C5-04`（**已闭合 · Cycle 6** · `生命周期未闭合` · `src/migration`）
- **原现象**：v1 → v2 新增异步计算未创建 `_AsyncTask_*` 表及索引，且异步切同步/改名/移除未作废旧任务表中的未投递任务。
- **闭合验证**：提交 `36549b0` 在 `apply_pre_recompute_ddl_with_exec` 幂等创建目标全部 `_AsyncTask_*` 表及索引（与 `src/async_computations/ddl.mbt` 逐字一致），并在 `run_migration_recomputations_in_tx` 入口（早于空 `rebuild_plan` 返回）新增 `invalidate_retired_async_task_tables_in_tx`；Cycle 6 干净克隆 `[Q07-C2-E2]` 与独立探针 `verifier_c6_probe4_global_async_added_and_empty_plan_removal`（覆盖新增 `Global` 异步计算建表入队与空 `rebuild_plan` 移除时同时作废 `pending` + `success` 任务）在 SQLite 与真实 PG 的 `native`/`js` 均通过。

## 根因与范围

### Cycle 6 干净克隆复验结果（`36549b00c1ce5d2bffaf8990c914ba69a60ca7c2`）
- **基础门禁与契约复验**（[verifier_clean_clone.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-6/verifier_clean_clone.log)）：
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src` 与 `--target js ./src` 全部退出码 `0`；
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`（`+25/-0`）、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`M-01` `4/4` 双后端零退化）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1` 与 `Q07-C2-E2` 在 `native`（`2131.39 ms`）与 `js`（`1498.06 ms`）双后端及 SQLite + 真实 PG 全部通过、`unknownCount = 0`（实测 `q07ContractCellsPassing = 6`，已追加至 `progress`）；
  - `src/runtime` `native 15/15`、`js 15/15` 零回归；工作者 5 组双后端坏真值自查证据（[bad_truth_def_c5_self_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-6/bad_truth_def_c5_self_check.log)）核验有效（`5/5` 变体双后端均以 `exit=2` 击杀）。
- **独立对抗性复查**（[verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-6/verifier_adversarial_probes.log)）：
  - 5 组独立对抗探针（`verifier_c6_probe1`..`probe5`）在 SQLite 与真实 PostgreSQL 的 `native` 与 `js` 双后端全部通过（`11/11`），涵盖：空表含 `NonNull`+`Unique`+`PartialUnique` 销毁与保留表 `NonNull` 变更并存拒绝、`Entity.identity` 窄化与重复旧行接管、`LIKE` 通配符隔离、新增 `Global` 异步计算建表入队 + 空 `rebuild_plan` 移除作废 `pending`/`success`、`NamedGenerator` 回填触发 `FilteredEntity` -> `Count` 链路。
  - 无新增实现缺陷或验证缺口，无同「机制·模块」复现。

## 下一步要达成的结果

- **当前步**：`M-02 Step 2.2`（执行 `Q07-C2-E3` 与 `Q07-C2-E4`；`M-02` 保持 **`开放`**，待 `Step 2.3` 完成 `Q07-C2-K1` 达成 `9/9` 后再标 `待审`）
- **要成立的不变量与输入范围**：
  1. **`StateMachine` 状态图迁移映射与持久化合法性守卫（`Q07-C2-E3`，对应 `REQ-05`、`D-06`）**：
     - 对变更状态图的 `StateMachine`（含 `Property` 与 `Global` 作用域、含带与不带 `compute_value`），在重算前对批准的 `StateGraphMapping` 执行持久化状态重映射：更新 `_RealDictionary_` 中 `__axiom_sm__:<handle_id>:<host|__global__>` 键（映射目标为 `Some(target_state)` 时改写为目标状态名，为 `None` 时重置为新状态图初始态 `initial_state`），并同步对齐无 `compute_value` 的属性列（带 `compute_value` 时按新状态计算并落库对齐）；
     - 若批准了 `EventRebuildHandler`，按规范流程集成执行事件重建处理器并与映射顺序自洽；
     - 在所有受影响的 `StateMachine`（覆盖 `rebuild_output = true`、`rebuild_state` 以及 **`state-only`（`rebuild_output = false`）**，严禁因 `!rebuild_output` 跳过）上强制执行持久化状态名合法性扫描：若任意宿主或全局键残留不在新状态图合法状态集合中的状态名，立即抛出 `MigrationError::InvalidPersistedState`（携带结构化 `data_context`、`host_id`、`persisted_state`、`allowed_states`）并整笔事务回滚；
     - 迁移后向 `StateMachine` 派发后续事件转移必须从迁移后的持久化状态正常流转，并与全新建库行为一致。
  2. **级联感知的破坏性删除范围模拟与执行期双向审计（`Q07-C2-E4`，对应 `REQ-06`、`D-07`）**：
     - 实现 `simulate_cascade_deletion_scope`：在隔离的 `SERIALIZABLE` 事务内执行预重算 DDL（`apply_pre_recompute_ddl_in_tx`）+ 约束清理 + 回填 + 过滤差分 + 模拟模式 `MigrationScheduler(Simulate)`，精确采集重算触发的全部级联删除目标记录 ID 集合（覆盖 `Transform` 收缩、`Transform` 值变更引发下游级联、`_isDeleted_` 已有宿主实体与关系硬删除及依赖级联、以及实体/关系 `computation-takeover` 丢弃旧数据），结束后以哨兵错误强制 `ROLLBACK`，确保数据库零残留且不触发任何外部副作用回调；
     - `generate_migration_diff` 接入精确模拟结果产出 `DestructiveScope` 决策要求，严格遵守**审批必要性不变量**：仅 `v1` 清单中已存在的记录类型允许产生 `DestructiveScope` 要求/决策；同一迁移内新建宿主上的 `_isDeleted_` 计算以及 `state-only` 项零存量删除，严禁产生多余的 `DestructiveScope` 要求；
     - 在真实 `MigrationEngine::migrate` 重算事务提交前（`MigrationScheduler(Enforce)`），收集全部实际执行的计算输出删除记录 ID，执行双向精确审计对账（`assert_destructive_scope_allowed` / `assert_executed_deletions_approved`）：任意未批准删除（`unexpected_ids`）或与批准集不符的缺漏偏差（`missing_ids`）立即抛出 `MigrationError::DestructiveComputedOutput` 并整笔事务回滚（存量数据、约束与 `_MigrationManifest_` 均零变更）；
     - 批准精确匹配时迁移原子提交，迁移后存量记录、过滤视图与下游聚合与全新建库真值逐字段一致。
  3. **双库双后端契约验证、坏真值自查与边界守则**：
     - 在 `src/migration/` 建成完整黑盒契约测试 `[Q07-C2-E3]` 与 `[Q07-C2-E4]`（不得引入任何未在 `check_q07_contracts.mjs` 注册的 `[Q07-*]` 标签），均同时覆盖 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`，严格使用 `@driver.with_isolated_pg_db` 并零孤儿库）且在 `--target native` 与 `--target js` 双后端全通；
     - 交付前针对 `Q07-C2-E3` 与 `Q07-C2-E4` 核心不变量至少执行 3 组双后端坏真值自查（如跳过 `state-only` 合法性守卫、跳过模拟事务回滚或放行未批准删除 ID）并留证于 `docs/axiom-schema-migration/evidence/cycle-7/`；
     - 严守写目录边界（仅允许改动 `src/migration/**` 与 `docs/axiom-schema-migration/**`；零越界修改其他子包及 `src/runtime/pkg.generated.mbti` 零行删除）。
- **判定标准与完成条件**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`（`12/12` 通过、`0` 失败、`0` 未知、`runtimeMbtiCompat.removedCount = 0`、`writeBoundary.violations = []`、`orphanDbsForWorktree = []`）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`4/4` 零退化）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 全部通过、`unknownCount = 0`（`q07ContractCellsPassing: 6 -> 8`）；
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src` 与 `--target js ./src` 退出码 `0`；
  - 推送代码检查点提交至 `origin axiom-schema-migration`（保持 `M-02` 为 `开放`），填写「工作者提案」并追加 `retro.md`。
- **下一圈可二元判定的预期（`cycle 7`）**：
  1. 在新代码检查点的干净克隆上，`check_q07_gates.mjs .` 退出码 `0`（`12/12`、`0` 越界、`0` 孤儿库）且 `check_q07_contracts.mjs . --contract 1 --pkg src/migration` 保持 `4/4` 退出码 `0`；
  2. `check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 全部通过、`unknownCount = 0`（`q07ContractCellsPassing: 6 -> 8`）；
  3. 独立对抗性审查覆盖 `StateMachine` `state-only` 非法残留状态拦截、`None -> initial_state` 重映射对齐、模拟回滚零副作用/零 DDL 残留、`_isDeleted_` 新建宿主零审批与已有宿主级联删除双向审计拦截，无阻塞实现缺陷，可接受推进至 `M-02 Step 2.3`。
- **预计投入**：工作者活动墙钟 `22–30 分钟`；独立验收者活动墙钟 `8–12 分钟`。

## 门禁

- **当前应红（本步新建目标，完成后应全绿）**：
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中的 `Q07-C2-E3` 与 `Q07-C2-E4`
- **完成本步应绿**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration`（`Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4` 双后端双库全绿，`unknownCount = 0`）
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src`、`moon check --deny-warn --target js ./src`
- **不得退化**：
  - 已完成里程碑 `M-01` 全部 4 个单元（`Q07-C1-M1`、`Q07-C1-A1`、`Q07-C1-D1`、`Q07-C1-D2`）、`M-02 Step 2.1` 全部 2 个单元（`Q07-C2-E1`、`Q07-C2-E2` 及 `DEF-C5-01`..`DEF-C5-04` 回归）、`src/runtime` `15/15`、`src/runtime/pkg.generated.mbti` 零行删除。

## 工作者提案

- **本步（`M-02 Step 2.2` / Cycle 7）完成了什么**：
  1. **`StateMachine` 状态图迁移映射与持久化合法性守卫（`Q07-C2-E3`，`REQ-05`、`D-06`）**：
     - 新增 [state_machine_migration.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/state_machine_migration.mbt)，实现 `sm_migration_state_key`、`read_persisted_sm_state_in_tx`、`write_persisted_sm_state_in_tx`、`apply_state_graph_mapping_in_tx` 与 `assert_persisted_states_legal_in_tx`；
     - 在 [recompute_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/recompute_executor.mbt) 的 `run_migration_recomputations_in_tx` 中，将 `StateGraphMapping` 重映射与 `assert_persisted_states_legal_in_tx` 前置于 `if !item.rebuild_output { continue }`，确保覆盖 `Property`（实体与关系宿主）、`Global` 与 `Entity`/`Relation` 作用域、`Some(target)` 与 `None -> initial_state` 重映射、无 `compute_value` 属性/字典列直接对齐与带 `compute_value` 通过 `MigrationHandlers.state_values` 计算对齐、以及对 `rebuild_output = true` / `rebuild_state` / **`state-only`（`rebuild_output = false`）** 全量执行持久化状态合法性守卫（非法残留状态立即抛出 `MigrationError::InvalidPersistedState` 并整笔事务回滚）；
     - 扩展 `MigrationHandlerContext` 新增 `persisted_state : String?`，使 `EventRebuildHandler` 在事务内直接读取重映射后的持久化状态且顺序严格在映射与合法性守卫之后。
  2. **级联感知破坏性删除范围模拟与执行期双向审计（`Q07-C2-E4`，`REQ-06`、`D-07`）**：
     - 新增 [destructive_audit.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/destructive_audit.mbt)，实现 `MigrationDeletionAudit`、`get_destructive_scope_record_name`（统一审批必要性不变量：仅 `rebuild_output == true` 且 `v1` 清单已存在的记录类型进入范围；新建宿主与 `state-only` 一律排除）、`collect_audited_deletions`（含 `InlineForeignKey` 关系解绑识别与同迁移新建临时行过滤）、`simulate_cascade_deletion_scope`（在隔离 `SERIALIZABLE` 事务内执行 `apply_pre_recompute_ddl_in_tx` + 约束清理 + 回填 + 过滤差分 + `Simulate` 模式拓扑重算并以哨兵错误强制 `ROLLBACK`，零 DDL/DML/副作用残留）、`get_destructive_deletion_scope`（分析性回退）、`get_cascade_aware_deletion_scope`、`assert_destructive_scope_allowed` 与 `assert_executed_deletions_approved`；
     - 在 [diff.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/diff.mbt) 与 [diff_validation.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/diff_validation.mbt) 接入级联模拟范围（含 `is_target_reliance` 级联依赖传播、新计算 `StateOnly` 放行与 `takeover` 精确 ID 守卫、以及 `DryRunPlan.deletion_scope`）；
     - 在 [recompute_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/recompute_executor.mbt) 修复 `rank_by_ctx` 漏登记属性计算 `h.id()` 拓扑秩的问题并增加实体 `is_target_reliance` 秩提升；
     - 在 [migrate.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/migrate.mbt) 将 `apply_pre_recompute_ddl_in_tx` 纳入主 `SERIALIZABLE` 事务原子回滚边界，并在提交前以 `MigrationDeletionAudit::new(Enforce)` + `assert_executed_deletions_approved` 完成执行期双向精确审计对账（任何 `unexpected_ids` / `missing_ids` 偏差立即抛出 `MigrationError::DestructiveComputedOutput` 并整笔事务回滚）；
     - 同步调整 [diff_contract_test.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/diff_contract_test.mbt) 中两处 `M-01` 占位测试的数据设置（为 `PUser` 补建匹配 v2 `role == "owner"` 的 `PUserTeam` 链接，为 `D3Item._isDeleted_` 用 `callback_name` 在 v1 返 `false`、v2 返 `true`），使既有 `M-01` 断言与真实级联模拟语义完全对齐。
  3. **双库双后端黑盒契约测试与坏真值自查**：
     - 新增 [state_machine_and_audit_contract_test.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/state_machine_and_audit_contract_test.mbt)（`[Q07-C2-E3]` 与 `[Q07-C2-E4]`），在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`，`@driver.with_isolated_pg_db`）及 `native`/`js` 双后端上全覆盖上述不变量、TOCTOU 双向（`unexpected_ids` + `missing_ids`）执行期回滚及全新建库孪生对账；
     - 完成 4 组双后端坏真值自查（[bad_truth_c7_self_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-7/bad_truth_c7_self_check.log)）：`BT-C7-1`（`state-only` 跳过合法性守卫）、`BT-C7-2`（映射只写属性列不写 `__axiom_sm__`）、`BT-C7-3`（模拟跳过回滚哨兵泄露 DDL/DML）、`BT-C7-4`（禁用 `assert_executed_deletions_approved` 放行未批准 TOCTOU 删除），`4/4` 在 `native` 与 `js` 均以 `exit=2` 击杀，还原后 `8/8` 全绿。
- **检查点提交**：代码提交 `7ce4a5f350d9087f2702945652610ed7ad9174f0`（已推送至 `origin axiom-schema-migration`，`M-02` 保持 **`开放`**）。
- **实际投入**：约 `28 分钟`（命中预计 `22–30 分钟`）。
- **对照预期的完成情况**：
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src` 与 `--target js ./src` 全部退出码 `0`；
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`（`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`，见 [check_q07_gates.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-7/check_q07_gates.log)）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`4/4` 零退化，见 [check_q07_contracts_c1.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-7/check_q07_contracts_c1.log)）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4` 在 `native`（`3222.71 ms`）与 `js`（`1851.51 ms`）双后端及 SQLite + 真实 PG 全通、`unknownCount = 0`（见 [check_q07_contracts_c2.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-7/check_q07_contracts_c2.log)）；
  - `src/runtime` `native 15/15`、`js 15/15` 零回归（见 [runtime_tests.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-7/runtime_tests.log)）。
- **进度量的本步值及来源**：`q07-contract-cells-passing = 8`（`6 -> 8`，来源：`check_q07_contracts.mjs . --contract 2 --pkg src/migration`，交由 Cycle 7 独立验收者在干净克隆上复核并追加）。
- **下一步提案及理由**：建议 Cycle 7 独立验收者在干净克隆上复验通过后接受推进至 **`M-02 Step 2.3`**（实现分阶段 `_MigrationRunState_` / `_MigrationOpLog_` 与全阶段/随机调用点故障注入断点续跑 `Q07-C2-K1`，含跨全新 `Controller` 续跑，达成 `9/9` 后标 `M-02` `待审`）。
- **复评或换量提案**：无（进度量 `q07-contract-cells-passing` 准确反映 `6 -> 8 -> 9` 的剩余契约进度，无方案证伪或停滞）。
- **向主 agent 提过的问题及得到的回答**：无。
