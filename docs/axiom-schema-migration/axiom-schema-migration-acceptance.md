# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

当前里程碑 `M-02`（刚开启）无未闭合缺陷（`0` 项阻塞缺陷）。

前序里程碑 `M-01` 已于 Cycle 4 在最后一个代码提交 `16ebd2f3f3a28d621a048498349817cd9af9b42b` 的干净克隆上经全量门禁、Contract 1 `4/4` 双后端双库、`bash scripts/ci.sh` 与独立对抗性探针复验确认 **`已完成`**，风险 `R-04` 已退休（`milestones: 1/3`，`risks: 4/6`）。

## 根因与范围

### Cycle 4 复验结果与 `M-01` 缺陷闭合确认
- **干净克隆复验（`16ebd2f3f3a28d621a048498349817cd9af9b42b`）**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`（`+25/-0`）、`pgIsolation.orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`（`evidence/cycle-4/verifier_clean_clone.log`）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`：`Q07-C1-M1`/`A1`/`D1`/`D2` `4/4` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 全通过、`failedCount = 0`、`unknownCount = 0`、`gatesExit = 0`；
  - `moon info ./src` 与 `moon info --target js ./src` 跨后端 `.mbti` 零分歧；
  - `bash scripts/ci.sh` 退出码 `0`：`wasm-gc 10/10`、`native 244/244`、`js 244/244` 全绿零回归；
  - 独立对抗性探针（`evidence/cycle-4/verifier_adversarial_probes.log`）：覆盖新增 `Count` 标 `Unrebuildable` 阻断、已有 `ScopedSequence` 变更无种子标 `Unrebuildable` 阻断与配齐种子放行、派生对称 `Transform` 关系 → `FilteredRelation` → 属性级 `Summation` 传播、上游手动 `Changed` 级联新晋触发既有宿主 `_isDeleted_` 实时 ID 对账、以及 `JoinTable` 关系 `_isDeleted_` 手动强制重建实时 ID 对账，SQLite + 真实 PG 在 `native` 与 `js` 均 `5/5` 全通过。
- **已于 Cycle 4 闭合的 `M-01` 缺陷卡片**：
  - `DEF-C3-01`（`失败通道丢失` · `src/migration/diff_validation.mbt`）：非 `ScopedSequence`（及未配齐种子/无种子决策的 `ScopedSequence`）计算 `Unrebuildable` 决策已稳定抛出 `UnrebuildableComputation`（`native`/`js` + SQLite/PG 实证闭合）；
  - `DEF-C3-02`（`手工注册表遗漏` · `src/migration/diff.mbt`）：`FilteredEntity`/`FilteredRelation`/`MergedEntity`/`MergedRelation` 多级视图边及 6 类属性级聚合 `property_name` 关系端点（源/目标/对称）已纳入拓扑传播与需求推导（`native`/`js` + SQLite/PG 实证闭合）；
  - `DEF-C3-03`（`多副本漂移` · `src/migration/diff.mbt` / `diff_validation.mbt`）：统一 `query_live_record_ids`（含 `InlineForeignKey` 非空外键过滤）并为全部既有宿主 `_isDeleted_` 注入实时存量 ID 双向对账，消除硬编码 `ids=[]`（`native`/`js` + SQLite/PG 实证闭合）。
- **`M-01` 早期已闭合缺陷（Cycle 2）**：`DEF-C1-01`（`上游契约不符` · `src/migration/catalog.mbt`）、`DEF-C1-02`（`跨边界丢字段` · `src/migration/manifest.mbt`）。`M-01` 累计 5 项缺陷机制各异，零跨圈机制复现。
- **给 `M-02` 的非阻塞实现提醒（来自评审账本 `N-01`/`N-02` 与本圈审查观察）**：
  - 遵循 `N-01`：异步任务作废必须在主迁移事务 `tx` 内基于 `@async_computations.resolve_task_table_name` 与目录存在性直接执行 `DELETE ... WHERE status IN ('pending', 'success')`，切勿在 `tx` 内调用会自开事务的 `AsyncComputationEngine::invalidate_unapplied_tasks`；
  - 遵循 `N-02`：预重算 DDL 在重入与模拟路径上须结合目录存在性幂等跳过已存在的表/列；
  - 若 `M-02` 涉及共享物理表的 `MergedEntity` 输入实体上独立的 `_isDeleted_` 或实体接管，注意按 `_merged_type_` 判别列过滤该输入实体所属行。

