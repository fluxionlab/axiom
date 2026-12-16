# 验收记录：Axiom v2.1 声明式准入、Mealy 状态机代数闭合与托管运行时（Q-02）

## 未闭合缺陷

- **当前未闭合阻塞缺陷数：`0`**。
- Cycle 4 独立验收 `M-02-S1` 局部返工（代码检查点 `1d8b71ca238ba45763a5982947745f851a593533`）结论为 **`接受`**；`REQ-04` 与 `REQ-05` 闭合，风险 `R-03` 退休（`risks: 2/6 -> 3/6`），进度量推进至 `7`（`12, 10, 9, 9, 7`），`M-02` 保持 `开放`，`next-step` 推进至 `M-02-S2`。
- 按缺陷卡片保留规则，以下保留当前里程碑 `M-02` 已闭合的全部卡片记录：

### 缺陷卡片 `DEF-01`（已闭合 · 原阻塞 `REQ-04`）

- **现象**：同一 `RecordStateMachineSpec` 对同一触发事件声明来自不同源状态的多条转移时，当前源状态存在转移但全部不满足 `host_match`、同时其他源状态存在满足 `host_match`（或无 `host_match`）的转移时，误抛 `StateCasMismatch` 而非 `Skip`。
- **根因机制与模块**：`状态模型缺维度` · `src/computations`（逃逸类别：**B 用例不足**；非复发）。
- **闭合证据与修复提交**：提交 `1d8b71c` 在 `src/computations/record_state_machine.mbt:978-1051` 按 `cur_state` 是否命中 `source_states()` 先分区再求值 `host_match`，闭合 5 分支完整真值表；Cycle 4 干净克隆 `bash scripts/ci.sh`（`native 550/550`、`js 549/549`）与独立负向变异 M1（破坏早退 `Skip` -> `EXIT=2` 精准击杀）全部通过，详见 `evidence/cycle-4/verifier_c4_report.txt`。

### 缺陷卡片 `DEF-02`（已闭合 · 原阻塞 `REQ-05`）

- **现象**：实体、关系连接表、`MergedEntity`、`MergedRelation` 上声明插入即物化 RSM 的 `state_property`/`version_property` 为 `nullable=false` 时，物理 `CREATE TABLE` DDL 仍由 `is_derived` 强制放宽为可空（未生成真实 DB `NOT NULL`）。
- **根因机制与模块**：`多副本漂移` · `跨模块`（逃逸类别：**A 验证体系缺陷** + `src/storage/table_map.mbt` / `src/migration/column_promotion.mbt` 多副本漂移；非复发）。
- **闭合证据与修复提交**：提交 `1d8b71c` 在 `src/core/{computation,schema}.mbt` 建立单一权威 `RecordStateMachineSpec::is_state_insert_materializable` / `Schema::insert_materialized_rsm_fields` / `Schema::merged_record_owners`，统一贯通 `src/storage/table_map.mbt`（四类物理表）、`src/runtime/rsm_init.mbt` 与 `src/migration/column_promotion.mbt`；Cycle 4 干净克隆验证 SQLite `PRAGMA table_info` + PostgreSQL `information_schema.columns` 元数据、Probe P1 证明 10/10 原始 SQL `INSERT NULL` 拒收全部命中精确 `@driver.DriverError::NotNullViolation`，且独立负向变异 M2（禁用 `rsm_init.mbt` 触发真实 DB `NOT NULL` 拦截）、M3（禁用 `table_map.mbt` 排除）、M4（回退 `column_promotion.mbt` 对齐触发 PG `migration_v2_modular_generative_fuzz` 失败）全部精准击杀（`EXIT=2`），详见 `evidence/cycle-4/verifier_c4_report.txt`。

## 根因与范围

- 基线提交：`d7c99f55754c75939ce1340fa59e6b94f6423883`（`bash scripts/ci.sh` 全绿：`wasm-gc 48/48`、`native 531/531`、`js 530/530`）。
- 已完成里程碑：`M-01`（`已完成`，`REQ-01..REQ-03`，`evidence/cycle-1/verifier_c1_report.txt`、`evidence/cycle-2/verifier_c2_report.txt`）。
- 当前里程碑：`M-02`（`开放`；`M-02-S1` 已在 Cycle 4 闭合 `REQ-04`、`REQ-05`、`DEF-01`、`DEF-02` 并退休风险 `R-03`，剩余 `M-02-S2` 闭合 `REQ-06` 及 `M-02` 待审全量门禁）。
- Cycle 4 独立核验确认零未闭合缺陷、零回归与零范围外改动；`M-02-S1` 共计 2 圈完成（占用了设计估算中为 `M-02`/`M-03` 预留的 1 圈缓冲），`C = 8` 仍在计划包络内无需调整。

