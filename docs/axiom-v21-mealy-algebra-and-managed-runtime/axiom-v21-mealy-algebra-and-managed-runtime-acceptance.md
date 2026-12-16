# 验收记录：Axiom v2.1 声明式准入、Mealy 状态机代数闭合与托管运行时（Q-02）

## 未闭合缺陷

Cycle 3 独立验收 `M-02-S1`（代码检查点 `423a9ee7c76b81db3428fed50aa29c4842d35812`）结论为 **`不接受`**（本步首次退回，不提请复评，由工作者局部返工闭合以下 2 张阻塞缺陷卡片）。里程碑 `M-02` 保持 `开放`，风险 `R-03` 保持 `开放`。

### 缺陷卡片 `DEF-01`（阻塞 · `REQ-04`）

- **现象**：当同一 `RecordStateMachineSpec` 对同一触发事件声明了来自不同源状态的多条转移（例如 `T1: running -> escalated [host_match: priority >= 10]` 与 `T2: retrying -> escalated [host_match: None]`），宿主记录处于 `running` 且不满足 `T1` 的 `host_match`（`priority = 1`）时，派发触发事件没有返回 `Skip`（不转移），反而抛出 `RuntimeError::ConcurrencyConflict(StateCasMismatch, "expected one of [retrying], actual 'running'")` 并回滚事务。
- **证据**：在干净克隆 `423a9ee` 上运行独立复现测试 `VERIFIER REPRO: host_match unsatisfied on current state must Skip even when another state has matching event transfer`（`moon test --target native`）稳定失败：`failed: fluxionlab/axiom/runtime.RuntimeError.ConcurrencyConflict`（`REPRO_EXIT=2`）；代码位置：`src/computations/record_state_machine.mbt:978-1035`；详见 `evidence/cycle-3/verifier_c3_report.txt`。
- **根因机制与模块**：`状态模型缺维度` · `src/computations`（先对全体 `event_matched_transfers` 过滤 `host_match` 得 `guard_matched_transfers`，再在 `guard_matched_transfers` 中匹配 `cur_state`，混淆了“当前源状态存在事件转移但全部未满足 `host_match`（应 `Skip`）”与“当前源状态对该事件无任何合法转移而其他状态满足 `host_match`（应 `StateCasMismatch`）”两个状态维度）。
- **能否在任务基线上复现**：否（`host_match` 为本步 `M-02-S1` 新增能力）。
- **逃逸证明**：在修复前提交 `423a9ee` 上运行工作者声称通过的 `moon test --target native ./src/computations`（含 `v21_mealy_rsm_and_atomic_init_test.mbt`）全绿通过；原因是测试中 `"escalate"` 事件仅配置了单条来自 `"running"` 的转移，缺失“多源状态共享同一触发事件且当前态 `host_match` 不满足而他态 `host_match` 满足”的组合场景。
- **逃逸类别**：**B 用例不足**（转移匹配状态维度漏分 + 缺多状态共享事件与 `host_match` 组合用例）。
- **同类普查**：覆盖 `RecordStateMachineHandle::apply_event` 全部 5 种事件匹配分支组合（① 当前态匹配且 `host_match` 唯一 `next` -> 转移；② 当前态匹配且 `host_match` 命中多个不同 `next` -> `ComputationFailed` 歧义；③ 当前态存在至少 1 条 `source_states().contains(cur_state)` 的事件转移但全部 `host_match` 为 `false` -> `Skip`；④ 当前态不在任何事件转移的 `source_states()` 中且存在他态转移满足 `host_match` -> `StateCasMismatch`；⑤ 全体事件转移均不满足 `host_match` -> `Skip`）；旧单列 `StateMachine` 无 `host_match`，不受影响。
- **补救**：修复 `src/computations/record_state_machine.mbt` 的转移匹配判定，并补充 SQLite + PostgreSQL、`native` + `js` 回归测试覆盖上述全部 5 种分支组合。
- **阻塞判断与依据**：**阻塞（范围内）** — 直接违反 `REQ-04` 与 Cycle 2「下一步要达成的结果」（以 `source_states().contains(current_state)` 与 `host_match` 合取判定可触发转移且不满足 `host_match` 不转移），且缺陷位于本步修改的产品代码中（概念 8）。

