# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

当前里程碑 `M-01` 存在 **3 项阻塞实现缺陷**（均在 commit `95aeae2d2dee1db588d7a3d2c64a50781889ade6` 干净克隆上于 `native` 与 `js` 双后端独立复现；`M-01` 已由 `待审` 恢复为 `开放`）：

1. **`DEF-C3-01`（阻塞 · 实现缺陷）**：`validate_approved_diff` 对非 `ScopedSequence` 既有计算标记 `ComputationDecisionKind::Unrebuildable` 时静默放行而非抛出 `UnrebuildableComputation`
   - **现象与当前失败证据**：当已有变更计算（例如 `global:orderCount` 的 `Count`、`StateMachine` 或 `Async` 计算）在 `approved_diff.decisions` 中被标记为 `ComputationDecisionKind::Unrebuildable` 时，`validate_approved_diff` 静默返回成功且 `rebuild_plan` 为空（`evidence/cycle-3/verifier_adversarial_probes.log`：`PROBE_1_UNREBUILDABLE=ACCEPTED(rebuild_len=0)`，`native` 与 `js` 一致），同时绕过 `EventRebuildHandler` / `AsyncCompletionHandler` / `DestructiveScope` 门禁。
   - **阻塞判断与依据**：**阻塞（范围内）** — 直接违反 `REQ-03` 与 `D-04`（不可重建计算必须抛出 `UnrebuildableComputation` 阻断迁移，残余容忍为 `0`；对照权威参考 `interaqt/src/runtime/migration.ts:2553-2560`），位于本步新建的 `src/migration/diff_validation.mbt`。

2. **`DEF-C3-02`（阻塞 · 实现缺陷）**：受影响计算下游拓扑传播遗漏「属性级关联聚合依赖 `FilteredRelation`/派生关系」与「`MergedEntity`/`MergedRelation` 输入派生实体/关系」两类传播边
   - **现象与当前失败证据**：在 `src/migration/diff.mbt` 的受影响重算传播计划中：
     - (a) 当 `FilteredRelation`（`AdminUserTeam`，`source_property="adminTeams"`）谓词变更时，绑定在该关系端点属性上的属性级聚合 `User.adminTeamCount = Count(record_name="Team", property_name=Some("adminTeams"))` 未被纳入 `DryRunPlan.rebuild_plan`（`evidence/cycle-3/verifier_adversarial_probes.log`：`PROBE_2A_FILTERED_REL_PROP_COUNT=false`，`native` 与 `js` 一致）；
     - (b) 当 `MergedEntity`（`MergedAB`，输入 `["DerivedA", "PlainB"]`）的派生输入实体 `DerivedA`（`Transform`）变更并批准重算时，下游依赖 `MergedAB` 的 `global:mergedCount` 未被纳入 `DryRunPlan.rebuild_plan`（`evidence/cycle-3/verifier_adversarial_probes.log`：`PROBE_2B_MERGED_ENTITY_PROPAGATION=false`，`native` 与 `js` 一致）。
   - **阻塞判断与依据**：**阻塞（范围内）** — `generate_migration_diff` 与 `validate_approved_diff` 依赖受影响重算计划判定全部下游处理器与破坏性范围需求（`REQ-03`、`D-04`），遗漏这两类依赖边会导致下游 `Async`/`Event`/`_isDeleted_` 需求与 `DryRunPlan.rebuild_plan` 静默缺项并在 `M-02` 遗漏重算，位于本步新建的 `src/migration/diff.mbt`。

