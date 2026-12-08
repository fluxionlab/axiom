# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

无（当前里程碑 `M-01` 既有阻塞缺陷 `DEF-C1-01` 与 `DEF-C1-02` 均已于 Cycle 2 经提交 `a75a73886a226d02eb316c11e29aa620d3b68f74` 干净克隆独立复验闭合）。

## 根因与范围

### 当前里程碑（`M-01`）已闭合缺陷卡片存档

#### `DEF-C1-01`（已于 Cycle 2 闭合 · 曾阻塞 · 实现缺陷）：PostgreSQL `PartialUnique` 目录谓词对账误报不匹配且括号剥离引发布尔优先级碰撞
- **现象与闭验证据**：Cycle 1 实测 PG `PartialUnique` 使用 `In`/`NotIn`/`Contains`/`StartsWith`/`EndsWith` 时报 `ConstraintMismatch::Different`（`PG_VIOLS=3`），且无条件剥离括号导致 `(a = 1 AND b = 2) OR c = 3` 与 `a = 1 AND (b = 2 OR c = 3)` 碰撞。Cycle 2 在 `a75a738` 干净克隆上复验：`[Q07-C1-A1]` 覆盖 SQLite 全合法 `MatchOp` 与 PG 全 `MatchOp`（含 `In`/`NotIn`/`Contains`/`StartsWith`/`EndsWith`）及 5 类漂移断言在 `native` 与 `js` 均通过；验收者额外对抗探针覆盖右结合 `And`/`Or`、负整/浮点 `In`、`Bool` `Eq`/`Ne`、`NOT` 原子、混合大小写列名 `orderStatus`、`BoolExp::True`/`NotIn([])`、特殊转义 `Contains("100%_a\\b'c")` 与 `NonNullConstraint`，在 SQLite 与真实 PG 均 `0` 违规（`evidence/cycle-2/verifier_clean_clone.log`）。
- **根因机制与模块**：`上游契约不符` · `src/migration`（`src/migration/catalog.mbt`）。
- **能否在任务基线上复现**：否（`M-01 Step 1.1` 新建引入）。
- **逃逸证明与逃逸类别**：Cycle 1 `Q07-C1-A1` 仅用单个 `MatchOp::Eq` 构造 `PartialUnique` → **B 用例不足**；已按 `compile_constraint_bool_exp` 权威操作集补齐正负向用例并通过坏真值自查（`evidence/cycle-2/bad_truth_def_c1_self_check.log`）。
- **同类普查与复现判断**：已遍历 `src/storage/schema_dialect.mbt` 全部 13 种 `MatchOp` 与 `And`/`Or`/`Not` 组合并在 SQLite 与 PG 实测；首次出现，无结构性复现。

#### `DEF-C1-02`（已于 Cycle 2 闭合 · 曾阻塞 · 实现缺陷）：`StateMachine` 多条同 `(current, next, trigger_record)` 转移的 `function_signature` 与 `model_hash` 顺序敏感且覆写丢失回调名
- **现象与闭验证据**：Cycle 1 实测共享 `(current, next, trigger_record)` 的多条转移逆序后 `model_hash` 不同且 `function_signature` 丢失回调。Cycle 2 在 `a75a738` 干净克隆上复验：`src/migration/manifest.mbt` 改用按全 8 字段规范 JSON 排序的无碰撞数组 `state_callbacks`/`transfer_callbacks`，`[Q07-C1-M1]` 覆盖 3 转移全排列顺序无关与前/中/后任一 `compute_target_name` 变更必触发 `function_signature` 与 `model_hash` 变化，在 `native` 与 `js` 双后端均通过且坏真值自查精准变红（`evidence/cycle-2/verifier_clean_clone.log`、`evidence/cycle-2/bad_truth_def_c1_self_check.log`）。
- **根因机制与模块**：`跨边界丢字段` · `src/migration`（`src/migration/manifest.mbt`）。
- **能否在任务基线上复现**：否（`M-01 Step 1.1` 新建引入）。
- **逃逸证明与逃逸类别**：Cycle 1 `Q07-C1-M1` 仅测单转移 `StateMachine` → **B 用例不足**；已补齐多条同三元组转移顺序无关与逐条回调变更敏感性断言。
- **同类普查与复现判断**：已复核 `manifest.mbt` 全部集合排序与签名构造，无其他同类非唯一键覆写；首次出现，无结构性复现。