### 缺陷卡片 `DEF-02`（阻塞 · `REQ-05`）

- **现象**：在实体或关系上声明 `RecordStateMachineSpec` 并将 `state_property`（所有可达初始态均无自定义 `compute_value_name`）与 `version_property` 声明为 `nullable=false` 时，数据库层实际生成的 `CREATE TABLE` DDL **没有生成 `NOT NULL` 约束**（SQLite `PRAGMA table_info("NnOrder")` 实测 `status` `notnull=0`、`ver` `notnull=0`，普通事实列 `amount` `notnull=1`）。独立负向变异 M3 禁用 `rsm_init.mbt` 的初态写入后，SQLite 毫无报错地向 `InitOrder.status` 插入了 `NULL`。
- **证据**：
  1. 在干净克隆 `423a9ee` 上运行独立复现测试 `VERIFIER REPRO D2` 实测 `PRAGMA_NOTNULL status=0 ver=0 amount=1`，失败 `RSM state_property declared nullable=false must have NOT NULL in DB DDL`（`REPRO_D2_EXIT=2`）；
  2. 独立负向变异 M3（禁用 `src/runtime/rsm_init.mbt:654` 写入 `state_property`）未触发任何 DB `NOT NULL` 约束报错，仅在后续应用断言失败（`Some(Null) != Some(Text("vip_review"))`）；
  3. 代码位置：`src/storage/table_map.mbt:296`（`nullable: prop.nullable || is_derived`）、`:360`（普通实体）、`:643`（关系连接表）及 `:1438-1449` / `:2056-2084` / `:2233`（`MergedEntity` / `MergedRelation`）；详见 `evidence/cycle-3/verifier_c3_report.txt`。
- **根因机制与模块**：`多副本漂移` · `跨模块`（`src/runtime/rsm_init.mbt` 已实现插入即原子物化，但 `src/storage/table_map.mbt` 仍沿用“所有 `derived_field_set` 字段一律强制 `nullable=true`”的旧假设，导致运行时插入物化契约与存储 DDL 映射层可空性判定漂移）。
- **能否在任务基线上复现**：基线无插入即物化，强制 `is_derived -> nullable=true` 为基线既有权宜逻辑；但 `REQ-05` 明确要求本步交付“使 DB 列可声明 `NOT NULL`”，违反本任务必达要求（概念 8 + 探索边界）。
- **逃逸证明**：在 `423a9ee` 上运行工作者全部测试（含 `v21_mealy_rsm_and_atomic_init_test.mbt` 与 `v21_mealy_rsm_facade_test.mbt`）全绿，原因是测试仅在 `@core.Property` 上声明了 `nullable=false`，未对真实数据库列元数据（SQLite `PRAGMA table_info` / PostgreSQL `information_schema.columns`）或原始 SQL `INSERT NULL` 负控进行验证。
- **逃逸类别**：**A 验证体系缺陷**（验证仅检查声明而未核对真实生效的 DB `NOT NULL` DDL 与数据库层 `NULL` 拒收行为）+ `src/storage/table_map.mbt` 漏同步。
- **同类普查**：覆盖 `src/storage/table_map.mbt` 中全部基于 `derived_field_set` / `is_derived` 放宽 `nullable` 的 4 类对象：普通物理实体、关系连接表、`MergedEntity` 物理列与 `required_properties`、`MergedRelation` 物理列与 `required_properties`；仅对满足插入即原子物化条件的 RSM `state_property`（非 `fence_property`、归属绑定目标且 `initial_state` 及全部 `initial_state_rules` 目标态均无 `compute_value_name`）与 `version_property`（非 `fence_property` 且归属绑定目标）尊重 `prop.nullable == false` 生成真实 DB `NOT NULL`，其余派生列与带自定义 `compute_value_name` 的初态列继续保持物理可空，确保既有单测与迁移零退化。
- **补救**：修复 `src/storage/table_map.mbt` 对上述插入即物化 RSM 列的 `NOT NULL` DDL 映射，补足 SQLite（`PRAGMA table_info` + 原始 SQL `INSERT NULL` 负控）与 PostgreSQL（`information_schema.columns` + 原始 SQL `INSERT NULL` 负控）双库双目标断言，并复跑全量既有 RSM 与 `src/migration` 测试确认风险 `R-03` 零回归。
- **阻塞判断与依据**：**阻塞（范围内）** — 直接违反 `REQ-05`（“使 DB 列可声明 `NOT NULL`”）、`D-05` 与 Cycle 2「下一步要达成的结果」（概念 8；区分声明与实际生效的行为）。