## 下一步要达成的结果

- **当前步**：`M-02 Step 2.1`（里程碑 `M-02` 当前状态：`开放`；待退休风险：`R-05`；**本步完成后保持 `M-02` 为 `开放`**，待 `Step 2.3` 达成 `9/9` 后再标 `待审`）
- **要成立的不变量与输入范围**：
  1. **契约单元 `[Q07-C2-E1]`（双方言结构 DDL 与托管约束目录对账，覆盖 `REQ-04`、`D-05`、`REQ-09`）**：
     - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）双方言及 `native`/`js` 双后端上，经由真实两阶段 `generate_migration_diff` → `approve_migration_diff` → `migrate` 完成：
       - 新增物理实体表（按外键拓扑序）、新增连接表、已有表 `ALTER TABLE ADD COLUMN` 新增列、以及已审批空独占事实表 `DROP TABLE`；
       - 托管约束目录对账（覆盖 `UniqueConstraint`、`PartialUnique`、`Entity.identity`、`NonNullConstraint`）：
         - PostgreSQL 完整支持新增、移除与同物理名改定义重建（旧/变约束于重算前在同一事务内清理，新约束于重算后校验并重建）；
         - SQLite 完整支持索引类约束（`Unique` / `PartialUnique` / `Entity.identity`）的新增、移除与同物理名改定义重建，新建表内联 `NonNullConstraint` `CHECK` 子句，已有表未变更 `NonNullConstraint` 经目录识别幂等跳过，而对已有 SQLite 表请求新增/移除/改定义 `NonNullConstraint` 时**显式抛出 `MigrationError::DialectCapability`**（绝不静默跳过或失真）；
       - 迁移完成后写入最新 `_MigrationManifest_`（含经 `classify_migration_compatibility` 计算的单跳不传递 `compatible_from`），且迁移后库结构、约束目录与业务读写结果与全新建库 twin 等价，且后续 `setup(Attach)` 以 `Exact`（新 schema）及在兼容情形下以 `DeclaredCompatible`（旧 schema 只读）均能正确验收。
  2. **契约单元 `[Q07-C2-E2]`（在线默认值回填、过滤视图差分、拓扑重算、接管、`ScopedSequence` 种子与异步旧纪元作废，覆盖 `REQ-05`、`D-06`、`REQ-09`）**：
     - 在 SQLite 与真实 PostgreSQL 双方言及 `native`/`js` 双后端上，于单笔事务内按严格顺序执行并满足：
       - **新增事实属性默认值回填**：覆盖 `Literal`、`NowMs`（严格读取可注入时钟而非硬编码系统时间）与 `NamedGenerator`（经注册回调），对存量行精确回填且不破坏原有列值；
       - **`FilteredEntity` / `FilteredRelation` 成员差分事件产出**：谓词变更或上游派生记录值变化导致成员进入/退出视图时，以存储层真实产出的 `RecordMutationEvent`（含视图退出派生事件）驱动下游聚合与计算准确收敛；
       - **受影响计算拓扑重算**：覆盖同步聚合（`Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any`）、`Transform`（增量对齐、值变更触发过滤视图退出传播、stale 输出删除）、`Changed`/`Unchanged`/`StateOnly` 决策语义（`Unchanged` 与 `StateOnly` 绝不重算输出）、计算种类替换（如 `Count`→`Summation` 或 `Transform`）、以及计算接管（`computation-takeover` 校验实时存量计数、丢弃旧事实输出并按新计算重建，覆盖 `property`、`entity`、`relation` 三类作用域）；
       - **`ScopedSequence` 初始化种子**：在重算事务内按与 `src/computations/scoped_sequence.mbt` 一致的 `__axiom_seq__:<seq_name>:<canonical_scope_json>` 键格式支持 `Max` 与 `Replace` 两种种子模式（迁移后新增记录从种子之上连续单调分配），并对 `ScopedSequenceNoSeed` 决策在事务内断言宿主计数仍为 `0`（非空拒绝并回滚）；
       - **异步计算迁移与旧纪元任务作废**：重算前在当前事务内直接按目标任务表将未投递任务（`pending`/`success`）物理作废（遵循 `N-01`，不触发嵌套事务错误），随后调用已注册的 `AsyncCompletionHandler` 落库结果；迁移后旧纪元异步任务晚到投递无法覆写迁移产出；
       - 迁移完成后结果与全新建库 twin / 独立真值逐字段一致，且迁移后继续执行 `create_fact` / `update_fact` / `delete_fact` 增量联动保持收敛。
  3. **架构边界与自查**：
     - 严守写目录边界（仅修改 `src/migration/**` 与 `docs/axiom-schema-migration/**`，零越界修改其他子包及 `src/runtime/pkg.generated.mbti` 零行删除）；
     - 交付前针对 `Q07-C2-E1` 与 `Q07-C2-E2` 执行坏真值自查（如禁用重算前约束清理或禁用异步任务作废或跳过默认值回填，在 `native` 与 `js` 双后端必红、还原后全绿，留证于 `evidence/cycle-5/`）。