### 已验收通过成果（`M-01 Step 1.1` 全部达成，不得退化）
- `src/runtime/` 纯增量向后兼容钩子/访问器（`runtimeMbtiCompat.removedCount = 0`）与 `_isDeleted_` 硬删除运行时契约（`src/runtime` `15/15` 双后端零回归）；
- `src/migration/` 规范 `_MigrationManifest_` & 纯 MoonBit SHA-256 `modelHash`（`Q07-C1-M1`）与 `setup` 兼容验收、声明式只读兼容、双库实时目录超集检查（`Q07-C1-A1`）。

## 下一步要达成的结果

- **当前步**：`M-01 Step 1.2`（完成 `M-01` 剩余两项契约单元 `Q07-C1-D1`、`Q07-C1-D2` 并标 `M-01` `待审`；里程碑 `M-01` 当前状态：`开放`，退休风险：`R-04`）
- **要成立的不变量与输入范围（对应 `REQ-03`, `D-04`, `Q07-C1-D1`, `Q07-C1-D2`）**：
  1. **两阶段 `generate_migration_diff`（含 `dry_run` 预演）与兼容性分类不变量（`Q07-C1-D1`）**：
     - 输入范围：覆盖 SQLite 与真实 PostgreSQL 双方言上任意从 `v1`（已持久化 `_MigrationManifest_` + 实时数据库状态/目录）到 `v2`（目标 `Schema`）的演进：新增/移除/变更实体、属性（含默认值、可空性、类型与自定义 `PropertyType`）、关系（含基数、从属级联与内联外键/连接表物理布局）、`RealDictionary`、托管约束（`Unique`/`PartialUnique`/`Entity.identity`/`NonNull` 含同物理名改定义与移除）、`Filtered*`/`Merged*` 视图、以及全部 12 类同步/异步 `Computation`；
     - 不可变与确定性：产出的 `MigrationDiff` 必须包含确定性 `from_model_hash`、`to_model_hash`、`diff_hash`、`changes`、`required_decisions`、`blocking_changes`、`compatibility`（含 `provisional` 与结合审批后的最终 `classify_migration_compatibility` 单跳兼容分类）与 `summary`，相同 `(v1, v2, db_state)` 在 `native` 与 `js` 双后端上产出逐字段等价的 `diff_hash` 与决策需求集；
     - 阻塞错误精确分类：不兼容物理布局变更（列类型变更、内联外键 ↔ 连接表物理布局迁移、非空事实表删除）必须识别并抛出 `PhysicalLayoutChange`；不可重建事件计算缺失重建处理器必须识别并抛出 `UnrebuildableComputation`；异步迁移计算缺失完成处理器必须识别并抛出 `AsyncMigrationComputation`；未批准或越界的破坏性删除范围必须识别并抛出 `DestructiveComputedOutput`；无清单且存在既有数据表/行时必须抛出 `MigrationBaseline`。
  2. **`validate_approved_diff` 强校验不变量（`Q07-C1-D1`）**：
     - 必须拒绝缺失审批、`from_model_hash` 与当前数据库清单不匹配（过期 diff）、`to_model_hash` 与当前目标模型不匹配（目标漂移）、`diff_hash` 被篡改、缺失任一必选决策、多余/不合法决策、以及约束移除审阅的实时目录物理定义指纹漂移（抛出具名错误而非静默放行）。
  3. **全部专项差异与决策契约不变量（`Q07-C1-D2`）**：
     - **`computation-takeover`**：覆盖 `property`、`entity`、`relation` 三类作用域的事实到计算接管；diff 必须采集并要求审阅存量记录数，校验期存量计数漂移或缺失接管决策必须拒绝；
     - **`empty-fact-record-removal`**：仅当独占事实表当前存量行数为 `0` 时允许生成该决策并放行审批，非空事实表移除一律按 `PhysicalLayoutChange` 阻塞；
     - **`scoped-sequence-seed` 与 `scoped-sequence-no-seed`**：新增或作用域变更的 `ScopedSequence` 按宿主存量计数区分要求 `seed`（`max` / `replace`）或 `no-seed` 决策；校验期存量与决策前提不符时必须拒绝；
     - **`state-graph-mapping`**：`StateMachine` 节点移除、新增或初始态变更时，审批映射的键集合必须恰好等于全部 `removed_state_names`（缺键或多余键均拒绝），每个映射值必须属于 `next_node_names` 或 `None`（映射到新初始态）；
     - **自定义 `PropertyType` 扩展迁移**：自定义类型新增、方言列类型变更、参数/编解码配置变更在 SQLite 与真实 PG 上必须正确产差异、区分兼容/不兼容物理布局并受 `validate_approved_diff` 保护。
  4. **收口 `M-01` 并满足量反映不了的完成条件**：
     - 退休 `R-04`：全部 12 类 `ComputationSpec` 清单签名、双库 `setup` 超集校验与两阶段 diff/审批规划均在 SQLite 与真实 PG 双后端闭环；
     - `src/runtime/pkg.generated.mbti` 相对基线保持 `removedCount = 0`；
     - 写目录边界严守 `REQ-08`（零越界修改），零 PG 孤儿库；
     - 交付前执行坏真值自查（至少针对 `validate_approved_diff` 过期哈希/缺决策/约束指纹漂移、或 `StateMachine` 映射缺键校验做坏真值注入，在 `native` 与 `js` 双后端必红、还原后全绿并留证）。