### 局部保留说明（已核验通过，返工期无需重做）

- `src/core/`：`BoolExp::FieldRef` 全仓静态闭合与三目标 `--deny-warn`、`RecordStateTransferSpec`（`from_states` / `host_match`）与 `RecordStateMachineSpec`（`initial_state_rules`）编译校验、Pass 3 / Pass 5 与 Theorem 2 依赖提取已核验通过；
- `src/migration/`：`FieldRef`、`from_states`、`host_match`、`initial_state_rules` 非默认 Manifest 编码与 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移已核验通过（Mutation M4 精准击杀）；
- `src/runtime/rsm_init.mbt`、`controller.mbt`、`business_transaction.mbt`、`admission_snapshot.mbt` 及 `src/async_computations/`：`materialize_rsm_initial_fields(_batch)` 全入口接线、CAS 实际命中源态（Mutation M1 精准击杀）与 PG 多源并发自环锁已核验通过。
- 局部返工仅聚焦闭合 `DEF-01` 与 `DEF-02` 及补充对应回归与双库元数据/原始 `INSERT NULL` 负控，并重跑受影响自动化回归道防止退化。

## 根因与范围

- 基线提交：`d7c99f55754c75939ce1340fa59e6b94f6423883`（`bash scripts/ci.sh` 全绿：`wasm-gc` `48/48`、`native` `531/531`、`js` `530/530`）。
- 已完成里程碑：`M-01`（`已完成`，`REQ-01..REQ-03`，见 Cycle 1/2 验收报告 `evidence/cycle-1/verifier_c1_report.txt`、`evidence/cycle-2/verifier_c2_report.txt`）。
- 本圈（Cycle 3）针对 `M-02-S1` 检查点 `423a9ee` 检出 2 项首次出现的阻塞实现缺陷（非复发）：
  1. `DEF-01`（`状态模型缺维度` · `src/computations`，逃逸类别 **B 用例不足**）：多状态共享同一触发事件时，`host_match` 先于 `cur_state` 过滤导致当前态 `host_match` 不满足时误报 `StateCasMismatch`。
  2. `DEF-02`（`多副本漂移` · `跨模块`，逃逸类别 **A 验证体系缺陷**）：`src/storage/table_map.mbt` 仍将所有派生列无差别强制为 `nullable=true`，导致 RSM `state_property`/`version_property` 声明 `nullable=false` 后数据库 DDL 未真实生成 `NOT NULL`，且测试未核验物理列元数据与数据库层 `NULL` 拒收。
- 两项缺陷均直接违反 `REQ-04` / `REQ-05` 核心不变量且位于本步新建/修改产品能力范围之内（概念 8），判定阻塞 `M-02-S1` 闭合；两项均为 `M-02-S1` 首次退回，按「何时复评」直接交工作者局部返工，不提请复评。

