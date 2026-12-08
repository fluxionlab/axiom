# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

当前里程碑 `M-02`（状态：`开放`；`Step 2.1` Cycle 5 复验结论：**`不接受`**）共有 **`4` 项阻塞实现缺陷**（均在最后代码提交 `47bc614b0aabf2ac2b084b665c7b6c4c641093ee` 的干净克隆上于 `native` 与 `js` 双后端稳定复现，见 [verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-5/verifier_adversarial_probes.log)）：

### `DEF-C5-01`（阻塞 · `手工注册表遗漏` · `src/migration/ddl_executor.mbt`）
- **现象**：在 SQLite 上移除已通过 `EmptyFactRecordRemoval` 审批的空事实实体表（如 `LegacyCode`，0 行），当该实体在 v1 声明了 `NonNullConstraint` 时，`MigrationEngine::migrate` 错误抛出 `MigrationError::DialectCapability`（`drop-non-null-constraint`）而拒绝执行 `DROP TABLE`。
- **证据**：`verifier_c5_probe1_sqlite_drop_empty_table_with_non_null_constraint` 在 `native` 与 `js` 均失败并报 `fluxionlab/axiom/migration.MigrationError.DialectCapability`（[verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-5/verifier_adversarial_probes.log)）；源码定位 [ddl_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/ddl_executor.mbt#L435-L463)（`assert_dialect_capabilities_for_schema_plan`）与 [ddl_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/ddl_executor.mbt#L717-L759)（`apply_pre_recompute_constraint_cleanup_in_tx`）。
- **能否在任务基线上复现**：否（由本步新增的 `ddl_executor.mbt` 引入）。
- **阻塞判断与依据**：**阻塞（范围内）** — 直接破坏 `REQ-04`、`D-05` 与 `Q07-C2-E1`（SQLite 上移除已审批空事实表应通过 `DROP TABLE` 正常完成，仅在已有保留表上原地增/删/改 `NonNullConstraint` 才触发 `DialectCapability`），且位于本步新建产品代码中。

### `DEF-C5-02`（阻塞 · `多副本漂移` · `src/migration/ddl_executor.mbt`）
- **现象**：在已有实体（如 `DerivedTag`）上新增或变更 `Entity.identity` 列集，且同一迁移内有重算（如 `Transform`）向该实体插入记录时，`ERStorage::create_in_tx` 执行 `INSERT ... ON CONFLICT (<new_identity_cols>) DO NOTHING` 直接失败（SQLite：`ON CONFLICT clause does not match any PRIMARY KEY or UNIQUE constraint`；PostgreSQL：`42P10 there is no unique or exclusion constraint matching the ON CONFLICT specification`），抛出 `MigrationError::Runtime`。
- **证据**：`verifier_c5_probe2_entity_identity_on_conflict_during_recompute` 在 SQLite 与真实 PostgreSQL 的 `native` 与 `js` 均失败并报 `fluxionlab/axiom/migration.MigrationError.Runtime`（[verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-5/verifier_adversarial_probes.log)）；源码定位 [ddl_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/ddl_executor.mbt#L200-L213)（新建表已提前建 `EntityIdentity` 索引）与 [migrate.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/migrate.mbt#L133-L177)（已有表的新/改 `EntityIdentity` 索引被推迟到重算后的 `reconcile_post_recompute_constraints_in_tx`）。
- **能否在任务基线上复现**：否（由本步新增的 `ddl_executor.mbt` / `migrate.mbt` 引入）。
- **阻塞判断与依据**：**阻塞（范围内）** — 直接破坏 `REQ-04`、`REQ-05`、`D-05`、`Q07-C2-E1` 与 `Q07-C2-E2`（同迁移内新增/变更 `Entity.identity` 与计算写入必须可收敛），且位于本步新建产品代码中。

### `DEF-C5-03`（阻塞 · `上游契约不符` · `src/migration/recompute_executor.mbt`）
- **现象**：当被重算计算的 `handle_id` 包含下划线 `_`（例如 `Bucket.avg_1`）时，`clear_computation_internal_cache_in_tx` 执行未转义的 SQL `LIKE '__axiom_avg__:Bucket.avg_1:%'`，把完全无关且未变更的计算（例如 `Bucket.avgX1`）在 `_RealDictionary_` 中的持久化增量缓存一并物理删除，导致迁移后该无关计算的增量更新发生静默漂移。
- **证据**：`verifier_c5_probe3_like_underscore_wildcard_cache_corruption` 在 SQLite 与真实 PostgreSQL 的 `native` 与 `js` 均在断言未变更计算 `Bucket.avgX1` 内部缓存存活处失败（`false is not true`，[verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-5/verifier_adversarial_probes.log)）；源码定位 [recompute_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/recompute_executor.mbt#L1074-L1109)。
- **能否在任务基线上复现**：否（由本步新增的 `recompute_executor.mbt` 引入）。
- **阻塞判断与依据**：**阻塞（范围内）** — 直接违背 `REQ-05`、`D-06` 与 `Q07-C2-E2`（未变更计算不得被破坏状态且迁移后增量联动必须与全新建库等价），且位于本步新建产品代码中。

### `DEF-C5-04`（阻塞 · `生命周期未闭合` · `src/migration`）
- **现象**：异步计算任务表在迁移中的创建与作废生命周期存在两处缺口：
  1. v1 → v2 **新增**异步计算（或更改 `task_record_name`）时，`migrate` 未创建目标 `_AsyncTask_*` 物理任务表及索引，导致迁移成功后首次业务写入触发异步计算调度时直接抛出 `RuntimeError::Driver`（SQLite `no such table` / PG `relation does not exist`）；
  2. v1 异步计算在 v2 **切换为同步计算**（或更改 `task_record_name` / 被移除）时，`run_migration_recomputations_in_tx` 仅检查新模型的 `comp_manifest.is_async`，未在事务内对旧模型原异步任务表执行未投递任务（`pending`/`success`）物理作废，导致 `invalidated_async_task_count == 0` 且旧纪元任务仍可被 worker 晚到完成。
- **证据**：`verifier_c5_probe4a_newly_added_async_task_table`（`RuntimeError::Driver`）与 `verifier_c5_probe4b_async_to_sync_invalidation`（`0 != 1`）在 SQLite 与真实 PostgreSQL 的 `native` 与 `js` 均稳定失败（[verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-5/verifier_adversarial_probes.log)）；源码定位 [ddl_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/ddl_executor.mbt#L474-L676)、[migrate.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/migrate.mbt#L115-L183) 与 [recompute_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/recompute_executor.mbt#L1040-L1068,L1448-L1455)。
- **能否在任务基线上复现**：否（由本步新增的 `ddl_executor.mbt` / `recompute_executor.mbt` / `migrate.mbt` 引入）。
- **阻塞判断与依据**：**阻塞（范围内）** — 直接违背 `REQ-05`、`D-06`、`Q07-C2-E2`（新增异步计算迁移后必须可正常增量调度；旧纪元未投递异步任务不得残留覆写），且位于本步新建产品代码中。

## 根因与范围

### Cycle 5 干净克隆复验结果（`47bc614b0aabf2ac2b084b665c7b6c4c641093ee`）
- **基础门禁与表层契约**（[verifier_clean_clone.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-5/verifier_clean_clone.log)）：
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src` 零分歧、`moon check --deny-warn --target native ./src` 与 `--target js ./src` 全部退出码 `0`；
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`（`+25/-0`）、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`M-01` `4/4` 零退化）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1` 与 `Q07-C2-E2` 在 `native`（`1658.28 ms`）与 `js`（`1201.1 ms`）双后端通过、`unknownCount = 0`（实测 `q07ContractCellsPassing = 6`，已追加至 `progress`）；
  - `src/runtime` `native 15/15`、`js 15/15` 零回归；工作者 3 组双后端坏真值自查证据（[bad_truth_self_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-5/bad_truth_self_check.log)）有效。
- **逃逸证明与逃逸类别**：
  - 在 `47bc614` 上执行工作者声称通过的 `check_q07_contracts.mjs --contract 2 --pkg src/migration`，`Q07-C2-E1` 与 `Q07-C2-E2` 全部返回 `ok`（`6/6`）；4 项缺陷均因现有 `execution_contract_test.mbt` 未覆盖对应维度用例而逃逸，**逃逸类别均为 B（用例不足）**：
    - `DEF-C5-01`：`execution_contract_test.mbt` 中的空表 `UnusedLegacy` 未声明 `NonNullConstraint`；
    - `DEF-C5-02`：`execution_contract_test.mbt` 的 `Entity.identity` 变更用例仅在无同迁移重算写入的纯事实实体 `Account` 上测试，未覆盖同迁移 `Transform` 向新增/变更 `Entity.identity` 已有实体插入的场景；
    - `DEF-C5-03`：`execution_contract_test.mbt` 未构造共享下划线单字差异的并行计算（如 `avg_1` 与 `avgX1`）来验证内部状态清理精确前缀隔离；
    - `DEF-C5-04`：`execution_contract_test.mbt` 的异步用例仅测了 v1/v2 同名已存在异步任务表的原位升级，未覆盖 v2 新增异步计算后的业务增量入队以及 v1 异步计算切同步/换任务表名时的旧任务作废。
- **同类普查与补救范围**：
  - `DEF-C5-01`：普查 `ddl_executor.mbt` 中所有检查 `schema_plan.constraint_changes` 的 SQLite `NonNullConstraint` 门禁与清理路径（`assert_dialect_capabilities_for_schema_plan`、`apply_pre_recompute_constraint_cleanup_in_tx`），统一以已审批待删除空表集合排除随 `DROP TABLE` 销毁的表级约束，同时保持保留已有表上新增/移除/改定义 `NonNullConstraint` 仍严格抛出 `DialectCapability`；
  - `DEF-C5-02`：普查所有 `EntityIdentity` 索引生命周期路径（新建表、已有表新增 `EntityIdentity`、已有表修改 `EntityIdentity` 列集、以及 `Entity` 接管先删旧行后重建），确保任何在重算期会被 `create_in_tx`（`ON CONFLICT`）写入的目标表在写入前其新 `EntityIdentity` 唯一索引已就绪，且不影响普通 `UniqueConstraint`/`PartialUnique` 重算前放宽、重算后重建的契约；
  - `DEF-C5-03`：全 `src/migration/` 检索 `LIKE` 确认 `recompute_executor.mbt:1096` 为唯一动态 `LIKE` 拼接点；须消除未转义通配符（对前缀做严格转义 `ESCAPE` 或改用精确前缀比较），并核对计算种类替换/重算时仅清理本目标计算状态而不触碰任何其他计算；
  - `DEF-C5-04`：普查全部异步计算演进路径（新增异步计算、异步计算原地升级、异步计算更换 `task_record_name`、异步计算切换为同步计算、异步计算被移除）：预重算 DDL（含 `apply_pre_recompute_ddl` 与 `apply_pre_recompute_ddl_in_tx`）须按与 `src/async_computations/ddl.mbt` 一致的表/索引结构幂等建全 `next` 模型声明的所有异步任务表；事务内作废须同时覆盖 `rebuild_plan` 中 `rebuild_output=true` 的新异步任务表以及 `previous_manifest` 中已切同步/已移除/已改任务表名的旧异步任务表。
- **复现判断**：当前里程碑 `M-02` 首次发现缺陷（4 张卡片机制分别为 `手工注册表遗漏`、`多副本漂移`、`上游契约不符`、`生命周期未闭合`，无同「机制·模块」复现），不触发结构性修改升级。

## 下一步要达成的结果

- **当前步**：`M-02 Step 2.1`（续用同一工作者一次性闭合 `DEF-C5-01`、`DEF-C5-02`、`DEF-C5-03`、`DEF-C5-04`；`M-02` 继续保持 **`开放`**，待 `Step 2.3` 达成 `9/9` 后再标 `待审`）
- **要成立的不变量与输入范围**：
  1. **闭合 `DEF-C5-01`（`Q07-C2-E1`）**：
     - 在 SQLite 上移除已审批 `EmptyFactRecordRemoval` 且 v1 声明了 `NonNullConstraint` 的空事实表，必须通过 `DROP TABLE` 成功完成迁移，不得抛出 `DialectCapability`；
     - 在 SQLite 上对**未移除的已有表**请求新增、移除或改定义 `NonNullConstraint`，仍必须显式抛出 `MigrationError::DialectCapability`（回归不退化）；
     - 在 PostgreSQL 上对两类场景均保持等价正确行为。
  2. **闭合 `DEF-C5-02`（`Q07-C2-E1` & `Q07-C2-E2`）**：
     - 在 SQLite 与真实 PostgreSQL 上，对已有实体新增或变更 `Entity.identity` 列集，且同一迁移内有重算（如 `Transform` 或 `Entity` 接管）向该实体写入记录时，迁移必须成功收敛（`ON CONFLICT` 命中已就绪的 `EntityIdentity` 唯一索引，绝不报缺少唯一约束错误），且迁移后目录与全新建库 twin 一致；
     - 普通 `UniqueConstraint` / `PartialUnique` 的“重算前清理旧/变约束、重算后校验并重建”不变量保持 100% 成立（不退化）。
  3. **闭合 `DEF-C5-03`（`Q07-C2-E2`）**：
     - 在 SQLite 与真实 PostgreSQL 上，被重算计算的 `handle_id` 包含 `_`（或 `%`）字符时，其内部缓存清理绝不得误删任何其他无关计算（例如名称仅在 `_` 位置不同的 `avg_1` vs `avgX1`）在 `_RealDictionary_` 中的持久化状态，且迁移后该无关计算的增量写入结果与全新建库真值逐字段一致。
  4. **闭合 `DEF-C5-04`（`Q07-C2-E2`）**：
     - 在 SQLite 与真实 PostgreSQL 上，v1 → v2 **新增**异步计算（或修改 `task_record_name`）后，`migrate` 必须已幂等创建目标 `_AsyncTask_*` 任务表及索引，使迁移后紧接的业务写入（`create_fact`/`update_fact`）可直接成功排入异步任务并可被 `AsyncComputationEngine` 查询与投递；
     - v1 异步计算在 v2 **切换为同步计算**、**更换 `task_record_name`** 或 **被移除**时，迁移事务内必须物理作废旧异步任务表中全部未投递任务（`status IN ('pending', 'success')`），累加计入 `MigrationPlan.invalidated_async_task_count`，并确保旧 worker 晚到完成/投递无法覆写迁移产出。
  5. **回归测试与坏真值自查**：
     - 将覆盖 `DEF-C5-01`..`DEF-C5-04` 全部 4 项修复的 SQLite + 真实 PostgreSQL 回归断言纳入 `[Q07-C2-E1]` / `[Q07-C2-E2]` 契约测试中（不引入未注册 `[Q07-*]` 标签）；
     - 交付前针对新增修复至少执行 2 组双后端坏真值自查并留证于 `evidence/cycle-6/`；
     - 严守写目录边界（仅修改 `src/migration/**` 与 `docs/axiom-schema-migration/**`，零越界修改其他子包及 `src/runtime/pkg.generated.mbti` 零行删除）。
- **判定标准与完成条件**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`（`12/12` 通过、`0` 失败、`0` 未知、`runtimeMbtiCompat.removedCount = 0`、`writeBoundary.violations = []`、`orphanDbsForWorktree = []`）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`4/4` 零退化）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1` 与 `Q07-C2-E2`（含 4 项缺陷双库回归）在 `native` 与 `js` 双后端全通、`unknownCount = 0`（`q07ContractCellsPassing = 6`）；
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src` 零分歧、`moon check --deny-warn --target native ./src` 与 `--target js ./src` 退出码 `0`；
  - 推送新代码检查点至 `origin axiom-schema-migration`（保持 `M-02` 为 `开放`），更新「工作者提案」与 `retro.md`。
- **下一圈可二元判定的预期（`cycle 6`）**：
  1. 在新代码检查点的干净克隆上，`DEF-C5-01`、`DEF-C5-02`、`DEF-C5-03`、`DEF-C5-04` 对应双库双后端回归断言及独立复验探针全部通过；
  2. `check_q07_gates.mjs .` 退出码 `0`（`12/12`、`0` 越界、`0` 孤儿库），`check_q07_contracts.mjs . --contract 1 --pkg src/migration` 保持 `4/4` 退出码 `0`，`--contract 2 --pkg src/migration` 中 `Q07-C2-E1` 与 `Q07-C2-E2` 在 `native`/`js` 双后端通过、`unknownCount = 0`；
  3. 独立对抗性复查未发现新阻塞实现缺陷，可接受推进至 `M-02 Step 2.2`。
- **预计投入**：续用工作者活动墙钟 `10–16 分钟`；独立验收者活动墙钟 `6–10 分钟`。

## 门禁

- **当前应红（本步修复前对抗探针必红，修复后应全绿）**：
  - `DEF-C5-01`（SQLite 移除带 `NonNullConstraint` 的空事实表）、`DEF-C5-02`（已有表新增/变更 `Entity.identity` + 同迁移 `Transform` 写入）、`DEF-C5-03`（含 `_` `handle_id` 清理缓存不误删无关计算）、`DEF-C5-04`（新增异步任务表创建与异步切同步/改名/移除旧任务作废）
- **完成本步应绿**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration`（`Q07-C2-E1`、`Q07-C2-E2` 双后端双库全绿，`unknownCount = 0`）
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src`、`moon check --deny-warn --target js ./src`
- **不得退化**：
  - 已完成里程碑 `M-01` 全部 4 个单元（`Q07-C1-M1`、`Q07-C1-A1`、`Q07-C1-D1`、`Q07-C1-D2`）、`src/runtime` `15/15`、`src/runtime/pkg.generated.mbti` 零行删除，以及 SQLite 保留已有表 `NonNullConstraint` 拒绝与普通 `UniqueConstraint` 放宽重建语义。

## 工作者提案

- **步编号与轮次**：`M-02 Step 2.1`（Cycle 6，续用第 1 次 — 闭合 Cycle 5 全部 4 项阻塞实现缺陷 `DEF-C5-01`..`DEF-C5-04`）
- **里程碑状态**：`M-02` 保持 **`开放`**（`Step 2.2` 与 `Step 2.3` 尚待执行，不提前标 `待审` 或 `已完成`）
- **代码检查点提交**：`36549b00c1ce5d2bffaf8990c914ba69a60ca7c2`（`36549b0`，已推送至 `origin axiom-schema-migration`）
- **本次缺陷闭合摘要**：
  1. **`DEF-C5-01`（`src/migration/ddl_executor.mbt`、`src/migration/migrate.mbt`）**：新增 `collect_approved_dropped_tables(approved_diff)`，并为 `assert_dialect_capabilities_for_schema_plan` 与 `apply_pre_recompute_constraint_cleanup_in_tx` 增加 `dropped_tables? : Map[String, Bool]` 可选参数；在 SQLite 上对已通过 `EmptyFactRecordRemoval` 审批待 `DROP TABLE` 的空表跳过其 `ChangeType::Removed` `Check`（`NonNullConstraint`）清理与 `DialectCapability` 报错，随 `assert_and_drop_empty_fact_tables_in_tx` 原子销毁；对保留已有表上的新增/移除/改定义 `NonNullConstraint` 仍严格抛出 `MigrationError::DialectCapability`。回归测试 `run_e1_drop_empty_table_with_non_null_on_driver` 已纳入 `[Q07-C2-E1]`（SQLite + 真实 PG）。
  2. **`DEF-C5-02`（`src/migration/ddl_executor.mbt`、`src/migration/recompute_executor.mbt`）**：新增 `ensure_entity_identity_index_for_entity_in_tx` 与 `ensure_entity_identity_indexes_in_tx`，在重算写入前确保目标实体的 `EntityIdentity` 唯一索引就绪，使 `ERStorage::create_in_tx` 的 `INSERT ... ON CONFLICT (<identity_cols>) DO NOTHING` 在 SQLite 与真实 PostgreSQL 上均成功收敛；对 `Entity` 接管及 `Entity.identity` 发生新增/收窄变更的同步 DataBased `Entity` 重算，延迟至清理旧行并清掉旧 Transform 跟踪状态后立即建新 `EntityIdentity` 索引再运行 `compute_full`（覆盖 `["code", "scope"] -> ["code"]` 窄化且旧行含重复 `code` 的场景）；普通 `UniqueConstraint`/`PartialUnique` 仍严格遵循重算前清理、重算后校验并重建语义。回归测试 `run_e1_entity_identity_on_conflict_recompute_on_driver` 已纳入 `[Q07-C2-E1]`（SQLite + 真实 PG）。
  3. **`DEF-C5-03`（`src/migration/recompute_executor.mbt`）**：新增 `escape_sql_like_literal` 对 `\`, `%`, `_` 做严格转义，`clear_computation_internal_cache_in_tx` 改用 `WHERE "key" LIKE $1 ESCAPE '\'` 精确前缀清理（全包检索确认此为 `src/migration/` 唯一动态 `LIKE` 拼接点）。回归测试 `run_e2_like_wildcard_cache_isolation_on_driver`（`Bucket.avg_1` 重算不得误删未变更 `Bucket.avgX1` 在 `_RealDictionary_` 的增量缓存且迁移后增量联动等价）已纳入 `[Q07-C2-E2]`（SQLite + 真实 PG）。
  4. **`DEF-C5-04`（`src/migration/ddl_executor.mbt`、`src/migration/recompute_executor.mbt`）**：
     - (a) 新增 `collect_schema_async_task_targets` 与 `compile_migration_async_task_table_ddl`（与 `src/async_computations/ddl.mbt` 表列/索引结构逐字一致），并在 `apply_pre_recompute_ddl_with_exec` 第 5 步幂等创建目标 schema 声明的全部 `_AsyncTask_*` 任务表及索引（同时覆盖 `apply_pre_recompute_ddl` 与 `apply_pre_recompute_ddl_in_tx`）；
     - (b) 新增 `extract_manifest_async_task_table`、`invalidate_async_task_table_by_name_in_tx` 与 `invalidate_retired_async_task_tables_in_tx`，在 `run_migration_recomputations_in_tx` 入口（早于 `rebuild_plan.length() == 0` 返回）对 v1 异步计算切同步、改 `task_record_name` 或被移除场景于事务内物理作废旧任务表全部 `status IN ('pending', 'success')` 行，去重累加计入 `MigrationPlan.invalidated_async_task_count`。回归测试 `run_e2_async_lifecycle_transitions_on_driver` 已纳入 `[Q07-C2-E2]`（SQLite + 真实 PG）。
- **门禁、契约测试与坏真值自查证据（`docs/axiom-schema-migration/evidence/cycle-6/`）**：
  - `moon fmt --check ./src`：通过（`exit 0`）
  - `moon info --target native ./src/migration` vs `moon info --target js ./src/migration`：零分歧（`diff -u` 空）；`moon check --deny-warn --target native/js ./src`：零警告零错误
  - `check_q07_gates.mjs .`：[check_q07_gates.json](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-6/check_q07_gates.json)（`exit 0`，`12/12` 通过，`0` 失败，`0` 未知，`writeBoundary.violations = []`，`runtimeMbtiCompat.removedCount = 0`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`）
  - `check_q07_contracts.mjs . --contract 1 --pkg src/migration`：[check_q07_contract1.json](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-6/check_q07_contract1.json)（`exit 0`，`M-01` `4/4` 双后端零退化）
  - `check_q07_contracts.mjs . --contract 2 --pkg src/migration`：[check_q07_contract2.json](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-6/check_q07_contract2.json)（`Q07-C2-E1` 与 `Q07-C2-E2` 在 `native`/`js` 双后端及 SQLite + 真实 PG 全部通过，`q07ContractCellsPassing = 6`，`unknownCount = 0`，`gatesExit = 0`）
  - `src/runtime`：`native 15/15`、`js 15/15` 零回归
  - 5 组双后端坏真值自查（覆盖 `DEF-C5-01`、`DEF-C5-02`、`DEF-C5-03`、`DEF-C5-04a`、`DEF-C5-04b`）：[bad_truth_def_c5_self_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-6/bad_truth_def_c5_self_check.log)（`5/5` 变体在 `native` 与 `js` 双后端全部以 `exit=2` 被对应 `[Q07-C2-E1]`/`[Q07-C2-E2]` 击杀，还原后基线 `6/6` 双后端全绿）
- **提案**：请 Cycle 6 独立验收者在代码提交 `36549b00c1ce5d2bffaf8990c914ba69a60ca7c2` 的干净克隆上复验 `DEF-C5-01`..`DEF-C5-04` 闭合与全部门禁；若通过则推进 `next-step` 至 `M-02 Step 2.2`（`M-02` 继续保持 `开放`）。