- **判定标准与完成条件**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`（`failedCount = 0`, `unknownCount = 0`, `runtimeMbtiCompat.removedCount = 0`, `writeBoundary.violations = []`, `orphanDbsForWorktree = []`）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`Q07-C1-M1`, `Q07-C1-A1`, `Q07-C1-D1`, `Q07-C1-D2` `4/4` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 全绿，`unknownCount = 0`）；
  - 因本步准备标 `M-01` 为 `待审`，必须完整运行一次全量 `bash scripts/ci.sh` 且退出码 `0`；
  - 产出代码检查点提交与 `evidence/cycle-3/` 证据输出（含坏真值自查日志），在设计文档把 `M-01` 标为 `待审`（不标 `已完成`），并在本文末尾填写「工作者提案」。
- **下一圈可二元判定的预期（`cycle 3`）**：
  1. 在最新代码提交的干净克隆上，`check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`4/4` 单元 `Q07-C1-M1`/`A1`/`D1`/`D2` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 全通过，`unknownCount = 0`，`progress: 2 -> 4`）；
  2. `check_q07_gates.mjs .` 退出码 `0`（`12/12` 通过、`0` 失败、`0` 未知、`runtimeMbtiCompat.removedCount = 0`、`writeBoundary.violations = []`、`orphanDbsForWorktree = []`）；
  3. 完整 `bash scripts/ci.sh` 在干净克隆上退出码 `0`（`wasm-gc`、`native`、`js` 全量包零警告零漂移零回归），且独立对抗性审查无阻塞实现缺陷，可确认 `M-01` `已完成` 并退休 `R-04`。
- **预计投入**：工作者活动墙钟 `20–28 分钟`；独立验收者活动墙钟 `8–12 分钟`。

## 门禁

- **当前应红（完成 `M-01 Step 1.2` 后应全绿）**：
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
- **完成本步（标 `M-01` `待审`）应绿**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
  - `bash scripts/ci.sh`
  - `moon info ./src && moon info --target js ./src`（无跨后端 `.mbti` 漂移）
- **不得退化（既有基线与 Step 1.1 成果）**：
  - `Q07-C1-M1`、`Q07-C1-A1`（含 `DEF-C1-01`/`DEF-C1-02` 全部回归断言）、`src/runtime` `15/15` 双后端测试、全量既有 `238/238` 测试及 `bash scripts/ci.sh`

## 工作者提案

