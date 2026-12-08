```text
status: 已完成
design-round: 1/3
cycle: 24/25
current-milestone: M-03
milestones: 3/3
risks: 6/6
progress: q04-contract-cells-passing(up): 0, 3, 3, 3, 4, 4, 4, 4, 4, 8, 8, 8, 12, 12, 12, 12, 12, 18, 18
reentries: 1
next-step: 无（全部里程碑已完成）
```

# Q-04 设计文档：全量内置同步计算算子、严格增量计划协议与双轨生成式模糊防线

## 1. 背景与基线

- **仓库与隔离工作树**：`/Users/camus/Work/fluxionlab/axiom-computations-full`（分支 `axiom-computations-full`，从 `main` 切出；远端 `origin = https://github.com/fluxionlab/axiom.git`，`gh auth status` 已登录）。
- **任务开始基线**：
  - Git revision：`40e6404`（`queue: mark Q-04 axiom-computations-full as 修复中`）。
  - 干净基线门禁（`bash scripts/ci.sh`）：全部 6 阶段退出码 `0`——`moon fmt --check` 通过、`.mbti` 零漂移、`moon check --deny-warn`（`native` & `js`）零警告、`src/core` `wasm-gc` `10/10` 通过、`moon test --target native` `113/113` 通过、`moon test --target js` `113/113` 通过。
  - 当前 `src/computations/` 基线状态：仅实现了 `CountHandle`（`src/computations/count.mbt`）与基础 `StateMachineHandle`（`src/computations/state_machine.mbt`，仅支持 `Property`/`Global` 静态值反推状态名）；`src/computations/computations.mbt` 对其余 10 个内置算子返回 `RuntimeError::Unsupported("computation operator reserved for Q-04 ...")`；现有 `src/computations/computations_test.mbt` 共有 `12` 项测试（`native 12/12` `47.3ms`、`js 12/12` `143.85ms`），其中 `computations_test.mbt:70-120` 含 Q-01 时期断言 `Average` 返回 `Unsupported` 的旧占位断言。**（Cycle 5 运行期复评更正）**：立项期原称「其它子包零占位断言」已被证伪——根包 `src/vertical_spine_e2e_test.mbt:2597-2765`（Q-01 提交 `439ed55`，且在最新 `origin/main` `7bcc2fc` 上仍原样存在）同样显式断言全部 10 个 Q-04 算子在 `@computations.build_computation_handle` 以及常规 `Order`/`Summation` Schema 在 `@computations.builtin_computation_registry` + `Controller::build_source_map(strict=true)` 上抛出 `RuntimeError::Unsupported`（见账本 `B-02`、`O-02`）。
