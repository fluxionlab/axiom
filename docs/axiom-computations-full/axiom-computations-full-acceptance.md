# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

当前里程碑 **`M-02`** 存在 **2 张**范围内阻塞实现缺陷卡片（Cycle 11 独立对抗审查检出，SQLite & 真实 PostgreSQL × `native` & `js` 四组合 100% 稳定复现）：

### 缺陷卡片 `D-C11-01`（`阻塞` · `开放`）
- **现象**：`src/computations/deps_common.mbt` 共享依赖解析与水合引擎存在 4 处结构性语义缺口，影响 `Transform`、`RealTime`、`RealDictionary` 与 `Custom`：
  1. `RecordDep.match_exp` 包含本地 JSON 点路径（如 `meta.tier = "vip"`）时在 `setup()` 即抛出 `Storage::UnknownRelation(P1Item.meta)`；包含有序 `Null` 比较（如 `score > Null`）时抛出 `Storage::InvalidQuery(Gt operator does not accept Null on P1BItem.score)`（`deps_common.mbt:696-706` 直调 `@storage.bool_exp_to_match_exp` 传入 `ctx.find_records`）。
  2. 关系型数据源（`Relation`/`FilteredRelation`/`MergedRelation`）的 `RecordDep`/`PropertyDep` 与 `Transform DataTrack` 未解析或订阅 `"source.*"`/`"target.*"` 端点路径、亦未在 `resolve_data_deps_in_tx` 过滤关系时水合端点记录（`deps_common.mbt:271-291, 444-475, 679-694, 717-734`）：关系 `RecordDep(match_exp=Atom("source.vip", Eq(true)))` 静默返回 `0`（期望 `1`）且源端点更新不重算；`Transform DataTrack(record_name="P5BOrdItem", attribute_query=["qty", "source.code", "target.sku"])` 在 `P5BOrd.code` 更新 `"O1" -> "O2"` 后静默停滞于 `"O1:S1x3"`（期望 `"O2:S1x3"`）。
  3. 限定 `PropertyDep` 指向 `InlineForeignKey` 关系（如 `PropertyDep("P1DOrderCust.target_id")`）时，`collect_data_dep_sources`（`deps_common.mbt:359-365`）已订阅物理外键宿主与外键列，但 `data_deps_event_relevant`（`deps_common.mbt:564-579`）遗漏对应的 `inline_fk_host_info` 判定，导致收到事件后误判 `Skip`，`p1d_linked_count` 停滞于 `0`（期望 `1`）。
  4. `build_entity_attribute_query`（`deps_common.mbt:105-166`）仅对第 0 跳去重，第 >=1 跳共享多跳前缀（如 `["order.customer.org.name", "order.customer.tier"]`，深路径在前、浅路径在后）重复调用 `add_child`，导致 `ERStorage::hydrate_children_into_arenas` 以后加的无子级 `"customer"` 节点覆盖前一个 `"customer"` 的 `nested_links`，静默丢失更深层水合数据（实测 `"MISSING_ORG_NODE:gold"`，期望 `"Acme:gold"`）。
