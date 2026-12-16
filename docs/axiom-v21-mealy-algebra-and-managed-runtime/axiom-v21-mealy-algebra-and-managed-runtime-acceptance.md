# 验收记录：Axiom v2.1 声明式准入、Mealy 状态机代数闭合与托管运行时（Q-02）

## 未闭合缺陷

- **当前未闭合阻塞缺陷数：`1`**（`DEF-03`）。
- Cycle 5 独立验收 `M-02-S2` 与 `M-02`（`待审`）（代码检查点 `95e5a025772a54b3a7186ff765fac3f0d2a0d6ec`）结论为 **`不接受`**；`M-02` 恢复为 `开放`，进度量维持 `7`（`12, 10, 9, 9, 7, 7`），`cycle` 推进至 `5/8`，`next-step` 维持 `M-02-S2`（首次退回，直接由工作者局部返工，不提请独立复评）。
- **已核验通过并局部保留的 `M-02-S2` 成果**（返工只需聚焦修复 `DEF-03` 及全量回归，无需重做）：
  - `ExternalProcessSpec` 新增 `co_owned_properties` 与 `settle_host_match` 字段及向后兼容构造器（`src/core/ports.mbt`）、Pass 3 活跃列纳入（M4 击杀）；
  - 单实体 `DerivedFieldGuard` 受控协同写正负控矩阵（`Public`/裸写/无守卫/弱守卫/`Or` 绕过/独占列/围栏列拒绝，`Protected` 带 `Eq`/`IsNull` 守卫放行；M1 击杀）；
  - `SettleOutcome::HostConditionUnsatisfied`、`settle_external_process` 与超时触发器 `settle_host_match` 零写库幂等跳过与正常结算（M2/M3 击杀）；
  - `MigrationManifest` 非默认编码（M5 击杀）与 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、根包 `@axiom` 门面重导出。
- 按缺陷卡片保留规则，以下保留当前里程碑 `M-02` 全部卡片（含已闭合 `DEF-01`、`DEF-02` 及新增阻塞 `DEF-03`）：

### 缺陷卡片 `DEF-03`（开放 · 阻塞 `REQ-06` / `M-02`）

- **现象**：当 `ExternalProcessSpec` 宿主或目标实体涉及 `MergedEntity` 与其具体成员实体跨层组合时，`Schema::compile`（Theorem 1）放行 4 类违反 `REQ-06` 独占性与纯 `DataBased` 禁止规则的 `co_owned_properties` 声明，并经 `DerivedFieldGuard::from_schema` 向下展开成员后在运行时允许 `Protected` 交互直接覆写受禁列；同时 `DerivedFieldGuard::from_schema` 在 `MergedEntity` 宿主场景下漏合并具体成员自身 `RecordStateMachineSpec.version_property` 作为守卫列：
  - **Case A**：具体成员实体有纯 `DataBased`（`Count`）派生列 `item_count`，`MergedEntity` 宿主 `ExternalProcessSpec` 声明 `co_owned_properties=["item_count"]` -> 编译通过且 `DerivedFieldGuard` 允许覆写 `ProbeSubJob.item_count`；
  - **Case B**：具体成员实体 `ExternalProcessSpec` 独占 `attempt_fence_property="fence_a"`，`MergedEntity` 宿主 `ExternalProcessSpec` 声明 `co_owned_properties=["fence_a"]` -> 编译通过且 `DerivedFieldGuard` 允许覆写 `ProbeSubJob.fence_a`；
  - **Case C**：`MergedEntity` 宿主 `ExternalProcessSpec` 独占 `attempt_fence_property="fence_a"`，具体成员实体 `ExternalProcessSpec` 声明 `co_owned_properties=["fence_a"]` -> 编译通过且 `DerivedFieldGuard` 允许覆写 `ProbeSubJob.fence_a`；
  - **Case D**：具体成员实体有非 RSM 独占派生列（`ScopedSequence` `seq_no`），`MergedEntity` 宿主 `ExternalProcessSpec` 声明 `co_owned_properties=["seq_no"]` -> 编译通过且 `DerivedFieldGuard` 允许覆写 `ProbeSubJob2.seq_no`；
  - **Case E（同源次级不一致）**：`MergedEntity` 宿主 `ExternalProcessSpec` 声明 `co_owned_properties=["result_url"]`，具体成员实体声明 RSM `version_property=Some("ver")` -> `DerivedFieldGuard::co_owned_guard_columns("ProbeSubJob2", "result_url")` 仅返回 `["fence_b"]`，漏掉具体成员自身 RSM `ver`。