- **下游冻结接口与只读边界核实**（实证日志见 `evidence/d0/runtime_frozen_interfaces.log`）：
  - `src/core/computation.mbt` 已完整冻结全部 12 种 `@core.ComputationSpec` 代数数据类型（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`、`Transform`、`StateMachine`、`RealTime`、`ScopedSequence`、`RealDictionary`、`Custom`）及其 `Schema` 校验逻辑。
  - `src/runtime/protocol.mbt`、`src/runtime/scheduler.mbt` 与 `src/runtime/controller.mbt` 已完整冻结 `ComputationHandle` 协议（含 4 分支 `IncrementalPlan`、`ComputationOutput::Mutations`/`Value`/`Skip`/`AsyncScheduled`/`FullRecomputeFallback`）、`Relation`-hosted `Property` 读写、`Controller::recompute_time_dependent`（发射 `clock_tick_event_record_name = "_ClockTick_"`）及 `ComputationSourceMap::build_with_schema` 视图拓扑展开。
  - `src/storage/global_state.mbt` 与 `src/storage/atomic.mbt` 已完整提供 `_RealDictionary_` 事务读写（`get_global_value_in_tx` / `set_global_value_in_tx`）与原子原语（`atomic_increment_global_in_tx` / `atomic_compare_and_set_global_in_tx`），经 `storage/atomic_test.mbt`（`[Q02-C2-S6]`）在真实 PostgreSQL 多连接竞争下实证通过。
  - 并行 `worktree` 独占写目录：本任务仅允许新增/修改 `src/computations/**` 与 `docs/axiom-computations-full/**`，严禁触碰 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/` 或根包 `src/`。

## 2. 目标与完成定义

### 2.1 核心目标与编号要求对应表

| 需求项 | 承重目标 | 确立方式 |
|---|---|---|
| 核心目标 1 | 数据驱动全量同步算子与严格 `plan_incremental` | 契约 1（`check_q04_contracts.mjs --contract 1`，`Q04-C1-A1..D1` 共 7 单元，`native`/`js` × SQLite/真实 PG 等量通过，`ExecutionTrace` 显式校验增量 vs 全量退化） |
| 核心目标 2 | 事件驱动全量同步算子与并发安全单调序列 | 契约 2（`check_q04_contracts.mjs --contract 2`，`Q04-C2-S1..Q2` 共 5 单元，含真实 PG 多连接并发 `ScopedSequence` 测试，`native`/`js` 等量通过） |
| 核心目标 3 | 双轨生成式模糊防线、独占写边界与合入 `main` | 契约 3（`check_q04_contracts.mjs --contract 3`，`Q04-C3-F1..E3` 共 6 单元，`40` 种子常驻 CI + `AXIOM_FUZZ_SEEDS=150` 扩展零失败 + 生产代码坏真值对照）+ `check_q04_gates.mjs` + `origin/main` 干净克隆终态复验 |
| `REQ-01` | 核心目标 1 | `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3`（数值聚合全作用域、NULL 归零口径、`Average` 分子分母事务持久化与回滚、`ExecutionTrace` 增量断言） |
| `REQ-02` | 核心目标 1 | `Q04-C1-A4`（`Every` `not_empty=false/true` 与 `Any` 短路增量及不可逆边界显式 `IncrementalPlan::FullRecompute` / `FullRecomputeFallback`，零偷查全表） |
| `REQ-03` | 核心目标 1、2 | `Q04-C1-T1`、`Q04-C2-T2`（`Transform` `DataTrack` + `EventTrack` 全作用域 `Entity`/`Relation`/`Property` 投影对齐、多 `event_deps` 去重与下游传播） |
| `REQ-04` | 核心目标 2 | `Q04-C2-S1`、`Q04-C2-S2`（全作用域 `StateMachine`、事务持久化 `current_state`、动态 `compute_value`、关系属性宿主检查、非法跳过与歧义 fail-fast） |
| `REQ-05` | 核心目标 2 | `Q04-C2-Q1`、`Q04-C2-Q2`（`ScopedSequence` 多维作用域、`match_exp`、`initialize_from` 种子化、`allow_manual_value` 于 `Scheduler::propagate` Phase B 真实可达校验并衔接上游缺口 `O-01`、以及真实 PG 多连接并发零撞号） |
| `REQ-06` | 核心目标 1 | `Q04-C1-R1`（`RealTime` 全局/属性、`_ClockTick_`、`last`/`next_recompute_time` 持久化、未到阈值跳过、跨阈值重算与 `data_deps` 即时重算） |
| `REQ-07` | 核心目标 1、2 | `Q04-C1-D1`、`Q04-C2-Q2`（`RealDictionary`、`Custom` 数据/事件轨道、`register_builtin_computations*` 完整 12 算子严格注册零 `Unsupported`） |
| `REQ-08` | 核心目标 3 | `Q04-C3-F1`、`Q04-C3-F2`、`Q04-C3-F3`（`computation_generative_fuzz` SQLite + PG、独立全新库全量重算预言机与坏真值验证） |
| `REQ-09` | 核心目标 3 | `Q04-C3-E1`、`Q04-C3-E2`、`Q04-C3-E3`（`event_computation_generative_fuzz` SQLite + PG、独立事件折叠预言机与坏真值验证） |
| `REQ-10` | 核心目标 1、2、3 | `check_q04_gates.mjs`（DAG、Perceus 零可变环、无全局可变注册表、`git:write-boundary` 独占写目录、`pg:isolation` 零孤儿库）+ `bash scripts/ci.sh` + `moon info --target native/js` 零 `.mbti` 分歧 + `AXIOM_FUZZ_SEEDS=150` |
| `REQ-11` | 核心目标 3 | `M-03 Step 3.2` 合并 `origin/main` → `bash scripts/ci.sh` → `gh pr create --fill` → `gh pr merge --merge` → 独立验收者在 `origin/main` 干净克隆上全量复验退出码 `0` |

### 2.2 完成定义

全部 3 份核心目标验收契约（`18/18` 单元，`unknownCount = 0`，`nativeOk == jsOk >= 1`）通过；两大模糊套件完成生产代码坏真值对照且在 `AXIOM_FUZZ_SEEDS=150` 下零失败；全部 6 条风险（`R-01..R-06`）退休；全部 3 个里程碑（`M-01..M-03`，含最终 PR 合入 `main` 与 `origin/main` 干净克隆复验）标为 `已完成`；`check_q04_gates.mjs` 与 `bash scripts/ci.sh` 退出码 `0` 且 `axiom_test_<wt_hash>_*` 零孤儿库。

## 3. 决定登记

### D-01：算子事务级内部状态统一持久化于 `_RealDictionary_` 冒号命名空间键
- **结论**：在不触碰 `src/storage/` 或 `src/core/` 的独占写边界下，凡需在事务内持久化并随事务原子回滚的算子内部状态，统一写入 `ctx.storage` 的 `_RealDictionary_` 表（经 `get_global_value_in_tx` / `set_global_value_in_tx` / `atomic_increment_global_in_tx` / `atomic_compare_and_set_global_in_tx`），使用严格冒号前缀命名空间键：
  - `Average` 分子分母状态：`__axiom_avg__:<handle_id>:<host_key>`（JSON `{"sum": <Double>, "count": <Int64>}`）
  - `StateMachine` 权威当前状态名：`__axiom_sm__:<handle_id>:<host_key>`（`Text(state_name)`）
  - `ScopedSequence` 作用域计数器：`__axiom_seq__:<seq_name>:<canonical_scope_json>`（`Int(current_val)`）
  - `RealTime` 时间戳状态：`__axiom_rt__:<handle_id>:<host_key>:last` / `:next`（`Int(ms)` 或 `Null`）
  - `Transform`（`DataTrack`）来源到派生行映射：`__axiom_tf__:<handle_id>:<source_id>`（JSON 派生 ID 数组）与 `__axiom_tf_idx__:<handle_id>`（已追踪来源 ID 列表）
- **理由**：`src/core/errors.mbt:26-49` 的 `assert_valid_identifier` 禁止用户 `RealDictionary` 名称含 `:`，结构性零碰撞；`src/storage/global_state.mbt:265-276` 与 `atomic.mbt` 直接操作 `_RealDictionary_` 且不发射 `RecordMutationEvent`，零虚假事件噪音；所有读写均在同一 `ctx.tx` 事务内完成，事务中止或重试时自动原子回滚，SQLite 与 PostgreSQL 语义完全等价。
- **证据位置**：`src/core/errors.mbt:26-49`、`src/storage/global_state.mbt:226-276`、`src/storage/atomic.mbt:235-405,559-663`、`evidence/d0/runtime_frozen_interfaces.log`。
- **被否的替代方案**：（1）在 `ERStorage` 中为每个算子动态新增隐藏物理列或系统表——违反并行 `worktree` 独占写边界（禁改 `src/storage/`）；（2）在 `Handle` 结构体内存 `Map` 缓存状态——事务回滚/重试或跨实例重连时发生内存与数据库漂移，且在并发 PG 下丢失一致性。
- **若错了的返工后果**：影响 `Average`、`StateMachine`、`ScopedSequence`、`RealTime`、`Transform` 全部 5 类有状态算子的持久化协议与回滚语义（跨 `M-01`、`M-02` 返工）。

### D-02：共享聚合绑定引擎与严格 `plan_incremental` 协议（零隐藏全表扫描）
- **结论**：将现有 `src/computations/count.mbt` 的物理关系绑定（`InlineFkChild`、`InlineFkHost`、`JoinTableLink`、对称关系、`FilteredEntity`/`FilteredRelation`/`Merged*` 逻辑/物理宿主分离、嵌套点路径依赖提取）抽离为包内共享引擎 `src/computations/agg_common.mbt`，统一服务 `Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any` 全部 6 个聚合算子：
  - **数值口径**：`Summation`、`WeightedSummation`、`Average` 严格对齐 `interaqt`（`Summation.ts` / `WeightedSummation.ts` / `Average.ts`）：`Null`/缺失/非有限浮点值按 `0.0` 计且 `Average` 计入分母，空集 `Summation`/`WeightedSummation`/`Average` 返回 `0.0`（或整数 `0L` 对 `Count`），全量与增量严格一致。
  - **严格增量边界**：`ERStorage` 在 `Create` / `Update` / `Delete` 均发射完整 `record` / `old_record`（`src/storage/er_storage.mbt:724,2119,2632,2806`）。本地过滤且字段可由事件直接读取时，`Count`/`Summation`/`WeightedSummation`/`Average` 在 `plan_incremental` 返回 `Incremental([], true)` 并于 `compute_incremental` 执行 O(1) 差值更新（`JoinTableLink` 跨目标实体字段读取最多执行单行 `find_one` / 单边 `find_relations(source_id, target_id)` 点查，严禁全表扫描）；遇到嵌套点路径过滤或无法局部判定的变更时，在 `plan_incremental` 显式返回 `FullRecompute`。
  - **`Every` 与 `Any` 短路增量 vs 显式退化**：
    - `Every(not_empty)`：`Create(match=false)` 或 `Update(true -> false)` 走短路 `Incremental` 直接置 `false`；`Create(match=true)` 在 `not_empty=false` 时保值走 `Incremental`，在 `not_empty=true` 且 `last_value=true` 时保值走 `Incremental`、且 `last_value=false` 时返回 `FullRecomputeFallback`（区分空集转非空 vs 仍有其它 `false`）；`Delete(match=false)`、`Update(false -> true)`、`Delete(match=true)` 且 `not_empty=true`、以及 FK 改绑可能移出 `false`/清空原宿主时，由 `plan_incremental` 显式返回 `IncrementalPlan::FullRecompute(...)`！
    - `Any`：`Create(match=true)` 或 `Update(false -> true)` 走短路 `Incremental` 直接置 `true`；`Create(match=false)` / `Delete(match=false)` / 同真值 `Update` 走 `Skip`；`Delete(match=true)`、`Update(true -> false)` 以及 FK 改绑移出 `true` 时，由 `plan_incremental` 显式返回 `IncrementalPlan::FullRecompute(...)`！
  - 每个算子均绑定独立 `ExecutionTrace`，所有测试显式断言可增量场景 `incremental_count` 递增且 `full_recompute_count` 不变、不可逆边界 `full_recompute_count` 递增且结果与全量真值一致。
- **理由**：消除 6 个聚合算子各自复制关系绑定代码导致的「多副本漂移」，同时严格兑现 Q-04 禁止在 `compute_incremental` 内偷做全量查询冒充 `Incremental` 的核心验收约束。
- **证据位置**：`src/computations/count.mbt:1-250,750-1021`、`src/storage/er_storage.mbt:724,2119,2632,2806`、`/Users/camus/Work/interqat/interaqt/src/runtime/computations/{Summation,WeightedSummation,Average,Every,Any}.ts`。
- **被否的替代方案**：为 `Every`/`Any` 维护隐藏 `matchCount`/`totalCount` 计数器从而永不返回 `FullRecompute`——直接违背 Q-04 明文验收约束（“在不可逆边界如 `Every` 最后一个 `false` 成员被删或修改显式返回 `FullRecompute`”）。
- **若错了的返工后果**：导致 `M-01` 全部聚合测试与 `M-03` `computation_generative_fuzz` 推倒重做。

### D-03：`Transform`（`DataTrack` + `EventTrack`）全作用域投影对齐与 `EventTrack` 去重模型
- **结论**：实现 `TransformHandle` 同时支持 `TransformTrack::DataTrack`（`ComputationKind::DataBased`）与 `TransformTrack::EventTrack`（`ComputationKind::EventBased`），覆盖 `Entity`、`Relation`、`Property` 全部目标作用域：
  - `DataTrack`（`Entity`/`Relation`）：`compute_full` 扫描来源记录集调用注册的 `TransformDataFn`（返回 `Array[TransformRowOutput]`：空/单/多条），对照 `_RealDictionary_` 中 `__axiom_tf__:<handle_id>:*` 索引做全量对齐（新建、原地更新、清理孤儿）；增量路径中 `Create` 插入并登记派生 ID 列表、`Update` 按索引位原地更新/增删对齐、`Delete` 精确删除全部已映射派生行并清理键；所有写库经 `ctx.storage.{create,update,delete}_in_tx` / `{create,update,delete}_relation_in_tx` 收集并返回 `ComputationOutput::Mutations(emitted)`，使 `Scheduler` 自动初始化派生行上的下游派生属性并拓扑传播至链式聚合。
  - `EventTrack`（`Entity`/`Relation`/`Property`）：订阅所有 `event_deps` 记录名及更新键；在 `apply_event` 中校验是否命中任意 `EventDepSpec`（`record_name`、`mutation_type`、`keys` 交集），**单次事件对同一 `TransformHandle` 严格去重至多调用一次回调**（防止重叠 `event_deps` 双插），返回 `Mutations(emitted)` 或 `Value(v)`；`initialize_all` 阶段 `compute_full` 对 `EventTrack` 返回 `Skip`。
  - `Property` 目标作用域：通过注册的 `TransformPropertyFn`（或同一回调返回标量值）输出 `ComputationOutput::Value(v)`。
- **理由**：完整对齐 `src/runtime/scheduler.mbt:683-686,1055-1070` 已冻结的 `Mutations` 传播协议（已由 `runtime_test.mbt:2568` 实证），同时零改动 `src/storage/` 表结构。
- **证据位置**：`src/runtime/scheduler.mbt:683-686,841-845,1055-1070`、`src/runtime/runtime_test.mbt:2065-2430,2568`、`evidence/d0/runtime_frozen_interfaces.log`。
- **被否的替代方案**：在派生实体表中硬编码 `_source_record_id` 物理列——要求用户 Schema 显式声明内部列或修改 `ERStorage`，破坏声明纯净性与独占写边界。
- **若错了的返工后果**：影响 `M-02` `Transform` 与 `M-03` 两大生成式模糊测试中的派生实体/链式聚合拓扑。

### D-04：全作用域 `StateMachine`（事务持久化 `current_state` + 关系属性修复 + 歧义 fail-fast）
- **结论**：升级 `src/computations/state_machine.mbt`：
  1. 在 `compute_full` 与 `apply_event` 中将当前状态名持久化至 `_RealDictionary_`（`__axiom_sm__:<handle_id>:<host_key>`），彻底取代仅靠反推 `compute_value` 猜测状态的脆弱逻辑（保留无持久化记录时回退 `identify_current_state` / `initial_state` 以兼容单测直调），使动态计数器（`last + 1`）与多状态同值映射准确转移且随事务原子回滚。
  2. 修复 `apply_event` 对 `Property` 宿主存在性的检查：当 `ctx.storage.table_map.is_relation_or_relation_view(entity)` 为真时调用 `ctx.find_relation_by_id(entity, hid)`，避免关系属性状态机误走 `find_one` 失败。
  3. 歧义转移拦截：扫描所有 `tr.current == current_state` 且命中 `(event, host_id)` 的转移边；若命中多条且指向不同 `tr.next` 状态，立即 `raise RuntimeError::ComputationFailed(...)` fail-fast 报错。
  4. 扩展 `Entity` / `Relation` 作用域：当 `target_scope` 为 `Entity(name)` 或 `Relation(name)` 时，状态转移后推进持久化 `current_state` 并调用注册的 `StateMutationFn`（产出 `Array[@storage.RecordMutationEvent]`），返回 `ComputationOutput::Mutations(emitted)` 参与下游传播与事务回滚。
- **理由**：直接消除现有 `StateMachineHandle` 在动态 `compute_value`、关系属性宿主与多作用域下的三处实证结构缺陷，且完全兼容现有 `StateMachineHandle::new` 公开 API。
- **证据位置**：`src/computations/state_machine.mbt:130-166,335-378`、`src/runtime/scheduler.mbt:617-622,728-752`、`/Users/camus/Work/interqat/interaqt/src/runtime/computations/StateMachine.ts` & `TransitionFinder.ts:222`。
- **被否的替代方案**：继续通过遍历 `states` 试调 `compute_value(None, None)` 猜状态——对 `counter` 流派（`event_computation_generative_fuzz` 必需）必然在第 2 跳永久失配卡死。
- **若错了的返工后果**：导致 `M-02` `Q04-C2-S1/S2` 与 `M-03` `event_computation_generative_fuzz` 全部失败。

### D-05：`ScopedSequence` 两阶段原子发号、创建期宿主边界与 Phase B 手工值可达校验协议（`design-r1` 修订，闭合 `B-03`）
- **结论**：实现 `ScopedSequenceHandle`（`kind() = EventBased`、`data_dep_sources() = []`、`event_dep_sources() = [host_entity]`），遵循 `interaqt` 创建期一次性单调发号语义、冻结 `Scheduler` 两阶段协议及 `D-01` 零内存/零 `tx_id` 持久化协调态约束，精确界定合法宿主边界与 Phase A/B 分工：
  1. **单一权威宿主边界判定（`is_dynamic_reenterable_view_host(tm, host_entity)`，构造期与运行期双入口一致执行）**：
     - **允许挂载（创建期成员身份不可变，每次 `Create` 必为物理新插，零需任何视图重入状态机）**：
       - 普通物理 `Entity`（含 `Transform` 派生实体）与普通物理 `Relation`（`JoinTable` 与 `InlineForeignKey`，含 `Transform` 派生关系）：`tm.get_view(host_entity)` 为 `None`；
       - `MergedEntity` / `MergedRelation` 的具体输入实体与具体输入关系：`tm.get_merged_entity_input(host_entity) is Some(_)` 或 `tm.get_merged_relation_input(host_entity) is Some(_)`（STI 判别列 `__type` 不可变）；
       - 纯具体输入构成的顶层或嵌套 `MergedEntity` / `MergedRelation`（如 `SqAllJob`、嵌套 `PureMid`）：要么 `tm.get_view(host_entity)` 为 `None`，要么 `v.kind` 为 `MergedEntity` / `MergedRelation` 且 `v.resolved_match_exp` 仅由不可变判别列 `@storage.merged_type_column_name`（`"__type"`）的 `Eq`/`In`/`Or`/`And` 构成（`match_exp_is_pure_discriminator(v.resolved_match_exp) == true`），且 `DerivedFieldGuard` 已将派生属性完整传播至全部具体输入。
     - **显式 fail-fast 拒绝（动态可重入视图 / 过滤视图，抛 `RuntimeError::ComputationFailed`，绝不抛 `Unsupported` 以严格保持 `REQ-07` 零 `Unsupported`）**：
       - 任意非具体合并输入的 `FilteredEntity` / `FilteredRelation`（含 1 级/多级、`BoolExp::True`、基于 `MergedEntity`/`MergedRelation` 或具体合并输入的过滤视图：`v.kind` 为 `FilteredEntity` 或 `FilteredRelation`）；
       - 包含任意过滤输入的 `MergedEntity` / `MergedRelation`（`v.kind` 为 `MergedEntity` 或 `MergedRelation` 且 `!match_exp_is_pure_discriminator(v.resolved_match_exp)`）。
     - **一致性与引导**：`ScopedSequenceHandle::from_table_map`（`table_map is Some(tm)` 时）与运行期 `compute_full`、`resolve_target_ids`、`apply_event`（经 `ctx.storage.table_map`，兜底 `schema = None` 直调构造）共享同一权威函数 `ensure_non_reenterable_host`，命中即抛类型化 `RuntimeError::ComputationFailed(computation=id, message=...)` 并明确指引改挂具体基实体/基关系并配合 `ScopedSequenceSpec.match_exp` 表达条件编号。
     - **彻底删除脆性视图状态机与跨进程 `tx_id` 依赖**：`ScopedSequenceHandle` 严禁维护任何 `__axiom_seq_pa__` / `__axiom_seq_alloc__` 视图标记键、任何 `ViewPhaseAState` 启发式反推状态机、任何 `ctx.tx.tx_id()` 持久化隔离逻辑或 Handle 内存可变缓存；其在 `_RealDictionary_` 中唯一持久化的事务态仅为作用域计数器 `__axiom_seq__:<seq_name>:<canonical_scope_json>`（与 `D-01` 完全对齐）。
  2. **Phase A（`compute_full(ctx, Some(rid))`，仅当 `initialize_all` 或新建记录目标属性为 `None | Null` 时由 `Scheduler` 调用）**：
     - 校验 `ensure_non_reenterable_host(ctx.storage.table_map)`。
     - 读取宿主记录并校验 `spec.match_exp`（不匹配直接返回 `ComputationOutput::Skip`，绝不消耗序号）。
     - 解析全部 `spec.scope`（`ScalarScope` 校验精确标量类型，`RefScope` 提取关联 ID，支持点路径经 `ctx.find_one` / 关系表逐跳解析），缺失/类型不符时 fail-fast 抛 `ComputationFailed`；拼装规范化 JSON 作用域键 `__axiom_seq__:<seq_name>:<canonical_scope_json>`。
     - 确定初始种子 `seed_before_first`：默认 `spec.initial_value - spec.step`；若配置了 `spec.initialize_from` 且当前作用域键尚不存在，扫描 `init.record_name`（过滤 `init.match_exp` 与同作用域）取已有最大值 `max_val`，取 `max(spec.initial_value - spec.step, max_val)` 作为 `seed_before_first`。
     - **并发零撞号两步协议**：
       - Step A：`ctx.storage.atomic_compare_and_set_global_in_tx(ctx.tx, counter_key, SqlValue::Null, SqlValue::Int(seed_before_first), default_value=Some(SqlValue::Null))`（在 PG 上执行 `INSERT ... ON CONFLICT ("key") DO NOTHING`，并发首插自动阻塞等待首个事务提交或回滚）；
       - Step B：`ctx.storage.atomic_increment_global_in_tx(ctx.tx, counter_key, SqlValue::Int(spec.step))`（在 PG 上行锁串行执行 `UPDATE ... SET value_int = COALESCE(value_int, 0) + step RETURNING value_int`），返回精确单调不重复序号 `allocated`（`SERIALIZABLE` 写冲突映射为 `RuntimeError::RetryableWriteConflict` 驱动重试）。
  3. **Phase B（`resolve_target_ids` + `apply_event`，真实可达的 `allow_manual_value` 校验且零重复发号）**：
     - `event_dep_sources() = [host_entity]`（经 `src/runtime/scheduler.mbt:63-69` 实证，同实体兄弟属性 `ce == e` 不会触发自循环或兄弟伪循环；若 `host_entity` 自身为派生实体则自然维持上游 `Entity -> Property` 拓扑顺序）。
     - `resolve_target_ids(ctx, ev)` 校验 `ensure_non_reenterable_host(ctx.storage.table_map)`，仅当 `ev.kind == MutationEventKind::Create && ev.record_name == host_entity` 时返回 `[ev.record_id]`，对 `Update` / `Delete` 返回 `[]`（序号一经创建不可变；单 `Action` 内 `delete_fact` + 同 ID `create_fact` 均自然按全新物理创建收敛，零状态冲突）。
     - `apply_event(ctx, create_event, Some(rid), current_val)` 校验 `ensure_non_reenterable_host(ctx.storage.table_map)`，检查**原始创建事件快照** `create_event.record.get(property)`（而非 Phase A 写回后的 `current_val`）：
       - 若 `create_event.record.get(property)` 为 `None | Some(Null)`：说明本次为常规空值创建，Phase A 已完成发号（或按 `match_exp` 跳过），直接返回 `ComputationOutput::Skip`，绝不重复发号；
       - 若 `create_event.record.get(property)` 为 `Some(manual_val)`（非空手工值，例如经 `ERStorage::create_in_tx` + `Scheduler::propagate` 写入）：先校验 `spec.match_exp`（不匹配返回 `Skip`）；匹配时若 `!spec.allow_manual_value`，立即 `raise RuntimeError::ComputationFailed(...)` 使事务回滚；若 `spec.allow_manual_value == true`，校验 `manual_val` 为合法有限数值（拒绝 `Text`/`Bool`/`NaN`/`Inf` 并抛 `ComputationFailed`），合法则返回 `ComputationOutput::Skip` 原样保留手工值且不消耗序列计数器。
  4. **独占写边界下的上游接口衔接（`O-01` 与 `O-03`）**：
     - 冻结的 `DerivedFieldGuard`（`src/runtime/protocol.mbt:435-485`）对所有 `p.computation is Some(_)` 一律在 `Controller::create_fact` 入口拦截写入（`O-01`），且不将 `FilteredEntity`/`FilteredRelation` 派生属性传播至基表（`O-03`）；冻结的 `Scheduler`（`src/runtime/scheduler.mbt:868,979-1157`）与进程局部 `TransactionConn::tx_id()`（`O-03`）已由 Cycle 20 定理 1 与双进程实证证明无法在 `src/computations/` 内以启发式状态机支持动态可重入视图。因此本任务在独占写边界内：`Q04-C2-Q1` 完整验证上述全部允许宿主上的 `Controller` 常规发号/`match_exp`/`initialize_from`/回滚/`DerivedFieldGuard` 拦截、`ERStorage::create_in_tx` + `Scheduler::propagate` 双路径 `allow_manual_value` 校验、跨进程重启一致性、以及动态可重入视图挂载的确定性 `RuntimeError::ComputationFailed` fail-fast 边界；`O-01` 与 `O-03` 留待后续具备 `src/runtime/` 与 `src/driver/` 写权限阶段统一扩展。
- **理由**：与 `interaqt` 权威语义（`ScopedSequence.ts:50-58`、`Entity.ts:301-305`）、`REQ-05`、`REQ-07`（零 `Unsupported`）、`D-01` 及冻结 `Scheduler`/`Driver` 边界 100% 自洽，彻底根除 `D-C14-03` → `D-C15-01` → `D-C17-01` → `D-C19-01`/`D-C19-02` 连续四圈视图状态机缺陷源头。
- **证据位置**：`evidence/r1/d05_redesign_taxonomy_experiment.log`（`EntityToTableMap` 11 类宿主拓扑 × `17` 允许 + `13` 拒绝 + `DerivedFieldGuard` 对齐最小实验，双端 `native`/`js` `2/2` 通过）、`src/storage/table_map.mbt:1182-1201,1454-1548,2035-2098,2447-2534`、`src/storage/atomic.mbt:235-314,559-615`、`src/runtime/scheduler.mbt:59-74,820-883,979-1157`、`src/runtime/protocol.mbt:435-485`、`/Users/camus/Work/interqat/interaqt/src/core/{ScopedSequence.ts:50-58,Entity.ts:301-305}`、`evidence/d1/frozen_12_operators_audit.log`。
- **被否的替代方案**：（1）在 `scoped_sequence.mbt` 中用持久化 `__axiom_seq_pa__` + `ctx.tx.tx_id()` + 7 态 `ViewPhaseAState` 支持动态可重入视图——Cycle 20 定理 1 证明其在冻结 `Scheduler` 下信息论不可判定，且进程局部 `tx_id()` 在双进程重启下必然碰撞（`D-C19-01`/`D-C19-02`、`B-03`）；（2）在 Handle 结构体用内存 `Map` 缓存在途状态——不受 `ROLLBACK TO SAVEPOINT` 回滚，直接违背 `D-01`（`D-C17-01`）；（3）仅保留单比特或带值 `__axiom_seq_alloc__` 而不区分同事务 Phase A→B——单 `Controller::dispatch` `Action` 内 `delete_fact` + 同 ID `create_fact`（`Case X1`）仍会抹除新标记导致下次合法重入崩溃；（4）在 `compute_full` 中检查非空值并设 `event_dep_sources() = []`——不可达死代码（`B-01`）；（5）修改 `src/runtime/` 或 `src/driver/`——违反 Q-04 独占写边界（`REQ-10`）。
- **若错了的返工后果**：导致 `Q04-C2-Q1`/`Q04-C2-Q2` 在具体/纯合并实体或过滤视图上出现误拒、漏拒或跨重启/并发漂移。

### D-06：`RealTime`、`RealDictionary`、`Custom` 与完整 12 算子统一注册契约
- **结论**：
  - `RealTimeHandle`（`DataBased`，支持 `Global` 与 `Property`）：`data_dep_sources()` 包含 `@runtime.clock_tick_event_record_name`（`"_ClockTick_"`）及 `spec.data_deps` / `spec.attribute_query`。在 `_RealDictionary_` 维护 `:last` 与 `:next` 毫秒时间戳；`compute_full` 使用 `ctx.now_ms` 执行注册的 `RealTimeValueFn` 与可选 `RealTimeNextFn`，写入 `:last` / `:next` 并返回值；收到 `_ClockTick_` 时，`Global` 在 `compute_incremental` 检查 `next_ms <= ctx.now_ms`（未到阈值直接 `Skip` 并记 `trace.record_skip()`），`Property` 在 `resolve_target_ids` 仅筛选 `next_ms <= ctx.now_ms` 的到期宿主 ID（无到期宿主返回 `[]` 并记 `skip`）；收到非 `_ClockTick_` 的数据依赖变更时立即以 `ctx.now_ms` 重算并刷新 `:next`。
  - `RealDictionaryHandle`（`DataBased`，`Global`）：解析并订阅 `spec.data_deps`（`RecordDep`、`PropertyDep`、`DictionaryDep`），调用注册的 `DictionaryComputeFn`（支持可选增量回调或全量重算），产出字典值并触发下游联动。
  - `CustomHandle`（全 4 作用域）：按 `ComputationSpec::is_event_based()` 区分 `DataBased` 与 `EventBased`；将 `spec.data_deps` 解析为结构化 `ResolvedDataDeps` 传入注册的 `CustomComputationHandlers`（含 `plan_incremental`、`compute_full`、`compute_incremental`、`apply_event`、`resolve_target_ids`），严格遵守 `spec.use_last_value` 与 `IncrementalPlan::Async` 透传；未注册必需回调时 fail-fast 抛 `RuntimeError::ComputationFailed`。
  - `ComputationCallbacks` 在保持既有 `register_count_predicate` / `register_state_value` / `register_state_target` 零破坏兼容的前提下，扩展其余算子的类型化回调注册方法；`build_computation_handle`、`register_builtin_computations`、`builtin_computation_registry`、`register_builtin_computations_on_controller` 完整注册全部 12 种内置算子工厂（`resolve_schema_handles(schema, strict=true)` 零 `Unsupported`）。
- **理由**：所有 12 算子共享统一 per-instance `ComputationCallbacks` 与 `ExecutionTraceBook`（零全局可变注册表、Perceus 零环），并完整打通 `Controller::recompute_time_dependent` 等冻结接口。
- **证据位置**：`src/core/computation.mbt:340-413`、`src/runtime/controller.mbt:531-570`、`src/runtime/protocol.mbt:175-380`、`src/computations/computations.mbt:1-102`。
- **被否的替代方案**：用全局静态 `Map` 存回调——违反 `AGENTS.md` 第 3 条与 `check_q04_gates.mjs`（`GLOBAL_MUTABLE_REGISTRY`）。
- **若错了的返工后果**：破坏公共 `.mbti` 契约与 `Q-07`/`Q-08` 下游调用兼容性。

### D-07：双轨生成式模糊测试预言机架构与可执行参考判定器
- **结论**：
  - `docs/axiom-computations-full/reference/check_q04_gates.mjs` 与 `check_q04_contracts.mjs` 作为唯一权威结构与契约判定器（18 单元矩阵 + 独占写目录边界 + PG 零孤儿库），已在 `d=0` 完成 6 组正/负向资格化验证（`evidence/d0/verifier_qualification.log`）。
  - `computation_generative_fuzz`（`src/computations/computation_generative_fuzz_test.mbt`）：使用确定性 `mulberry32(seed)` 生成含多实体、多基数关系（含自对称与 `n:n` 权重）、`FilteredEntity` / `FilteredRelation`、`DataTrack` `Transform` 派生实体、以及多级链式依赖（聚合套聚合、Filtered 视图套聚合、Transform 派生实体再聚合）的 Schema，随机执行 `30..60` 步增删改/关联操作；**每步将增量调度后的数据库状态与「独立全新数据库从零回放相同事实快照并运行 `setup` 全量重算（Full Recompute Oracle）」逐字段对账**，同时断言 `ExecutionTrace` 真实命中增量分支，并在 SQLite 与真实 PostgreSQL（单个 `with_isolated_pg_db` 库内按种子 `DROP SCHEMA public CASCADE; CREATE SCHEMA public;` 高速重置）上双路执行。
  - `event_computation_generative_fuzz`（`src/computations/event_computation_generative_fuzz_test.mbt`）：使用确定性 `mulberry32(seed)` 生成多节点 `StateMachine`（状态名与动态计数器 `compute_value` 两种流派，覆盖交互/宿主/关系链接触发）、`ScopedSequence`（多作用域 + `match_exp`）与 `EventTrack` `Transform`（多 `event_deps` 重叠去重、数组输出、条件跳过与链式 `Count`），随机驱动 `Controller.dispatch` 与存储写入 `30..60` 步，**每步与独立纯内存事件折叠参考预言机逐字段逐记录对账**，同样覆盖 SQLite 与真实 PostgreSQL。
  - 两者均通过 `@driver.get_env("AXIOM_FUZZ_SEEDS")` 支持常驻 CI `40` 种子与扩展验收 `>= 150` 种子，失败消息打印精确 `seed`、`step` 与最近操作摘要，并附生产代码坏真值对照测试（`Q04-C3-F3`、`Q04-C3-E3`）。
- **理由**：独立全新库全量重算预言机与独立纯事件折叠预言机天然不共享任何被测增量代码路径，从结构上杜绝“预言机复用被测实现导致同错同过”。
- **证据位置**：`docs/axiom-computations-full/reference/check_q04_gates.mjs`、`docs/axiom-computations-full/reference/check_q04_contracts.mjs`、`evidence/d0/gates_baseline.json`、`evidence/d0/contracts_baseline.json`、`evidence/d0/verifier_qualification.log`。
- **被否的替代方案**：在模糊测试里调用被测 handle 自己的 `compute_full` 当唯一真值——会掩盖 `compute_full` 与 `compute_incremental` 共享有缺陷的 helper 的同错问题（全新库从零重建事实 + 独立数值/事件折叠真值双保险彻底杜绝该盲区）。
- **若错了的返工后果**：导致 `M-03` 模糊套件漏检增量或事件语义缺陷，需重写预言机。

## 4. 风险清单

| 编号 | 状态 | 不确定的量 | 依赖它的决定 | 消除方式与分支 |
|---|---|---|---|---|
| `R-01` | `已退休` | `_RealDictionary_` 冒号命名空间键在事务回滚、并发原子操作与零事件污染上是否满足所有有状态算子需求（立项期义务） | `D-01`, `D-04`, `D-05`, `D-06` | **立项期已退休**：源码核实 `src/core/errors.mbt:26-49` 禁 `:`、`src/storage/global_state.mbt:265-276` 无事件副作用、实跑 `storage/atomic_test.mbt`（`[Q02-C2-S6]`）在 SQLite & 真实 PG 通过（`evidence/d0/runtime_frozen_interfaces.log`）。 |
| `R-02` | `已退休` | 冻结的 `src/core/`、`src/storage/`、`src/runtime/` 及根包 `src/` 接口与既有测试能否不经修改即承载全部 12 算子并使 `bash scripts/ci.sh` 通过（立项期义务；Cycle 5 因 `B-02` 重开，经负责人授权按方案 A 于 `origin/main` `9841612` 解除后重退休） | `D-02`, `D-03`, `D-04`, `D-05`, `D-06` | **已退休（恢复后全仓符号普查 + `origin/main` `9841612` 合并实证）**：（1）冻结运行时子包（`src/core/`、`src/storage/`、`src/runtime/`）12 算子触发与可达性核查成立（`evidence/d0/runtime_frozen_interfaces.log`、`evidence/d1/frozen_12_operators_audit.log`，`O-01` 仍有效）；（2）负责人授权执行 Cycle 5 推荐方案 A：主仓 `origin/main` 提交 `9841612` 已将 `src/vertical_spine_e2e_test.mbt:2611-2764` 解耦为空 `ComputationRegistry` 严格 `Unsupported` 校验（并同步在 `axiom-roadmap.md` 恢复 `Q-04` 为 `修复中`），已合并进 `axiom-computations-full`（零冲突、`git:write-boundary` `violations=[]`）；（3）全仓按符号普查确认无其它根包或非 `src/computations` 子包断言 Q-04 算子返回 `Unsupported`，`src/vertical_spine_e2e_test.mbt` `5/5` 通过且全量 `bash scripts/ci.sh` 通过；因合入已完工的 Q-05 `src/activity` 含纯不可变递归树 ADT，已同步精准化 `check_q04_gates.mjs` 对外包纯不可变 `Array` 树与真实可变 `mut`/`Ref` 环的区分（对 `src/computations` 及核心层保持最严格全容器检测不变）。 |
| `R-03` | `已退休` | 数值/布尔聚合在复杂拓扑（`InlineFkChild` FK 改绑、多对多对称关系 + 链接权重更新、`Filtered*`/`Merged*` 离开-外变-重入、多层聚合套聚合、`Every`/`Any` 不可逆边界、多跳中间视图与全局关系布局及 JSON 点路径）下，是否存在增量漏触、双算或 `Average` 事务回滚残留 | `D-02` | **Cycle 10 验收已退休**：`M-01` 全部 6 个聚合算子收口于 `agg_common.mbt` 单一权威引擎（含 `UnboundRelation`、`EntityLifecycle` 中间跳与 `AttributeQuery::Tree` 关系+JSON 3VL 水合），在干净克隆通过 `Q04-C1-A1..A4`（`native 50/50`、`js 50/50`）、`M-01` 47 项并发聚合差分全量预言机扫雷（SQLite & 真实 PG）、全量 `bash scripts/ci.sh`（`176/176`）、5 组生产坏真值对照及独立 `ADV-C10 Probes 1..4`（双库双端全过，`verifier_cycle10.log`）。 |
| `R-04` | `已退休` | `ScopedSequence` 两阶段 `CAS + atomic_increment` 在真实 PG 高并发抢占全新作用域与回滚场景下是否零撞号/无死锁重试耗尽；`Transform` 派生实体/关系更新删除是否触发完整下游级联且无孤儿行；`StateMachine` 动态 `compute_value` 与 `Entity`/`Relation` 作用域是否零状态漂移；`ScopedSequence` 按 `design-r1` 修订后的 `D-05` 宿主边界（允许具体物理表/具体关系/具体合并输入/纯具体合并顶层与嵌套视图，对动态可重入过滤视图双入口统一以 `ComputationFailed` fail-fast）在彻底移除 `__axiom_seq_pa__` / `__axiom_seq_alloc__` / `ViewPhaseAState` / `tx_id()` 后是否跨进程重启、单 `Action` 删后重建与 `SAVEPOINT` 零漂移 | `D-01`, `D-03`, `D-04`, `D-05`, `D-06` | **Cycle 22 验收已退休**：干净克隆（commit `64dece5` / 代码 `558ae72`）实证全包 12 算子严格注册零 `Unsupported`、`check_q04_gates.mjs` `10/10`（含全 Handle `D-01` 机检）、Contract 1 `7/7`、Contract 2 `5/5`（`12/18`，含真实 PG 多连接并发与 `SERIALIZABLE` 重试）、全仓 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native 232/232`、`js 232/232`）、生产代码零 `tx_id()`/`__axiom_seq_pa__`/`__axiom_seq_alloc__`/`ViewPhaseAState` 残留、工作者 6 组 + 独立 5 组坏真值（`ADV-BT-C22-1..5`）100% 双端捕获，以及独立对抗探针 `ADV-C22-P1..P4`（真 SQLite 文件 & 真 PG 重连重启、3 级纯合并实体/关系、对称关系、下游聚合、`Case X1`、`BusinessTransaction` `SAVEPOINT` 回滚、3VL `match_exp`、负值自种子化与 `EventTrack` `Transform` → `ScopedSequence` → `StateMachine`/`Count`）`16/16` 全绿（`evidence/cycle-22/verifier_cycle22.log`）。 |
| `R-05` | `已退休` | 两大生成式模糊套件在真实 PostgreSQL 上跑 `40` 种子常驻 CI 与 `150` 种子扩展验收时的执行耗时（`bash scripts/ci.sh` 控制在合理秒级内）及预言机对隐蔽增量/事件缺陷的检出敏感性 | `D-07` | **Cycle 23 验收已退休**：干净克隆（commit `1f826a3` / 代码 `c9b748f`）实测全仓 `bash scripts/ci.sh`（含常驻 `40` 种子两大模糊套件）退出码 `0` 仅耗时 `131s`（`wasm-gc 10/10`、`native 238/238`、`js 238/238`），`--contract all` `18/18 pass`（`Q04-C3-F1..E3` `6/6`、`native 99/99 59.2s`、`js 99/99 47.9s`、`unknownCount = 0`），`--contract 3 --fuzz-seeds 150` 双端零失败（`native 168.6s`、`js 151.5s`，总 `320.5s`）；单隔离库按种子重置 `public` schema 与 `F2` 偏离（100% 步跑 Oracle A 纯参考 + Oracle B 全新库，PG `ora_pg` 第 0/每 3/终步 + 中间步跨方言全新 SQLite）经复核满足目的且 `totalAxiomTestDbs = 0`；工作者 10 组 + 独立 8 组生产坏真值（`ADV-BT-C23-1..8`，含 `N-07` `ADV-BT-A` 3VL `under_not`、独立 Oracle B `FRESH-DB ORACLE MISMATCH` 与 `Transform` 追踪退化）`8/8` 双库双端 100% 捕获，`ADV-DIAG-C23` 实证 `inc_numeric=1276` / `inc_bool=680` / `full_bool_fb=530` / `inc_tf=357`（`evidence/cycle-23/verifier_cycle23.log`）。 |
| `R-06` | `已退休` | 并行执行期间 `Q-05`/`Q-06` 可能先行合入 `main`，最终合并 `origin/main` 并经 PR 合入后是否出现跨包交互回归或 `.mbti`/文件冲突 | `D-01`, `D-07` | **Cycle 24 验收已退休**：`M-03 Step 3.2` 同步 `origin/main`（无 rebase，祖先含 `1261a8f`/`8771a19`）并经 PR #3（`https://github.com/fluxionlab/axiom/pull/3`，`MERGED`，合入提交 `1a9dfe092de1e3c054d39a7c5a21db69493dc824`）合入 `main`；Cycle 24 独立验收者在 `origin/main` 干净克隆上复验 PR #3 全量 `185` 文件写边界（`--base HEAD^1` `violations=[]`，仅 `src/computations/pkg.generated.mbti` 变更且 `src/` 字节全同）、`check_q04_gates.mjs` `10/10`、全仓 `bash scripts/ci.sh`（`131s`，`wasm-gc 10/10`、`native 238/238`、`js 238/238`，`.mbti` 跨端 SHA-256 零分歧）、`--contract all` `18/18`、`--contract 3 --fuzz-seeds 150` `6/6`（`150` 种子零失败）及 `totalAxiomTestDbs = 0` 全绿（`evidence/cycle-24/verifier_cycle24.log`）。 |

## 5. 验收契约

### 契约 1（对应核心目标 1：全部内置数据驱动计算算子与严格 `plan_incremental` 协议）
- **人口的权威来源**：`docs/axiom-computations-full/reference/check_q04_contracts.mjs` 中 `CONTRACT_CELLS` 属于 Contract 1 的全部 7 个结构化契约单元（`Q04-C1-A1`, `Q04-C1-A2`, `Q04-C1-A3`, `Q04-C1-A4`, `Q04-C1-T1`, `Q04-C1-R1`, `Q04-C1-D1`）× 双后端（`native`, `js`）× 双数据库（SQLite, 真实 PG `127.0.0.1:55439`），以及 `check_q04_gates.mjs` 从 `src/**/moon.pkg` 结构发现的全部子包 + `git:write-boundary` + `pg:isolation`。
- **信任基**：MoonBit 1.0 编译器与 `moon test -v` 输出格式、本机 SQLite（`-lsqlite3` / `node:sqlite`）、隔离 Docker PostgreSQL `axiom-pg-test`（`127.0.0.1:55439`）及仓库既有门禁 `bash scripts/ci.sh`。
- **未知即失败**：任何测试名中出现未登记的 `[Q04-...]` 标签或 `src/` 下出现未登记的 `moon.pkg` 子包均归类为 `UNKNOWN` 并导致判定器非零退出；任何单元在 `native` 与 `js` 通过数不等（`nativeOk != jsOk`）或为 `0` 均判定失败。
- **残余容忍**（抄录自 Task 价值判断）：核心语义不变量残余缺陷容忍度为 **0**；编译警告、`.mbti` 漂移、独占写目录越界、架构 DAG 违例、Perceus 可变引用环与 `axiom_test_*` 孤儿库容忍度均为 **0**。
- **资格化方式**：已在立项期于独立克隆完成正/负向对照（`evidence/d0/verifier_qualification.log`：`NEG-0..NEG-5` 验证 `UNKNOWN_PKG`、`WRITE_BOUNDARY_VIOLATION`、`PERCEUS_MUTABLE_CYCLE`、`GLOBAL_MUTABLE_REGISTRY`、`UNKNOWN_TAG` 全部准确拒收，正向探针 `Q04-C1-A1` 在 `native`/`js` 准确计数通过）；每个里程碑交付前另对生产代码执行坏真值注入自查。
- **真实切片运行结果（立项期 `d=0` 基线）**：
  - 清单位置：`evidence/d0/contracts_baseline.json`、`evidence/d0/gates_baseline.json`。
  - 计数：Contract 1 单元 `passed = 0`, `failed(missing) = 7`, `unknown = 0`（基线 `src/computations` 既有测试 `native 12/12`、`js 12/12` 全绿）；结构门禁 `passed = 8`（6 个子包 + `git:write-boundary` + `pg:isolation`）, `failed = 0`, `unknown = 0`。
  - 实测单位成本：`check_q04_gates.mjs` 处理 `6` 个子包（`>= 5`），单包中位耗时 **`7.15 ms`**（总耗时 `140 ms` 含 git + PG 检查）；`check_q04_contracts.mjs` 运行 `src/computations` 双后端 `12` 个测试总耗时 **`358.86 ms`**（`native 47.30 ms`、`js 143.85 ms`）。

### 契约 2（对应核心目标 2：全部内置事件驱动计算算子与并发安全单调序列）
- **人口的权威来源**：`docs/axiom-computations-full/reference/check_q04_contracts.mjs` 中 `CONTRACT_CELLS` 属于 Contract 2 的全部 5 个结构化契约单元（`Q04-C2-S1`, `Q04-C2-S2`, `Q04-C2-T2`, `Q04-C2-Q1`, `Q04-C2-Q2`）× 双后端（`native`, `js`）× 双数据库（SQLite, 真实 PG `127.0.0.1:55439`，含真实 PG 多连接并发 `ScopedSequence`），叠加 `check_q04_gates.mjs`。
- **信任基**：同契约 1。
- **未知即失败**：同契约 1。
- **残余容忍**（抄录自 Task 价值判断）：事件驱动状态机转移、动态 `compute_value`、事件 `Transform` 重叠去重与 `ScopedSequence` 并发零撞号残余缺陷容忍度为 **0**；门禁与隔离库残余容忍为 **0**。
- **资格化方式**：同契约 1，叠加 `M-02` 生产代码坏真值对照（如移除 `ScopedSequence` 原子递增锁或破坏 `StateMachine` 持久化状态 / 歧义检测时在 `native` & `js` 立即失败）。
- **真实切片运行结果（立项期 `d=0` 基线）**：
  - 清单位置：`evidence/d0/contracts_baseline.json`、`evidence/d0/gates_baseline.json`。
  - 计数：Contract 2 单元 `passed = 0`, `failed(missing) = 5`, `unknown = 0`；结构门禁 `8/8` 通过。
  - 实测单位成本：同契约 1（单包中位 `7.15 ms`，`src/computations` 双后端测试 `358.86 ms`；全仓 `bash scripts/ci.sh` 基线实测约 `40 s`）。

### 契约 3（对应核心目标 3：双轨生成式模糊测试防线、独占写边界与合入 `main` 终态复验）
- **人口的权威来源**：`docs/axiom-computations-full/reference/check_q04_contracts.mjs` 中 `CONTRACT_CELLS` 属于 Contract 3 的全部 6 个结构化契约单元（`Q04-C3-F1`, `Q04-C3-F2`, `Q04-C3-F3`, `Q04-C3-E1`, `Q04-C3-E2`, `Q04-C3-E3`）× 双后端（`native`, `js`），涵盖 `40` 种子常驻 CI 与 `AXIOM_FUZZ_SEEDS=150` 扩展种子运行、生产代码坏真值对照日志、`check_q04_gates.mjs`（含 `git:write-boundary` 与 `pg:isolation`）、全量 `bash scripts/ci.sh`，以及最终 `origin/main` 干净克隆复验。
- **信任基**：同契约 1，外加确定性 `mulberry32` 种子空间（`1..40` 常驻 CI，`1..150` 扩展验收）与 GitHub PR 合入后的 `origin/main` 不可变提交树。
- **未知即失败**：同契约 1。
- **残余容忍**（抄录自 Task 价值判断）：两个模糊预言机在 `40` 种子 CI 与 `>= 150` 种子扩展验收中失败容忍度为 **0**；生产代码坏真值对照检出漏网容忍度为 **0**；独占写边界违例与孤儿库容忍度为 **0**。
- **资格化方式**：判定器脚本已于 `d=0` 完成资格化（`evidence/d0/verifier_qualification.log`）；两大模糊预言机本身在 `M-03 Step 3.1` 建成时必须完成生产代码坏真值注入对照（注入 `src/computations/` 增量偏移、陈旧均值、错误 `Every`/`Any` 退化、漏转移、重复事件去重失效、序号碰撞等故障，确认双后端均在明确 `seed + step` 立即变红，还原后全绿）。
- **真实切片运行结果（立项期 `d=0` 基线）**：
  - 清单位置：`evidence/d0/contracts_baseline.json`、`evidence/d0/gates_baseline.json`。
  - 计数：Contract 3 单元 `passed = 0`, `failed(missing) = 6`, `unknown = 0`；总进度 `q04-contract-cells-passing = 0/18`。
  - 实测单位成本：同契约 1；参考上一任务 `Q-03` 三大存储模糊套件在 `150` 种子扩展压测下的实测耗时（`native 78s`、`js 61s`，见 `docs/axiom-erstorage-views-and-fuzz/retro.md:809`），预计本任务两大计算模糊套件 `40` 种子常驻 CI 约 `10–20s`、`150` 种子扩展压测约 `40–75s`。

## 6. 圈计划

| 里程碑 | 状态 | 前置 | 可观察结果 | 覆盖要求 | 退休风险 | 进度量 | 预计圈数及依据 |
|---|---|---|---|---|---|---|---|
| `M-01` | `已完成` | 无 | 竖切闭环：共享聚合绑定引擎 + 全部 6 个数值与布尔聚合算子（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`）严格落实 `plan_incremental` 与不可逆边界显式 `FullRecompute`，并在 `M-01` 聚合差分全量预言机扫雷及 SQLite & 真实 PG × `native` & `js` 通过 `Q04-C1-A1..A4` | `REQ-01`, `REQ-02`, `REQ-10`（部分） | `R-03` | `q04-contract-cells-passing(up)`: `0 -> 4` | 原预计 `2–3` 圈（Cycle 5 校准预计第 6 圈闭合）；Cycle 9 复评校准于 Cycle 10 闭合；**实测于 Cycle 10 干净克隆独立验收 `已完成`**（`R-03` 已退休、`176/176` CI 全绿） |
| `M-02` | `已完成` | `M-01` | 剩余 6 个内置算子全面闭环：`Transform`（`DataTrack` + `EventTrack`）、`RealTime`、`RealDictionary`、`Custom`、全作用域 `StateMachine`（事务持久化 `current_state` + 关系属性 + 歧义拦截）与并发安全 `ScopedSequence`（含真实 PG 多连接并发零撞号及 `design-r1` 清晰宿主边界）；全部 12 算子严格注册零 `Unsupported`，通过 `Q04-C1-T1/R1/D1` 与 `Q04-C2-S1/S2/T2/Q1/Q2` | `REQ-03`, `REQ-04`, `REQ-05`, `REQ-06`, `REQ-07`, `REQ-10`（部分） | `R-04` | `q04-contract-cells-passing(up)`: `4 -> 12` | 原预计 `2–3` 圈（Cycles 11–13）；Cycles 11–19 闭合 12/12 算子、`12/18` 契约与全 Handle `D-01` 机检；Cycle 20 裁定 `再设计`（`B-03`、`reentries: 1`），`design-r1` 修订 `D-05` 后**实测于 Cycle 22 干净克隆独立验收 `已完成`**（`D-C19-01`/`D-C19-02` 彻底根除、`R-04` 已退休、`232/232` CI 全绿、`ADV-C22-P1..P4` `16/16` 与 `ADV-BT-C22-1..5` `5/5` 全过） |
| `M-03` | `已完成` | `M-02` | 双轨生成式模糊防线（`computation_generative_fuzz` + `event_computation_generative_fuzz`）在 SQLite & 真实 PG 通过 `40` 种子 CI 与 `150` 种子扩展压测及生产代码坏真值对照（`12 -> 18`）；合并最新 `origin/main`、通过全量 `bash scripts/ci.sh` 后经 PR 合入 `main`，并在 `origin/main` 干净克隆上全量复验通过 | `REQ-08`, `REQ-09`, `REQ-10`, `REQ-11` | `R-05`, `R-06` | `q04-contract-cells-passing(up)`: `12 -> 18` | 预计 `2–3` 圈（Cycle 21 复评确认校准为 Cycles 23–25）；**实测提前于 Cycle 24 `已完成`**（Cycle 23 验收通过 `Step 3.1` 退休 `R-05`；Cycle 24 于 PR #3 合入 `origin/main` `1a9dfe0` 后在 `origin/main` 干净克隆全量复验 `bash scripts/ci.sh` `238/238`、`18/18` 契约、`150` 种子零失败、`check_q04_gates.mjs` `10/10` 与 `violations=[]` 全部通过，退休 `R-06`） |

