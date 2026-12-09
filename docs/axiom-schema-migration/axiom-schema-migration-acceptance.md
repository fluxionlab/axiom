# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

当前里程碑 `M-02`（状态：`开放`；`Step 2.2` Cycle 11 复验结论：**`接受`**；`DEF-C10-01` 已彻底闭合，连同 `DEF-C8-01`、`DEF-C8-02` 结构性完成条件全部通过干净克隆与独立未列名变体核验）共有 **`0` 项未闭合阻塞实现缺陷**。

---

以下保留当前里程碑 `M-02` 已闭合缺陷卡片供历史追踪：

### `DEF-C10-01`（**已闭合 · Cycle 11** · `状态模型缺维度` · `src/migration/dependency_graph.mbt`）
- **原现象**：`MigrationDependencyGraph` 在 `expand_channel_closure` 中对 `deleting_records` 与 `prop:*.*` 同时沿 `view_children` 与 `view_parents` 做无向不动点展开，导致源于物理输入 `A` 的变更经 `MergedEntity` / `MergedRelation` 反弹污染不相交兄弟输入 `B`（Probe V1a 构成假环致 `AA_Host.cnt = 2 != 1`；Probe V1b 虚假标脏无关兄弟异步计算 `SideB.asyncNote`）。
- **Cycle 11 核验**：提交 `ec6f5e297ddb9026e2ad499fa92ef19c976a003e` 将向上物理源解析收口为 `seed_computation_output`（及 `is_target_reliance` 直接 `rel.target`）的一次性目标展开，在 `expand_channel_closure` 中彻底移除 `deleting_records` 与 `prop:*.*` 的 `view_parents` 反弹，改为严格单向向下沿 `view_children` 传播；在干净克隆上于 SQLite + 真实 PostgreSQL × `--target native`/`--target js` 双后端验证 Probe V1a（含全新建库双胞胎对账）、Probe V1b、`MergedRelation([RelA, RelB])` 回归以及 4 组 8 用例独立未列名结构变体（Probe 1 `FilteredEntity` over `MergedEntity`、Probe 2 `ZParent2 -> ZChild2` reliance 级联到 `ActiveChild2` + `AllChild2` + `AllNode2` 共享属性星型拓扑、Probe 3 `FilteredRelation` over `MergedRelation`、Probe 4 `P4SideA._isDeleted_` 硬删除与破坏性范围隔离）全部 `100%` 通过。

### `DEF-C8-01`（**已闭合 · Cycle 10，Cycle 11 零退化** · `多副本漂移` · `src/migration/recompute_executor.mbt`）
- **原现象**：`StateMachine` 挂载于 `_isDeleted_` 并携带 `StateGraphMapping` 时，存在绕过 `finalize_item_events` / `collect_audited_deletions` 审计汇点的静默删行路径。
- **闭合状态**：全包输出写/删收口至唯一审计汇点，Cycle 10–11 零退化。

### `DEF-C8-02`（**已闭合 · Cycle 10–11** · `多副本漂移` · `src/migration/recompute_executor.mbt`）
- **原现象**：`ComputationSourceMap` 粗粒度 `Property -> Entity` 边、`collect_computation_output_reach` 粗粒度 `"record:E"` 与 `sm_reaches` 压制三副本冲突导致 Probe E 滞留陈旧值 `2 != 1`。
- **闭合状态**：`diff.mbt` 与 `recompute_executor.mbt` 共享唯一三通道属性级权威图 `src/migration/dependency_graph.mbt` 并经 Cycle 11 闭合视图方向语义缺陷 `DEF-C10-01`，全部星型与视图组合变体双库双后端全通。

### `DEF-C7-01` / `DEF-C7-02`（**已闭合 · Cycle 8，Cycle 11 零退化**）
### `DEF-C5-01`..`DEF-C5-04`（**已闭合 · Cycle 6，Cycle 11 零退化**）

## 根因与范围