- **证据**：Cycle 5 干净克隆（`95e5a02`）独立探针复现输出 `CASE_A_COMPILED=true GUARD_ALLOWED=true`、`CASE_B_COMPILED=true GUARD_ALLOWED=true`、`CASE_C_COMPILED=true GUARD_ALLOWED=true`、`CASE_D_COMPILED=true GUARD_ALLOWED=true`、`CASE_E_GUARD_COLS=fence_b`（详见 `evidence/cycle-5/verifier_c5_report.txt`）。
- **根因机制与模块**：`多副本漂移` · `跨模块`（`src/core/compile.mbt` 与 `src/core/schema.mbt` / `src/runtime/protocol.mbt` 对 `ExternalProcessSpec` 跨 `MergedEntity` 归属展开不对称）。
- **能否在任务基线上复现**：否（`co_owned_properties` 为本步 `95e5a02` 新增能力）。
- **逃逸证明**：在 `95e5a02` 上运行工作者声称通过的 5 份新增测试与完整 `bash scripts/ci.sh`（`wasm-gc 55/55`、`native 559/559`、`js 558/558`）均退出 `0`——**没有相关测试**（仅覆盖“DataBased 在 `MergedEntity`、EP 在具体成员”单向，缺失反向及双向 `attempt_fence_property` / `ScopedSequence` / RSM `version_property` 跨 `MergedEntity` 用例）。
- **逃逸类别**：**B 用例不足**（配合 `src/core/compile.mbt` 与 `src/runtime/protocol.mbt` 对 `MergedEntity` 展开口径统一）。
- **是否同因复发**：**非同因复发**（与 `DEF-02` 虽同属「`多副本漂移` · `跨模块`」大类标签，但 `DEF-02` 违反的是 RSM `NOT NULL` 物理 DDL 可空性规则、`table_map`/`column_promotion` 路径，而 `DEF-03` 违反的是 `REQ-06` Theorem 1 `ExternalProcessSpec` 跨 `MergedEntity` 独占围栏与 `DataBased` 禁止协同规则，具体规则与失效因果不同）。
- **同类普查**：核查 `enforce_theorem_1_unique_owners` 中 `ExternalProcessSpec` 与 `ComputationBinding` 的全部跨 `MergedEntity` 展开（`exclusive_fence_owners`、`data_based_owners`、`rsm_all_owners`、`port_owners`、`owner_map` 及 `co_owned_properties` 检查）以及 `DerivedFieldGuard::from_schema` 中按展开后实体收集 `co_owned_guard_cols` 与 `host_rsm_versions` 的一致性，确保正反两向（`MergedEntity` 宿主 vs 具体成员实体）均无漏检与语义漂移。
- **补救**：闭合上述跨 `MergedEntity` 全部双向编译校验与运行时守卫列收集，并补充覆盖 Case A/B/C/D/E（含双向 `attempt_fence_property`、双向 `DataBased`、`ScopedSequence` 独占列、以及 `MergedEntity` EP + 具体成员 RSM `version_property` 守卫）的 `wasm-gc`/双目标回归测试。
- **阻塞判断与依据**：**阻塞（范围内）**。直接违反 `REQ-06`、`D-06` 与 `M-02-S2` 完成条件 #1（`co_owned_properties` 绝不包含 `attempt_fence_property` 与纯 `DataBased` 派生列）与 #2（独占围栏与非协同派生列绝不放行），由本步新增代码造成，故阻塞 `M-02` 标为 `已完成`。

### 缺陷卡片 `DEF-01`（已闭合 · 原阻塞 `REQ-04`）

- **现象**：同一 `RecordStateMachineSpec` 对同一触发事件声明来自不同源状态的多条转移时，当前源状态存在转移但全部不满足 `host_match`、同时其他源状态存在满足 `host_match` 的转移时，误抛 `StateCasMismatch` 而非 `Skip`。
- **根因机制与模块**：`状态模型缺维度` · `src/computations`（逃逸类别：**B 用例不足**；非复发）。
- **闭合证据与修复提交**：提交 `1d8b71c`；Cycle 4 干净克隆 `bash scripts/ci.sh` 与负向变异 M1 精准击杀通过（`evidence/cycle-4/verifier_c4_report.txt`）。

