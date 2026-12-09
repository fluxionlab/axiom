# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

当前里程碑 `M-03`（状态：`开放`；前置里程碑 `M-01`、`M-02` 均已于干净克隆复验 **`已完成`**，`R-05` 已于 Cycle 12 退休）共有 **`0` 项未闭合阻塞实现缺陷**。

- `M-02` 全部历史缺陷卡片（`DEF-C5-01..04`、`DEF-C7-01..02`、`DEF-C8-01..02`、`DEF-C10-01`）均已彻底闭合且于 Cycle 12 干净克隆全量 `bash scripts/ci.sh` 与独立对抗审查中保持零退化归档。

## 根因与范围

### Cycle 12 干净克隆复验结果（`666cefc506ee2a8d7925590b494a5370bd2b9a11`，`M-02` `待审` 完整核验）
- **基础门禁、契约与全量 CI 复验**（[verifier_clean_clone.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-12/verifier_clean_clone.log)）：
  - `git diff --stat ec6f5e2..666cefc -- src/runtime/ src/computations/` 为空（`666cefc` 仅代码修改 `src/migration/**`，`src/runtime/**` 及全部其它子包零改动）；
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src` 与 `--target js ./src` 全部退出码 `0`；
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`（`+25/-0`）、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`M-01` `4/4` 零退化、`unknownCount = 0`）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 退出码 `0`：`Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4`、`Q07-C2-K1` **`5/5`** 在 `native` 与 `js` 双后端及 SQLite + 真实 PostgreSQL（`127.0.0.1:55439`）全部通过、`unknownCount = 0`（实测 `q07ContractCellsPassing = 9`，已入账 `progress`）；
  - 全量 `bash scripts/ci.sh` 在干净克隆上退出码 `0`（`wasm-gc 10/10`、`native 249/249`、`js 249/249`），Post-CI `check_q07_gates.mjs .` 退出码 `0`（`orphanDbsForWorktree = []`, `totalAxiomTestDbs = 0`）；
  - 核验工作者 4 组双后端坏真值自查（[bad_truth_k1_self_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-12/bad_truth_k1_self_check.log)：`BT1..BT4` 在 `native` 与 `js` 均以退出码 `2` 精准变红、还原后全绿）真实有效。
- **独立对抗性未列名故障点与复杂组合场景核验**（[verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-12/verifier_adversarial_probes.log)）：
  - 在独立干净克隆 `/tmp/axiom-q07-verify-c12` 上构造并运行 4 组未列名对抗探针（SQLite 真实文件关闭重开 + 真实 PostgreSQL 隔离库 × `--target native`/`--target js` 双后端，核验完毕已清理临时克隆、临时 `.db` 并复跑 `check_q07_gates.mjs .` 确认 `orphanDbsForWorktree = []`, `totalAxiomTestDbs = 0`）：
    1. `verifier_c12_probe1_sqlite_and_pg`（互引新建表 `P1NewA <-> P1NewB` 触发 PG `deferred_fks` + 新表 `EntityIdentity`/`NonNullConstraint`/`UniqueConstraint` + 已有表新增 `1:1` 内联 FK + `NowMs`/`NamedGenerator` 默认值回填 + 含约束 `EmptyFactRecordRemoval`：对 Phase 1 前 `9` 个 DDL 写点逐一以 `fail_after_execute=true` + `hard_kill_after_trigger=true` 注入 SIGKILL 并交替 Path A/Path B 跨全新驱动/`Controller` 续跑）：双后端双库 **全过**；
    2. `verifier_c12_probe2_sqlite_and_pg`（存量 `AsyncComputation` `pending` 任务作废 + 新建 `AsyncComputation` 任务表 + `ComputationTakeover` + `_isDeleted_` 硬删除经 `is_target_reliance` 级联删除 `P2Child` + `ConstraintRemoval` 删 `UniqueConstraint`/改定义 `PartialUnique` 及 PG 增删改 `NonNullConstraint`：覆盖 `AfterSchemaApplied`、`BeforeComputationApplied`/`AfterConstraintsApplied` 主事务回滚完整性与 `COMMIT` 后 `fail_after_execute+hard_kill` SIGKILL 遗留 `phase=ManifestWritten, status=Running` × Path A/Path B 跨全新驱动/`Controller` 续跑）：双后端双库 **全过**；
    3. `verifier_c12_probe3_sqlite_and_pg`（`AfterManifestWrittenPostCommit` 阶段对 `None`/未审批 `Generated`/篡改 `diff_hash`/伪造无关 `from_model_hash` 全部以 `InvalidApprovedDiff` 拦截、`dry_run=true` 与 `setup(Attach)=Exact` 均不误改 `_MigrationRunState_`、最终合法续跑原子收敛至 `Succeeded`）：双后端双库 **全过**；
    4. `verifier_c12_probe4_sqlite_dialect_capability_fail_fast`（SQLite 已有表新增 `NonNullConstraint` 在创建任何 `_MigrationRunState_` 或执行任何 Phase 1 DDL 前以 `DialectCapability` 立即失败，零表/零列/零运行记录残留）：双后端 **全过**。
  - `4/4` `native`、`4/4` `js` 零失败，无新增阻塞实现缺陷或验证缺口。**结论：`接受`**，确认 `M-02` `已完成`、退休 `R-05`（`milestones: 2/3`, `risks: 5/6`），推进 `current-milestone: M-03`、`next-step: M-03 Step 3.1`。

