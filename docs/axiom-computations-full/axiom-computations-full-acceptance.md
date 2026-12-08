# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

无（当前里程碑 **`M-02`** 尚无未闭合缺陷）。

### 前序已完成里程碑 `M-01` 闭合汇总（Cycle 10 独立复验 `已完成`，`R-03` `已退休`）
- `D-C8-01`（`已闭合` · Cycle 10 复验通过）：`状态模型缺维度 · src/computations`——多跳嵌套路径中间跳实体生命周期依赖（`NestedDepRule::EntityLifecycle`）与关系跳后接 JSON 叶子路径（`N-04(1)`）已在 commit `ff3c86f` 闭合，经干净克隆 `Q04-C1-A1..A4`（`50/50`）、`M-01` 47 项并发聚合差分全量预言机扫雷、全仓 `bash scripts/ci.sh`（`176/176`）及独立对抗探针 `ADV-C10 Probe 2/4`（3 跳含中间 `FilteredEntity` + `FilteredRelation` + JSON + `Not(...)`、2 跳 `MergedRelation`/`Symmetric` + JSON，SQLite & PG × `native` & `js`）复验闭合。
- `D-C8-02`（`已闭合` · Cycle 10 复验通过）：`状态模型缺维度 · src/computations`——`AggRelationBinding::UnboundRelation` 消除 `Unbound` 对实体与关系/关系视图的混同，已在 commit `ff3c86f` 闭合，经干净克隆专项回归、`M-01` 差分预言机扫雷、`ExecutionTrace` 增量断言及独立对抗探针 `ADV-C10 Probe 1/3/4`（合成基表 `MergedEntity` + `InlineFK`、纯 `InlineFK` `Every`/`Any`、链接+端点 JSON、关系宿主属性、回调与对称关系，SQLite & PG × `native` & `js`）复验闭合。
- `N-04(1)/(2)`（`已闭合` · Cycle 10 复验通过）：关系跳后接 JSON 列（`segs[walked_hops]` + `AttributeQuery::Tree` SQL 3VL 水合）与本地 JSON 点路径顶层列监听（严格 O(1) 增量且不误 `Skip`）均经双库双后端与冲突 `meta` 列对抗探针 `ADV-C10 Probe 2/3` 复验闭合。
- `M-01` 全部 9 张历史阻塞卡片（`D-C1-01`、`D-C1-02`、`D-C2-01`、`D-C4-01`、`D-C6-01`、`D-C6-02`、`D-C7-01`、`D-C8-01`、`D-C8-02`）已全部闭合。

## 根因与范围

1. **`M-01` 正式收口（Cycle 10）**：`状态模型缺维度 · src/computations` 与 `多副本漂移 · src/computations` 全部结构性收口并经独立全新库全量重算差分预言机扫雷及独立 `ADV-C10 Probes 1..4` 复验无漂移；`M-01` 标为 `已完成`，`R-03` 标为 `已退休`，里程碑推进至 **`M-02`**（`milestones: 1/3`、`risks: 3/6`）。
2. **`M-03` 备忘（来自 Cycle 10 独立坏真值检查 `ADV-BT-A`）**：当前 `M-01` 扫雷对 `inc vs fresh-DB setup()` 同用 `hydrate_relation_path_atom` 的坏真值不敏感（生产 3VL 正确性由专项直接真值断言与 `ADV-C10 Probe 2` 确立）；在 `M-03` 建成最终 `computation_generative_fuzz` 时须按 `D-07` 保留与实现解耦的直接参考真值 / SQL 校验，防范 `compute_full` 与 `compute_incremental` 同错同过。
3. **`M-02 Step 2.1` 范围与前置账本约束**：
   - 覆盖设计文档 `D-01`、`D-03`、`D-06`、`REQ-03`、`REQ-06`、`REQ-07` 与契约单元 `Q04-C1-T1`、`Q04-C1-R1`、`Q04-C1-D1`、`Q04-C2-T2`；
   - 须落实立项账本注意事项 **`N-01`**（`Transform` `DataTrack` 派生 `Relation` 在 `_RealDictionary_` 追踪映射须同时适配 `JoinTable` 与 `InlineForeignKey` 布局的删除/更新与孤儿清理）与 **`N-02`**（`Custom` 同时声明非空 `data_deps` 与 `event_deps` 时须有明确不静默吞事件的归类或 fail-fast 行为）；
   - 沿用 Cycle 9 运行期复评纪律：交验前须完成覆盖全作用域/多事件/时间边界/回滚路径的**系统化组合参考矩阵自扫**与生产代码坏真值敏感性自检，避免 `M-02` 重演逐圈手工排雷。