### 6.1 验收命令与量反映不了的完成条件

- **`M-01` 验收命令**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`Q04-C1-A1..A4` `4/4` 等量通过，`unknownCount = 0`，`gatesExit = 0`）
  - `bash scripts/ci.sh`（待审时全量运行）与 `moon info --target native ./src && moon info --target js ./src`（仅 `src/computations/pkg.generated.mbti` 变更且跨后端零分歧）
  - 量反映不了的完成条件（含 Cycle 9 运行期复评修订）：
    1. 所有 `Q04-C1-A1..A4` 测试均同时覆盖 SQLite 与真实 PG（`127.0.0.1:55439`）；显式断言 `ExecutionTrace` 增量命中与 `Every`/`Any` 不可逆边界 `FullRecompute`；零增量内偷查全表；留存 `M-01` 生产代码坏真值自查日志；检查点已推送至 `origin axiom-computations-full`。
    2. **Cycle 9 复评补充的结构性收口条件（一次性闭合 `状态模型缺维度 · src/computations` 全部同类）**：闭合 `D-C8-01`（多跳嵌套路径中间跳实体生命周期依赖）、`D-C8-02`（消除 `Unbound` 对实体与 `JoinTable`/`InlineForeignKey`/`FilteredRelation`/`MergedRelation` 关系的混同，含 `source.*`/`target.*`/嵌套端点路径与物理外键宿主订阅，覆盖 `Global` 与 `Property(property_name=None)`）与 `N-04`（关系跳后接 JSON 列的叶段解析 + 本地 JSON 点路径字段监听防误 `Skip`）。
    3. **Cycle 9 复评前移的验证方法（终结串行手工排雷）**：`M-01 Step 1.2` 必须建成并运行 **`M-01` 聚合差分全量预言机扫雷套件**（覆盖全部绑定形态 × 6 聚合算子 × 3VL/全算子/JSON 点路径/1–2 跳含中间 `FilteredEntity`/`source.*`/`target.*`/单事务多写与回滚，每步与独立全新库全量重算预言机及权威查询在 SQLite & 真实 PG × `native` & `js` 上零漂移，并留存坏真值敏感性自检日志，同时作为 `M-03` `computation_generative_fuzz` 可复用底座）。
    4. **有界门禁口径（`N-03`）**：维持既有 `check_q04_gates.mjs` `9/9` 全绿，不再追逐 `EXP-C8-7` 这类掩盖当前树 `0` 成员的开放文本合成 AST 正则写法。