- **证据**：干净克隆 commit `db9e8f2`（代码 `74452e3`）上 `ADV-C11-P1`（`P1A..P1E`）与 `ADV-C11-P5`（`5B`）在 SQLite & 真实 PG × `native` & `js` 四组合 100% 稳定复现；完整输出见 `docs/axiom-computations-full/evidence/cycle-11/verifier_cycle11.log` 第 3.2 节。
- **根因机制与模块**：`状态模型缺维度 · src/computations`
- **能否在任务基线上复现**：否（`deps_common.mbt` 及上述 4 个算子为本步新建代码）。
- **逃逸证明**：在当前代码上运行工作者声称通过的 `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`60/60 pass`）与 `transform_contract_test.mbt` / `realtime_dict_custom_contract_test.mbt`（`10/10 pass`）全部通过，因既有测试与组合扫雷均未覆盖 JSON/`Null` `RecordDep.match_exp`、关系 `source.*`/`target.*` 依赖、`InlineFK` 关系 `PropertyDep` 及共享多跳前缀 `attribute_query`。
- **逃逸类别**：**B 类（用例不足）**。
- **同类普查**：全查 `src/computations/deps_common.mbt`（842 行）及其 4 个调用方（`transform.mbt`、`real_time.mbt`、`real_dictionary.mbt`、`custom.mbt`），确认上述 4 处覆盖共享依赖编译、订阅、水合与相关性检查的同类缺口（`MergedEntity`/`MergedRelation` 基础投影与 `DictionaryDep` 级联经 `ADV-C11-P4`/`5C`/`5F`/`6D` 验证通过）。
- **补救**：补齐 `deps_common.mbt` 对上述 4 类依赖形态的编译/订阅/相关性/去重水合语义，并扩展双库双端回归与组合参考矩阵扫雷覆盖上述全部维度（含先红后绿验证）。
- **阻塞判断与依据**：**阻塞（范围内）**——位于当前步新建产品代码 `src/computations/deps_common.mbt` 中，直接导致 `Transform`/`RealTime`/`RealDictionary`/`Custom` 违背核心目标 1（零残余缺陷容忍度）、`REQ-03`、`REQ-06`、`REQ-07` 与 `D-03`/`D-06`。

### 缺陷卡片 `D-C11-02`（`阻塞` · `开放` · 触发结构性修改）
- **现象**：自引用关系路径与同物理实体/视图 `RecordDep` 在 `Transform`、`RealTime`、`Custom` 中因 `else if` 遮蔽与重复的单宿主误剪枝发生静默状态漂移：
  1. `deps_common.mbt:499-517, 583-604` 与 `transform.mbt:822-896` 对「事件命中源/宿主实体」与「事件命中关系跳路径（`event_hits_path_relation_hop`）」采用互斥 `if ... else ...`，在自引用实体（如 `P6Emp.mgr -> P6Emp`）上更新仅被关系跳引用的字段（`attribute_query = ["name", "mgr.tier"]` 或 `["mgr.grace_ms"]`）时被 `if` 分支误判 `Skip`，或即使命中局部字段也仅按单行 `source_id` 走 `Incremental` 而漏算所有下属/子记录；实测 `6A`（`Entity`-scoped `Transform`）`dev_card.mgr_tier` 停滞于 `"L5"`（期望 `"L6"`），`6B`（`Property`-scoped `RealTime`）`dev.rt_mgr_grace` 停滞于 `100`（期望 `999`）。
  2. `transform.mbt:828-835, 910-925`、`real_time.mbt:236-244, 279-290`、`custom.mbt:229-240` 三处重复硬编码「`event.record_name == entity || same_physical_entity(tm, event.record_name, entity)` 时仅影响 `[event.record_id]` 且 `Delete` 直接跳过/返回 `[]`」，导致：
     - 自引用父记录更新（`P2Task.parent -> P2Task`）后子记录 `c1.tf_eff` 停滞于 `"Child@Root"`（期望 `"Child@RootV2"`）、`c1.rt_due` 停滞于 `false`（期望 `true`）；
     - 同物理实体 `FilteredEntity` `RecordDep`（`P2Task.custom_peer_cnt` 依赖 `RecordDep("P2ActiveTask")`）或同实体 `RecordDep`（`P6CTask.rt_peer_cnt` 依赖 `RecordDep("P6CTask")`）在新增或删除同行记录时，既有/存活宿主永久停滞（新增后 `1` 期望 `2`、删除后 `2` 期望 `1`）。
- **证据**：干净克隆 commit `db9e8f2` 上 `ADV-C11-P2`（`P2-Transform`/`P2-RealTime`/`P2-Custom`）、`ADV-C11-P5`（`5G`）与 `ADV-C11-P6`（`6A`/`6B`/`6C`）在 SQLite & 真实 PG × `native` & `js` 四组合 100% 稳定复现；完整输出见 `docs/axiom-computations-full/evidence/cycle-11/verifier_cycle11.log` 第 3.2 节。
- **根因机制与模块**：`状态模型缺维度 · src/computations`（结构性复现 `D-C11-01`）
- **能否在任务基线上复现**：否（新建产品代码）。
- **逃逸证明**：运行工作者声称通过的 `check_q04_contracts.mjs . --contract 1`（`60/60 pass`）全部通过，因既有测试与组合扫雷均未包含自引用实体路径、`Property` 依赖同行 `RecordDep` 或同物理基表 `FilteredEntity` `RecordDep`。
- **逃逸类别**：**B 类（用例不足）**。
- **同类普查**：全查 `src/computations/{deps_common,transform,real_time,real_dictionary,custom}.mbt` 全部 `plan_incremental`、`data_deps_event_relevant`、`resolve_target_ids` 与 `same_physical_entity` 调用点，确认全部 3 处重复的 `Property` 单宿主剪枝副本（`transform.mbt`、`real_time.mbt`、`custom.mbt`）与全部 3 处互斥 `else if` 遮蔽（`deps_common.mbt` × 2、`transform.mbt` × 1）均属同一结构性根因。
- **补救与结构性修改要求**：将 `DataBased` `Property` 算子（`Transform`/`RealTime`/`Custom`）的事件相关性（非互斥检查关系跳）、是否允许删除跳过以及「单宿主 vs 全宿主」受影响宿主解析统一收口至 `deps_common.mbt` 单一权威推导位置，彻底消除 3 处重复的 `same_physical_entity` 单宿主剪枝副本；`Entity`/`Relation` `DataTrack` `Transform` 对命中关系跳的事件一律优先走 `FullRecompute`；补齐上述全部场景的双库双端先红后绿回归，并将该维度纳入组合扫雷。
- **阻塞判断与依据**：**阻塞（范围内）**——位于当前步新建产品代码中，直接导致 `Transform`/`RealTime`/`Custom` 产生静默状态漂移，违背核心目标 1（零残余缺陷容忍度）与 `REQ-03`/`REQ-06`/`REQ-07`。

### 前序已完成里程碑 `M-01` 闭合汇总（Cycle 10 独立复验 `已完成`，`R-03` `已退休`）
- `M-01` 全部 9 张历史阻塞卡片及 `N-04(1)/(2)` 已于 Cycle 10 全部闭合，`Q04-C1-A1..A4`（`50/50`）在 Cycle 11 干净克隆复验无任何退化。

## 根因与范围

1. **逃逸证明与逃逸类别**：`D-C11-01` 与 `D-C11-02` 均属 **B 类（用例不足）**。工作者在 Cycle 11 交付了 4 个新算子、Contract 1 `7/7`、Contract 2 `Q04-C2-T2` 与组合扫雷，并完成 5 组生产坏真值验证（独立验收亦抽查 `RealTimeHandle::is_host_due` 证实坏真值敏感性成立），但在新建共享引擎 `deps_common.mbt` 及三处 `Property` 算子宿主定位上漏建了「JSON/`Null` `RecordDep.match_exp`、关系 `source.*`/`target.*`、共享多跳前缀、`InlineFK` `PropertyDep`、自引用关系跳与同物理实体/视图 `RecordDep`」的组合维度用例，致既有 `60/60` 测试静默放过。
2. **复现判断与结构性原因**：`D-C11-01` 与 `D-C11-02` 在当前里程碑 `M-02` 内同属 **`状态模型缺维度 · src/computations`**，触发协议「复现与结构性修改」判定。经全面普查，结构性原因明确为两处：
   - （a）`deps_common.mbt` 的路径/谓词/水合模型缺维度（未复齐 `M-01` 已验证的 JSON/有序 `Null` SQL 可编译边界、关系 `source.*`/`target.*` 端点维度与多跳前缀树去重）；
   - （b）`transform.mbt`、`real_time.mbt`、`custom.mbt` 三处各自复制了「同物理实体即单宿主且删除跳过」的粗糙判断并与 `deps_common.mbt` 中的互斥 `else if` 叠加，缺乏区分「纯自身局部字段依赖」与「跨行关系跳/集合 `RecordDep`/限定 `PropertyDep`/视图依赖」的单一权威推导位置。
   故将消除上述重复副本并收口至单一权威推导位置作为本步完成条件（连同 `check_q04_gates.mjs` 或结构不变量核验确保无重复单宿主剪枝副本）。
3. **非缺陷确认（排除误报）**：
   - `ADV-C11-P4`（`MergedEntity -> Stage1 Transform -> Stage2 Transform -> Summation` 与 `Global` `EventTrack` `Transform` 重叠 `event_deps` 去重）、`ADV-C11-5C`（`MergedRelation` `DataTrack` `Transform`）、`ADV-C11-5F`（`RealDictionary` 隐式 `dictionary_name` 依赖）、`ADV-C11-6D`（单次 `_ClockTick_` `RealTime -> RealTime` 级联与 `FilteredEntity` 重入）与 `ADV-C11-6E`（`Custom` `Property` `IncrementalPlan::Async`）在 SQLite & 真实 PG × `native` & `js` 上全部通过；
   - `ADV-C11-5A` 证实 `ERStorage` 对 `JoinTable` 强制 `UNIQUE(source_id, target_id)` 约束，不存在同 `(s, t)` 多源并存导致误删的问题。
4. **范围与主 agent 澄清核查**：Cycle 11 工作者就 `src/vertical_spine_e2e_test.mbt:1995` 向主 agent 提问后，主 agent 沿用负责人已授权方案 A 在 `origin/main` 提交 `f70192e`，本分支以无冲突 `git merge --no-edit origin/main`（`8771a19`）同步吸收，保持 `writeBoundary.violations == []` 且根包 `15/15` 双端全绿，合规无偏离。
5. **阻塞判断依据**：`D-C11-01` 与 `D-C11-02` 均位于本步新建的 `src/computations/` 产品代码中，导致核心目标 1 与 `REQ-03`/`REQ-06`/`REQ-07` 的零残余缺陷标准不成立，属范围内阻塞缺陷，结论为 **`不接受`**，`M-02` 维持 **`开放`**，`next-step` 维持 **`M-02 Step 2.1`**（续用同一步工作者闭合）。

## 下一步要达成的结果

- **归属与里程碑状态**：**`M-02 Step 2.1`**（第 1 次续用同一步工作者闭合 `D-C11-01` 与 `D-C11-02`；**`M-02` 保持 `开放`**，不标 `待审`）。
- **必须成立的不变量、输入范围、结构性完成条件与判定标准**：
  1. **闭合 `D-C11-01`（共享依赖编译、订阅、相关性与多跳水合完整性）**：
     - **`RecordDep.match_exp` SQL 安全边界**：对任意实体的 `RecordDep`（被 `RealTime`、`RealDictionary`、`Custom` 使用），当 `match_exp` 含本地 JSON 点路径（如 `meta.tier = "vip"`）、关系跳后接 JSON 路径或有序 `Null` 比较（`Gt`/`Gte`/`Lt`/`Lte(Null)`）时，不得抛出 `UnknownRelation` 或 `InvalidQuery`，必须按严格 SQL 3VL 返回精确过滤集合并在对应列/JSON 顶层列变更时触发重算。
     - **关系源 `source.*` / `target.*` 完整语义**：当 `RecordDep`、`PropertyDep` 或 `DataTrack` `Transform` 的数据源为 `Relation` / `FilteredRelation` / `MergedRelation` 且 `attribute_query` / `match_exp` / `property_path` 引用 `source.*` / `target.*`（及更深端点跳）时，必须自动订阅相应源/目标实体及其属性变更、准确判定事件相关性、在过滤与取数时水合端点字段并及时重算（覆盖 `JoinTable` 与 `InlineForeignKey`）。
     - **`InlineForeignKey` 关系上的限定 `PropertyDep` 相关性对称**：凡 `collect_data_dep_sources` 订阅的物理外键宿主与外键列事件，在相关性判定中必须对称放行（不得在 `InlineForeignKey` 建边/删边/改绑时被误判 `Skip`）。
     - **多跳共享前缀水合无覆盖**：对任意顺序的多条多跳路径（如 `["order.customer.org.name", "order.customer.tier"]` 及更深/多分支共享前缀），水合结果必须同时保留全部层级的子节点与字段，不得因重复子节点覆盖而丢失较深层级。
  2. **闭合 `D-C11-02`（自引用与同物理实体依赖正确性 + 结构性单一权威收口）**：
     - **非互斥的关系跳检查与正确退化**：在自引用实体（如 `Emp.mgr -> Emp`、`Task.parent -> Task`）上，当 `attribute_query` 或 `PropertyDep` 引用了关系跳字段时（无论是否同时引用局部字段），更新目标端点的关系跳字段不得被同实体局部检查遮蔽为 `Skip`；对 `Entity`/`Relation` 目标的 `DataTrack` `Transform`，命中任何关系跳依赖时必须退化为 `FullRecompute` 以同步所有受影响的源记录（含全部下属/子记录）。
     - **结构性单一权威收口（消除 3 处重复单宿主剪枝副本）**：`Property` 作用域的 `DataBased` 算子（`Transform`、`RealTime`、`Custom`）不得各自维护独立的 `same_physical_entity` 单宿主/删除跳过剪枝逻辑，必须统一经单一权威依赖范围判定决定事件仅影响 `[event.record_id]`（且删除可跳过）还是影响全部宿主 `find_all_host_ids`（包含自引用关系跳、同实体 `RecordDep`、同物理基表 `FilteredEntity`/`MergedEntity` `RecordDep` 及限定 `PropertyDep`，且删除同行/离视图记录不可跳过）。
     - **结构验证要求**：确认三处重复单宿主剪枝副本已消除（仅剩单一权威推导位置），并在未列出的变体/回归用例上验证自引用 `Transform`/`RealTime`/`Custom` 与同物理实体 `RecordDep`/`FilteredEntity` 在 Create/Update/Delete 全路径与独立参考真值/全新库全量重算 100% 一致。
  3. **先红后绿回归、扫雷扩展与坏真值自查**：
     - 在修复生产代码前，将覆盖 `D-C11-01`（`P1A..P1E`、`5B`）与 `D-C11-02`（`P2`、`5G`/`6A`/`6B`/`6C`）的双库（SQLite & 真实 PG）回归加入 `transform_contract_test.mbt` / `realtime_dict_custom_contract_test.mbt` 并留存先红后绿日志至 `docs/axiom-computations-full/evidence/cycle-12/`；
     - 同步将上述维度纳入组合参考矩阵扫雷并留存针对性坏真值敏感性自检（如破坏共享前缀去重或重新引入单宿主误剪枝时在 `native` & `js` 立即变红、还原后全绿）。
  4. **边界与检查点**：
     - 严守 `src/computations/**` 与 `docs/axiom-computations-full/**` 独占写边界（`writeBoundary.violations == []`）；
     - 确认 `.mbti` 跨 `native`/`js` 零分歧且相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变化；
     - 推送检查点至 `origin axiom-computations-full` 并更新「工作者提案」（`M-02` 保持 `开放`）。
- **下一圈（Cycle 12）可二元判定的预期**：
  1. **缺陷闭合与契约预期 1**：`D-C11-01`（JSON/`Null` `RecordDep.match_exp`、关系 `source.*`/`target.*` 依赖、`InlineFK` `PropertyDep`、共享多跳前缀去重）与 `D-C11-02`（自引用 `Transform`/`RealTime`/`Custom` 与同物理实体/视图 `RecordDep` 全路径 + 单一权威宿主解析收口）在 SQLite & 真实 PG × `native` & `js` 上先红后绿 100% 通过；`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 退出码 **`0`**（`7/7 pass`）且 `--contract 2` `Q04-C2-T2` `pass`（`q04ContractCellsPassing == 8`、`unknownCount == 0`）。
  2. **门禁与边界预期 2**：`node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10` exit 0、`writeBoundary.violations == []`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`）、`moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 分歧及根包 `src/vertical_spine_e2e_test.mbt` + `src/merged_and_downstream_freeze_test.mbt`（`15/15` 双端）全部退出码 `0`。
- **预计投入**：续用工作者修复 1 步 `12–18 min` + 独立验收者 1 圈 `10–14 min`。

## 门禁

- **当前应红（待闭合的新增回归与 Step 2.2 未实现单元）**：
  - 本圈检出 `D-C11-01` / `D-C11-02` 复现回归用例（修复前应红，闭合后在 SQLite & 真实 PG × `native` & `js` 全绿）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2`（`Q04-C2-T2` 已绿，`Q04-C2-S1/S2/Q1/Q2` 属 `M-02 Step 2.2`）
- **当前已绿且不得退化**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`7/7 pass`，`native 60/60`、`js 60/60`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10 pass`，退出码 `0`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 跨端分歧
  - 根包 `src/vertical_spine_e2e_test.mbt` 与 `src/merged_and_downstream_freeze_test.mbt`（`native 15/15`、`js 15/15`）

## 工作者提案

- **归属与状态**：**`M-02 Step 2.1`（Cycle 12 · 第 1 次续用）**；按验收记录要求，**`M-02` 保持 `开放`**（不标 `待审`，待 `M-02 Step 2.2` 补齐全作用域 `StateMachine` 与 `ScopedSequence` 后统一标 `待审`）。
- **检查点提交**：
  - 代码、测试与 Cycle 12 实证检查点：`dc683bc`（随后提交本提案与 `retro.md` 文档并推送至 `origin axiom-computations-full`）
- **本步做了什么**：
  1. **先红后绿复现（生产代码改动前）**：
     - 在 `src/computations/transform_contract_test.mbt`（`[Q04-C1-T1]` × 2）与 `src/computations/realtime_dict_custom_contract_test.mbt`（`[Q04-C1-R1]` × 2、`[Q04-C1-D1]` × 2）新增 6 项双库（SQLite & 真实 PG）回归与组合扫雷，全面覆盖 `D-C11-01`（`P1A..P1E`、`5B` + 关系宿主属性 + `FilteredRelation`/`InlineForeignKey` 关系源 + 共享多跳含兄弟分支前缀）与 `D-C11-02`（`P2-Transform`/`P2-RealTime`/`P2-Custom`、`5G`/`6A`/`6B`/`6C` + 自引用与同基表 `FilteredEntity`/限定 `PropertyDep` 组合扫雷）。
     - 修复前运行捕获 6/6 稳定 RED（`transform_contract_test`: `Some(Text(":NO_SRC:x3")) != Some(Text("O1:Acme:S1x3"))`；`RealTime`: `Some(Int(1)) != Some(Int(2))`；`RealDictionary`/`Custom`: `RuntimeError.Storage` `UnknownRelation`），`native` 与 `js` 完全一致（留存 `docs/axiom-computations-full/evidence/cycle-12/pre_fix_repro.log`）。
  2. **完整闭合 `D-C11-01`（`src/computations/deps_common.mbt`、`src/computations/transform.mbt`）**：
     - **`RecordDep.match_exp` SQL 3VL 安全边界（`P1A`/`P1B`）**：新增 `filter_entity_records_in_tx`，对 `bool_exp_all_atoms_sql_compilable(tm, record_name, expr)` 成立的查询直推 `@storage.bool_exp_to_match_exp`，对含本地 JSON 点路径、关系跳+JSON 点路径或有序 `Null` 比较（`Gt/Gte/Lt/Lte(Null)`）的查询复用 `M-01` 已验证的 `precompute_entity_atoms` + `eval_bool_exp_with_atom_eval` 精确执行 SQL 3VL（零 `UnknownRelation`/`InvalidQuery`）。
     - **关系源 `source.*`/`target.*` 及更深端点跳完整语义（`P1C`/`5B`）**：新增 `record_to_related_record`（无环 Arena 偏移）与 `hydrate_relation_records_in_tx`，同时在关系记录 `fields`（`"source.<k>"`/`"target.<k>"`）与 `relations`（`"source"`/`"target"` 嵌套树）水合端点及更深跳；新增 `filter_relation_records_in_tx` 复用 `precompute_unbound_relation_nested_atoms` 支持关系 `RecordDep.match_exp` 上的 `source.*`/`target.*` 及更深端点跳/JSON 3VL 过滤；更新 `collect_record_path_dep_sources`、`classify_path_relation_hop_impact`、`load_property_host_record`、`resolve_data_deps_in_tx` 与 `TransformHandle::load_data_source_records`/`load_single_data_source_record` 全链路统一支持 `Relation`/`FilteredRelation`/`MergedRelation`（覆盖 `JoinTable` 与 `InlineForeignKey`）及 `link.*`/`&.*` 别名；同步加固 `inline_fk_host_info` 识别合成 `MergedEntity` 基表。
     - **`InlineForeignKey` 限定 `PropertyDep` 相关性对称（`P1D`）**：在 `classify_data_dep_event_impact` 对限定 `PropertyDep` 对称加入 `inline_fk_host_info(table_map, rec_name)` 判定，确保 `InlineForeignKey` 建边/删边/改绑不误 `Skip`，同时无关列（如 `P1Order.note`）仍精确 `Skip`。
     - **多跳共享前缀去重水合（`P1E`）**：在 `build_entity_attribute_query` 维护全深度前缀树去重索引 `sub_idx_by_key`（按 `<rq_idx>:<parent_key>:<seg>` 复用已有子 Arena 节点），确保任意顺序与任意深度/兄弟分支共享前缀（如 `["order.customer.org.name", "order.customer.region.code", "order.customer.tier"]`）零覆写丢失。
  3. **结构性闭合 `D-C11-02`（单一权威依赖范围与宿主解析收口）**：
     - 在 `src/computations/deps_common.mbt` 建立单一权威 `DataDepEventImpact`（`Irrelevant` / `SingleHost(String)` / `AllHosts`）、`classify_path_relation_hop_impact`、`classify_data_dep_event_impact`、`transform_data_track_as_deps`、`resolve_property_data_dep_target_ids` 与 `resolve_event_property_default_target_ids`：
       - **非互斥关系跳检查**：所有宿主 `attribute_query`、非限定 `PropertyDep` 及 `Entity`/`Relation` `DataTrack` `Transform` 均非互斥检查关系跳；自引用实体（如 `C12Emp.mgr -> C12Emp`、`P2CTask.parent -> P2CTask`）上的关系跳命中升级为 `AllHosts`（`Entity`/`Relation` `Transform` 优先退化 `FullRecompute`），彻底消除 `else if` 遮蔽，并准确区分非自引用第 0 跳自有 `InlineFK` 改绑（单宿主增量）与跨行/自引用/更深跳（全宿主）。
       - **彻底消除 3 处重复单宿主剪枝副本**：`transform.mbt`、`real_time.mbt`、`custom.mbt` 全部删去各自 `same_physical_entity` 单宿主/删除跳过剪枝与硬编码 `Delete -> Skip`，统一委托至 `deps_common.mbt` 单一权威 `classify_data_dep_event_impact` + `resolve_property_data_dep_target_ids`（核查 `grep same_physical_entity src/computations/{transform,real_time,real_dictionary,custom}.mbt` 为 **`0` 处**；`checks_step2_1_c12.log` 第 1 节）。
  4. **针对性生产坏真值敏感性自检**：
     - 执行 5 组针对性生产坏真值探针（`BT-C12-1` 破坏共享多跳前缀去重、`BT-C12-2` 重引入 `same_physical_entity` 单宿主/删除跳过误剪枝、`BT-C12-3` 移除限定 `PropertyDep` `InlineFK` 对称检查、`BT-C12-4` 关闭关系 `source.*`/`target.*` 相关性、`BT-C12-5` 重引入 `Entity` `Transform` 自引用 `else if` 遮蔽），在 SQLite & 真实 PG × `native` & `js` 上 **5/5 立即变红捕获**，还原后 `16/16` 全绿（`docs/axiom-computations-full/evidence/cycle-12/bad_truth_sensitivity.log`）。
- **实际投入**：约 `26 分钟`（`2026-12-08T08:05:08Z` – `2026-12-08T08:31Z`）。
- **对照 Cycle 12 预期的完成情况**（自测结果，最终裁定交独立验收者）：
  - **缺陷闭合与契约预期 1**：**自测命中**。
    - `D-C11-01` & `D-C11-02` 6 项新增双库回归 + 3 组新增组合扫雷先红（6/6 RED，`pre_fix_repro.log`）后绿（16/16 GREEN，`post_fix_verification.log`），5 组针对性生产坏真值 5/5 双端捕获（`bad_truth_sensitivity.log`）。
    - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 退出码 **`0`**，**`7/7 pass`**（`native 66/66`, `js 66/66`, `Q04-C1-A1: 6/6`, `A2: 6/6`, `A3: 6/6`, `A4: 20/20`, `T1: 6/6`, `R1: 4/4`, `D1: 4/4`, `q04ContractCellsPassing = 8/18`, `unknownCount = 0`；证据 `docs/axiom-computations-full/evidence/cycle-12/contracts_c1.json`）。
    - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2` 中 **`Q04-C2-T2` `pass`**（`2/2`，`q04ContractCellsPassing = 8/18`, `unknownCount = 0`；证据 `docs/axiom-computations-full/evidence/cycle-12/contracts_c2.json`）。
  - **门禁与边界预期 2**：**自测命中**。
    - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 **`0`**，**`10/10 pass`**，`writeBoundary.violations == []`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`（证据 `docs/axiom-computations-full/evidence/cycle-12/gates.json`）。
    - `moon fmt --check`、`moon check --deny-warn --target native/js`、`moon info --target native/js` 零 `.mbti` 分歧（相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变化，本轮零公开接口变动）及根包 `src/vertical_spine_e2e_test.mbt` + `src/merged_and_downstream_freeze_test.mbt`（`native 15/15`、`js 15/15`）全部退出码 `0`（证据 `docs/axiom-computations-full/evidence/cycle-12/checks_step2_1_c12.log`）。
- **进度量的本步值及来源**：
  - `q04-contract-cells-passing = 8`（Contract 1 `7/7` + Contract 2 `Q04-C2-T2` `1/5`，`src/computations` 双端通过数 `60 -> 66`，`unknownCount = 0`）。
  - 来源：`docs/axiom-computations-full/evidence/cycle-12/contracts_c1.json` 与 `contracts_c2.json`。
- **下一步提案及理由**：
  - 提案经 Cycle 12 独立验收确认 `D-C11-01` 与 `D-C11-02` 闭合后进入 **`M-02 Step 2.2`**：完成全作用域 `StateMachine`（事务级持久化 `current_state`、`Entity`/`Relation`/关系属性宿主、动态 `compute_value`、`compute_target` 与歧义转移 fail-fast 拦截，`Q04-C2-S1`/`Q04-C2-S2`）、`ScopedSequence`（基于 `ERStorage` 原子原语分作用域单调递增、`match_exp`/`allow_manual_value`/`initialize_from` 及真实 PG 多连接并发零撞号，`Q04-C2-Q1`/`Q04-C2-Q2`）、全部 **12/12** 内置算子严格注册零 `Unsupported`、交验前组合参考矩阵自扫与坏真值自查，以及全量 `bash scripts/ci.sh` 通过后将 **`M-02` 标为 `待审`**（推进 `q04-contract-cells-passing: 8 -> 12`）。
- **复评或换量提案**：无（`D-C11-01` 与 `D-C11-02` 均在既有决定与独占写边界内完成结构性单一权威收口，无需复评或换量）。
- **向主 agent 提过的问题及得到的回答**：本续用步无新问题（沿用 Cycle 11 澄清及已合并的 `origin/main` `f70192e`）。