## 下一步要达成的结果

- **归属与里程碑状态**：**`M-02 Step 2.1`**（派发新工作者；`M-02` 保持 **`开放`**，不标 `待审`——`StateMachine` 全作用域升级与 `ScopedSequence` 将于 `M-02 Step 2.2` 补齐后统一标 `M-02` `待审`）。
- **必须成立的不变量、输入范围与判定标准**：
  1. **`Transform` 双轨全作用域派生投影（`Q04-C1-T1` 与 `Q04-C2-T2`，`REQ-03`、`D-03`、`N-01`）**：
     - **`DataTrack`（`Q04-C1-T1`）**：支持 `Entity`、`Relation`（同时覆盖 `JoinTable` 与 `InlineForeignKey` 布局）与 `Property` 目标作用域；初始化全量投影与来源记录的 `Create`/`Update`/`Delete` 增量对齐支持空/单条/多条数组返回、按来源追踪映射实现原地更新/增删与孤儿派生行/孤儿边精确清理（无残留、无重复插入）；返回的 `ComputationOutput::Mutations` 触发下游派生属性初始化及链式聚合（如 `Transform` 派生实体再接 `Count`/`Summation`）；事务中止时派生实体/关系写入及 `_RealDictionary_` 映射状态全部原子回滚。
     - **`EventTrack`（`Q04-C2-T2`）**：支持 `Entity`、`Relation`、`Property` 目标作用域；`initialize_all` 阶段 `compute_full` 返回 `Skip` 不误产出；订阅全部声明 `event_deps` 并按 `record_name`、`mutation_type`、`keys` 精确过滤；当单次事件同时命中同一 `Transform` 的多条重叠 `event_deps` 时严格去重仅触发一次回调；支持空/单条/多条输出与下游链式聚合传播；事务异常时全部派生写入原子回滚。
     - 同步验证增量执行结果与独立参考模型 / 全量重算在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` 与 `--target js` 上 100% 等价。
  2. **`RealTime` 时间驱动计算（`Q04-C1-R1`，`REQ-06`、`D-06`）**：
     - 支持 `Global` 与 `Property`（实体与关系宿主，多宿主独立阈值）作用域；订阅 `@runtime.clock_tick_event_record_name`（`"_ClockTick_"`）及声明的 `data_deps` / `attribute_query`；
     - 在事务内按 `D-01` 命名空间持久化 `last_recompute_time` 与 `next_recompute_time`（随事务回滚）；
     - 结合可注入 `ManualClock` 与 `Controller::recompute_time_dependent()`：推进时钟未跨越 `next_recompute_time` 阈值时严格短路 `Skip`（`ExecutionTrace.skip_count` 递增、不重复写库、不递增重算次数）；精确到达或跨越阈值时触发重算并刷新 `last`/`next_recompute_time`（支持 `next_recompute_time = None` 终止后续时间重算）；非 `_ClockTick_` 的 `data_deps` 变更立即按当前 `ctx.now_ms` 重算并更新下一次阈值。
  3. **`RealDictionary` 全局派生字典与 `Custom` 自定义计算（`Q04-C1-D1`，`REQ-07`、`D-06`、`N-02`）**：
     - `RealDictionary` 支持 `Global` 作用域，完整解析并订阅 `data_deps`（`RecordDep`、`PropertyDep`、`DictionaryDep`）并支持字典级联联动、增量/全量回调与事务回滚；
     - `Custom` 支持 `Global`/`Entity`/`Relation`/`Property` 全 4 作用域及 `data_deps`/`event_deps`（显式处置双非空声明不静默吞事件，`N-02`）；支持 `plan_incremental`（含 `Incremental`、`FullRecompute`、`Skip` 与 `Async` 计划透传至 `on_async_scheduled` 钩子）、`compute_full`、`compute_incremental`（遵循 `use_last_value`）、`apply_event` 与 `resolve_target_ids`；缺失必需注册回调时 fail-fast 抛出 `RuntimeError::ComputationFailed`；
     - `build_computation_handle` / `register_builtin_computations*` / `builtin_computation_registry` 完整注册除 `ScopedSequence` 外的全部 11 种内置算子（`Q04-C1-D1` 覆盖 `RealDictionary`、`Custom` 数据轨道与已实现内置算子严格注册零 `Unsupported`；完整 12/12 严格注册于 `Step 2.2` 加入 `ScopedSequence` 后闭环）。
  4. **交验前组合参考矩阵自扫与坏真值敏感性自检**：
     - 新增测试覆盖上述全部算子在 SQLite & 真实 PG × `native` & `js` 上的多步操作序列（含单事务多写、回滚、视图/级联联动）并与独立参考模型对账；
     - 对 `Transform`/`RealTime`/`RealDictionary`/`Custom` 执行生产代码坏真值注入自检（如破坏 `DataTrack` 孤儿清理、`EventTrack` 重叠 `event_deps` 去重、`RealTime` 未到期跳过阈值或 `Custom` `Async` 透传），在 `native` & `js` 立即变红、还原后全绿，留存证据至 `docs/axiom-computations-full/evidence/cycle-11/`。
  5. **边界与检查点**：
     - 严守 `src/computations/**` 与 `docs/axiom-computations-full/**` 独占写边界（`writeBoundary.violations == []`），不触碰其它子包或根包；
     - 公开签名变更后执行 `moon info ./src && moon fmt ./src`，确认仅 `src/computations/pkg.generated.mbti` 变化且 `moon info --target native/js` 零分歧；
     - 提交检查点并推送至 `origin axiom-computations-full`，在验收记录末尾填写「工作者提案」（保持 `M-02` 为 `开放`）。
- **下一圈（Cycle 11）可二元判定的预期**：
  1. **推进预期 1**：`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 退出码 **`0`**（Contract 1 达 **`7/7 pass`**：`Q04-C1-A1..A4`、`Q04-C1-T1`、`Q04-C1-R1`、`Q04-C1-D1` 全部 `nativeOk == jsOk >= 1`），且 `--contract 2` 中 `Q04-C2-T2` `pass`（`q04ContractCellsPassing: 4 -> 8`，`unknownCount == 0`），覆盖 SQLite & 真实 PG、`ExecutionTrace` 与坏真值自查证据。
  2. **门禁预期 2**：`node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`9/9` exit 0、`writeBoundary.violations == []`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`）、`moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 跨端分歧及 `moon test --target native/js ./src/computations`（含根包 `src/vertical_spine_e2e_test.mbt` 无回归）全部退出码 `0`。
- **预计投入**：工作者 1 步 `22–30 min` + 独立验收者 1 圈 `10–14 min`。

## 门禁

- **当前应红（`M-02` 未完成契约单元，`M-02 Step 2.1` 完成后前 4 项应绿）**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（当前 `Q04-C1-T1`/`R1`/`D1` 缺失，退出码非 0；`M-02 Step 2.1` 完成后应 `7/7 pass` 退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2`（`Q04-C2-T2` 于 `Step 2.1` 变绿，`Q04-C2-S1/S2/Q1/Q2` 属 `Step 2.2`）
- **当前已绿且不得退化**：
  - `bash scripts/ci.sh`（退出码 `0`：`wasm-gc 10/10`、`native 176/176`、`js 176/176`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`9/9 pass`，退出码 `0`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）
  - `Q04-C1-A1..A4` 全部 4 个聚合契约单元及 `M-01` 47 项并发聚合差分全量预言机扫雷（`native 50/50`、`js 50/50`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 跨端分歧

## 工作者提案

- **归属与状态**：**`M-02 Step 2.1`**（Cycle 11）；按验收记录要求，**`M-02` 保持 `开放`**（不标 `待审`，待 `M-02 Step 2.2` 补齐全作用域 `StateMachine` 与 `ScopedSequence` 后统一标 `待审`）。
- **检查点提交**：
  - 上游同步合并提交：`8771a19`（`git merge --no-edit origin/main`，吸收 `f70192e` 及已合入主干的 `Q-06` `src/async_computations`；零冲突，`writeBoundary.violations == []`）
  - 代码、测试与 Cycle 11 实证检查点提交：`74452e3`（随后提交本提案与 `retro.md` 文档并推送至 `origin axiom-computations-full`）
- **本步做了什么**：
  1. **共享依赖解析与回调扩展（`src/computations/deps_common.mbt`、`src/computations/trace_and_callbacks.mbt`）**：
     - 向后兼容扩展 `ComputationCallbacks`，新增 `TransformRowOutput`（`EntityRow` / `RelationLink` / `PropertyValue`）、`ResolvedDataDep`、`ResolvedDataDeps`、`CustomComputationHandlers` 及 `Transform`（`DataTrack` / `EventTrack` / `EventTrack` 动态目标解析）、`RealTime`（求值 / `next_recompute`）、`RealDictionary`（全量 / 增量 / 规划器）与 `Custom` 的全部类型化回调注册与读取接口。
     - 建成 `deps_common.mbt`，统一实现 `DataDepSpec`（`RecordDep` / `PropertyDep` / `DictionaryDep`）与 `EventDepSpec` 订阅提取、`inline_fk_host_info`（仅匹配 `RelationLayout::InlineForeignKey`，遵守 `SINGLE_AGG_BINDING_OWNER` 结构门禁）、支持点路径关系水合的 `build_entity_attribute_query` / `extract_value_from_hydrated_record`、`data_deps_event_relevant`、支持按依赖键集合局部分批读取的 `resolve_data_deps_in_tx`，以及单次事件命中多条重叠 `event_deps` 即短路的 `event_matches_any_dep`。
  2. **`Transform` 双轨全作用域实现（`src/computations/transform.mbt`，`REQ-03`、`D-03`、`N-01`）**：
     - **`DataTrack`（`Q04-C1-T1`）**：支持 `Entity`、`Relation`（三阶段增量对齐同时适配 `JoinTable` 与 `InlineForeignKey` 布局，落实立项账本 **`N-01`**）与 `Property`（实体与关系宿主）作用域；在 `_RealDictionary_` 中使用事务级命名空间 `__axiom_tf__:<id>:<source_id>` 与 `__axiom_tf_idx__:<id>` 持久化 `(index, link_id, source_id, target_id)` 追踪映射，实现空/单条/多条数组投影、原地更新、精确孤儿行/孤儿边清理（无残留、无重复插入）、`ComputationOutput::Mutations` 触发下游派生属性初始化及链式聚合（如 `Transform -> Count/Summation`）、`FilteredEntity` 与 `FilteredRelation`-over-`InlineForeignKey`（显式退化 `FullRecompute` 规避 `find_relation_by_id_in_tx` 对内联外键返回 `None`）、事务中止原子回滚；缺失回调或 `TransformRowOutput` 作用域不匹配严格 fail-fast 抛出 `RuntimeError::ComputationFailed`。
     - **`EventTrack`（`Q04-C2-T2`）**：支持 `Entity`、`Relation`、`Property` 作用域；`initialize_all` 阶段 `compute_full` 返回 `Skip` 不误产出；订阅全部 `event_deps` 按 `record_name`/`mutation_type`/`keys` 过滤，对单事件命中同计算多条重叠 `event_deps` 严格去重仅触发一次回调；支持跨实体目标解析（`register_transform_event_target`）、空/单条/多条输出、链式下游传播与事务回滚。
  3. **`RealTime` 时间驱动计算（`src/computations/real_time.mbt`，`REQ-06`、`D-06`）**：
     - 支持 `Global` 与 `Property`（实体与关系多宿主独立阈值）作用域；订阅 `@runtime.clock_tick_event_record_name`（`"_ClockTick_"`）及 `data_deps` / `attribute_query`；在事务内经 `_RealDictionary_` `__axiom_rt__:<id>:<host_key>:{last,next}` 持久化 `last_recompute_time` 与 `next_recompute_time`（随事务回滚）。
     - 结合可注入 `ManualClock` 与 `Controller::recompute_time_dependent()`：未跨越阈值或 `next_recompute_time = None` 终止后严格短路 `Skip`（递增 `ExecutionTrace.skip_count`、不写库、不重算）；到达/跨越阈值时精确重算并刷新下一阈值；非 `_ClockTick_` 的 `data_deps` 变更立即按当前 `ctx.now_ms` 重算并更新阈值。
  4. **`RealDictionary` 与 `Custom`（`src/computations/real_dictionary.mbt`、`src/computations/custom.mbt`，`REQ-07`、`D-06`、`N-02`）**：
     - `RealDictionary` 支持 `Global` 作用域（非 `Global` 或缺回调 fail-fast），完整解析 `RecordDep`/`PropertyDep`/`DictionaryDep` 级联联动、自循环保护（`spec.dictionary_name == target_global_name`）、增量/全量回调与事务回滚。
     - `Custom` 支持 `Global`/`Entity`/`Relation`/`Property` 全 4 作用域及 `DataBased`/`EventBased` 双轨；落实立项账本 **`N-02`**（同时声明非空 `data_deps` 与 `event_deps` 时在构建期 fail-fast 拒绝，绝不静默吞事件）；支持 `plan_incremental` 全部 4 分支（含 `IncrementalPlan::Async(payload)` 透传至 `RuntimeHook::on_async_scheduled`）、`use_last_value` 钳位（`false` 时强制传入 `None`）、局部 `data_deps` 解析与缺失回调 fail-fast。
  5. **内置注册表更新（`src/computations/computations.mbt`、`src/computations/computations_test.mbt`、`src/computations/pkg.generated.mbti`）**：
     - 注册 `Transform`、`RealTime`、`RealDictionary`、`Custom`，累计完成 **11/12** 内置算子（仅剩 `ScopedSequence` 返回 `RuntimeError::Unsupported` 留待 `M-02 Step 2.2`）；更新 `computations_test.mbt` 既有占位测试从 `RealTime` 指向 `ScopedSequence`；运行 `moon info && moon fmt` 确认仅 `src/computations/pkg.generated.mbti` 更新且 `native` / `js` 零分歧。
  6. **双库双后端契约测试、组合参考矩阵自扫与生产坏真值自查**：
     - 新增 `src/computations/transform_contract_test.mbt`（6 项测试：`[Q04-C1-T1]` × 4、`[Q04-C2-T2]` × 2，SQLite & 真实 PG），包含 `DataTrack` 确定性 `mulberry32` 组合参考矩阵扫雷（SQLite `8 seeds × 22 steps`、PG `4 seeds × 18 steps` + 每 seed 末尾全新独立 DB 从零全量重算预言机对账）与 `EventTrack` 多步事件折叠参考预言机扫雷（SQLite `24 steps`、PG `18 steps`）。
     - 新增 `src/computations/realtime_dict_custom_contract_test.mbt`（4 项测试：`[Q04-C1-R1]` × 2、`[Q04-C1-D1]` × 2，SQLite & 真实 PG），覆盖全作用域、`ManualClock` 16 步时间/数据扫雷、`DictionaryDep` 级联、`Custom` 全 4 作用域 / `Async` 钩子 / `use_last_value` / `N-02` / 14 步参考扫雷，以及 **11 算子 13 句柄 `resolve_schema_handles(..., strict=true)` 零 `Unsupported` 严格注册校验**。
     - 完成 5 组生产代码坏真值敏感性自检（`BT-C11-1..5`：关闭 `Transform` 孤儿清理、关闭 `EventTrack` 重叠 `event_deps` 去重、破坏 `RealTime` 未到期 `Skip`、断开 `DictionaryDep` 级联、将 `Custom` `Async` 改写为 `Skip`），在 `native` & `js`（SQLite & 真实 PG）全部 **5/5 立即变红**，还原后全绿（`evidence/cycle-11/bad_truth_sensitivity.log`）。
- **实际投入**：约 `37 分钟`（`2026-12-08T07:04:38Z` – `2026-12-08T07:42Z`，含中途向主 agent 澄清并同步 `origin/main` `f70192e`）。
- **对照 Cycle 11 预期的完成情况**（自测结果，最终裁定交独立验收者）：
  - **推进预期 1**：**自测命中**。
    - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 退出码 **`0`**，Contract 1 达 **`7/7 pass`**（`Q04-C1-A1: 6/6`, `A2: 6/6`, `A3: 6/6`, `A4: 20/20`, `T1: 4/4`, `R1: 2/2`, `D1: 2/2`；`native 60/60`, `js 60/60`, `unknownCount = 0`；证据 `docs/axiom-computations-full/evidence/cycle-11/contracts_c1.json`）。
    - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2` 中 **`Q04-C2-T2` `pass`**（`nativeOk = 2, jsOk = 2, fail = 0`，其余 4 单元 `Q04-C2-S1/S2/Q1/Q2` 为 `missing` 属 Step 2.2；`q04ContractCellsPassing: 4 -> 8`，`unknownCount = 0`；证据 `docs/axiom-computations-full/evidence/cycle-11/contracts_c2.json`）。
    - 坏真值自查 5/5 捕获并还原全绿（证据 `docs/axiom-computations-full/evidence/cycle-11/bad_truth_sensitivity.log`）。
  - **门禁预期 2**：**自测命中**。
    - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 **`0`**，**`10/10 pass`**（因吸收 `origin/main` `f70192e` 含已合入的 `Q-06` `src/async_computations`，发现子包数由 7 增至 8，加上 `git:write-boundary` 与 `pg:isolation` 合计 `10/10`；`writeBoundary.violations == []`、`mergeBase = f70192e4b7ef476f03080d64657f1490aa0d4cf9`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`；证据 `docs/axiom-computations-full/evidence/cycle-11/gates.json`）。
    - `moon fmt --check`（exit 0）、`moon info --target native/js` 跨端零 `.mbti` 分歧且相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变化、`moon check --deny-warn --target native/js`（全 13 任务 exit 0）、`moon test --target native/js src/computations`（`60/60`）以及根包 `src/vertical_spine_e2e_test.mbt` + `src/merged_and_downstream_freeze_test.mbt`（`native 15/15`、`js 15/15` 无回归）全部退出码 `0`（证据 `docs/axiom-computations-full/evidence/cycle-11/checks_step2_1.log`）。
- **进度量的本步值及来源**：
  - `q04-contract-cells-passing = 8`（由 `4` 推进至 `8`：Contract 1 `7/7` + Contract 2 `Q04-C2-T2` `1/5`；`unknownCount = 0`）。
  - 来源：`docs/axiom-computations-full/evidence/cycle-11/contracts_c1.json` 与 `docs/axiom-computations-full/evidence/cycle-11/contracts_c2.json`。
- **下一步提案及理由**：
  - 提案验收通过后进入 **`M-02 Step 2.2`**：完成全作用域 `StateMachine`（事务级持久化 `current_state`、`Entity`/`Relation`/关系属性宿主、动态 `compute_value`、`compute_target` 与歧义转移 fail-fast 拦截，`Q04-C2-S1`/`Q04-C2-S2`）、`ScopedSequence`（基于 `ERStorage` 原子原语分作用域单调递增、`match_exp`/`allow_manual_value`/`initialize_from` 及真实 PG 多连接并发零撞号，`Q04-C2-Q1`/`Q04-C2-Q2`）、全部 **12/12** 内置算子严格注册零 `Unsupported`、交验前组合参考矩阵自扫与坏真值自查，以及全量 `bash scripts/ci.sh` 通过后将 **`M-02` 标为 `待审`**（推进 `q04-contract-cells-passing: 8 -> 12`）。
- **复评或换量提案**：无（全部既定决定 `D-01`/`D-03`/`D-06` 与注意事项 `N-01`/`N-02` 均已顺利落地无反证；`q04-contract-cells-passing` 准确刻画 `4 -> 8 -> 12 -> 18` 剩余进度，无需复评或换量）。
- **向主 agent 提过的问题及得到的回答**：
  - **问题**：注册 `TransformHandle` 后，运行根包无回归检查 `src/vertical_spine_e2e_test.mbt:1995`（`DerivedFieldGuard` 端到端测试）失败并抛出 `RuntimeError::ComputationFailed`；原因是该测试第 2052–2086 行仅声明两条模拟 `Transform` 关系（`assign_primary_reviewer`、`assign_featured_owner`）并传入 `@computations.builtin_computation_registry(schema)` 而未注册 `Transform` 回调。询问主 agent：应如何处置以同时保持 `Transform` 缺失回调严格 fail-fast（`REQ-07`）与 `REQ-10` 独占写边界（禁改 `src/vertical_spine_e2e_test.mbt`）。
  - **回答**：主 agent 明确澄清：（1）保持 `TransformHandle` 缺失回调严格 fail-fast（绝不静默跳过）；（2）沿用用户已授权的方案 A，在主仓 `origin/main` 提交并推送了 `f70192e`（`test(root): provide explicit noop handles for mock Transform relations in DerivedFieldGuard e2e test`），为该测试两条模拟 `Transform` 关系注册显式 `GuardNoopRelationHandle`；（3）指示本 worktree 执行 `git fetch origin && git merge --no-edit origin/main`（禁用 rebase）吸收 `f70192e`（及已合入的 `Q-06`），维持 `writeBoundary.violations == []` 并验证根包无回归。
  - **执行结果**：已干净完成合并（merge commit `8771a19`，零冲突），`check_q04_gates.mjs .` 报告 `writeBoundary.violations == []`（`10/10 pass`），根包 `src/vertical_spine_e2e_test.mbt` 与 `src/merged_and_downstream_freeze_test.mbt` 在 `native` 与 `js` 均 **`15/15` 全绿**。