- **`M-02` 验收命令**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`7/7` 退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2`（`5/5` 退出码 `0`）
  - `bash scripts/ci.sh`（待审时全量运行）与 `moon info --target native/js` 零跨后端分歧
  - 量反映不了的完成条件（含 Cycle 18 复评与 **`design-r1` 再设计修订，闭合 `B-03`**）：
    1. 全部 12 算子均经 `resolve_schema_handles(..., strict=true)` 零 `Unsupported` 通过；`ScopedSequence` 真实 PG 多连接并发测试零撞号且事务回滚无脏号；`StateMachine` 覆盖动态计数器 `compute_value`、关系属性宿主与歧义 fail-fast；留存 `M-02` 生产代码坏真值自查日志；检查点已推送至 `origin axiom-computations-full`。
    2. **保留 `D-01` 零 Handle 内存事务状态结构门禁（Cycle 18 成果，已于 Cycle 19 复验闭合 `D-C17-01`）**：保持 `check_q04_gates.mjs` 面向全部结构发现 `impl @runtime.ComputationHandle` 结构体的 `D-01` 机检全绿（`10/10`，`ADV-GATE-V4` 已由 Cycle 20 `N-09` 关闭为有界残余，不再扩写开放文本正则）。
    3. **`design-r1` `D-05` 收口条件（替代已由 Cycle 20 定理 1 证伪的旧动态可重入视图状态机条款）**：
       - 在 `src/computations/scoped_sequence.mbt` 中彻底删除 `__axiom_seq_pa__`、`__axiom_seq_alloc__`、`ViewPhaseAState`/`ViewPhaseANote`、`view_delete_sources_for_host` 及一切对 `ctx.tx.tx_id()` 的持久化隔离读取/写入；`_RealDictionary_` 中仅保留作用域计数器 `__axiom_seq__:<seq_name>:<canonical_scope_json>`；
       - 落实单一权威 `is_dynamic_reenterable_view_host(tm, host_entity)` 与 `ensure_non_reenterable_host`（在构造期 `from_table_map` 与运行期 `compute_full`/`resolve_target_ids`/`apply_event` 双入口一致生效），对全部允许宿主（普通物理实体/关系、`MergedEntity`/`MergedRelation` 具体输入、纯具体输入构成的顶层与嵌套 `MergedEntity`/`MergedRelation`、`Transform` 派生实体/关系）完整支持全部 `REQ-05` 能力（含 `Case X1` 单 `Action` 删后同 ID 重建、跨进程/重启一致性与 `SAVEPOINT` 双向回滚），对全部动态可重入/过滤视图（`FilteredEntity`、`FilteredRelation` 及含任意过滤输入的 `MergedEntity`/`MergedRelation`）统一以 `RuntimeError::ComputationFailed(...)` fail-fast 拒绝（绝不抛 `Unsupported`）；
       - 清理/替换原专测动态可重入视图 `ViewPhaseAState` 的旧测试文件（`scoped_sequence_view_lifecycle_test.mbt`、`scoped_sequence_d_c17_01_test.mbt` 及 `scoped_sequence_contract_test.mbt` 末尾 `D-C14-03` 过滤视图用例），新增覆盖全部 11 类宿主拓扑（允许类端到端发号/双路径 `allow_manual_value`/`Case X1`/跨进程模拟与 `SAVEPOINT` 回滚 + 拒绝类构造期/运行期 `schema=Some`/`schema=None` `ComputationFailed` 零 `Unsupported`）的双库双端回归与针对性生产坏真值对照。
- **`M-03` 验收命令**：
  - `Step 3.1`（分支复验）：`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`（`18/18` 退出码 `0`）、`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150`（`6/6` 退出码 `0`）、`bash scripts/ci.sh`（退出码 `0`）与生产代码坏真值对照日志；其中 `computation_generative_fuzz` 须落实 `D-07` 与 `N-07`（`ADV-BT-A` 备忘）双保险，对核心数值/布尔/3VL 聚合叠加不共享生产 `compute_full` 的独立参考真值断言。
  - `Step 3.2`（合入 `main` 与终态复验）：工作者先执行 `git fetch origin && git merge origin/main`（禁用 rebase）、通过全量 `bash scripts/ci.sh` 与 `150` 种子扩展测试后推送 `origin axiom-computations-full`、执行 `gh pr create --fill` 与 `gh pr merge --merge`；独立验收者在 **`origin/main` 干净克隆** 上复跑 `bash scripts/ci.sh`、`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`、`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150`、`node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 与 `moon info --target native/js` 零分歧，全部退出码 `0` 且 `axiom_test_<wt_hash>_*` 零孤儿库。