3. **`DEF-C3-03`（阻塞 · 实现缺陷）**：操作者显式批准重建既有宿主上的 `_isDeleted_` 计算（或由批准计划新晋进入 `rebuild_output=true`）时，`validate_approved_diff` 使用硬编码空集 `ids=[]` 对账，反向拒绝真实存量 ID 并放行虚假空集
   - **现象与当前失败证据**：在 `Item` 表存在 `2` 行真实存量记录且 `_isDeleted_` 计算未触发临时自动重建时，操作者显式提交 `Computation(Changed)` + `DestructiveScope(ids=live_ids)` 被错误拒绝，而提交虚假的 `DestructiveScope(ids=[])` 反而被错误放行（`evidence/cycle-3/verifier_adversarial_probes.log`：`PROBE_3_COMP_ID=Item._isDeleted_ LIVE_IDS_LEN=2`、`PROBE_3_FORCE_HARD_DELETE_REAL_IDS=REJECTED(...)`、`PROBE_3_FORCE_HARD_DELETE_EMPTY_IDS=ACCEPTED`，`native` 与 `js` 一致）。
   - **阻塞判断与依据**：**阻塞（范围内）** — 直接违反 `REQ-03`、`D-04` 与价值判断中「未授权破坏性变更拦截残余容忍为 0」的硬约束，且允许空破坏性审批绕过既有存量硬删除门禁，位于本步新建的 `src/migration/diff_validation.mbt`（`effective_requirements_for_approved_plan`）。

## 根因与范围

### 本圈新增阻塞缺陷卡片（Cycle 3）

#### `DEF-C3-01`（开放 · 阻塞 · 实现缺陷）：非 `ScopedSequence` 计算的 `ComputationDecisionKind::Unrebuildable` 决策未转换为阻塞错误
- **现象**：对已有变更计算（`Count`/`Summation`/`Transform`/`StateMachine`/`Async` 等）提交 `decision = ComputationDecisionKind::Unrebuildable` 时，`validate_approved_diff` 返回 `Ok(DryRunPlan)` 且 `rebuild_plan` 与 `blocking_changes` 均为空。
- **证据**：`evidence/cycle-3/verifier_adversarial_probes.log`（`PROBE_1_UNREBUILDABLE=ACCEPTED(rebuild_len=0)`，`native` & `js`）；源码 `src/migration/diff_validation.mbt:50-61` 与 `src/migration/diff_validation.mbt:228-380`。
- **根因机制与模块**：`失败通道丢失` · `src/migration`（`src/migration/diff_validation.mbt`）。
- **能否在任务基线上复现**：否（`M-01 Step 1.2` 新建引入）。
- **逃逸证明**：在修复前代码上运行工作者声称通过的 `Q07-C1-D1` / `Q07-C1-D2`（`4/4` 通过），没有任何用例测试对非 `ScopedSequence` 既有变更计算提交 `ComputationDecisionKind::Unrebuildable` 的拒绝路径 → **B 用例不足**。
- **同类普查**：普查 `ComputationDecisionKind` 全部 4 个枚举变体（`Changed`、`Unchanged`、`StateOnly`、`Unrebuildable`）在 `build_approved_rebuild_plan`、`effective_requirements_for_approved_plan` 与 `get_recompute_blocking_changes` 中的处置，确认除 `ScopedSequence` 已配齐 `ScopedSequenceSeed`/`ScopedSequenceNoSeed` 的合法特例外，任何 `Unrebuildable` 决策（含新增与已有计算）均不得被静默吞掉。
- **补救**：使任何未由合法 `ScopedSequence` 种子/无种子决策豁免的 `ComputationDecisionKind::Unrebuildable` 决策在校验阶段稳定抛出 `MigrationError::UnrebuildableComputation`，并在 `[Q07-C1-D1]` 补齐双库双后端负向回归断言与坏真值自查。
- **复现判断**：当前里程碑 `M-01` 首次出现 `失败通道丢失 · src/migration`，无跨圈机制复现。
- **阻塞判断与依据**：阻塞（`REQ-03`、`D-04` 核心契约）。