### 缺陷卡片 `DEF-02`（已闭合 · 原阻塞 `REQ-05`）

- **现象**：实体、关系连接表、`MergedEntity`、`MergedRelation` 上声明插入即物化 RSM 的 `state_property`/`version_property` 为 `nullable=false` 时，物理 `CREATE TABLE` DDL 仍被强制放宽为可空。
- **根因机制与模块**：`多副本漂移` · `跨模块`（逃逸类别：**A 验证体系缺陷**；非复发）。
- **闭合证据与修复提交**：提交 `1d8b71c`；Cycle 4 干净克隆 `bash scripts/ci.sh`、Probe P1（10/10 精确 `NotNullViolation`）及负向变异 M2/M3/M4 精准击杀通过（`evidence/cycle-4/verifier_c4_report.txt`）。

## 根因与范围

- 基线提交：`d7c99f55754c75939ce1340fa59e6b94f6423883`（`bash scripts/ci.sh` 全绿：`wasm-gc 48/48`、`native 531/531`、`js 530/530`）。
- 已完成里程碑：`M-01`（`已完成`，`REQ-01..REQ-03`，`evidence/cycle-1/verifier_c1_report.txt`、`evidence/cycle-2/verifier_c2_report.txt`）。
- 当前里程碑：`M-02`（`开放`；`M-02-S1` 已在 Cycle 4 闭合 `REQ-04`、`REQ-05`、`DEF-01`、`DEF-02` 并退休 `R-03`；`M-02-S2` 在 Cycle 5 首次验收中检出阻塞缺陷 `DEF-03`，已局部保留其余通过成果并退回工作者局部返工，不提请独立复评）。
- 逃逸证明与阻塞依据：见 `DEF-03` 卡片与 `evidence/cycle-5/verifier_c5_report.txt`；本次未发现范围外缺陷。

## 下一步要达成的结果

- **目标步**：`M-02-S2` 局部返工（闭合阻塞缺陷 `DEF-03`，使 `REQ-06` 与契约 `C-02` 100% 闭合，完成 `M-02` 全量门禁并重新将 `M-02` 标为 `待审`；严禁越界改动 `REQ-07..REQ-10`/`M-03`，保持已核验通过的 `M-02-S2` 成果零退化）。
- **必须成立的不变量与完成条件**：
  1. **跨 `MergedEntity` 双向 Theorem 1 闭合（闭合 `DEF-03` Case A/B/C/D）**：
     - 无论 `ExternalProcessSpec` 声明在 `MergedEntity` 宿主还是具体成员实体上，其 `attempt_fence_property` 在自身及所有展开的具体成员实体上保持绝对独占，绝不能被同一或另一 `ExternalProcessSpec`（无论声明在 `MergedEntity` 还是具体成员上，也无论声明顺序）通过 `co_owned_properties` 覆盖；
     - 无论纯 `DataBased` 派生列（如 `Count`/`Lookup` 等）声明在 `MergedEntity` 还是具体成员实体上，任何覆盖该成员的 `ExternalProcessSpec.co_owned_properties`（无论宿主是 `MergedEntity` 还是具体成员）均必须在 `Schema::compile` 期明确拒绝；
     - 无论非 RSM / 非端口独占派生列（如 `ScopedSequence` 等）声明在 `MergedEntity` 还是具体成员实体上，任何覆盖该成员的 `ExternalProcessSpec.co_owned_properties` 均必须在 `Schema::compile` 期以 `DuplicateDerivedOwner` 明确拒绝；
     - 合法的 `MergedEntity` / 具体成员 RSM + `ExternalProcessSpec` 协同写（含 `state_property` 与普通 `co_owned_properties`）仍可正常编译通过。
  2. **跨 `MergedEntity` `DerivedFieldGuard` 守卫列对称性（闭合 `DEF-03` Case E）**：
     - 当 `ExternalProcessSpec` 声明在 `MergedEntity` 宿主且 `co_owned_properties` 非空、其具体成员实体声明有 `RecordStateMachineSpec(version_property=Some(vp))` 时，`DerivedFieldGuard::co_owned_guard_columns(concrete_member, co_prop)` 必须同时包含 `ep.attempt_fence_property` 与该具体成员上的 `vp`，并允许 `Protected` 交互凭该具体成员的 `vp` 等值守卫安全更新 `co_prop`（且无守卫/`Public`/裸写仍严格拒绝）。
  3. **先红后绿回归验证、全量门禁与里程碑待审**：
     - 新增覆盖 Case A/B/C/D/E 的先红后绿回归测试（在修复前证明上述用例失败，修复后在 `src/core` `wasm-gc` 与 `native`/`js` 双目标全绿），并遵守专业术语规范；
     - 完整运行一次 `bash scripts/ci.sh` 全绿（`moon fmt --check`、`moon info` 零漂移零分叉、三目标 `--deny-warn`、`wasm-gc` + `native` + `js` 全部测试零删减通过、`AXIOM_Q06_SNAPSHOT` 三项哈希与基线逐字符一致）；
     - 将设计文档第 6 节 `M-02` 重新标为 `待审`，提交干净检查点并推送至 `origin axiom-v21-mealy-algebra-and-managed-runtime`。