## 下一步要达成的结果

- **目标步**：`M-02-S1`（局部返工闭合 `DEF-01` 与 `DEF-02`，并完成 `R-03` 实证；`M-02` 保持 `开放`，仍不越界改动 `REQ-06`/`M-03`）。
- **必须成立的不变量与完成条件**：
  1. **闭合 `DEF-01`（`REQ-04` 多状态共享事件与 `host_match` 完整语义）**：
     - 对同一 `RecordStateMachineSpec` 与同一触发事件，按以下完整真值表判定结果：
       - 当宿主当前态 `cur_state` 存在至少 1 条 `source_states().contains(cur_state)` 且 `host_match` 为真的事件匹配转移时：若所有命中转移具有唯一 `next` 则执行原子 CAS 转移；若存在多个不同 `next` 则报 `ComputationFailed` 歧义错误；
       - 当 `cur_state` 存在至少 1 条 `source_states().contains(cur_state)` 的事件匹配转移、但其中全部转移的 `host_match` 均求值为 `false` 时：无论是否存在来自**其他源状态**且 `host_match` 为真（或无 `host_match`）的同事件转移，均必须返回 `Skip`（零写入、零版本递增、不抛出 `StateCasMismatch`）；
       - 当 `cur_state` 不属于任何事件匹配转移的 `source_states()`，且至少存在 1 条他态事件匹配转移满足 `host_match` 时：仍按 `CasConflictPolicy` 抛出 `StateCasMismatch`（或 `Ignore`）；当全体事件匹配转移均不满足 `host_match` 时返回 `Skip`。
     - 新增 SQLite + PostgreSQL（`127.0.0.1:55439`）、`native` + `js` 回归测试，证明修复前复现场景（`running -> escalated [priority >= 10]` 与 `retrying -> escalated [unconditional]` 共享事件，`running` 且 `priority=1` 必 `Skip`；非法态 `completed` 仍报 `StateCasMismatch`）先红后绿。
  2. **闭合 `DEF-02`（`REQ-05` 物理 DB `NOT NULL` 真实生效与全量兼容）**：
     - 当宿主（覆盖普通实体、关系连接表及 Merged 实体/关系）将满足插入即原子物化条件的 RSM `state_property`（归属绑定目标、非 `fence_property`，且 `initial_state` 及全部 `initial_state_rules` 目标态均无 `compute_value_name`）或 `version_property`（归属绑定目标且非 `fence_property`）声明为 `nullable=false` 时，数据库层 `CREATE TABLE` DDL **必须真实生成 `NOT NULL` 约束**；
     - 其他派生列（聚合/Lookup/普通 `owned_properties`、`fence_property`、含自定义 `compute_value_name` 初态的 `state_property`）继续保持物理可空，不破坏既有单测与迁移行为；
     - 新增 SQLite（`PRAGMA table_info` 断言 `notnull == 1` + 原始 SQL `INSERT` 缺省/`NULL` 触发 DB `NOT NULL` 约束报错）与 PostgreSQL（`information_schema.columns` 断言 `is_nullable == "NO"` + 原始 SQL `INSERT` `NULL` 触发 DB `NOT NULL` 约束报错）双库双目标（`native` + `js`）验证，同时证明 `Controller`/`ActionWriteContext`/`BusinessTransactionScope` 单插、批插与关系插入在真实 `NOT NULL` 列上全部原子成功。
  3. **风险 `R-03` 复验与零退化**：
     - 在真实 DB `NOT NULL` DDL 生效的前提下，于 SQLite + PostgreSQL、`native` + `js` 与 `src/core` `wasm-gc` 下完整通过受影响包（`src/core`、`src/storage`、`src/runtime`、`src/computations`、`src/async_computations`、`src/migration`、根包）全量测试，含全部既有 RSM 合约/模糊测试与 `src/migration` 全量测试，`moon fmt --check`、`moon info` 零漂移零分叉及 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；
     - 保持已核验通过的 `M-02-S1` 其余交付物无退化、零改动 `REQ-06`/`M-03`、不标 `M-02` 为 `待审`，提交干净检查点并推送至 `origin axiom-v21-mealy-algebra-and-managed-runtime`。