### 6.2 初始步划分

- **`M-01 Step 1.1`**：抽离共享聚合绑定引擎 `agg_common.mbt`，加固 `Count` 全作用域/视图/嵌套聚合，实现 `Summation`、`WeightedSummation` 与 `Average`（事务内 `_RealDictionary_` sum/count 持久化与回滚），扩展 `ComputationCallbacks` 与工厂注册，完成 `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3` 双库双后端测试并推送检查点至 `origin axiom-computations-full`（`M-01` 保持 `开放`；Cycle 3 已验收 `接受`）。
- **`M-01 Step 1.2`**（Cycle 9 复评修订收口步，**须起新工作者**）：在已完成 `Every`/`Any`、单权威引擎收口（`D-C4-01`/`D-C6-01`/`D-C6-02`/`D-C7-01`）基础上，一次性结构闭合 `状态模型缺维度` 全部同类（`D-C8-01`、`D-C8-02`、`N-04`），建成并跑通 **`M-01` 聚合差分全量预言机扫雷套件**（SQLite & 真实 PG × `native` & `js` 零漂移 + 坏真值敏感性自查），通过全量 `bash scripts/ci.sh`、`check_q04_gates.mjs` 与 `Q04-C1-A1..A4`，推送检查点并标 `M-01` 为 `待审`。
- **`M-02 Step 2.1`**：实现 `Transform`（`DataTrack` + `EventTrack` 全作用域投影对齐、`_RealDictionary_` 映射追踪、多 `event_deps` 重叠去重）、`RealTime`（全局+属性、`_ClockTick_`、持久化 `last`/`next_recompute_time`）、`RealDictionary` 与 `Custom`（数据/事件双轨与 `Async` 透传），通过覆盖全作用域/多事件/时间边界/回滚的组合参考自扫完成 `Q04-C1-T1`、`Q04-C1-R1`、`Q04-C1-D1` 与 `Q04-C2-T2`（Contract 1 达 `7/7`），推送检查点（`M-02` 保持 `开放`）。
- **`M-02 Step 2.2`**（**`design-r1` 再设计修订收口步**，须起全新工作者）：在已完成 12/12 严格注册、Contract 1 `7/7` + Contract 2 `5/5`、全仓 CI、`D-C14-01`/`D-C14-02`/`D-C17-01` 与全 Handle `D-01` 机检基础上，按 `design-r1` 修订后的 `D-05` 在 `src/computations/scoped_sequence.mbt` 中彻底删除 `__axiom_seq_pa__`、`__axiom_seq_alloc__`、`ViewPhaseAState`/`ViewPhaseANote`、`view_delete_sources_for_host` 及所有 `ctx.tx.tx_id()` 持久化逻辑；落地单一权威 `is_dynamic_reenterable_view_host` + `ensure_non_reenterable_host`（构造期与运行期双入口一致对动态可重入/过滤视图抛 `RuntimeError::ComputationFailed`，绝不抛 `Unsupported`）；清理旧动态视图状态机测试并补齐覆盖 11 类宿主拓扑（普通实体/关系、具体合并输入、纯具体顶层与嵌套合并实体/关系含 `SqAllJob`、`Transform` 派生实体/关系、`Case X1` 单 `Action` 删后同 ID 重建、跨进程/重启与 `SAVEPOINT` 回滚，以及全部过滤视图 fail-fast 拒绝）的双库双端回归与坏真值对照；跑通全量 `bash scripts/ci.sh`、`check_q04_gates.mjs`（`10/10`）、`--contract 1`/`--contract 2` 与跨端 `.mbti` 零分歧，推送检查点并重标 `M-02` 为 `待审`。
- **`M-03 Step 3.1`**：复用 `M-01` 聚合预言机底座与 `M-02` 参考扫雷建成完整 `computation_generative_fuzz`（独立全新库全量重算预言机 + `N-07` 不共享生产 `compute_full` 的独立参考真值双保险，含聚合套聚合、Filtered 视图套聚合、Transform 派生实体再聚合）与 `event_computation_generative_fuzz`（独立事件折叠预言机），完成 SQLite + 真实 PG × `native` + `js` `40` 种子 CI 与 `AXIOM_FUZZ_SEEDS=150` 扩展压测、生产代码坏真值注入对照日志与 `Q04-C3-F1..E3` 全部 `6/6`（总进度 `18/18`），推送检查点至 `origin axiom-computations-full`（`M-03` 保持 `开放`，先在分支完成独立验收后再合入 `main`）。
- **`M-03 Step 3.2`**：拉取并合并最新 `origin/main`（`git merge origin/main`，禁用 rebase），全量复跑 `bash scripts/ci.sh`、`check_q04_contracts.mjs --contract all` 与 `AXIOM_FUZZ_SEEDS=150` 全绿后推送分支，执行 `gh pr create --fill` 与 `gh pr merge --merge` 合入 `main`，标 `M-03` 为 `待审` 交由独立验收者在 `origin/main` 干净克隆上完成终态核验。