- **下一圈（Cycle 6）可二元判定的预期**：
  1. `DEF-03`（Case A/B/C/D 编译期双向拒绝与 Case E `DerivedFieldGuard` 具体成员 RSM `version_property` 守卫对称）在 `src/core` `wasm-gc`、`native` 与 `js` 100% 通过，且独立变异破坏展开逻辑可被回归测试精准击杀。
  2. 完整 `bash scripts/ci.sh` 在干净克隆上退出 `0`（`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、`.mbti` 零分叉、既有测试零删减），`M-02` 具备标为 `已完成` 的充分证据。
- **预计投入**：工作者局部返工约 `10–15` 分钟，验收者局部续验约 `8–10` 分钟。

## 门禁

- **当前应红（完成本步返工应转绿）**：
  - `DEF-03` Case A/B/C/D：`MergedEntity` 宿主与具体成员双向 `ExternalProcessSpec.co_owned_properties` 尝试纳入 `DataBased` 派生列、独占 `attempt_fence_property`、或非 RSM 独占 `ScopedSequence` 列时 `Schema::compile` 必须明确报错拒绝；
  - `DEF-03` Case E：`MergedEntity` 宿主 `ExternalProcessSpec.co_owned_properties` 在带有 RSM `version_property` 的具体成员实体上，`DerivedFieldGuard::co_owned_guard_columns` 与 `check_action_update` 必须同时识别 `attempt_fence_property` 与该具体成员的 `version_property`。
- **不得退化（完成本步返工须保持全绿）**：
  - 完整 `bash scripts/ci.sh`（`moon fmt --check`、`moon info` native/js 零漂移零分叉、`moon check --deny-warn` native+js+`src/core wasm-gc`、`src/core` `wasm-gc` 全部测试、全仓 `native` 与 `js` 全部测试）；
  - `AXIOM_Q06_SNAPSHOT` 三项哈希与基线（`v1=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）逐字符一致；
  - `M-01`（`REQ-01..REQ-03`）、`M-02-S1`（`REQ-04`、`REQ-05`、`DEF-01`、`DEF-02`、`R-03`）及 `M-02-S2` 已核验通过的全部 `REQ-06` 正负控测试（含 M1–M5 判别力）全量零退化。

## 工作者提案