#### `DEF-C3-02`（开放 · 阻塞 · 实现缺陷）：受影响计算依赖传播遗漏属性级关系绑定与 `MergedEntity`/`MergedRelation` 视图边
- **现象**：(1) `FilteredRelation` 谓词变更或派生关系变更未能传播至按 `property_name` 绑定该关系端点的属性级聚合计算（`Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any`）；(2) 派生实体/关系变更未能经由 `MergedEntity`/`MergedRelation` 传播至依赖该合并视图的下游计算。
- **证据**：`evidence/cycle-3/verifier_adversarial_probes.log`（`PROBE_2A_FILTERED_REL_PROP_COUNT=false`、`PROBE_2B_MERGED_ENTITY_PROPAGATION=false`，`native` & `js`）；源码 `src/migration/diff.mbt:3108-3198,3272-3305`。
- **根因机制与模块**：`手工注册表遗漏` · `src/migration`（`src/migration/diff.mbt`）。
- **能否在任务基线上复现**：否（`M-01 Step 1.2` 新建引入）。
- **逃逸证明**：`Q07-C1-D1` 仅测试了直接以 `record_name = "ActiveUser"` 声明的全局 `Count` 传播，未测试绑定关系端点 `property_name` 的属性级聚合传播与经过 `MergedEntity`/`MergedRelation` 的下游传播 → **B 用例不足**。
- **同类普查**：普查 `MigrationManifest` 中全部视图与依赖载体——`FilteredEntity`、`FilteredRelation`、`MergedEntity`（`input_entities`）、`MergedRelation`（`input_relations`），以及全部 12 类 `ComputationSpec` 的数据依赖字段（`record_name` + 结合宿主实体/关系查表解析的 `property_name` 关系端点、`data_deps` 中 `RecordDep`/`PropertyDep`/`DictionaryDep`），确保无任何视图类型或属性级聚合关系端点被遗漏。
- **补救**：在受影响重算传播逻辑中完整覆盖全部视图类型（`Filtered*` 与 `Merged*`）以及属性级聚合的 `property_name` 关系端点解析，并在 `[Q07-C1-D1]` 补齐双库双后端传播与下游需求断言。
- **复现判断**：当前里程碑 `M-01` 首次出现 `手工注册表遗漏 · src/migration`，无跨圈机制复现。
- **阻塞判断与依据**：阻塞（`REQ-03`、`D-04` 核心规划不变量）。

#### `DEF-C3-03`（开放 · 阻塞 · 实现缺陷）：`effective_requirements_for_approved_plan` 对新晋进入重建计划的 `_isDeleted_` 计算硬编码 `ids=[]`
- **现象**：当既有宿主上的 `_isDeleted_` 计算在 `generate_migration_diff` 临时计划中未被重建（例如结构未变但操作者手动批准 `Computation(Changed)`，或由其他手动批准的计算级联进入 `rebuild_output=true`），`validate_approved_diff` 构造的 `DestructiveScope` 要求使用硬编码空数组 `ids=[]` 而不是实时数据库存量 ID，导致合法真实 ID 被拒而虚假空集被放行。
- **证据**：`evidence/cycle-3/verifier_adversarial_probes.log`（`PROBE_3_COMP_ID=Item._isDeleted_ LIVE_IDS_LEN=2`、`PROBE_3_FORCE_HARD_DELETE_REAL_IDS=REJECTED(...)`、`PROBE_3_FORCE_HARD_DELETE_EMPTY_IDS=ACCEPTED`，`native` & `js`）；源码 `src/migration/diff_validation.mbt:192-210` 与 `src/migration/diff.mbt:3614-3645`。
- **根因机制与模块**：`多副本漂移` · `src/migration`（`src/migration/diff_validation.mbt` / `src/migration/diff.mbt`）。
- **能否在任务基线上复现**：否（`M-01 Step 1.2` 新建引入）。
- **逃逸证明**：`Q07-C1-D1` 仅测试了新添加 `_isDeleted_`（天然已在临时计划内）的 `DestructiveScope`，未测试操作者手动覆盖/下游新晋触发既有宿主 `_isDeleted_` 时的实时 ID 对账 → **B 用例不足**。
- **同类普查**：同时核查 `diff.mbt` 与 `diff_validation.mbt` 中所有需要读取既有宿主实时行 ID 的位置（`read_live_takeover_scope`、`enrich_diff_with_live_db` 的 `_isDeleted_` 与 `validate_approved_diff` 批准后新晋 `_isDeleted_`），统一实时行 ID 读取语义（含对 `InlineForeignKey` 关系使用非空外键过滤，避免混入未关联宿主行）。
- **补救**：确保所有进入最终批准重建计划（`rebuild_output=true`）且作用于既有记录的 `_isDeleted_` 计算均使用实时数据库存量 ID 集合进行双向对账，并在 `[Q07-C1-D1]` 补齐双库双后端正负向回归断言（真实 ID 通过、空集/漏 ID/多 ID 均抛 `DestructiveComputedOutput`）。
- **复现判断**：当前里程碑 `M-01` 首次出现 `多副本漂移 · src/migration`，无跨圈机制复现。
- **阻塞判断与依据**：阻塞（`REQ-03`、`D-04` 与破坏性范围零容忍红线）。