## 7. 估算与硬预算

- **预计总圈数 `C = 25`**（历史演变：`8`（立项 `d0`）→ `12`（Cycle 5 复评恢复校准）→ `16`（Cycle 9 复评校准）→ `20`（Cycle 16 复评校准）→ `22`（Cycle 18 复评校准）→ **`25`（Cycle 21 运行期复评复核 `design-r1` 后正式确认）**：已用 `21` 圈（含 Cycle 20 复评与本轮 Cycle 21 `design-r1` 复核；`design-r1` 再设计不另计圈）+ `1` 圈（Cycle 22 `M-02` 按新 `D-05` 收口与独立验收闭合）+ `2` 圈（Cycles 23–24 `M-03 Step 3.1` 双轨模糊套件与分支验收，含 `N-07` 双保险与 1 圈缓冲）+ `1` 圈（Cycle 25 `M-03 Step 3.2` 合入 `main` 与 `origin/main` 干净克隆终态复验））。
- **实测单位成本（立项参考 vs 本任务 Cycles 1–20 实测）**：
  - 立项参考（`Q-03` 实测均值）：工作者 `18.3 min/步`、验收者 `8.3 min/圈`、独立评审 `4.75 min/轮`、复评率 `0.00`。
  - **本任务 Cycles 1–20 实测**：
    - 工作者（15 步合计 `365 min`）：总均值 **`24.3 min/步`**（`M-01` 8 步均值 `20.0 min/步`；`M-02` 7 步均值 `29.3 min/步`）。
    - 独立验收者（15 圈合计 `220 min`）：总均值 **`14.7 min/圈`**（`M-01` 8 圈均值 `13.4 min/圈`；`M-02` 7 圈均值 `16.1 min/圈`，含干净克隆全仓 CI 与双库双后端对抗探针）。
    - 独立评审（立项 2 轮 + 运行期 6 轮，含 Cycle 21，前 7 轮合计 `~48 min`）：均值 **`~6.9 min/轮`**；运行期复评频率 `6/21 = 0.29`。
    - 本地判定器开销：`check_q04_gates.mjs` `~285 ms`（单包中位 `10.05 ms`），`src/computations` 双后端测试 `~45–55 s`，全量 `bash scripts/ci.sh` 约 `105–135 s`（238 项）。