## 下一步要达成的结果

> 进入 **`M-03 Step 3.1`**（`current-milestone: M-03`, `next-step: M-03 Step 3.1`；本步完成后保持 `M-03` 为 `开放`，待 `Step 3.2` 合入 `origin/main` 与 PR 后标 `待审`）：在 `src/migration/` 内建成两大确定性 `mulberry32` 迁移生成式模糊测试套件（`[Q07-C3-F1]`、`[Q07-C3-F2]`）及坏真值敏感性资格化 + 工作树卫生检验（`[Q07-C3-Q1]`），在 `--target native` 与 `--target js` 双后端及 SQLite + 真实 PostgreSQL（`127.0.0.1:55439`）上完成 `40` 种子默认常驻 CI 与 `AXIOM_MIGRATION_FUZZ_SEEDS=100` 扩展压测零失败（`progress: 9 -> 12`）。

### 要成立的不变量、输入范围与完成条件

1. **`migration_generative_fuzz`（`[Q07-C3-F1]`，对齐 `REQ-07` / `REQ-09` 与 `interaqt` `migrationGenerativeFuzz.spec.ts`）**：
   - 使用确定性 `mulberry32(seed)` 伪随机数发生器；常驻 CI 默认运行 `40` 个固定种子（`seed = 1..40`），通过读取环境变量 `AXIOM_MIGRATION_FUZZ_SEEDS`（双后端 `native`/`js` 均受控支持，严禁在 `src/migration/` 新增 FFI——通过只读窄接口或纯配置机制按 `check_q07_gates.mjs` 规则合规获取，如检查 `src/driver/` 是否已公开环境变量读取 helper；若无且不能改动 `src/driver/`，需向主 agent 提问确认）支持扩展至 `>= 100` 种子，任何断言失败必须在错误消息中打印精确 `seed` 与 `step`；
   - 每个种子在 SQLite（持久化文件或可控跨实例连接）与真实 PostgreSQL（复用单一隔离库并通过 `DROP SCHEMA public CASCADE; CREATE SCHEMA public` 快速复位，严禁遗留孤儿库）上随机生成多实体多关系（覆盖 `1:1`、`n:1`、`n:n` 含连接属性）v1 模型与随机存量数据，随机组合加法/结构演进变异（加带默认值属性、加实体、加关系、加全局/属性聚合计算、加约束），经真实两阶段 `generate_migration_diff` → 显式构造 `ApprovedDiff` → `migrate` 执行；
   - 偶数种子在随机 DB 调用点（经 `FaultInjectingDriver`）或随机阶段边界（经 `MigrationFaultInjector`）注入故障后，于全新 `Controller` 上续跑 kill-resume，逐字段对账存量保真、默认值回填、新计算与独立朴素/全新建库预言机 100% 等价，并执行迁移后 `create_fact`/`update_fact`/`delete_fact` 增量联动冒烟与 `setup(Attach)` = `Exact` 零超集违规。