### 当前里程碑（`M-01`）已闭合缺陷卡片存档

#### `DEF-C1-01`（已于 Cycle 2 闭合 · 曾阻塞 · 实现缺陷）：PostgreSQL `PartialUnique` 目录谓词对账误报不匹配且括号剥离引发布尔优先级碰撞
- **根因机制与模块**：`上游契约不符` · `src/migration`（`src/migration/catalog.mbt`）；Cycle 2 干净克隆复验闭合。

#### `DEF-C1-02`（已于 Cycle 2 闭合 · 曾阻塞 · 实现缺陷）：`StateMachine` 多条同 `(current, next, trigger_record)` 转移的 `function_signature` 与 `model_hash` 顺序敏感且覆写丢失回调名
- **根因机制与模块**：`跨边界丢字段` · `src/migration`（`src/migration/manifest.mbt`）；Cycle 2 干净克隆复验闭合。

### 本圈已核验通过部分（不得退化）
- 干净克隆 `95aeae2d2dee1db588d7a3d2c64a50781889ade6` 上 `check_q07_gates.mjs .`（`12/12`、`0` 失败、`0` 未知、`runtimeMbtiCompat.removedCount = 0`、`writeBoundary.violations = []`、`orphanDbsForWorktree = []`）、`check_q07_contracts.mjs . --contract 1 --pkg src/migration`（`4/4` 双后端通过）、`moon fmt --check`、`moon info`（`native`/`js` 零分歧）与全量 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native 244/244`、`js 244/244`）均已通过（`evidence/cycle-3/verifier_clean_clone.log`）。

## 下一步要达成的结果

- **当前步**：`M-01 Step 1.2`（续用同一工作者一次闭合 `DEF-C3-01`、`DEF-C3-02`、`DEF-C3-03` 全部 3 项阻塞实现缺陷，并重新将 `M-01` 标为 `待审`；里程碑 `M-01` 当前状态：`开放`，待退休风险：`R-04`）
- **要成立的不变量与输入范围**：
  1. **闭合 `DEF-C3-01`（`Unrebuildable` 阻断不变量）**：
     - 对任何非 `ScopedSequence`（或未同时配备合法 `ScopedSequenceSeed`/`ScopedSequenceNoSeed` 的 `ScopedSequence`）计算，只要 `approved_diff.decisions` 中给出 `ComputationDecisionKind::Unrebuildable`（无论该计算是新增还是已在 `v1` 存在，覆盖同步聚合、事件计算、`StateMachine` 与异步计算），`validate_approved_diff` 与 `validate_approved_diff_pure` 必须在 SQLite 与真实 PG 双后端均抛出 `MigrationError::UnrebuildableComputation`，绝不静默返回空重建计划；
     - 既有 `ScopedSequence` + 合法 `ScopedSequenceSeed`/`ScopedSequenceNoSeed` 的 `Unrebuildable` 组合保持正常放行。
  2. **闭合 `DEF-C3-02`（视图与属性级关系聚合完整拓扑传播不变量）**：
     - 受影响计算传播必须同时覆盖全部视图类型（`FilteredEntity`、`FilteredRelation`、`MergedEntity`、`MergedRelation` 含多级级联）以及全部 6 类属性级聚合（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`）经由 `property_name` 绑定的关系端点（无论源侧 `source_property` 或目标侧 `target_property`，含普通关系、`FilteredRelation` 与 `MergedRelation`）；
     - 上述拓扑下，当上游 `FilteredRelation` 谓词变更或 `MergedEntity`/`MergedRelation` 任一派生输入变更时，下游属性级聚合或依赖合并视图的计算必须进入 `DryRunPlan.rebuild_plan`，且若该下游为 `Async`/事件/`_isDeleted_` 计算，其对应处理器与破坏性范围需求必须在 `generate_migration_diff` 与 `validate_approved_diff` 中被准确要求与强制校验。
  3. **闭合 `DEF-C3-03`（新晋 `_isDeleted_` 实时存量 ID 精确对账不变量）**：
     - 任何进入最终批准重建计划（`rebuild_output=true`）且宿主记录已在 `v1` 清单中存在的 `_isDeleted_` 硬删除计算——包括临时 diff 中已在计划内的项、操作者手动批准 `Computation(Changed)` 覆盖未变/`state-only` 的项、以及经下游传播新晋进入重建计划的项——都必须对照**实时数据库存量 ID 集合**（若为 `InlineForeignKey` 关系按非空外键过滤）执行双向精确对账：
       - 提供与实时存量一致的 ID 集合必须通过校验；
       - 提供空集（当存量非空时）、漏 ID 或多 ID 必须抛出 `MigrationError::DestructiveComputedOutput` 并携带准确的 `unexpected_ids`/`missing_ids`。
  4. **回归与坏真值自查**：
     - 在 `src/migration/diff_contract_test.mbt`（`[Q07-C1-D1]` / `[Q07-C1-D2]`）中补充覆盖 `DEF-C3-01`、`DEF-C3-02`（属性级关系聚合 + `MergedEntity`/`MergedRelation` 传播）与 `DEF-C3-03`（手动强制重建既有宿主 `_isDeleted_` 真实 ID 通过、虚假空集/缺 ID 拒绝）的双库（SQLite + 真实 PG）双后端（`native` + `js`）回归测试；
     - 对新增守卫执行坏真值自查（双后端必红、还原后全绿并留证于 `evidence/cycle-4/`）；
     - 严守写目录边界（零越界修改，`src/runtime/pkg.generated.mbti` 相对基线 `removedCount = 0`，PG 零孤儿库）。