- **判定标准与完成条件**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`（`12/12` 通过、`0` 失败、`0` 未知、`runtimeMbtiCompat.removedCount = 0`、`writeBoundary.violations = []`、`orphanDbsForWorktree = []`）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`4/4` 零退化）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1` 与 `Q07-C2-E2` 在 `native` 与 `js` 双后端均通过、`unknownCount = 0`（`q07ContractCellsPassing = 6`，`progress: 4 -> 6`）；
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src` 零分歧、`moon check --deny-warn --target native ./src` 与 `moon check --deny-warn --target js ./src` 均退出码 `0`；
  - 提交并推送代码检查点至 `origin axiom-schema-migration`（保持 `M-02` 为 `开放`），填写「工作者提案」并追加 `retro.md`。
- **下一圈可二元判定的预期（`cycle 5`）**：
  1. 在新代码检查点的干净克隆上，`check_q07_gates.mjs .` 退出码 `0`（`12/12`、`0` 越界、`0` 孤儿库），且 `check_q07_contracts.mjs . --contract 1 --pkg src/migration` 保持 `4/4` 退出码 `0`；
  2. `check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1` 与 `Q07-C2-E2` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 均通过、`unknownCount = 0`（`q07ContractCellsPassing: 4 -> 6`）；
  3. 独立对抗性审查覆盖 SQLite `NonNullConstraint` `DialectCapability` 拒绝、重算前约束放宽 + 写入 + 重算后约束重建、`FilteredEntity` 退出传播、异步旧纪元任务作废防晚到覆写与 `ScopedSequence` `Max`/`Replace` 续配，无阻塞实现缺陷。
- **预计投入**：工作者活动墙钟 `22–30 分钟`；独立验收者活动墙钟 `8–12 分钟`。

## 门禁

- **当前应红（`M-02 Step 2.1` 完成后应绿）**：
  - `check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中的 `Q07-C2-E1` 与 `Q07-C2-E2`（当前 `0/5`，完成本步后 `2/5`，总计 `q07ContractCellsPassing = 6/12`）
