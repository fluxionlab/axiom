# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

当前里程碑 **`M-02`** 累计 **3 张**缺陷卡片：Cycle 11 检出的 **`D-C11-01`** 与 **`D-C11-02`** 均已于 Cycle 12 干净克隆独立复验闭合；Cycle 12 独立对抗审查新检出 **1 张**范围内阻塞实现缺陷卡片 **`D-C12-01`**（SQLite & 真实 PostgreSQL × `native` & `js` 四组合 100% 稳定复现）：

### 缺陷卡片 `D-C12-01`（`阻塞` · `开放`）
- **现象**：`src/computations/deps_common.mbt` 中 `collect_data_dep_sources`（第 665–685 行）与 `classify_data_dep_event_impact`（第 999–1031 行）对限定 `PropertyDep` 发生订阅-判定漂移：当限定 `PropertyDep` 的数据源为关系/关系视图并引用 `source.*`/`target.*`（覆盖 `JoinTable`、`FilteredRelation` over `JoinTable`、`FilteredRelation` over `InlineForeignKey`、`MergedRelation`），或数据源为实体/实体视图并经非内联关系跳引用属性（如 `FilteredEntity` + `JoinTable` 1:1 关系跳）时，`collect_data_dep_sources` 以 `include_record_root = false` 调用 `collect_record_path_dep_sources` 且未为该记录/视图订阅任何能命中 `Create`/`Delete`/视图进出的键（`source`/`target` 分支在 `deps_common.mbt:582` 直接 `continue` 跳过根记录，而实体非内联关系属性名不存在于 `Create`/`Delete` 事件的 `rec.fields` 中）。尽管 `classify_data_dep_event_impact`（第 1004–1006 行）本身已预期对 `event.record_name == rec_name && event.kind != Update` 触发 `AllHosts`，但 `Scheduler` 根本不会将该事件路由至对应计算，导致 `RealDictionary`、`RealTime`、`Custom` 全部静默停滞：
  1. `PropertyDep("AdvP1OrdItem.source.code")` / `PropertyDep("AdvP1OrdItem.target.sku")`（`JoinTable` 关系）：新建连接后停滞于 `"|"`（期望 `"O1|S1"`），删除连接后停滞于 `"O2|S1"`（期望 `"|"`）；
  2. `PropertyDep("AdvP1BigOrdItem.source.code")`（`FilteredRelation` over `JoinTable`）：连接进入视图后停滞于 `""`（期望 `"O2"`）；
  3. `PropertyDep("AdvP1ActiveOrdCust.target.name")`（`FilteredRelation` over `InlineForeignKey`）：宿主 `active: false -> true` 进入视图（未改 FK 列）后停滞于 `""`（期望 `"Bob"`）；
  4. `PropertyDep("AdvP5ActiveOrd.profile.label")`（`FilteredEntity` + `JoinTable` 1:1 关系跳）：记录 `active: false -> true` 进入视图后停滞于 `""`（期望 `"VIP"`）；
  5. `PropertyDep("AdvP5MergedRel.source.code")`（`MergedRelation`）：在输入关系 `AdvP5RelA` 新建连接后停滞于 `""`（期望 `"O1"`）；
  6. `RealTime` 与 `Custom` `Property` 作用域上的 `PropertyDep("AdvP5OrdSku.source.code")`：新建连接后均停滞于 `""`（期望 `"O1"`）。