2. **`migration_destructive_fuzz`（`[Q07-C3-F2]`，对齐 `REQ-07` / `REQ-09` 与 `interaqt` `migrationDestructiveFuzz.spec.ts`）**：
   - 使用确定性 `mulberry32(seed)` 伪随机数发生器（同样默认 `40` 种子常驻 CI、支持 `AXIOM_MIGRATION_FUZZ_SEEDS >= 100` 扩展，失败消息打印精确 `seed` 与 `step`），同时覆盖 SQLite 与真实 PostgreSQL；
   - 在含 `Transform` 派生实体 + `FilteredEntity` + 下游聚合的拓扑上随机生成存量数据，全面覆盖 `11` 类破坏性/变更变异菜单：
     1. `Transform` 收缩（删除部分已有派生行 + 下游过滤视图/聚合收敛）；
     2. `Transform` 值变更触发 `FilteredEntity` 成员退出/留存与下游聚合收敛；
     3. `_isDeleted_` 已有宿主硬删除（含从属级联删除）；
     4. `_isDeleted_` 新建宿主（**严禁**要求多余 `DestructiveScope` 审批）；
     5. `_isDeleted_` `state-only`（零删除、**严禁**要求多余 `DestructiveScope` 审批）；
     6. 空事实实体退役（`EmptyFactRecordRemoval`）；
     7. `Count` 变更（`Changed` 重算）与未变更（`Unchanged` 免重算）决策；
     8. 计算种类替换（如 `Count` → `Summation`）；
     9. 事实属性计算接管（`ComputationTakeover`）；
     10. 非法非空事实实体删除（`PhysicalLayoutChangeError` 阻塞且库状态无损）；
     11. 非法列类型变更（`PhysicalLayoutChangeError` 阻塞且库状态无损）；
   - 校验**审批必要性不变量**（`DestructiveScope` 仅针对 `v1` 已有记录类型产出），偶数种子叠加故障注入与全新 `Controller` 续跑 kill-resume，逐字段与独立朴素预言机对账并校验迁移后增量写入收敛。