## 下一步要达成的结果

- **目标步**：`M-02-S2`（闭合 `REQ-06` `ExternalProcessSpec` 受控协同写 `co_owned_properties` 与结算前置宿主条件 `settle_host_match`，完成 `M-02` 全部契约 `C-02` 验证并标 `M-02` 为 `待审`；严禁越界改动 `REQ-07..REQ-10`/`M-03`）。
- **必须成立的不变量与完成条件**：
  1. **声明层、编译校验与活跃度推导闭合（`src/core`、`src/migration`、`src/facade.mbt`）**：
     - `@core.ExternalProcessSpec` 新增 `co_owned_properties : Array[String]`（默认 `[]`）与 `settle_host_match : BoolExp?`（默认 `None`），保持既有构造器调用 100% 向后兼容；
     - `Schema::compile`（Theorem 1 与结构校验）强制校验：① `co_owned_properties` 每项均属于 `host_entity` 已声明属性；② `co_owned_properties` **绝不包含** `attempt_fence_property`（围栏属性保持绝对独占）；③ `co_owned_properties` **绝不包含**纯 `DataBased` 派生列；④ `settle_host_match` 通过 `validate_record_match_exp` 校验（仅引用 `host_entity` 合法字段且不含 `HierarchyMatch`）并将 `settle_host_match.referenced_keys()` 纳入 Pass 3 活跃分析；
     - `MigrationManifest` 对 `co_owned_properties == []` 与 `settle_host_match == None` 省略序列化（确保 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移），对非默认 `co_owned_properties` / `settle_host_match` 执行确定性编码并验证字段变更触发 manifest 哈希变化；
     - 新增公开枚举变体（`SettleOutcome::HostConditionUnsatisfied`）及公共构造/辅助接口在 `src/facade.mbt` 同步重导出，`src/core` 通过 `--target wasm-gc`，全仓通过 `--target native` 与 `--target js` `--deny-warn`。
  2. **运行时受控协同写守卫 `DerivedFieldGuard`（`src/runtime`）**：
     - 针对 `(entity, prop)` 属于某 `ExternalProcessSpec.co_owned_properties` 的列，记录必需乐观守卫列集合（`ep.attempt_fence_property` + 同宿主 `RecordStateMachineSpec.version_property` 若存在）；
     - **严格拒绝负控**：外部裸写（`Controller::create_fact`/`update_fact`/`create_facts_batch`）、`Public` 交互、以及 `Protected`（或 `Internal`）交互中 `update_fact` 的 `match_exp` 未显式约束任一必需守卫列时，一律抛出 `RuntimeError::DerivedFieldWriteForbidden`；同样，未声明在 `co_owned_properties` 中的普通外部过程独占列与 `attempt_fence_property` 即使带守卫也一律拒绝；
     - **受控放行正控**：`ActionWriteContext` 隶属 `Protected` 交互，且为 `create_fact`（新建初始值）或 `update_fact` 的 `match_exp` 显式约束至少一个必需守卫列（`attempt_fence_property` 或同宿主 RSM `version_property`）时，允许原子写入 `co_owned_properties`；
     - 同步确保在 `Protected` 交互携带过时围栏/版本号执行 `update_fact` 时（`WHERE` 守卫不匹配），不会静默覆盖记录（0 行更新或并发冲突按既有契约可判定）。
  3. **结算前置宿主条件 `settle_host_match` 与幂等枚举（`src/async_computations`）**：
     - `SettleOutcome` 新增变体 `HostConditionUnsatisfied(process_name~ : String, host_entity~ : String, record_id~ : String, attempt_fence~ : Int64)` 并在全仓穷尽匹配；
     - `settle_external_process` 在锁定 `host_rec` 并通过 `attempt_fence` 校验与 `AlreadySettled` 校验之后，若 `proc.settle_host_match` 为 `Some(expr)` 且在锁定 `host_rec` 上求值为 `false`（含 `BoolExp::FieldRef` 支持）：执行**零写库**（不覆盖宿主状态/协同字段、不递增版本、不触发下游派生变更）并幂等返回 `SettleOutcome::HostConditionUnsatisfied(...)`；
     - 当 `settle_host_match` 求值为 `true` 时正常应用终态补丁并返回 `SettleOutcome::Applied`，且重复结算仍保持 `AlreadySettled`、旧围栏仍保持 `StaleAttemptIgnored` 语义不变。
  4. **双库双目标测试、`M-02` 待审全量门禁与卫生纪律**：
     - 新增 SQLite + PostgreSQL（`127.0.0.1:55439`）、`native` + `js` 与 `src/core` `wasm-gc` 先红后绿 + 负控回归测试，完整覆盖编译期正负控、`DerivedFieldGuard` 全部正负控矩阵、`settle_host_match` 幂等跳过 vs 正常结算（含管理员经 `Protected` 带守卫更新宿主后僵尸/迟到或条件失效的 Worker 结算被安全跳过不覆写新状态）、`MigrationManifest` 非默认编码与根包 `@axiom` 门面端到端；
     - 遵守专业术语规范（新建测试名称与注释不使用内部轮次/缺陷卡缩写）；
     - 完整运行一次 `bash scripts/ci.sh` 全绿（`wasm-gc` + `native` + `js` + `moon fmt --check` + `moon info` 零分叉 + `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移），将设计文档第 6 节 `M-02` 标为 `待审`，提交干净检查点并推送至 `origin axiom-v21-mealy-algebra-and-managed-runtime`。
- **下一圈（Cycle 5）可二元判定的预期**：
  1. `REQ-06` 声明层、编译校验（含 Theorem 1 与 Pass 3）、`DerivedFieldGuard` 受控协同写正负控矩阵与 `settle_host_match` 幂等返回 `HostConditionUnsatisfied`（零写库）在 SQLite + PostgreSQL、`native` + `js` 与 `src/core` `wasm-gc` 100% 通过。
  2. `MigrationManifest` 对 `co_owned_properties` 与 `settle_host_match` 默认省略（`AXIOM_Q06_SNAPSHOT` 三项哈希与基线逐字符一致）、非默认编码改变哈希，`src/facade.mbt` 完整重导出且 `.mbti` 三目标零分叉。
  3. 完整 `bash scripts/ci.sh` 退出 `0`，`M-02` 标为 `待审` 且未越界改动 `M-03`（`REQ-07..REQ-10`），交付干净检查点提交。
- **预计投入**：工作者约 `22–28` 分钟，验收者约 `12–15` 分钟。

## 门禁

- **当前应红（完成本步应转绿）**：
  - `REQ-06` 编译校验正负控（`co_owned_properties` 拒绝 `attempt_fence_property` / 纯 `DataBased` 派生列 / 未知列、`settle_host_match` 校验与 Pass 3 活跃列）；
  - `REQ-06` `DerivedFieldGuard` 正负控（`Protected` 交互带围栏/版本守卫放行 `co_owned_properties`，无守卫/`Public`/裸写/`attempt_fence_property`/非协同列严格报 `DerivedFieldWriteForbidden`）；
  - `REQ-06` `settle_host_match` 双库测试（宿主条件不满足时 `settle_external_process` 零写库并返回 `SettleOutcome::HostConditionUnsatisfied`，满足时正常 `Applied`）；
  - `REQ-06` `MigrationManifest` 非默认编码哈希变化测试与根包 `@axiom` 门面端到端测试。
- **不得退化（完成本步须保持全绿）**：
  - 完整 `bash scripts/ci.sh`（`moon fmt --check`、`moon info` native/js 零漂移零分叉、`moon check --deny-warn` native+js+`src/core wasm-gc`、`src/core` `wasm-gc` 全部测试、全仓 `native` 与 `js` 全部测试）；
  - `AXIOM_Q06_SNAPSHOT` 三项哈希与基线（`v1=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）逐字符一致；
  - `M-01`（`REQ-01..REQ-03`）与 `M-02-S1`（`REQ-04`、`REQ-05`、`DEF-01`、`DEF-02`、真实 DB `NOT NULL` DDL 与 `R-03`）全量零退化。