### Cycle 11 干净克隆复验结果（`ec6f5e297ddb9026e2ad499fa92ef19c976a003e`）
- **基础门禁与表层契约复验**（[verifier_clean_clone.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-11/verifier_clean_clone.log)）：
  - `git diff --stat c5fb5d1..HEAD -- src/runtime/ src/computations/` 为空（`src/runtime/` 与 `src/computations/` 严格零改动）；`13a8b27..ec6f5e2` 仅代码改动 `src/migration/dependency_graph.mbt` 与 `src/migration/state_machine_and_audit_contract_test.mbt`；
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src`（零分歧）、`moon check --deny-warn --target native ./src` 与 `--target js ./src` 全部退出码 `0`；
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`（`+25/-0`）、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`M-01` `4/4` 零退化）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration` 中 `Q07-C2-E1`、`Q07-C2-E2`、`Q07-C2-E3`、`Q07-C2-E4` 在 `native`（`4505.88 ms`）与 `js`（`2552.07 ms`）双后端及 SQLite + 真实 PG 均通过、`unknownCount = 0`（仅 `Q07-C2-K1` 待 `M-02 Step 2.3`；实测 `q07ContractCellsPassing = 8`，已追加至 `progress`）；
  - `src/runtime` `native 15/15`、`js 15/15` 零回归；工作者修复前红态复现（[red_repro.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-11/red_repro.log)）与 2 组双后端坏真值自查（[bad_truth_def_c10_self_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-11/bad_truth_def_c10_self_check.log)：`BT1_NATIVE=2`, `BT1_JS=2`, `BT2_NATIVE=2`, `BT2_JS=2`）核验真实有效。
- **独立对抗性未列名结构变体核验**（[verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-11/verifier_adversarial_probes.log)）：
  - 在独立干净克隆 `/tmp/axiom-q07-verify-c11` 上新增并运行 4 组双库探针（共 8 用例 × `native`/`js` 双后端，核验完毕已清理临时克隆且确认 PG `orphanDbsForWorktree = []`, `totalAxiomTestDbs = 0`）：
    1. `verifier_c11_probe1_{sqlite,pg}`（`FilteredEntity C11ActiveCombined` over `MergedEntity([C11SideA, C11SideB])`：仅 `C11SideA.status` 计算变更，验证向下 `prop:C11SideA.status -> prop:C11Combined.status -> lifecycle:C11ActiveCombined -> c11ActiveTotal` 收敛 `15.0 -> 55.0`，且未变更兄弟 `C11SideB.asyncNote` 零虚假标脏）：双后端 **全过**；
    2. `verifier_c11_probe2_{sqlite,pg}`（`ZParent2 -> ZChild2` reliance 级联删除同时穿透 `ActiveChild2 = FilteredEntity(ZChild2)` 与 `AllChild2 = MergedEntity([ZChild2, OtherChild2])`，叠加 `AllNode2 = MergedEntity([AA_Host2, ZMid2])` 共享 `cnt` 属性名星型拓扑：验证 `AA_Host2.cnt` 收敛 `2 -> 1`、`activeChild2Count` 收敛 `2 -> 1`、`allChild2Count` 收敛 `3 -> 2`，且未变更兄弟 `OtherChild2.asyncCheck` 零虚假标脏）：双后端 **全过**；
    3. `verifier_c11_probe3_{sqlite,pg}`（`FilteredRelation P3VipLinks` over `MergedRelation([P3RelA, P3RelB])`：仅 `P3RelA.tier` 计算变更 `"std" -> "vip"`，验证向下 `prop:P3RelA.tier -> prop:P3AllLinks.tier -> lifecycle:P3VipLinks -> p3VipCount` 收敛 `1 -> 2`，且未变更兄弟 `P3RelB.asyncTag` 零虚假标脏）：双后端 **全过**；
    4. `verifier_c11_probe4_{sqlite,pg}`（`P4SideA._isDeleted_` 硬删除作用于 `MergedEntity([P4SideA, P4SideB])` 输入：验证 `DestructiveScope` 仅含 `P4SideA` ID 而不含 `P4SideB`、未变更兄弟 `P4SideB.asyncNote` 零虚假标脏、且 `p4CombinedCnt` 收敛 `2 -> 1`）：双后端 **全过**；
  - `8/8` `native`、`8/8` `js` 零失败，无新增阻塞缺陷或验证缺口。**结论：`接受`**，接受工作者提案，推进 `next-step` 至 `M-02 Step 2.3`。

## 下一步要达成的结果

> `M-02` 保持 `开放`，推进至 **`M-02 Step 2.3`**（`next-step: M-02 Step 2.3`）：在 `src/migration/` 内实现分阶段 `_MigrationRunState_` / `_MigrationOpLog_` 与全阶段/随机调用点故障注入断点续跑（kill-resume，含跨全新 `Controller` 实例续跑），达成 `Q07-C2-K1`（`progress: 8 -> 9`），并在通过当前里程碑全部验收命令、全量 `bash scripts/ci.sh` 与坏真值自查后将 `M-02` 标为 `待审`。

### 要成立的不变量、输入范围与完成条件

1. **分阶段 `_MigrationRunState_` 与幂等 `_MigrationOpLog_` 持久化契约（对齐 `D-08` 与 `REQ-06`）**：
   - 持久化控制表 `_MigrationRunState_`（`id`, `target_model_hash`, `approved_diff_hash`, `phase`, `status`, `error_message`, `updated_at`）与 `_MigrationOpLog_`（`migration_id`, `op_key`, `completed_at`），阶段严格单调：`pending` → `schema-applied` → `computation-applied` → `constraints-applied` → `manifest-written` → `succeeded` / `failed`；
   - 预重算增量 DDL（新增物理表、新增连接表、新增列）结合 `_MigrationOpLog_` 与实时目录存在性检查以幂等阶段落盘为 `schema-applied`；当在该阶段或之后崩溃并重跑（含从头重跑 `generate_migration_diff` → 审批 → `migrate`，对齐评审账本 `N-02`）时，绝不因重复建表/重复加列而失败，且 `simulate_cascade_deletion_scope` 同样先查实时目录安全跳过已提交的新表/新列；
   - 约束清理、默认值回填、过滤视图差分、拓扑重算、`ScopedSequence` 种子、空事实表删除、后置约束重建验证与 `_MigrationManifest_` 切换在主 `SERIALIZABLE` 事务内原子提交，任何阶段失败均完整回滚数据与后置 DDL 并留下清晰可续跑状态（或 `failed` 记录），重跑 `migrate` 必须自动检测并安全幂等收敛至 `succeeded`；
   - 续跑（尤其是跨全新进程 / 全新 `Controller` 实例续跑）必须无条件重新初始化进程侧存储映射、句柄与调度器，不得因空内存状态或跳过 DDL 阶段而导致空指针、漏重算或重复写入。
2. **纯接口级故障注入器 `MigrationFaultInjector` 与全阶段 kill-resume 验证（`Q07-C2-K1`）**：
   - 在 `src/migration/` 内提供纯接口级 `MigrationFaultInjector`（支持按阶段名称/边界触发故障，以及包装 `&@driver.DatabaseDriver` 按第 `N` 次 SQL 执行触发故障），严禁修改 `src/driver/**`、`src/runtime/**`、`src/storage/**`、`src/computations/**`、`src/async_computations/**`；
   - 在 `[Q07-C2-K1]` 中同时覆盖 **SQLite（真实文件/持久化或共享连接，支持跨全新 `Controller` 续跑）** 与 **真实 PostgreSQL（`127.0.0.1:55439` 隔离库）**，并在 `--target native` 与 `--target js` 双后端验证：
     - (a) 全部阶段边界注错（`pending`、`schema-applied` 前后、`computation-applied` 前后、`constraints-applied` 前后、`manifest-written` 前后）中断后，使用**全新 `Controller` 实例**重跑 `migrate`（并覆盖“中断后重调 `generate_migration_diff` → 审批 → `migrate`”以及“携带原 `approved_diff` 直接续跑 `migrate`”两种续跑路径），最终均收敛至 `succeeded`；
     - (b) 随机/逐次 DB 执行点故障注入（经包装驱动在多个 `N` 点注错，包含主事务内与预重算 DDL 阶段），续跑后终态（全部表行、派生属性、`_RealDictionary_` 计算状态与 `ScopedSequence` 计数、托管约束目录、`_MigrationManifest_` 与 `_MigrationRunState_` = `succeeded`）与**无中断迁移**及**全新建库双胞胎**逐字段 100% 等价，且迁移后增量 `create_fact`/`update_fact`/`delete_fact` 正常收敛；
     - (c) 续跑幂等性与错误恢复护栏：冲突的 `target_model_hash` / 未完成 run 切换目标模型时有明确可预测语义（不会静默混用旧 run 的 `op_log` 或产生半迁移损坏态）；续跑后再次调用 `setup(Attach)` 以 `Exact` 模式通过且 `0` 超集违规。
3. **自查、目录边界与 `M-02` 待审全量门禁**：
   - 执行至少 `2` 组双后端坏真值自查（例如：破坏 `_MigrationOpLog_` / 目录幂等跳过导致 `schema-applied` 续跑报重复列错；或破坏跨全新 `Controller` 续跑初始化/事务原子性导致终态与双胞胎偏离），确保在 `native` 与 `js` 均精准变红、还原后全绿，证据写入 `docs/axiom-schema-migration/evidence/cycle-12/`；
   - 严守写目录边界（`src/runtime/**` 与 `src/computations/**` 零新增改动，`check_q07_gates.mjs .` 退出码 `0`、`12/12`、`0` 越界、`0` PG 孤儿库）；
   - 准备将 `M-02` 标为 `待审` 时，运行当前里程碑全部验收命令（`check_q07_gates.mjs .`、`check_q07_contracts.mjs . --contract 1 --pkg src/migration`、`check_q07_contracts.mjs . --contract 2 --pkg src/migration` 及全量 `bash scripts/ci.sh`），全部退出码 `0` 后在设计文档将 `M-02` 标为 `待审`（不标 `已完成`），留证并推送检查点。

### 下一圈（Cycle 12）可二元判定预期与预计投入

1. **预期 1（`Q07-C2-K1` 与 `Contract 2` 全绿）**：在最新代码检查点的干净克隆上，`check_q07_contracts.mjs . --contract 2 --pkg src/migration` 退出码 `0`（`Q07-C2-E1..E4` + `Q07-C2-K1` `5/5` 在 SQLite + 真实 PG × `native`/`js` 双后端全部通过，`unknownCount = 0`，`progress: 8 -> 9`）；
2. **预期 2（门禁、写边界与全量 CI）**：`check_q07_gates.mjs .` 退出码 `0`（`12/12`、`0` 越界、`src/runtime` 零新增改动、`runtimeMbtiRemoved = 0`、`0` PG 孤儿库），`Contract 1` 保持 `4/4` 零退化，且全量 `bash scripts/ci.sh` 在干净克隆上退出码 `0`；
3. **预期 3（`M-02` 闭环与 `R-05` 退休）**：独立验收者在干净克隆上对全阶段故障注入、跨全新 `Controller` 续跑及未列名故障点变体开展对抗审查，无阻塞实现缺陷，确认 `M-02` `已完成`、退休 `R-05` 并将 `next-step` 推进至 `M-03 Step 3.1`；
- **预计投入**：新工作者活动墙钟 `18–26 分钟`，独立验收者活动墙钟 `10–14 分钟`（含 `M-02` `待审` 全量 `bash scripts/ci.sh` 复验）。

## 门禁

- **当前应红（实现 `M-02 Step 2.3` 后应全绿）**：
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration`（当前 `4/5`，缺 `Q07-C2-K1`）
- **完成本步（标 `M-02` `待审`）应绿**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 2 --pkg src/migration`（`5/5` 双后端双库全绿，`unknownCount = 0`）
  - `bash scripts/ci.sh`（全量 `fmt`/`info`/`check --deny-warn`/`wasm-gc`/`native`/`js` 零警告零漂移全绿）
- **不得退化**：
  - 已完成里程碑 `M-01` 全部 4 个单元（`Q07-C1-M1`、`Q07-C1-A1`、`Q07-C1-D1`、`Q07-C1-D2`）、`M-02 Step 2.1–2.2` 全部 4 个单元（`Q07-C2-E1`..`Q07-C2-E4`，含 `DEF-C5-01..04`、`DEF-C7-01..02`、`DEF-C8-01..02`、`DEF-C10-01` 全部回归与双后端坏真值敏感性）、`src/runtime` `15/15`、`src/runtime/pkg.generated.mbti` 零行删除。

## 工作者提案

- **步与代码检查点**：`M-02 Step 2.3`（Cycle 12），代码检查点提交 **`666cefc`**（仅修改 `src/migration/**`，`src/runtime/**` 及全部其它子包零改动）。
- **本步完成了什么**：
  1. **分阶段 `_MigrationRunState_` 与幂等 `_MigrationOpLog_` 控制面（`src/migration/run_state.mbt`、`src/migration/errors.mbt`）**：
     - 落地独立控制表 `_MigrationRunState_`（`id`, `target_model_hash`, `approved_diff_hash`, `phase`, `status`, `error_message`, `updated_at`）与 `_MigrationOpLog_`（`migration_id`, `op_key`, `completed_at`，主键 `(migration_id, op_key)`）；
     - 实现严格单调阶段 `MigrationPhase`（`pending` → `schema-applied` → `computation-applied` → `constraints-applied` → `manifest-written` → `succeeded` / `failed`）与 `MigrationRunStatus`（`pending` / `running` / `succeeded` / `failed`），带单调时间戳与 `begin_or_resume_migration_run` / `update_migration_run_phase[_in_tx]` / `finish_migration_run` / `discard_unfinished_migration_run` / `load_latest_migration_run` / `load_unfinished_migration_run` / `list_migration_runs` / `load_migration_op_log`；
     - 冲突护栏：存在未完成 run 且请求切换至不同 `target_model_hash` 时立即抛出类型化 `MigrationError::MigrationRunConflict`，绝不静默混用旧 run 的 `_MigrationOpLog_` 或产生半迁移损坏态。
  2. **纯接口级故障注入器与驱动包装器（`src/migration/fault_injector.mbt`）**：
     - 在 `src/migration/` 内提供零 FFI、无 Perceus 环的 `MigrationFaultInjector`（覆盖全部 11 个阶段边界：`BeforePending`、`AfterPending`、`BeforeSchemaApplied`、`AfterSchemaApplied`、`BeforeComputationApplied`、`AfterComputationApplied`、`BeforeConstraintsApplied`、`AfterConstraintsApplied`、`BeforeManifestWritten`、`AfterManifestWrittenInTx`、`AfterManifestWrittenPostCommit`）以及 `&@driver.DatabaseDriver` / `&@driver.TransactionConn` 包装器 `FaultInjectingDriver`（支持按第 `N` 次 `query`/`execute`/`commit` 注入 `AXFLT` 故障、执行前/执行后注错、`hard_kill_after_trigger` 模拟 `SIGKILL` 留下 `status = running`，且永不拦截 `rollback` 确保事务连接安全释放）；严禁触碰 `src/driver/**`、`src/runtime/**`、`src/storage/**`。
  3. **分阶段幂等执行与跨实例断点续跑（`src/migration/ddl_executor.mbt`、`src/migration/diff.mbt`、`src/migration/diff_validation.mbt`、`src/migration/destructive_audit.mbt`、`src/migration/migrate.mbt`）**：
     - `apply_pre_recompute_ddl_with_op_log` 对新实体表、延迟外键、实体索引、连接表及索引、新增列及列索引、系统表与异步任务表逐语句结合 `_MigrationOpLog_` + 实时目录存在性检查幂等落盘并推进至 `schema-applied`；
     - 修正 `plan_migration_schema` 与 `approved_changes_match_expected`，使预重算增量 DDL 规划与新表约束描述在 `schema-applied` 崩溃前后完全不变，保证「携带原 `approved_diff` 直接续跑」与「中断后重调 `generate_migration_diff` → 审批 → `migrate`」（对齐 `N-02`）两条续跑路径均 100% 幂等通过；
     - 主 `SERIALIZABLE` 事务内原子推进 `computation-applied` → `constraints-applied` → `_MigrationManifest_`（含 `_MigrationOpLog_` 幂等记录）→ `manifest-written`，提交后落账 `succeeded` 并重连调度器；同时支持主事务已提交（`manifest-written`）但落账 `succeeded` 前崩溃后的安全幂等终结；`simulate_cascade_deletion_scope_inner` 透传 `AXFLT`/`FaultInjected` 故障而不吞入分析回退。
  4. **双后端双库 `[Q07-C2-K1]` 契约套件（`src/migration/kill_resume_contract_test.mbt`）**：
     - 在**真实文件持久化 SQLite**（每次崩溃关闭驱动并重开全新 `SqliteDriver` + 全新 `Controller` 模拟跨进程重启）与**真实隔离 PostgreSQL**（`127.0.0.1:55439`，每次崩溃重开全新 `PostgresDriver` + 全新 `Controller`）上同时覆盖：(1) 全部 11 个阶段边界 × Path A（原 `approved_diff`）与 6 个关键边界 × Path B（重调 `generate_migration_diff` → 审批 → `migrate`）；(2) 单次迁移连续 4 次跨阶段崩溃链复用同一 `run.id` 最终收敛；(3) `FaultInjectingDriver` 覆盖预重算 DDL、执行后 DDL（`ALTER TABLE ADD COLUMN` 与 `_MigrationOpLog_` 之间）、主事务、`COMMIT` 前后、`finish_migration_run`、`hard_kill`（`SIGKILL`）与 `intercept_queries=true` 扫点；(4) `MigrationRunConflict`（`schema-applied` 与 `manifest-written` 切换目标模型拦截）、`discard_unfinished_migration_run`、多跳 `v1 -> v2 -> v3` 隔离与 `DeclaredCompatible` 保留、`dry_run` 零落盘、续跑后 `setup(Attach)` = `Exact` 零违规、以及与无中断迁移和全新建库双胞胎逐字段等价及迁移后 `create_fact`/`update_fact`/`delete_fact` 实时收敛。
- **实际投入**：约 `38 分钟`（含实现、发现并根治 `diff.mbt`/`diff_validation.mbt` 在 `schema-applied` 后续跑 `approved_diff.changes` 漂移与 `destructive_audit.mbt` 吞掉嵌套 `Storage(Driver(AXFLT))` 故障两处真实边界缺陷、4 组双后端坏真值自查与全量 `bash scripts/ci.sh`）。
- **对照上一圈预期的完成情况**：
  1. `check_q07_contracts.mjs . --contract 2 --pkg src/migration` 退出码 `0`：`5/5`（`Q07-C2-E1..E4` + `Q07-C2-K1`）在 `native`/`js` 双后端及 SQLite + 真实 PG 全绿，`unknownCount = 0`（`docs/axiom-schema-migration/evidence/cycle-12/contract2.log`）；
  2. `check_q07_gates.mjs .` 退出码 `0`（`12/12`、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`，`docs/axiom-schema-migration/evidence/cycle-12/gates.log`）；`Contract 1` 保持 `4/4` 零退化（`docs/axiom-schema-migration/evidence/cycle-12/contract1.log`）；全量 `bash scripts/ci.sh` 退出码 `0`（`wasm-gc 10/10`、`native 249/249`、`js 249/249`，`docs/axiom-schema-migration/evidence/cycle-12/full_ci.log`）；
  3. 4 组双后端坏真值自查（`BT1` 破坏 `_MigrationOpLog_`/目录跳过、`BT2` 破坏 `schema-applied` 续跑默认值回填、`BT3` 破坏 `manifest-written` 提交后续跑终结、`BT4` 破坏 `MigrationRunConflict` 守卫）在 `native` 与 `js` 均精准变红（`8/8` 退出码 `2`），还原后全绿（`docs/axiom-schema-migration/evidence/cycle-12/bad_truth_k1_self_check.log`）；
  4. 已在 `docs/axiom-schema-migration/axiom-schema-migration.md` 将 `M-02` 标为 `待审`（未标 `已完成`）。
- **进度量的本步值及来源**：`q07-contract-cells-passing = 9`（较上圈 `8` 推进 `+1`，来源 `docs/axiom-schema-migration/evidence/cycle-12/contract2.log`：`Contract 1` `4/4` + `Contract 2` `5/5`，`unknownCount = 0`；待独立验收者在干净克隆上复测入账）。
- **下一步提案及理由**：建议独立验收者在最新代码提交 `666cefc` 的干净克隆上执行 `M-02` 全部验收命令（含全量 `bash scripts/ci.sh`）及全阶段/未列名故障点对抗审查；若无阻塞实现缺陷，确认 `M-02` `已完成`、退休 `R-05` 并将 `next-step` 推进至 `M-03 Step 3.1`（实现 `migration_generative_fuzz`、`migration_destructive_fuzz` 与坏真值资格化，达成 `Q07-C3-F1`/`F2`/`Q1`）。
- **复评或换量提案**：无需复评，无需换量（`M-03 Step 3.1` 仍沿用 `q07-contract-cells-passing(up)` `9 -> 12`）。
- **向主 agent 提过的问题及得到的回答**：无（Task、设计 `D-08`/`N-02` 与验收标准已完整明确）。