- **判定标准与完成条件**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`（`12/12`、`0` 失败、`0` 未知、`runtimeMbtiCompat.removedCount = 0`、`writeBoundary.violations = []`、`orphanDbsForWorktree = []`）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`4/4` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 全通，`unknownCount = 0`）；
  - 完整运行一次 `bash scripts/ci.sh` 且退出码 `0`（含 `moon info` 与 `moon info --target js` 零分歧）；
  - 提交并推送代码检查点至 `origin axiom-schema-migration`，在设计文档重新将 `M-01` 标为 `待审`（不标 `已完成`），填写「工作者提案」并追加 `retro.md`。
- **下一圈可二元判定的预期（`cycle 4`）**：
  1. 在新检查点提交的干净克隆上，`DEF-C3-01`（非 `ScopedSequence` 计算 `Unrebuildable` 决策抛 `UnrebuildableComputation`）、`DEF-C3-02`（`FilteredRelation` 属性级聚合 + `MergedEntity`/`MergedRelation` 下游传播进入 `rebuild_plan` 及对应需求）、`DEF-C3-03`（手动强制重建既有宿主 `_isDeleted_` 接受真实 ID 且拒绝空集/漏 ID）在 `native` 与 `js` 双后端及 SQLite + 真实 PG 全部通过；
  2. `check_q07_gates.mjs .` 退出码 `0`（`12/12`、`0` 越界、`0` 孤儿库）且 `check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`（`4/4` 双后端通过、`unknownCount = 0`）；
  3. 完整 `bash scripts/ci.sh` 在干净克隆上退出码 `0` 且对抗性审查无新增阻塞缺陷，可确认 `M-01` `已完成` 并退休 `R-04`。
- **预计投入**：续用工作者活动墙钟 `8–12 分钟`；独立验收者活动墙钟 `6–9 分钟`。

## 门禁

- **当前应红（修复 `DEF-C3-01`、`DEF-C3-02`、`DEF-C3-03` 后应全绿）**：
  - 针对 `DEF-C3-01`、`DEF-C3-02`、`DEF-C3-03` 的新增双库双后端回归断言（见 `evidence/cycle-3/verifier_adversarial_probes.log`）
- **完成本步（重新标 `M-01` `待审`）应绿**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
  - `bash scripts/ci.sh`
  - `moon info ./src && moon info --target js ./src`（无跨后端 `.mbti` 漂移）
- **不得退化**：
  - `Q07-C1-M1`、`Q07-C1-A1`（含 `DEF-C1-01`/`DEF-C1-02` 回归）、`Q07-C1-D1`、`Q07-C1-D2` 既有全部断言、`src/runtime` `15/15`、全量 `244/244` 测试及 `bash scripts/ci.sh`

## 工作者提案

- **本步做了什么（`M-01 Step 1.2` / Cycle 4 续用第 1 次：一次闭合 `DEF-C3-01`、`DEF-C3-02`、`DEF-C3-03`）**：
  - **`DEF-C3-01`（`src/migration/diff_validation.mbt`）**：在 `build_approved_rebuild_plan` 中显式校验全部 `ComputationDecisionKind::Unrebuildable` 决策——除 `ScopedSequence` 且已同时配齐 `ScopedSequenceSeed` 或 `ScopedSequenceNoSeed` 的合法特例外，任何新增或既有计算标记 `Unrebuildable`（覆盖 `Count`/`Summation`/`Transform`/`StateMachine`/`Async` 等）均立即在 `validate_approved_diff` 与 `validate_approved_diff_pure` 抛出 `MigrationError::UnrebuildableComputation`，杜绝静默放行与门禁绕过。
  - **`DEF-C3-02`（`src/migration/diff.mbt`）**：
    - 以 `extract_view_dep_edges` 统一覆盖全部 4 类视图边（`FilteredEntity.base_entity`、`FilteredRelation.base_relation`、`MergedEntity.input_entities`、`MergedRelation.input_relations`）并在 `build_affected_rebuild_plan_from_seeds` 纳入新增/变更的 `MergedEntity`/`MergedRelation` 脏节点种子，支持多级级联传播；
    - 升级 `extract_computation_dep_records(manifest, comp)`，通过 `resolve_relation_endpoint_deps` 与 `collect_entity_view_ancestors` 解析全部 6 类属性级聚合（`Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any`）的 `property_name` 关系端点（源侧、目标侧与对称关系，覆盖普通/`FilteredRelation`/`MergedRelation`）、`PropertyDep` 与 `attribute_query` 关联路径，使受影响下游计算及其 `Async`/事件/`_isDeleted_` 需求准确进入 `generate_migration_diff`、`validate_approved_diff` 与 `DryRunPlan.rebuild_plan`。
  - **`DEF-C3-03`（`src/migration/diff.mbt` & `src/migration/diff_validation.mbt`）**：
    - 抽出单一权威实时行 ID 读取函数 `query_live_record_ids`（对 `InlineForeignKey` 关系自动按非空外键列过滤，供接管范围、临时 diff 富化与批准校验三处共用，消除多副本漂移）；
    - `MigrationEngine::validate_approved_diff` 为所有作用于 `v1` 既有宿主的 `_isDeleted_` 计算读取实时存量 ID 映射 `live_destructive_ids` 并传入 `validate_approved_diff_pure` / `effective_requirements_for_approved_plan`，彻底移除硬编码 `ids=[]`，确保无论是临时计划内、操作者手动 `Changed` 强制重建还是经下游传播新晋进入 `rebuild_output=true` 的既有宿主 `_isDeleted_` 均严格按实时存量 ID 双向对账（真实 ID 通过；虚假空集/漏 ID/多 ID 均抛 `MigrationError::DestructiveComputedOutput` 并携带精确 `unexpected_ids`/`missing_ids`）。
  - **双库双后端回归与坏真值自查（`src/migration/diff_contract_test.mbt`）**：在 `[Q07-C1-D1]` 补齐上述 3 项（含 `Count`/`StateMachine`/`Async` 的 `Unrebuildable` 阻断、`FilteredRelation` 源侧/目标侧属性聚合与关联 `_isDeleted_`、`MergedEntity`→`FilteredEntity`→`Count`/`Async` 与 `MergedRelation`→属性 `Count` 多级传播、手动强制重建既有宿主 `_isDeleted_` 的空集/部分/多 ID/精确 ID 对账及 `InlineForeignKey` 非空外键过滤）在 SQLite 与真实 PG（`127.0.0.1:55439`）及 `native`/`js` 双后端的全量正负向回归；4 组针对新增守卫的双后端坏真值自查均以 `exit=2` 变红、还原后 4/4 全绿。
  - 代码检查点提交：`16ebd2f3f3a28d621a048498349817cd9af9b42b`（已推送至 `origin axiom-schema-migration`）；已在设计文档重新将 `M-01` 标为 `待审`（未标 `已完成`，交由 Cycle 4 独立验收者在干净克隆上复验判定并退休 `R-04`）。
- **实际投入**：活动墙钟约 `9 分钟`（命中预计 `8–12 分钟`）。
- **对照预期的完成情况**：
  1. `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 退出码 `0`：`Q07-C1-M1`/`A1`/`D1`/`D2` `4/4` 在 `native`（`4/4`, `1028.46 ms`）与 `js`（`4/4`, `839.75 ms`）双后端及 SQLite + 真实 PG 全通、`failedCount = 0`、`unknownCount = 0`、`gatesExit = 0`（`evidence/cycle-4/check_q07_contracts_c1.log`）；
  2. `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`runtimeMbtiCompat.removedCount = 0`、`writeBoundary.violations = []`、`pgIsolation.orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`（`evidence/cycle-4/check_q07_gates.log`）；
  3. 完整 `bash scripts/ci.sh` 退出码 `0`：`moon fmt --check`、`moon info` + `moon info --target js` 零漂移、`moon check --deny-warn` 双目标零警告、`wasm-gc 10/10`、`native 244/244`、`js 244/244` 全绿零回归（`evidence/cycle-4/full_ci.log`）；
  4. 4 组双后端坏真值自查（`BT-C3-01` 禁用 `Unrebuildable` 守卫、`BT-C3-02a` 禁用 `resolve_relation_endpoint_deps`、`BT-C3-02b` 禁用 `MergedEntity`/`MergedRelation` 视图边、`BT-C3-03` 恢复新晋 `_isDeleted_` 硬编码 `ids=[]`）在 `native` 与 `js` 均精准以 `exit=2` 变红、还原后全绿（`evidence/cycle-4/bad_truth_def_c3_self_check.log`）。
- **进度量的本步值及来源**：`q07-contract-cells-passing(up) = 4`（由 `check_q07_contracts.mjs . --contract 1 --pkg src/migration` 实测，与 Cycle 3 实测 `4/4` 一致并已闭合全部 3 项阻塞缺陷）。
- **下一步提案及理由**：待 Cycle 4 独立验收者在干净克隆复验 `DEF-C3-01`/`02`/`03` 闭合、`M-01` `已完成` 并退休 `R-04` 后，按圈计划推进至 **`M-02 Step 2.1`**（双方言结构 DDL 与托管约束目录对账 `Q07-C2-E1` + 默认值回填、过滤视图差分、拓扑重算、计算接管、`ScopedSequence` 种子与异步旧纪元任务作废 `Q07-C2-E2`，目标 `progress: 4 -> 6`）。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及得到的回答**：无。