## 工作者提案

- **步编号与代码检查点提交**：`M-02-S2` / `95e5a025772a54b3a7186ff765fac3f0d2a0d6ec`（`feat(core,runtime,async_computations,migration): add ExternalProcessSpec co_owned_properties guarded writes and settle_host_match idempotent settlement`）
- **本步修改与新增文件清单**：
  - 核心声明、编译校验、Theorem 1 与 Pass 3 活跃分析：
    - `src/core/ports.mbt`（`ExternalProcessSpec` 新增 `co_owned_properties : Array[String]`、`settle_host_match : BoolExp?` 及默认参数构造器）
    - `src/core/schema.mbt`（`compute_derived_fields_cache` 纳入 `ep.co_owned_properties`）
    - `src/core/compile.mbt`（`validate_external_processes` 校验 `co_owned_properties` 与 `settle_host_match`；`enforce_theorem_1_unique_owners` 两阶段保留 `exclusive_fence_owners` 并禁止 `co_owned_properties` 覆盖任何 `attempt_fence_property`、纯 `DataBased` 派生列含 `MergedEntity` 继承列、及非 RSM/非端口独占派生列）
    - `src/core/compiler_passes.mbt`（Pass 3 `run_pass_3_old_record_liveness` 纳入 `ep.settle_host_match` 引用列）
    - `src/core/pkg.generated.mbti`
    - `src/core/external_process_coownership_and_settle_match_test.mbt`（新增 2 个 `wasm-gc`/`native`/`js` 编译正负控与 Pass 3 测试）
  - 运行时受控协同写守卫：
    - `src/runtime/protocol.mbt`（`DerivedFieldGuard` 记录 `co_owned_guard_cols`，新增 `co_owned_guard_columns`、`check_action_create`、`check_action_update` 及精确等值/`IsNull` 守卫谓词判定）
    - `src/runtime/controller.mbt`（`ActionWriteContext` 携带 `interaction_visibility`，`create_fact`/`create_facts_batch`/`update_fact` 接入 `check_action_create`/`check_action_update`；`Controller` 与 `BusinessTransactionScope` 裸写维持 `check_write`）
    - `src/runtime/pkg.generated.mbti`
    - `src/runtime/external_process_coownership_guard_test.mbt`（新增 SQLite + PostgreSQL 2 个正负控矩阵测试）
  - 结算前置宿主条件与超时对齐：
    - `src/async_computations/external_process.mbt`（`SettleOutcome` 新增 `HostConditionUnsatisfied`；`settle_external_process_impl` 在围栏与 `AlreadySettled` 校验后评估 `settle_host_match`，不满足时零写库幂等返回 `HostConditionUnsatisfied`）
    - `src/async_computations/scheduled_trigger.mbt`（`execute_external_process_timeout_trigger` 同步校验 `settle_host_match`，不满足时标记 `StaleFenceSkipped` 且零写库）
    - `src/async_computations/pkg.generated.mbti`
    - `src/async_computations/external_process_settle_host_match_test.mbt`（新增 SQLite + PostgreSQL 2 个端到端生命周期测试）
  - 迁移清单与根门面验证：
    - `src/migration/manifest.mbt`（`encode_external_process_spec` 省略默认空 `co_owned_properties` 与 `None` `settle_host_match`，非默认时确定性排序去重编码）
    - `src/migration/v21_manifest_non_default_wbtest.mbt`（新增 1 个 `ExternalProcessSpec` 非默认编码与编解码回环测试）
    - `src/external_process_coownership_facade_test.mbt`（新增 SQLite + PostgreSQL 2 个根包 `@axiom` 门面端到端测试）
  - 里程碑状态更新：
    - `docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`（第 6 节 `M-02` 标记为 `待审`）