- **证据**：干净克隆 commit `07e0723`（代码 `dc683bc`）上 `ADV-C12-P1`（`P1A_CREATE`、`P1A_DEL`、`P1B_ENTER`、`P1C_ENTER`）与 `ADV-C12-P5`（`P5A_FENT_JT_HOP`、`P5B_MREL_SRC`、`P5C_RT_JT_PROP`、`P5C_CUSTOM_JT_PROP`）在 SQLite & 真实 PG × `native` & `js` 四组合 100% 稳定复现；完整输出见 `docs/axiom-computations-full/evidence/cycle-12/verifier_cycle12.log` 第 3 节。
- **根因机制与模块**：`多副本漂移 · src/computations`（订阅源收集 `collect_data_dep_sources` 与事件相关性判定 `classify_data_dep_event_impact` 分别独立手写遍历同一套 `DataDepSpec` 规则，导致两处反复向相反方向漂移：`D-C11-01(3)` 为「已订阅但漏判定」，本卡片为「已判定但漏订阅」）。
- **能否在任务基线上复现**：否（`deps_common.mbt` 及上述 3 类算子为本步新建代码）。
- **逃逸证明**：在 commit `07e0723` 干净克隆上运行工作者声称通过的 `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`7/7 pass`，`native 66/66`，`js 66/66`）与 `realtime_dict_custom_contract_test.mbt`（`8/8 pass`）全部通过；因既有回归仅对 `InlineForeignKey` 基关系（`P1OrderCust`）验证了限定 `PropertyDep`（借由 `inline_fk_host_info` 顺带订阅了宿主实体而侥幸触发），未覆盖 `JoinTable` 关系、`FilteredRelation`（`JoinTable` / `InlineFK`）、`MergedRelation` 及 `FilteredEntity + JoinTable` 关系跳的限定 `PropertyDep` 创建/删除/视图进出。
- **逃逸类别**：**B 类（用例不足）**。
- **同类普查**：全查 `src/computations/deps_common.mbt` 全部 6 处 `collect_record_path_dep_sources` 调用点及 `collect_data_dep_sources` 与 `classify_data_dep_event_impact` 全部 5 类依赖分支（`DictionaryDep`、宿主 `attribute_query`、`RecordDep`、限定 `PropertyDep`、非限定 `PropertyDep`）：`Transform`（`include_record_root=true`）、`RecordDep`（`include_record_root=true`）、`DictionaryDep` 与宿主 `attribute_query`/非限定 `PropertyDep`（Phase A 负责新建初始化）均对称；唯独限定 `PropertyDep`（`deps_common.mbt:665-685`）对关系/视图的 `source.*`/`target.*` 与实体/视图的非内联关系跳存在订阅-判定不对称（同时须注意：对实体限定 `PropertyDep` 补齐生命周期订阅时，不得破坏实体自身兄弟派生属性与引用该 `Global` 字典之间的无环拓扑）。
- **补救**：修复限定 `PropertyDep` 的订阅-判定不对称，并建立覆盖全部 `DataDepSpec` 形态 × 实体/视图/关系布局的「订阅键与相关性对称性」回归与双库双端验证（含先红后绿与坏真值自查）。
- **阻塞判断与依据**：**阻塞（范围内）**——位于本步新建产品代码 `src/computations/deps_common.mbt` 中，直接导致 `RealDictionary`/`RealTime`/`Custom` 在限定 `PropertyDep` 场景下静默停滞，违背核心目标 1（零残余缺陷容忍度）、`REQ-06`/`REQ-07` 以及 Cycle 11/12 验收记录第 1 条要求（覆盖 `JoinTable` 与 `InlineForeignKey` 的 `Relation`/`FilteredRelation`/`MergedRelation` `PropertyDep` 完整订阅与重算）。

### 缺陷卡片 `D-C11-01`（`阻塞` · `已闭合` · Cycle 12 复验通过）
- **摘要**：`deps_common.mbt` 4 处缺口（`RecordDep.match_exp` 本地 JSON / 关系+JSON / 有序 `Null` 3VL、`RecordDep` & `Transform` 关系 `source.*`/`target.*` 水合与端点更新、`InlineFK` 基关系限定 `PropertyDep` 相关性对称、多跳共享前缀去重）均已在 `dc683bc` 修复，经 Cycle 12 干净克隆 `check_q04_contracts.mjs --contract 1`（`66/66` 双端）、`ADV-C12-P2`/`P3`/`P4`/`P5E` 与独立坏真值 `ADV-BT-C12` 复验闭合（注：限定 `PropertyDep` 在非 `InlineFK` 关系与视图上的订阅漏路由问题单列为 `D-C12-01` 追踪）。
- **根因机制与模块**：`状态模型缺维度 · src/computations`

### 缺陷卡片 `D-C11-02`（`阻塞` · `已闭合` · Cycle 12 复验通过）
- **摘要**：自引用关系跳非互斥检查（`Transform`/`RealTime`/`Custom`）与结构性单一权威收口（删除 `transform.mbt`/`real_time.mbt`/`custom.mbt` 三处重复 `same_physical_entity` 单宿主/删除跳过剪枝副本，统一收口至 `deps_common.mbt:1149` `resolve_property_data_dep_target_ids` 与 `classify_data_dep_event_impact`）已在 `dc683bc` 完成，经 Cycle 12 干净克隆静态普查（`same_physical_entity` 在 4 算子文件 `0` 处）与 `ADV-C12-P3`（2 跳互循环 + 3 跳自引用共享前缀）/`P4` 复验闭合。
- **根因机制与模块**：`状态模型缺维度 · src/computations`

### 前序已完成里程碑 `M-01` 闭合汇总（Cycle 10 独立复验 `已完成`，`R-03` `已退休`）
- `M-01` 全部 9 张历史阻塞卡片及 `N-04(1)/(2)` 已于 Cycle 10 全部闭合，`Q04-C1-A1..A4`（`50/50`）在 Cycle 12 干净克隆复验无任何退化。

## 根因与范围

1. **逃逸证明与逃逸类别**：`D-C12-01` 属 **B 类（用例不足）**。工作者在 Cycle 12 完整闭合了 `D-C11-01` 的全部 4 类原复现点与 `D-C11-02` 的结构性单一权威收口，所有 6 项新增双库回归、3 组扫雷与 5 组坏真值探针（及验收者独立注入 `ADV-BT-C12`）均成立，独立对抗探针 `ADV-C12-P2`（合成基表 `MergedEntity` 关系跳与 `InlineFK`）、`ADV-C12-P3`（2 跳互循环 + 3 跳自引用共享前缀 + 关系 3VL）、`ADV-C12-P4`（`OneToMany` `Transform` + 仅关系跳 `InlineFK` 增量改绑 + `RealTime` 终止 + `Custom` `use_last_value=false` 钳位）与 `ADV-C12-P5D/E`（`ManyToMany` `Transform` + 三重 JSON 关系 `RecordDep`）亦全部双库双端通过；但在限定 `PropertyDep` 上仅测试了 `InlineForeignKey` 基关系（`P1OrderCust`），未覆盖 `JoinTable`/`FilteredRelation`/`MergedRelation` 的 `source.*`/`target.*` 以及 `FilteredEntity` + `JoinTable` 关系跳，导致 `collect_data_dep_sources` 漏订阅逃逸。
2. **复现判断**：`D-C12-01` 根因机制为 **`多副本漂移 · src/computations`**，与当前里程碑既有卡片 `D-C11-01`/`D-C11-02`（`状态模型缺维度 · src/computations`）不同，不构成同一「机制·模块」复现；但因 `collect_data_dep_sources` 与 `classify_data_dep_event_impact` 此前已在 `D-C11-01(3)`（反向漂移）与 `D-C12-01`（正向漂移）各出现一次不对称，本步要求将「订阅源收集与事件相关性判定双向对称性」纳入全矩阵验证不变量，从根源杜绝该对称性缺陷反复出现。
3. **非缺陷确认（排除误报）**：`ADV-C12-P2`、`ADV-C12-P3`、`ADV-C12-P4`、`ADV-C12-P5D`、`ADV-C12-P5E` 与 `ADV-C12-P1D`（`FilteredEntity` + `InlineFK` `PropertyDep`）在 SQLite & 真实 PG × `native` & `js` 上全部通过。
4. **阻塞判断依据**：`D-C12-01` 位于本步新建产品代码 `src/computations/deps_common.mbt` 中，直接造成 `RealDictionary`/`RealTime`/`Custom` 静默状态漂移，违背核心目标 1 零残余缺陷标准与 `REQ-06`/`REQ-07`，属范围内阻塞缺陷。因 `M-02 Step 2.1` 处于第 1 次续用（未达 2 次续用上限）且本缺陷边界高度收窄清晰，结论为 **`不接受`**，`M-02` 维持 **`开放`**，`next-step` 维持 **`M-02 Step 2.1`**（第 2 次续用同一步工作者闭合）。

## 下一步要达成的结果

- **归属与里程碑状态**：**`M-02 Step 2.1`**（第 2 次续用同一步工作者闭合 `D-C12-01`；**`M-02` 保持 `开放`**，不标 `待审`）。
- **必须成立的不变量、输入范围与完成条件**：
  1. **闭合 `D-C12-01`（限定 `PropertyDep` 全布局/全视图生命周期订阅完整性）**：
     - 对所有使用 `DataDepKind::PropertyDep` 的算子（`RealDictionary`、`RealTime`、`Custom`，覆盖 `Global` 与 `Property` 作用域），凡限定 `PropertyDep` 指向以下任一形态，均必须在新建、删除及视图进入/退出时被 `Scheduler` 路由并准确重算，不得静默停滞：
       - `JoinTable` 关系引用 `source.*` / `target.*`（及更深端点跳）与直接关系字段；
       - `FilteredRelation`（底层为 `JoinTable` 或 `InlineForeignKey`）引用 `source.*` / `target.*`（特别是仅因视图谓词字段变更触发进出视图、未改 FK 列时）；
       - `MergedRelation` 引用 `source.*` / `target.*`（任一输入关系增删改）；
       - `Entity` / `FilteredEntity` / `MergedEntity` 经非内联（`JoinTable`）或内联关系跳引用属性（特别是记录因视图谓词字段变更进出 `FilteredEntity` 时）。
  2. **无虚假拓扑环不变量**：
     - 当 `Global` 计算（如 `RealDictionary` / `Custom`）声明针对实体 `E` 的限定 `PropertyDep("E.<field>")`（或经关系跳的限定 `PropertyDep`），而实体 `E` 同时挂载了依赖该 `Global` 计算的派生属性 `E.<derived_prop>` 时，`ComputationSourceMap` 仍必须保持无环且 `setup()` / 派发正常收敛（不得因订阅过宽引入虚假依赖环）。
  3. **订阅-相关性对称性不变量**：
     - 对任意合法的 `DataDepSpec`（`RecordDep`、`PropertyDep`、`DictionaryDep`）与 `attribute_query` 组合，凡被 `classify_data_dep_event_impact` 判定为非 `Irrelevant` 的实际 `ERStorage` 变更事件（`Create`/`Update`/`Delete`、含视图进出与关系改绑），`collect_data_dep_sources` 产出的订阅键集合必须至少命中 `Scheduler` 对该事件提取的一个路由键（不得再次出现「已判定但漏订阅」或「已订阅但漏判定」）。
  4. **先红后绿回归与坏真值自查**：
     - 修复生产代码前，将覆盖 `D-C12-01` 全部 6 类场景（`JoinTable` 关系 `source.*`/`target.*`、`FilteredRelation` over `JoinTable`、`FilteredRelation` over `InlineFK`、`MergedRelation` `source.*`、`FilteredEntity` + `JoinTable` 关系跳、`RealTime` & `Custom` `Property` 作用域）以及上述无虚假拓扑环场景的双库（SQLite & 真实 PG）回归加入 `realtime_dict_custom_contract_test.mbt`，留存先红后绿日志及针对性生产坏真值对照日志至 `docs/axiom-computations-full/evidence/cycle-13/`。
  5. **边界与检查点**：
     - 严守 `src/computations/**` 与 `docs/axiom-computations-full/**` 独占写边界（`writeBoundary.violations == []`）；
     - 确认 `.mbti` 跨 `native`/`js` 零分歧且相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更；
     - 推送检查点至 `origin axiom-computations-full` 并更新「工作者提案」（`M-02` 保持 `开放`）。
- **下一圈（Cycle 13）可二元判定的预期**：
  1. **缺陷闭合与契约预期 1**：`D-C12-01` 全部 6 类限定 `PropertyDep` 场景与无虚假拓扑环回归在 SQLite & 真实 PG × `native` & `js` 上先红后绿 100% 通过且留存坏真值自查证据；`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 退出码 **`0`**（`7/7 pass`）且 `--contract 2` `Q04-C2-T2` `pass`（`q04ContractCellsPassing == 8`、`unknownCount == 0`），经独立验收通过并推进 `next-step` 至 **`M-02 Step 2.2`**。
  2. **门禁与边界预期 2**：`node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10` exit 0、`writeBoundary.violations == []`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`）、`moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 分歧及根包 `src/vertical_spine_e2e_test.mbt` + `src/merged_and_downstream_freeze_test.mbt`（`15/15` 双端）全部退出码 `0`。
- **预计投入**：第 2 次续用工作者修复 1 步 `6–10 min` + 独立验收者 1 圈 `8–12 min`。

## 门禁

- **当前应红（待闭合的 `D-C12-01` 回归与 Step 2.2 未实现单元）**：
  - `D-C12-01` 6 类限定 `PropertyDep` 复现回归用例（修复前应红，闭合后在 SQLite & 真实 PG × `native` & `js` 全绿）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2`（`Q04-C2-T2` 已绿，`Q04-C2-S1/S2/Q1/Q2` 属 `M-02 Step 2.2`）
- **当前已绿且不得退化**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`7/7 pass`，`native 66/66`、`js 66/66`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10 pass`，退出码 `0`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 跨端分歧
  - 根包 `src/vertical_spine_e2e_test.mbt`（`5/5`）与 `src/merged_and_downstream_freeze_test.mbt`（`10/10`）双端 `15/15`

## 工作者提案

- **提交检查点**：代码、回归测试与 Cycle 13 实证提交 `b5ceb89`（分支 `axiom-computations-full`，随后提交本提案与运行记录并推送至 `origin axiom-computations-full`；**`M-02` 保持 `开放`**，不标 `待审`）。
- **本步已完成内容与 `D-C12-01` 闭合设计**：
  1. **细粒度生命周期订阅模式 `RootSubMode` 与 `add_record_lifecycle_keys`（`src/computations/deps_common.mbt`、`src/computations/transform.mbt`）**：
     - 在 `deps_common.mbt` 引入三态 `priv enum RootSubMode { HostLocalOnly; LifecycleKeys; FullRecord }` 及 `add_record_lifecycle_keys(target_scope, table_map, record_name, out)`：
       - 对实体 / 实体视图（`Entity` / `FilteredEntity` / `MergedEntity`）订阅 `<record_name>.id`；
       - 对关系 / 关系视图（`Relation` / `FilteredRelation` / `MergedRelation`，覆盖 `JoinTable` 与 `InlineForeignKey`）订阅 `<record_name>.source_id` 与 `<record_name>.target_id`，并在底层为 `InlineForeignKey` 时对称补齐 `<fk_host>.id` 与 `<fk_host>.<fk_prop>`；
       - 以上键精确命中 `ERStorage` + `Scheduler::collect_event_source_keys` 对全部 `Create` / `Delete` / 视图进入与退出（含 `make_inline_link_record(sid, tid)` 无 `id` 列的情形）及 `InlineForeignKey` 外键列修改所发出的路由键，同时**绝不发出裸表/裸关系名**，从而在 `ComputationSourceMap::dep_matches_producer` 与 `view_dep_matches_producer` 中**绝不与同一实体或关系上的无关兄弟派生属性形成虚假依赖环**，但完整保留对派生实体/派生关系及视图谓词传递依赖列的真实拓扑边。
     - `collect_data_dep_sources` 对限定 `PropertyDep` 统一采用 `RootSubMode::LifecycleKeys` 调用 `collect_record_path_dep_sources`（同时移除此前对 `InlineForeignKey` 顺带写死裸 `add(fk_host)` 的遗留块，消除潜在环）；对 `RecordDep`、通配 `*` 及 `Transform DataTrack`（`transform.mbt`）保持 `RootSubMode::FullRecord`（保留既有 `skip_count` 契约）；对宿主 `attribute_query`（无 `*`）及非限定 `PropertyDep` 保持 `RootSubMode::HostLocalOnly`（由 Scheduler Phase A 负责宿主新建）。
     - 在 `collect_record_path_dep_sources` 的 `source.*`/`target.*`（`segs.length() >= 2`）与关系跳循环中统一改用 `RootSubMode::LifecycleKeys` / `add_record_lifecycle_keys`（替代裸 `add(ep.relation_name)`、`add(fk_host)` 与 `add(ep.target_entity)`），并补齐实体关系跳链路属性别名 `&.<field>` / `link.<field>` 的订阅与 `classify_path_relation_hop_impact` 的对称判定（同时收窄关系跳上 `Update` 事件仅在 `changed_keys` 为空、命中 `source_id`/`target_id` 或命中查询的 `&.<field>`/`link.<field>` 时触发 `AllHosts`，使 `collect_data_dep_sources` 与 `classify_data_dep_event_impact` 达到严格双向对称）。
  2. **先红后绿双库回归与全矩阵对称性白盒不变量（`src/computations/realtime_dict_custom_contract_test.mbt`、`src/computations/deps_common_wbtest.mbt`）**：
     - 生产代码改动前，在 `realtime_dict_custom_contract_test.mbt` 新增 4 项 `[Q04-C1-D1]` 双库（SQLite & 真实 PostgreSQL）回归：
       - `D-C12-01 qualified PropertyDep full layout/view lifecycle subscriptions (6 scenarios + MergedEntity)`（SQLite & PG）：覆盖 `D-C12-01` 全部 6 类场景——`JoinTable` `source.code`/`target.sku`（独立字典 `d_c13_jt_endpoints`，无直接字段搭车）+ 直接字段 `qty`（`d_c13_jt_qty`）、`FilteredRelation` over `JoinTable`（`C13BigOrdItem.source.code` 进出视图）、`FilteredRelation` over `InlineForeignKey`（`C13ActiveOrdCust.target.name` 仅改谓词列 `active` 进出视图）、`FilteredEntity + JoinTable 1:1` 关系跳（`C13ActiveOrd.profile.label` 进出视图）、`MergedRelation`（`C13MergedRel.source.code` 跨输入关系 `C13RelA`/`C13RelB` 增删）、`RealTime` & `Custom` `Property` 作用域（`C13Board.{rt_ord_codes,custom_ord_codes}`），外加 `MergedEntity` 关系跳（`C13AnyOrd.primary_tag.tag`）；
       - `D-C12-01 qualified PropertyDep acyclicity with sibling derived feedback mirrors`（SQLite & PG）：`Global` 字典 `d_c13_cycle_guard` 同时声明 `C13AOrd.code`、`C13AActiveOrd.profile.label`、`C13AOrdItem.source.code`、`C13AOrdCust.target.name`、`C13AActiveOrdCust.target.name`，而全部 5 个涉及的实体/关系（`C13AOrd`、`C13ACust`、`C13AProfile`、`C13AOrdItem`、`C13AOrdProfile`）同时挂载依赖 `d_c13_cycle_guard` 的兄弟派生属性 `global_mirror`，验证 `ctrl.build_source_map(strict=true)` 无环且派发端到端收敛；
     - 在 `src/computations/deps_common_wbtest.mbt` 新增白盒矩阵不变量测试 `D-C12-01 subscription-relevance symmetry across DataDepSpec & attribute_query matrix`，覆盖 13 类 `DataDepSpec`/`attribute_query` 组合 × 37 类真实 `ERStorage` 事件形状，机器验证不变量 #2（限定 `PropertyDep` 零裸记录键）与不变量 #3（凡 `classify_data_dep_event_impact != Irrelevant` 且非 Phase A 宿主新建，必与 `Scheduler::collect_event_source_keys` 交集非空）。
     - 修复前实测（`evidence/cycle-13/pre_fix_repro.log`）：`native` & `js` 均 **`8/13 ok, 5/13 FAILED`**（`EXIT=2`），稳定复现 Scenario 1 停滞（`"|" != "O1|S1"`）、不变量 #2 虚假环（`RuntimeError.CyclicComputationDependency`）与白盒裸键/漏订阅失败；修复后实测（`evidence/cycle-13/post_fix_verification.log`）：`realtime_dict_custom_contract_test.mbt` + `transform_contract_test.mbt` + `deps_common_wbtest.mbt` 在 `native` & `js` 均 **`21/21 ok, 0 failed`**（`EXIT=0`，0 警告）。
  3. **针对性生产坏真值对照自查（`evidence/cycle-13/bad_truth_sensitivity.log`）**：
     - `BT-C13-1`（限定 `PropertyDep` 退回 `RootSubMode::HostLocalOnly`）：`native` & `js` 均 **7/13 FAILED**（`EXIT=2`，捕获全部 6 场景停滞与白盒不变量 #3 违背）；
     - `BT-C13-2`（限定 `PropertyDep` 放宽为 `RootSubMode::FullRecord`）：`native` & `js` 均 **3/13 FAILED**（`EXIT=2`，SQLite & PG 均抛出 `CyclicComputationDependency` 且白盒不变量 #2 违背）；
     - `BT-C13-3`（`add_record_lifecycle_keys` 删去关系 `.source_id`/`.target_id`）：`native` & `js` 均 **3/13 FAILED**（`EXIT=2`，SQLite & PG 停滞 `"|" != "O1|S1"` 且白盒不变量 #3 违背）；
     - 还原后校验 `RESTORE_VERIFIED=OK`，`native` & `js` 均 **`13/13 ok`**（`EXIT=0`）。
- **验证命令与实测结果（全部留存于 `docs/axiom-computations-full/evidence/cycle-13/`）**：
  1. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` -> **`EXIT=0`**，`passedCells = 7/7`（`Q04-C1-A1/A2/A3/A4/T1/R1/D1` 全 `pass`），`native 71/71`、`js 71/71`，`q04ContractCellsPassing = 8/18`，`unknownCount = 0`，`gatesExit = 0`（`contracts_c1.json`）。
  2. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2` -> `Q04-C2-T2 = pass`，`native 71/71`、`js 71/71`，`q04ContractCellsPassing = 8/18`，`unknownCount = 0`，`gatesExit = 0`（`Q04-C2-S1/S2/Q1/Q2` 属下一小步 `M-02 Step 2.2`，`contracts_c2.json`）。
  3. `node docs/axiom-computations-full/reference/check_q04_gates.mjs .` -> **`EXIT=0`**，`passedCount = 10/10`，`failedCount = 0`，`unknownCount = 0`，`writeBoundary.violations = []`，`pgIsolation.orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`（`gates.json`）。
  4. `moon info && moon fmt`、`moon fmt --check`、`moon info --target native/js` 跨端 `.mbti` `diff -u`（`MBTI_CROSS_DIFF_EXIT=0`，相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）、`moon check --deny-warn --target native/js`（双端 `EXIT=0`）、`same_physical_entity` 静态普查（`SINGLE_AUTHORITY_GREP_MATCHES=0`）、根包 `src/vertical_spine_e2e_test.mbt` + `src/merged_and_downstream_freeze_test.mbt`（`native 15/15`、`js 15/15`，`EXIT=0`）（`checks_step2_1_c13.log`）。
- **向主 agent 提过的问题及得到的回答**：本轮（Cycle 13 第 2 次续用）无新增需澄清或升级的问题（Cycle 11 与主 agent 就 `Transform` 严格 fail-fast 及 `origin/main` `f70192e` 合并方式达成的既有澄清维持有效不变）。
- **偏差与风险说明**：无偏差；全程严守 `src/computations/**` 与 `docs/axiom-computations-full/**` 独占写边界，无孤儿 PostgreSQL 库，未修改任何 Q-04 冻结项，**`M-02` 保持 `开放`**。建议独立验收者对 `b5ceb89`（及随后文档提交）复验闭合 `D-C12-01` 并推进 `next-step` 至 **`M-02 Step 2.2`**。