- **本步做了什么（`M-01 Step 1.2`）**：
  - 在 `src/migration/` 新增并格式化导出两阶段迁移规划、兼容性分类与审批强校验完整实现（未改动 `src/runtime/` 或任何越界目录）：
    - `src/migration/diff.mbt`：实现 `MigrationSchemaPlan` / `plan_migration_schema`（增量 DDL、SQLite & PG 实时目录托管约束对账 `Added`/`Removed`/`Changed`、存量事实属性默认值回填计划）、`get_storage_blocking_changes`（表变更、`InlineForeignKey <-> JoinTable` 物理布局迁移、事实/计算属性类型与 `collection` 变更、自定义 `PropertyType` 方言列类型变更、非空事实表删除）、`classify_migration_compatibility`（复复用 `find_model_superset_violations` 实现 provisional 与 post-approval 单跳只读兼容分类）、`get_state_graph_change` / `requires_state_graph_mapping`、`MigrationDiff` 与纯 MoonBit SHA-256 `compute_migration_diff_hash`、基于依赖拓扑的 `build_provisional_rebuild_plan`、以及带实时库对账的 `MigrationEngine::generate_migration_diff`（覆盖 `empty-fact-record-removal`、`scoped-sequence-seed`/`no-seed`、`computation-takeover` 全三类作用域、`state-graph-mapping`、`constraint-removal` 实时指纹、`event-rebuild-handler`、`async-completion-handler` 与现有宿主 `_isDeleted_` `destructive-scope`）；
    - `src/migration/diff_validation.mbt`：实现 `approve_migration_diff`、`validate_approved_diff_pure` 与 `MigrationEngine::validate_approved_diff`（干跑预演 + 全维度强校验：拒缺审/未批状态/过期 `from_model_hash`/目标漂移 `to_model_hash`/篡改 `diff_hash`/篡改 `changes` 并重算哈希/重复决策/未知计算/缺失决策/约束实时指纹漂移/`StateMachine` 映射缺键·多余键·非法目标·与 `Unchanged` 矛盾/接管与空表与无种子实时行数漂移/缺失事件或异步处理器，并精确抛出 `MigrationBaseline`、`InvalidApprovedDiff`、`PhysicalLayoutChange`、`UnrebuildableComputation`、`AsyncMigrationComputation`、`DestructiveComputedOutput`）；
    - `src/migration/diff_contract_test.mbt` & `src/migration/moon.pkg`（仅测试引入 `fluxionlab/axiom/computations`）：建成 `[Q07-C1-D1]` 与 `[Q07-C1-D2]` 端到端双库（SQLite + 真实 PostgreSQL `127.0.0.1:55439`）双后端（`native` + `js`）契约测试套件，覆盖全部要求项与负向拒绝矩阵；
    - 更新并校对 `src/migration/pkg.generated.mbti`（`moon info` 与 `moon info --target js` 零分歧）。
  - 代码检查点提交：`95aeae2d2dee1db588d7a3d2c64a50781889ade6`（已推送至 `origin axiom-schema-migration`）；已在设计文档将 `M-01` 标为 `待审`（未标 `已完成`，交由独立验收者在干净克隆上复验判定并退休 `R-04`）。
- **实际投入**：活动墙钟约 `21 分钟`（在预计 `20–28 分钟` 内）。
- **对照预期的完成情况**：
  1. `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`：`Q07-C1-M1`/`A1`/`D1`/`D2` `4/4` 在 `native`（`4/4`, `859.49 ms`）与 `js`（`4/4`, `711.09 ms`）双后端及 SQLite + 真实 PG 全通，`failedCount = 0`, `unknownCount = 0`, `gatesExit = 0`（`evidence/cycle-3/check_q07_contracts_c1.log`）；
  2. `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`runtimeMbtiCompat.removedCount = 0`、`writeBoundary.violations = []`、`pgIsolation.orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`（`evidence/cycle-3/check_q07_gates.log`）；
  3. 完整 `bash scripts/ci.sh` 退出码 `0`：`moon fmt --check`、`moon info` + `moon info --target js` 零漂移、`moon check --deny-warn` 双目标零警告、`wasm-gc 10/10`、`native 244/244`、`js 244/244` 全绿零回归（`evidence/cycle-3/full_ci.log`）；
  4. 3 组双后端坏真值自查（`BT-01` 禁用过期 `from_model_hash` 守卫、`BT-02` 移除 `constraint_removal_fingerprint_key` 实时定义指纹、`BT-03` 禁用 `StateGraphMapping` 缺键守卫）在 `native` 与 `js` 均精准以 `exit=2` 变红，还原后 4/4 全绿（`evidence/cycle-3/bad_truth_step1_2_self_check.log`）。其中首轮自查主动暴露并补强了过期哈希用例未重算 `diff_hash` 的掩盖风险。
- **进度量的本步值及来源**：`q07-contract-cells-passing(up) = 4`（由 `check_q07_contracts.mjs . --contract 1 --pkg src/migration` 实测，待独立验收者干净克隆复跑确认 `2 -> 4`）。
- **下一步提案及理由**：待独立验收者复验通过并确认 `M-01` `已完成`、退休 `R-04` 后，按圈计划推进至 **`M-02 Step 2.1`**（双方言结构 DDL 与托管约束目录对账 `Q07-C2-E1` + 默认值回填、过滤视图差分、拓扑重算、计算接管、`ScopedSequence` 种子与异步旧纪元任务作废 `Q07-C2-E2`，目标 `progress: 4 -> 6`）。
- **复评或换量提案**：无（当前进度量 `q07-contract-cells-passing(up)` 与 `M-02` 剩余工作一致，无方案被证伪或估算失准）。
- **向主 agent 提过的问题及得到的回答**：无（本步未遇到设计/规则未覆盖的决策歧义）。