- **下一圈（Cycle 4）可二元判定的预期**：
  1. `DEF-01` 闭合：多状态共享同一触发事件且当前态 `host_match` 为假而他态 `host_match` 为真时在 SQLite + PostgreSQL、`native` + `js` 稳定 `Skip`（非法态仍报 `StateCasMismatch`），无任何回归。
  2. `DEF-02` 闭合：RSM `state_property` 与 `version_property` 声明 `nullable=false` 在 SQLite（`PRAGMA table_info` `notnull=1` + 原始 SQL `INSERT NULL` 被拒）与 PostgreSQL（`information_schema.columns` `is_nullable='NO'` + 原始 SQL `INSERT NULL` 被拒）上均证实真实 DB `NOT NULL` 生效，且普通实体、关系连接表与 Merged 场景均通过。
  3. 全部既有 RSM 合约/模糊测试、`src/migration` 全量测试、三目标 `--deny-warn`、`moon fmt --check`、`moon info` 零分叉与 `AXIOM_Q06_SNAPSHOT` 哈希零漂移 100% 全绿（具备退休 `R-03` 并闭合 `REQ-04`/`REQ-05` 的充分证据）。
- **预计投入**：工作者局部返工约 `12–18` 分钟，验收者局部续验约 `8–10` 分钟。

## 门禁

- **当前应红（完成本步返工应转绿）**：
  - `DEF-01` 复现用例：多状态共享同一触发事件且当前态 `host_match` 不满足而他态无 `host_match`（或满足）时必须 `Skip`（SQLite + PG，`native` + `js`）；
  - `DEF-02` 复现用例：RSM `state_property` 与 `version_property` 声明 `nullable=false` 时，SQLite `PRAGMA table_info` `notnull == 1`、PostgreSQL `information_schema.columns` `is_nullable == "NO"`，且原始 SQL `INSERT NULL` 被数据库 `NOT NULL` 约束拒绝（SQLite + PG，`native` + `js`）。
- **不得退化（完成本步须保持全绿）**：
  - `moon fmt --check`、`moon info` native/js 零漂移零分叉、`moon check --deny-warn`（`native` + `js` + `src/core wasm-gc`）；
  - `src/core`（`wasm-gc`/`native`/`js`）、`src/storage`、`src/runtime`、`src/computations`、`src/async_computations`、`src/migration`、根包（`native` + `js`）全量测试，含全部既有 RSM 合约/模糊测试、`src/migration` 全量测试与 `M-01`（`REQ-01..REQ-03`）回归；
  - `AXIOM_Q06_SNAPSHOT` 三项哈希与基线（`v1=3341b4f1...`、`v2=3979ad27...`、`diff=b7123ddb...`）逐字符一致。

## 工作者提案