- **假设与下一次核对点**：
  - 进度量维持 `q04-contract-cells-passing(up)`（当前 `12/18`，`M-02` 收口后立即在 `M-03` 推进 `12 -> 18`）。
  - 核对点 1（**已命中**）：`Cycle 10` 结束时 `M-01` 达成 `已完成` 且 `R-03` `已退休`（命中）。
  - 核对点 2（**已命中 · Cycle 22**）：`Cycle 22` 独立验收者在干净克隆上确认 `D-C19-01`/`D-C19-02` 根除、全部 11 类宿主拓扑与 `ADV-C22-P1..P4` / `ADV-BT-C22-1..5` 通过，正式将 `M-02` 标为 `已完成`、`R-04` 标为 `已退休`（`milestones: 2/3`、`risks: 4/6`、`progress = 12/18`、`next-step = M-03 Step 3.1`）（命中）。
  - 核对点 3（**已提前命中 · Cycle 23**，Cycle 21 复评原定 `Cycle 24` 结束）：`M-03 Step 3.1` 于 Cycle 23 干净克隆独立验收通过（`Q04-C3-F1..E3` `6/6`、`progress = 18/18`、`40` 种子 CI `131s` + `150` 种子双端扩展压测零失败 + 工作者 10 组与独立 8 组生产坏真值 100% 捕获，`R-05` `已退休`，`risks: 5/6`，`next-step: M-03 Step 3.2`）。
  - 核对点 4（**已提前命中 · Cycle 24**，Cycle 21 复评原定 `Cycle 25` 结束）：`M-03 Step 3.2` 完成 `origin/main` 合并与 PR #3 合入 `main`（`1a9dfe0`），经 Cycle 24 独立验收者在 `origin/main` 干净克隆全量终态复验通过（`R-06` `已退休`、`risks: 6/6`、`M-03` `已完成`、`milestones: 3/3`、`progress: 18/18`、`status: 已完成`，低于 `C = 25` 提前 1 圈收官）。
  - **Cycle 20/21 运行期复评与 `design-r1` 再设计核对**：Cycle 20 独立评审以定理 1 证明冻结 `Scheduler` + 进程局部 `tx_id()` 下动态可重入视图 `ScopedSequence` 启发式状态机信息论不可解，裁定 `再设计`（`reentries: 0 -> 1`、`B-03`、`O-03`）；`design-r1` 经最小实验验证 `EntityToTableMap` 11 类宿主拓扑分类（`evidence/r1/d05_redesign_taxonomy_experiment.log`）并修订 `D-05`、`R-04`、§6 与 §7；**Cycle 21 独立评审亲自核验 `diff design-r1`、`table_map.mbt`、`er_storage.mbt`、`relation_writes.mbt`、`filtered_views.mbt`、`protocol.mbt` 与 `scheduler.mbt` 源码后确认 `B-03` 闭合成立，经 `snapshot review-c20` 正式落盘 `C = 25`、推进 `cycle: 21/25` 与 `next-step: M-02 Step 2.2` 裁定 `继续`**。
  - **Cycle 5 运行期复评估算实测核对（历史保留）**：`M-01` 已用 4 圈仍未闭合，建议恢复后将 `C` 由原 `8` 修正为 `11–12`。
  - **Cycle 9 运行期复评估算实测核对（历史保留）**：`M-01` 历 8 圈累出 9 张 B 类卡片，前移 `M-01` 聚合差分预言机扫雷并起新工作者一次性收口，将 `C` 由 `12` 校准为 `16`（于 Cycle 10 成功命中核对点 1）。
  - **Cycle 16 运行期复评估算实测核对（历史保留）**：`M-02` 历 5 圈已实现全部 12 算子并达成 `12/18` 契约全绿与 `228/228` 全仓 CI，仅余 `D-C15-01`；起全新工作者消除跨事务 pending 态，将 `C` 由 `16` 校准为 `20`（Cycle 17 闭合 `D-C15-01` 但违背 `D-01` 引入 `D-C17-01` 致核对点 2 未命中）。
  - **Cycle 18 运行期复评估算实测核对**：`M-02` 已闭合 `D-C15-01` 与全部 12/18 契约及 `234/234` CI，全包 12 算子普查证实仅 `ScopedSequenceHandle.phase_a_view_allocs` 违背 `D-01`；要求起全新工作者从干净 `HEAD` 彻底移除该内存缓存回归 `D-01`、在 `check_q04_gates.mjs` 固化全 Handle `D-01` 机检并补齐多作用域/`SAVEPOINT`/多 `propagate()`/`initialize_all` 视图生命周期参考模型扫雷，将 `C` 由 `20` 校准为 `22`（剩余 `3–4` 圈约 `2–2.5 h` 活动墙钟，设 Cycle 19 为 `M-02` 终极核对点）。
- **硬预算**（与估算独立）：
  - 付费外部 API 调用硬上限：`0`（来源：Task 价值判断；已用量：`0`）。
  - 宿主机 `127.0.0.1:5432` 与非自身测试库触碰上限：`0`（来源：`AGENTS.md` 与 Task 价值判断；已用量：`0`）。
  - 其它子包文件改动硬上限：`0`（来源：Q-04 并行 worktree 独占写边界；已用量：`0`；**Cycle 5 复评在突破本硬预算前依固定约束 5 判 `停止尝试`**）。
  - 用户未设墙钟或圈数硬上限（遵循固定约束 7，以有界有效推进为准）。