- **步编号与代码检查点提交**：`M-02-S2`（局部返工 #1）/ `fba595009d9fc3dd140001a252317460bbdee3c3`（`fix(core,runtime): close bidirectional MergedEntity Theorem 1 ownership and member RSM version guard symmetry for ExternalProcess co_owned_properties`）
- **本次修复的阻塞缺陷条目与同类普查**：
  - 阻塞缺陷：`DEF-03`（Case A/B/C/D/E）。
  - 定向同类扫查：通盘核查 `src/core/compile.mbt` 中 `enforce_theorem_1_unique_owners` 的全部跨 `MergedEntity` 展开路径（Step 2 `ComputationBinding` 的 `expanded_binding_owners` / `data_based_owners` / `rsm_state_owners` / `rsm_all_owners`、Step 3a `ExternalProcessSpec.attempt_fence_property` 的 `exclusive_fence_owners`、Step 3b `state_property` / `on_*` / `co_owned_properties`、以及 Step 4 `ScheduledTriggerSpec.on_due_patches`），全部统一沿 `schema.merged_record_owners(...)` 展开；同时核查 `src/runtime/protocol.mbt` 中 `DerivedFieldGuard::from_schema` 针对 `ExternalProcessSpec.co_owned_properties` 按展开后每个具体 `owner` 单独合并其同宿主 RSM `version_property`（既补齐具体成员自身 RSM 版本列，又不向无 RSM 的兄弟成员泄漏）。
  - 保留已锁定成果：未改动 `src/core/ports.mbt`、`src/core/compiler_passes.mbt`、`src/async_computations/`、`src/migration/`、`src/facade.mbt` 及 `.mbti` 公共接口，零触碰 `M-03`（`REQ-07..REQ-10`）。
- **本步修改文件清单**：
  - `src/core/compile.mbt`（`enforce_theorem_1_unique_owners` 双向 `MergedEntity` 展开闭合）
  - `src/runtime/protocol.mbt`（`DerivedFieldGuard::from_schema` 按展开后的每个 `owner` 合并 `attempt_fence_property` + 宿主与成员 RSM `version_property`）
  - `src/core/external_process_coownership_and_settle_match_test.mbt`（新增跨 `MergedEntity` 双向 Theorem 1 回归测试，覆盖 Case A `Count`/`Lookup`、Case B/C 双向且双顺序 `attempt_fence_property`、Case D 正反向 `ScopedSequence`、2 层嵌套 `MergedEntity` 及合法正反向 RSM + EP 协同写）
  - `src/runtime/external_process_coownership_guard_test.mbt`（新增 SQLite + PostgreSQL 跨 `MergedEntity` EP + 具体成员 RSM `version_property` 守卫对称性与兄弟隔离回归测试，覆盖 Case E 正负控）
  - `docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`（第 6 节 `M-02` 重新标为 `待审`）
- **修复前后证据与执行的验证命令、退出码**：
  - 修复前红证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-6/red_before_fix.txt`（未修前 `wasm-gc` `CORE_EXIT=2`、`native` `RUNTIME_EXIT=2` 均在新增目标断言精准失败）
  - 修复后定向回归：
    - `moon test --target wasm-gc ./src/core/external_process_coownership_and_settle_match_test.mbt` -> 退出码 `0`（`3/3`）
    - `moon test --target native ./src/core/external_process_coownership_and_settle_match_test.mbt ./src/runtime/external_process_coownership_guard_test.mbt` -> 退出码 `0`（`7/7`）
    - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/core/external_process_coownership_and_settle_match_test.mbt ./src/runtime/external_process_coownership_guard_test.mbt` -> 退出码 `0`（`7/7`）
  - 修复后全量门禁：`bash scripts/ci.sh`（于代码检查点 `fba5950`）-> 退出码 `0`（耗时 `2m29s`：`moon fmt --check` 通过、`moon info` 零漂移零分叉、三目标 `--deny-warn` 通过、`wasm-gc ./src/core 56/56`、`native 562/562`、`js 561/561`、`AXIOM_Q06_SNAPSHOT` 三项哈希 `v1=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf` 与基线逐字符一致）；完整日志见 `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-6/worker_m02_s2_c6_ci.txt`。
- **进度量本步实测值与来源**：`剩余未闭合编号要求数(down)` 预计 `7 -> 6`（闭合 `DEF-03` 与 `REQ-06`，待 Cycle 6 独立验收者复验更新状态头；来源：`evidence/cycle-6/worker_m02_s2_c6_ci.txt`）。
- **实际投入**：约 `7` 分钟（含先红后绿测试、定向同类修复与全量 `bash scripts/ci.sh` `2m29s`）。
- **向主 agent 提过的问题与回答**：无。
- **下一步请求**：请 Cycle 6 独立验收者在检查点 `fba5950` 上局部续验 `DEF-03` 闭合与 `M-02`（`待审`），若通过则将 `M-02` 标为 `已完成` 并将 `next-step` 推进至 `M-03-S1`。