3. **坏真值敏感性资格化与工作树卫生检验（`[Q07-C3-Q1]`，对齐 `REQ-07` / `REQ-08`）**：
   - 对两大模糊套件预言机完成**坏真值敏感性资格化**（`>= 6` 类典型坏真值注入：至少涵盖缺失默认值回填、聚合计算值偏移、漏删 `Transform` 陈旧行、`FilteredEntity` 退出未触发下游重算、`_isDeleted_` 误对新建宿主/state-only 要求审批、kill-resume 漏收敛或漏回滚等），验证每类坏真值在 `native` 与 `js` 双后端均立即精准变红并打印包含 `seed` 与 `step` 的诊断信息；
   - 严守写目录边界与架构不变量（仅修改 `src/migration/**` 与 `docs/axiom-schema-migration/**`，`src/runtime/**` 及全部其它子包零新增改动，零 FFI 越界，无 Perceus 引用环，`check_q07_gates.mjs .` 退出码 `0`、`12/12`、`0` 越界、`runtimeMbtiRemoved = 0`、`0` PG 孤儿库）；
   - 通过 `check_q07_contracts.mjs . --contract all --pkg src/migration`（`12/12` 单元全绿，`unknownCount = 0`）以及 `check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`100` 种子双后端双库零失败），连同 `evidence/cycle-13/` 留证推送检查点（本步保持 `M-03` 为 `开放`，待 `Step 3.2` 合入 `main` 后标 `待审`）。

### 下一圈（Cycle 13）可二元判定预期与预计投入

1. **预期 1（`Contract 3` 全部 3 单元与 `100` 种子扩展压测全绿）**：在最新代码检查点的干净克隆上，`check_q07_contracts.mjs . --contract all --pkg src/migration` 退出码 `0`（`12/12` 单元全通、`unknownCount = 0`、`progress: 9 -> 12`），且 `check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100` 退出码 `0`（两大模糊套件在 SQLite + 真实 PG × `native`/`js` 上 `100` 种子零失败，`[Q07-C3-Q1]` `>= 6` 类坏真值资格化全过）；
2. **预期 2（写边界、零 FFI 越界与 `M-01`/`M-02` 零退化）**：`check_q07_gates.mjs .` 退出码 `0`（`12/12`、`0` 越界、`src/runtime` 零新增改动、`runtimeMbtiRemoved = 0`、`0` PG 孤儿库），`moon fmt --check` / `moon info`（`native`/`js` 零分歧）/ `moon check --deny-warn` 全绿；
3. **预期 3（`Step 3.1` 对抗复验通过并推进 `Step 3.2`）**：独立验收者在干净克隆上核验 `AXIOM_MIGRATION_FUZZ_SEEDS` 真生效（如复测不同种子数/坏真值注入真实变红）及 11 类破坏性变异覆盖完整，无阻塞实现缺陷，判 `接受` 并将 `next-step` 推进至 `M-03 Step 3.2`（合并 `origin/main`、全量 CI 与 PR 合入 `main`）；
- **预计投入**：新工作者活动墙钟 `22–32 分钟`，独立验收者活动墙钟 `10–14 分钟`（含 `100` 种子扩展压测复验）。

## 门禁

- **当前应红（实现 `M-03 Step 3.1` 后应全绿）**：
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration`（当前 `0/3`，缺 `Q07-C3-F1`, `Q07-C3-F2`, `Q07-C3-Q1`）
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`
- **完成本步（`M-03 Step 3.1`）应绿**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract all --pkg src/migration`（`12/12` 双后端双库全绿，`unknownCount = 0`）
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`3/3` 双后端双库 `100` 种子全绿，`unknownCount = 0`）
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src`、`moon check --deny-warn --target js ./src`
- **不得退化**：
  - 已完成里程碑 `M-01`（`4/4`：`Q07-C1-M1`, `Q07-C1-A1`, `Q07-C1-D1`, `Q07-C1-D2`）与 `M-02`（`5/5`：`Q07-C2-E1`..`Q07-C2-E4`, `Q07-C2-K1`），`src/runtime` `15/15`、`src/runtime/pkg.generated.mbti` 零行删除、`0` PG 孤儿库。

## 工作者提案

- **本步完成内容（`M-03 Step 3.1` / Cycle 13，代码检查点：`e742739cf40e4c6355827f2f3f86898950e43315`；`M-03` 保持 `开放` 待 `Step 3.2` 合入 `main` 后标 `待审`）**：
  1. **共享确定性模糊基础（`src/migration/fuzz_common_test.mbt`）**：实现 `mulberry32` PRNG（`MigFuzzRng`）、通过 `@driver.get_env("AXIOM_MIGRATION_FUZZ_SEEDS")` 无 FFI 读取并校验种子数（默认 `40`，支持扩展至 `>= 100`）、SQLite 文件复位与 PG 单隔离库 `DROP SCHEMA IF EXISTS public CASCADE; CREATE SCHEMA public` 快速复位、完整实体/关系逻辑快照对账、显式两阶段 `MigrationDecision` 构造器及托管约束目录签名提取。
  2. **`migration_generative_fuzz`（`[Q07-C3-F1]`，`src/migration/migration_generative_fuzz_test.mbt`）**：每个种子在 SQLite（持久化文件跨实例重开）与真实 PostgreSQL（`127.0.0.1:55439`）上随机生成 3 实体 × 2..3 关系（覆盖 `1:1`/`n:1`/`n:n` 含 `weight` 连接属性）v1 模型与随机托管约束变化（`Unique`: `None`/`Full`/`Pair`/`Partial`/`Renamed`；PG 覆盖 `NonNull` 增删，SQLite 保留已有表 `NonNull` 不变并在新建实体挂载内联 `NonNull`），执行随机 `create`/`update`/`delete`/关系增删存量操作，再随机组合 1..3 项加法/结构变异（`AddProperty` 覆盖 `Literal`/`NowMs`/`NamedGenerator`、`AddEntity`、`AddRelation`、`AddGlobalCount`、`AddGlobalSummation`、`AddPropertyCount` 覆盖 `1:1`/`n:1`/`n:n`），经真实两阶段 `generate_migration_diff` → `approve_migration_diff` → `migrate` 执行；偶数种子交替使用 `FaultInjectingDriver`（随机 DB 调用点崩溃）与 `MigrationFaultInjector`（随机阶段边界崩溃）跨全新驱动与 `Controller` 续跑 kill-resume；逐字段对账存量保真、默认值回填、独立朴素计算真值、迁移后 `create`/`update`/`delete` 与关系增删增量联动、托管约束目录对账 + SQLite 全新建库孪生签名等价 + 实测约束行为探针，以及 `setup(Attach) == Exact` 零超集违规。
  3. **`migration_destructive_fuzz`（`[Q07-C3-F2]`，`src/migration/migration_destructive_fuzz_test.mbt`）**：在含 `MigA` / `MigB` / `MigBChild`（`is_target_reliance=true`） / `MigRelAB`（`n:n`） + `MigDrv`（`Transform`） → `MigBig`（`FilteredEntity` `value > 50`） → `migd_big_sum`（`Summation`）与 `migd_cnt_a` / `migd_cnt_b` / `migd_cnt_bchild` 的拓扑上随机生成存量数据，全面覆盖全部 11 类破坏性/变更变异菜单（`TransformShrink`、`TransformValueChange` 触发 `FilteredEntity` 退出/留存、`HardDeletion` 含 `is_target_reliance` 子记录与 `n:n` 关系级联、`HardDeletionNewHost`、`HardDeletionStateOnly(omit/empty)`、`RemoveEmptyEntity`、`CountChange(changed/unchanged)`、`ComputationTypeChange`、`Takeover`、`BlockedRemoveNonEmptyEntity`、`BlockedTypeChange`），seeds `1..26` 确定性保证全部 13 个变体/子变体均同时覆盖奇数（无故障）与偶数（kill-resume）种子，seeds `27..N` 全随机抽样；强制校验审批必要性不变量（所有 `DestructiveScope` 仅指向 `v1` 既有记录且 ID 为去重存量子集）、阻塞变异 fail-closed 且 `v1` 数据 100% 无损、独立朴素预言机对账与迁移后 live 增量冒烟。
  4. **坏真值敏感性资格化与工作树卫生检验（`[Q07-C3-Q1]`，`src/migration/migration_qualification_test.mbt`）**：在 SQLite 与真实 PostgreSQL × `native`/`js` 上完成正对照 + **8 类**预言机坏真值注入资格化（`MissingDefaultBackfill`、`AggregateCountDrift`、`DataFidelityMutation`、`KillResumeIncompleteConvergence`、`StaleTransformRowLeftBehind`、`FilteredExitMissedDownstream`、`SpuriousApprovalForNewHost`、`StateOnlyUnexpectedDeletion`），全部立即精准变红并输出 `seed=` 与 `step=`；同步验证 `AXIOM_MIGRATION_FUZZ_SEEDS` 解析与 `src/runtime` 向后兼容冒烟（无钩子 `Controller::setup()` 与 `MigrationSetupHook`）。另在交付前对真实生产代码临时注入 2 项真实缺陷（跳过 `backfill_new_fact_property_defaults_in_tx` 与去掉 `get_destructive_scope_record_name` 的 `v1` 存在守卫），`[Q07-C3-F1]` 与 `[Q07-C3-F2]` 在 `native` 与 `js` 均于同一确定性种子精准变红并打印 `seed=` 与 `step=`，还原后全绿（[bad_truth_prod_self_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-13/bad_truth_prod_self_check.log)）。
- **实际投入**：约 `16 分钟`（位于预计 `22–32 分钟` 之内）。
- **对照预期的完成情况**（全部留证于 `docs/axiom-schema-migration/evidence/cycle-13/`）：
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧、零 `.mbti` 变动）、`moon check --deny-warn --target native/js ./src` 与 `src/runtime` `15/15` 双后端测试全部通过（[format_info_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-13/format_info_check.log)）；
  - `check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`src/runtime` 零新增改动、`runtimeMbtiRemoved = 0`、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`（[check_q07_gates.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-13/check_q07_gates.log)、[post_verify_gates.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-13/post_verify_gates.log)）；
  - `check_q07_contracts.mjs . --contract all --pkg src/migration`（默认 `40` 种子）退出码 `0`：**`12/12`** 全通、`unknownCount = 0`、`native 12/12 (30.5 s)`、`js 12/12 (15.2 s)`、`gatesExit = 0`（[check_q07_contracts_all_40.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-13/check_q07_contracts_all_40.log)）；
  - `check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`100` 种子扩展压测）退出码 `0`：**`3/3`**（全量 `12/12`）双库双后端 `100` 种子零失败、`unknownCount = 0`、`native 12/12 (45.4 s)`、`js 12/12 (24.9 s)`、`gatesExit = 0`（[check_q07_contracts_c3_100.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-13/check_q07_contracts_c3_100.log)）。