- **执行的验证命令、退出码与证据位置**：
  - `moon test --target native ./src/core/external_process_coownership_and_settle_match_test.mbt ./src/runtime/external_process_coownership_guard_test.mbt ./src/async_computations/external_process_settle_host_match_test.mbt ./src/migration/v21_manifest_non_default_wbtest.mbt ./src/external_process_coownership_facade_test.mbt` -> 退出码 `0`（`11/11`）
  - `NODE_PATH="$PWD/node_modules" moon test --target js ...`（同上 5 个文件）-> 退出码 `0`（`11/11`）
  - `bash scripts/ci.sh`（在代码检查点 `95e5a02` 上全量执行）-> 退出码 `0`（耗时 `2m28s`：`moon fmt --check` 通过、`moon info` 零漂移零分叉、三目标 `--deny-warn` 通过、`wasm-gc ./src/core` `55/55`、`native` `559/559`、`js` `558/558`；`AXIOM_Q06_SNAPSHOT` 三项哈希 `v1=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf` 与基线逐字符一致）；完整日志见 `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-5/worker_m02_s2_ci.txt`，接口差异见 `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-5/mbti_diff.txt`。
- **进度量本步实测值与来源**：`剩余未闭合编号要求数(down)` 预计 `7 -> 6`（覆盖 `REQ-06`，待 Cycle 5 独立验收者复验并更新状态头；来源：`evidence/cycle-5/worker_m02_s2_ci.txt`）。
- **实际投入**：约 `24` 分钟（含编码、双库测试与全量 `bash scripts/ci.sh` `2m28s`）。
- **向主 agent 提过的问题与回答**：无。
- **下一步请求**：请 Cycle 5 独立验收者在检查点 `95e5a02` 上核验 `M-02-S2` 与 `M-02`（`待审`），若通过则闭合 `M-02` 并将 `next-step` 推进至 `M-03-S1`。