- **目标步、返工阻塞条目与代码检查点提交**：`M-02-S1` 局部返工（闭合阻塞缺陷 **`DEF-01`**、**`DEF-02`** 及 `R-03` 复验），代码检查点提交 `1d8b71ca238ba45763a5982947745f851a593533`；里程碑 `M-02` 保持 `开放`（未改动 `REQ-06`/`M-03`，未篡改已局部保留通过部分）。
- **本次修改文件清单（共 8 个文件）**：
  - `DEF-01`（`REQ-04`）：`src/computations/record_state_machine.mbt`（按 `cur_state` 是否匹配 `source_states()` 先分区再求值 `host_match`，实现 5 分支完整真值表）。
  - `DEF-02`（`REQ-05`，含同类多副本定向扫查）：
    - `src/core/computation.mbt`（新增单一权威判定 `RecordStateMachineSpec::is_state_insert_materializable`）、`src/core/schema.mbt`（新增 `Schema::merged_record_owners` 与 `Schema::insert_materialized_rsm_fields`）、`src/core/pkg.generated.mbti`（`moon info` 自动生成）；
    - `src/storage/table_map.mbt`（从 `derived_field_set` 排除 `schema.insert_materialized_rsm_fields()`，统一覆盖普通实体、关系连接表、`MergedEntity` 与 `MergedRelation` 四类物理 DDL 与 `required_properties`）；
    - `src/runtime/rsm_init.mbt`（`collect_matching_rsm_bindings` 改用 `storage.schema.merged_record_owners` 消除多副本展开漂移）；
    - **同类定向扫查修复**：`src/migration/column_promotion.mbt`（全仓扫查 `is_computation_owned_property` 发现其在列可空性演进推导中存在第二份 `p.nullable || is_computation_owned_property(...)` 副本，已在 `migration_v2_modular_generative_fuzz` `takeoverRsmBackfill` 中触发 PG 迁移目录 vs 新建 twin 漂移；同步收敛为 `p.nullable || (attr.nullable && is_computation_owned_property(...))` 对齐 `EntityToTableMap` 单一事实源）。
  - 回归测试：`src/computations/v21_mealy_rsm_and_atomic_init_test.mbt`（新增 `DEF-01` 5 分支真值表双库测试、`DEF-02` 四类表物理元数据 `PRAGMA table_info`/`information_schema.columns` + 原始 SQL `INSERT NULL` 拒收双库测试，并在 `run_atomic_init_rules_case` 增补 `InitOrder`/`InitMembership` 真实 DB `NOT NULL` 断言）。
- **修复前后证据位置（`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-4/`）**：
  - 修复前红证据：`evidence/cycle-4/red_before_fix.txt`（`RED_EXIT=2`：`DEF-01` 失败于 `RuntimeError.ConcurrencyConflict`，`DEF-02` 失败于 `SQLite PRAGMA table_info(NnOrder.status) notnull mismatch`）；
  - `.mbti` 差异与双目标一致性：`evidence/cycle-4/mbti_diff.txt`（`MBTI_NATIVE_JS_PARITY=OK`）；
  - 修复后全量验证输出：`evidence/cycle-4/worker_m02_s1_c4_gates.txt`。
- **验证命令与退出码**：
  - `moon info --target native && moon info --target js` + `diff -u`：`exit 0`（零漂移零分叉）；
  - `moon fmt --check`：`exit 0`；
  - `moon check --deny-warn --target wasm-gc ./src/core` / `--target native` / `--target js`：`exit 0`（零警告）；
  - `moon test --target wasm-gc ./src/core`：`exit 0`（`53/53`）；
  - `moon test --target native`：`exit 0`（`550/550`，+2，含 `DEF-01`/`DEF-02`、全量 RSM 合约/模糊测试与 `migration_v2_modular_generative_fuzz` PG/SQLite fresh-twin 全绿）；
  - `NODE_PATH="$PWD/node_modules" moon test --target js`：`exit 0`（`549/549`，+2）；
  - `AXIOM_Q06_SNAPSHOT`（SQLite + PG，`native` + `js`）：`v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff_hash=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`（与基线逐字符一致）。
- **进度量本步观测与下一步建议**：
  - 本步自测进度量参考：`剩余未闭合编号要求数(down)` 预计 `9 -> 7`（`REQ-04`、`REQ-05`；待 Cycle 4 验收者局部续验判定，并评估退休风险 `R-03`）；
  - 建议下一步：`M-02-S2`（`REQ-06` + `M-02` 完整 `bash scripts/ci.sh` 待审门禁）。
- **实际投入与提问记录**：本轮返工活动墙钟约 `13` 分钟；未向主 agent 提问，未请求复评或换量。