- **进度量本步值及来源**：`q07-contract-cells-passing = 12`（由 `9 -> 12`，来源 `check_q07_contracts_all_40.log` 与 `check_q07_contracts_c3_100.log` 实测 `q07ContractCellsPassing = 12`，留待 Cycle 13 独立验收者于干净克隆复测入账）。
- **下一步提案及理由**：待 Cycle 13 独立验收者在干净克隆复验 `M-03 Step 3.1` 通过后，推进至 **`M-03 Step 3.2`**（合并最新 `origin/main`、运行全量 `bash scripts/ci.sh` 与 `--fuzz-seeds 100`、`gh pr create --fill` + `gh pr merge --merge` 合入 `main`，并标 `M-03` 为 `待审` 供独立验收者在 `origin/main` 干净克隆上最终复验并退休 `R-06`）。
- **复评或换量提案**：无需复评；进入 `M-03 Step 3.2` 时按设计 §6 既定计划由验收者将进度量换量为 `m03-main-integration-gates-remaining(down)`（初值 `4 -> 0`）。
- **向主 agent 提过的问题及回答**：无（`@driver.get_env("AXIOM_MIGRATION_FUZZ_SEEDS")` 已在 `src/driver/pkg.generated.mbti` 公开，无须改动 `src/driver` 或任何禁止目录）。