- **完成本步应绿**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
  - `moon test -v --target native ./src/migration` 与 `NODE_PATH="$PWD/node_modules" moon test -v --target js ./src/migration`（含 `Q07-C1-*` `4/4` + `Q07-C2-E1`、`Q07-C2-E2` 全绿）
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src`、`moon check --deny-warn --target js ./src`
- **不得退化**：
  - 已完成里程碑 `M-01` 全部 4 个单元（`Q07-C1-M1`、`Q07-C1-A1`、`Q07-C1-D1`、`Q07-C1-D2`）、`src/runtime` `15/15`、以及全仓 `244/244` 既有测试与 `src/runtime/pkg.generated.mbti` 零删除。

## 工作者提案

- **步编号与状态**：`M-02 Step 2.1`（Cycle 5）；`M-02` 保持 **`开放`**（待 `Step 2.2` 与 `Step 2.3` 达成 `9/9` 后标 `待审`）。
- **代码检查点提交**：`47bc614b0aabf2ac2b084b665c7b6c4c641093ee`（`47bc614`，已推送至 `origin axiom-schema-migration`）。
- **本步做了什么**：
  1. 新增 [ddl_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/ddl_executor.mbt)：实现 SQLite 与 PostgreSQL 双方言结构 DDL 与托管约束目录对账（`REQ-04`、`D-05`）：
     - `assert_dialect_capabilities_for_schema_plan`：在执行任何 DDL 前对 SQLite 已有表请求新增/移除/改定义 `NonNullConstraint` CHECK 显式抛出 `MigrationError::DialectCapability`（新建表内联 CHECK 与已有表未变更 CHECK 正常放行/幂等跳过）；
     - `apply_pre_recompute_ddl` / `apply_pre_recompute_ddl_in_tx`：结合实时目录幂等（`N-02`）按外键拓扑序建新实体表（含新建表内联 `NonNullConstraint` CHECK、`EntityIdentity` 索引、PG 延迟外键与非托管索引）、新建连接表、`ALTER TABLE ADD COLUMN` 新增列及关联外键索引，并幂等确保 `_RealDictionary_` 与 PG `_axiom_id_seq`；
     - `apply_pre_recompute_constraint_cleanup_in_tx`：重算前于主事务内 `DROP INDEX` / PG `ALTER TABLE DROP CONSTRAINT` 清理移除或改定义的约束；
     - `assert_and_drop_empty_fact_tables_in_tx`：事务内复核已审批 `EmptyFactRecordRemoval` 表仍为 0 行并执行 `DROP TABLE IF EXISTS`（非空拒绝并回滚）；
     - `reconcile_post_recompute_constraints_in_tx`：重算后在主事务内重查实时目录、重建/补建全部声明的 `Unique` / `PartialUnique` / `EntityIdentity` / PG `NonNull` 约束并断言 `find_constraint_reconciliation_violations` 为空。
  2. 新增 [recompute_executor.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/recompute_executor.mbt)：实现单事务在线回填、视图差分、拓扑重算、`ScopedSequence` 种子与异步作废（`REQ-05`、`D-06`）：
     - `backfill_new_fact_property_defaults_in_tx`：支持 `Literal`、`NowMs`（严格读可注入 `Clock`）与 `NamedGenerator`（含实体、混凝土 `MergedEntity` 输入与连接表关系），保留既有非空列值并通过 `ERStorage` 产出真实变更事件；
     - `recompute_filtered_memberships_in_tx`（含完整 `BoolExp` / `MatchOp` 解码与临时只读旧谓词 `ERStorage` 评估）：精确计算新增及谓词变更的 `FilteredEntity` / `FilteredRelation` 进入/退出成员事件；
     - `assert_computation_takeover_in_tx`：事务内复核 `Property`/`Entity`/`Relation` 接管存量与宿主计数；
     - `run_migration_recomputations_in_tx`：严格按 `ComputationSourceMap::topo_rank` 排序执行；严守 `rebuild_output == false`（`Unchanged`/`StateOnly` 不重算输出）；在主事务 `tx` 内基于 `@async_computations.resolve_task_table_name` 与目录存在性直接 `DELETE ... WHERE status IN ('pending', 'success')` 作废旧纪元异步任务（遵循 `N-01`，无嵌套事务）再执行 `AsyncCompletionHandler`；支持 `EventRebuildHandler`、计算种类替换前清理陈旧聚合内部缓存（`__axiom_agg_item__`/`__axiom_sum__`/`__axiom_avg__`/`__axiom_rt__`）、`Property`/`Entity`/`Relation` 接管旧值丢弃与重建、以及 `_isDeleted_` 硬删除与真实存储事件流传播；
     - `seed_scoped_sequences_in_tx`：事务内执行 `ScopedSequenceNoSeed` 零行断言，并以与 `ScopedSequenceHandle` 完全一致的 `__axiom_seq__:<seq_name>:<canonical_scope_json>` 键格式支持 `ScalarScope` 与 `RefScope` 的 `Max`/`Replace` 种子写入。
  3. 新增 [migrate.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/migrate.mbt)：提供 `MigrationOptions`、`MigrationPlan` 与 `MigrationEngine::migrate` 端到端两阶段审批校验 → 方言能力守卫 → `dry_run` 支持 → 停挂旧调度器 → 幂等预重算 DDL → 单笔 `SERIALIZABLE` 原子事务（约束清理 → 回填 → 过滤视图差分 → 接管核验 → 拓扑重算 → 序列种子 → 空表删除 → 后置约束对账验证 → 写入带单跳 `compatible_from` 的 `_MigrationManifest_`）→ 激活内存调度器。
  4. 新增双库双后端契约测试 [execution_contract_test.mbt](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/execution_contract_test.mbt) 覆盖 `[Q07-C2-E1]` 与 `[Q07-C2-E2]`（SQLite + 真实 PostgreSQL `127.0.0.1:55439`），并同步更新 [pkg.generated.mbti](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/src/migration/pkg.generated.mbti)（`native` 与 `js` 零分歧）。
- **实际投入**：活动墙钟约 `25 分钟`（在预计 `22–30 分钟` 范围内）。
- **对照预期的完成情况**：
  1. `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`：退出码 `0`（`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`（`+25/-0`）、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`；见 `evidence/cycle-5/check_q07_gates.json`）；
  2. `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`：退出码 `0`（`4/4` 零退化、`unknownCount = 0`、`gatesExit = 0`；见 `evidence/cycle-5/check_q07_contract1.json`）；
  3. `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration`：`Q07-C2-E1` 与 `Q07-C2-E2` 在 `native`（`1773.59 ms`）与 `js`（`1179.3 ms`）双后端及 SQLite + 真实 PG 全通过、`unknownCount = 0`、`gatesExit = 0`（`q07ContractCellsPassing = 6/12`；`E3`/`E4`/`K1` 按计划留待 `Step 2.2`/`2.3`；见 `evidence/cycle-5/check_q07_contract2.json`）；
  4. `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src` 零分歧、`moon check --deny-warn --target native ./src` 与 `--target js ./src` 全通过；
  5. 坏真值自查（`evidence/cycle-5/bad_truth_self_check.log`）：3 组独立坏真值注入（`BT-1` 禁用重算前约束清理、`BT-2` 禁用默认值回填、`BT-3` 禁用异步任务作废）在 `native` 与 `js` 双后端均精准 `exit=2` 变红，还原后 `6/6` 全绿。
- **进度量的本步值及来源**：`q07-contract-cells-passing(up) = 6`（较上圈 `4` 增加 `2`，来源：`evidence/cycle-5/check_q07_contract2.json` `q07ContractCellsPassing: 6`）。
- **下一步提案及理由**：提案推进至 **`M-02 Step 2.2`**（实现 `StateMachine` 状态图迁移映射与持久化状态名合法性守卫 `Q07-C2-E3`，以及级联破坏性删除范围回滚事务模拟与执行期双向删除审计 `Q07-C2-E4`，达成 `progress: 6 -> 8`，保持 `M-02` 为 `开放`）。理由：`Step 2.1` 已建立完整的双方言执行管道与 `apply_pre_recompute_ddl_in_tx` 事务内 DDL 复用原语，可直接支撑 `Step 2.2` 的状态图重映射/合法性扫描与回滚模拟审计。
- **复评或换量提案**：无（进度量与既定计划一致，无决定被证伪）。
- **向主 agent 提过的问题及回答**：无。
