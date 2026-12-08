# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

### `D-C8-01`（`阻塞` · `M-01 Step 1.2`）
- **现象**：当聚合算子（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`）的 `match_exp` 包含经过中间 `FilteredEntity` 的 2 跳及以上嵌套关系路径，且后续一跳为 `ManyToMany` `JoinTable`（如 `active_customer.tags.name Contains "vip"`）或外键落在子表上的 `OneToMany` `InlineForeignKey`（如 `active_customer.reviews.note Contains "great"`）时，修改中间 `FilteredEntity` 的过滤条件字段使记录离开或重入该视图（仅触发中间视图 `Delete`/`Create` 而未改写起点记录、连接表或叶子表）后，全部聚合算子均**永不重算**，与权威 `ERStorage::find` SQL 语义及全新库全量重算发生永久漂移。
- **证据**：干净克隆 commit `b0a91d8`（代码 `3c11b59`）上运行独立对抗探针 `ADV-C8 Probe 2`（日志：`docs/axiom-computations-full/evidence/cycle-8/verifier_cycle8.log` 第 3.2 节），在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` 与 `--target js` 四组合上 100% 稳定复现以下全部 5 项失败：
  - `g_cnt_m2m_fv=Some(Int(1)) sql=0`
  - `g_cnt_o2m_fv=Some(Int(1)) sql=0`
  - `store.cnt_o2m_fv=Some(Int(1)) sql=0`
  - `store.sum_m2m_fv=Some(Float(50)) expected=0.0`
  - `store.every_m2m_fv=Some(Bool(true)) expected=false`
- **根因机制与模块**：`状态模型缺维度` · `src/computations`（`src/computations/agg_common.mbt:36-39,494-568` 的 `NestedDepRule` 与 `walk_nested_relation_path` 仅记录 `RelationRecord(ep.relation_name)`、`InlineForeignKey` 宿主 `EntityField(logical_fk_owner, fk_property)` 与最终叶子 `EntityField(cur_entity, leaf)`，缺失「遍历路径上每个中间跳目标实体 `ep.target_entity` 的生命周期依赖（`Create`/`Delete`）」维度，导致 `data_dep_sources` 与 `nested_deps_trigger_event` 漏订阅中间 `FilteredEntity`/`MergedEntity`/实体生命周期变更）。
- **能否在任务基线上复现**：是（经 `git show 40e6404:src/computations/count.mbt:187-281` 核实基线 `resolve_nested_filter_deps` 已存在同一缺失，经 `agg_common.mbt` 共享扩散至全部 6 个聚合算子）。
- **逃逸证明**：在修复前代码（`b0a91d8` / `3c11b59`）运行工作者全部既有测试 `check_q04_contracts.mjs . --contract 1`（`native 42/42`、`js 42/42`）、`bash scripts/ci.sh`（`168/168`）与 `bad_truth_and_structural_gate_c8.log` 均未暴露该失败，因既有 2 跳测试 `tags.vendor.name` 未将中间实体设为 `FilteredEntity` 且未翻转中间实体视图成员资格。
- **逃逸类别**：**B（用例不足）**。
- **同类普查**：核查 `src/computations/agg_common.mbt:494-568,635-659,954-962` 及全部 4 种绑定（`Unbound`、`InlineFkChild`、`InlineFkHost`、`JoinTableLink`）：凡经由 `walk_nested_relation_path` 推导的多跳嵌套路径（`>= 2` 跳）只要任一中间跳 `ep.target_entity` 并非下一跳 `InlineForeignKey` 的 `fk_owner`（包括下一跳为 `JoinTable`、`OneToMany` 子表外键或 `FilteredRelation`），均完全漏掉 `ep.target_entity` 的 `Create`/`Delete` 订阅与触发；统一影响全部 6 个聚合算子。
- **补救与结构性修改判断**：与当前里程碑既有已闭合卡片 `D-C2-01` 同属 **`状态模型缺维度 · src/computations`**，且叠加下方 `D-C8-02` 同机制复现；须在结构上为 `NestedDepRule` 补齐中间跳实体生命周期维度（对路径遍历的每一跳 `ep.target_entity` 统一产出生命周期依赖并纳入 `data_dep_sources` 与 `nested_deps_trigger_event`），并覆盖双库双后端多跳中间 `FilteredEntity` 回归（具体推进与验收策略一并交运行期独立评审审定）。
- **阻塞判断与依据**：**阻塞（范围内）**——位于本任务为 `M-01` 新建/维护的产品文件 `src/computations/agg_common.mbt` 中，直接导致 `M-01` 交付的全部 6 个聚合算子在 `FilteredEntity` 多跳嵌套谓词下违背核心目标 1、`REQ-01`/`REQ-02` 及 Task 价值判断（「残余缺陷容忍度为 0」），按概念 8 属当前里程碑范围内阻塞缺陷。

### `D-C8-02`（`阻塞` · `M-01 Step 1.2`）
- **现象**：当 `Global`（`property_name = None`）聚合算子直接以关系（`Relation`）作为 `record_name` 时，出现两类稳定失效：
  1. 对 `ManyToMany` `JoinTable` 关系使用 `@core.Schema::new` 明文允许的 `target.*`/`source.*` 谓词或取值字段（如 `Count(record_name="P4OrderTag", property_name=None, match_exp=Eq("target.label", "vip"))`），静默返回 `0`（应为 `1`）；
  2. 对 `1:1`/`1:n`/`n:1` `InlineForeignKey` 关系（如 `Count(record_name="P4OrderCust", property_name=None, match_exp=None)`），创建关联记录后聚合值永久停留在 `0`（权威 `ERStorage::find_relations("P4OrderCust")` 返回 `1` 条关系）。
- **证据**：干净克隆 commit `b0a91d8`（代码 `3c11b59`）上运行独立对抗探针 `ADV-C8 Probe 3`（日志：`docs/axiom-computations-full/evidence/cycle-8/verifier_cycle8.log` 第 3.3 节），在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` 与 `--target js` 四组合上 100% 稳定复现以下两项失败：
  - `g_join_rel_target=Some(Int(0)) expected=1`
  - `g_inline_rel_cnt=Some(Int(0)) find_relations=1`
- **根因机制与模块**：`状态模型缺维度` · `src/computations`（`src/computations/agg_common.mbt:6-30,340-491,585-629,878-890,2425-2435` 将 `property_name = None` 下的「实体聚合」与「关系聚合（`JoinTable` vs `InlineForeignKey`）」混同为单一 `AggRelationBinding::Unbound` 变体：对 `InlineForeignKey` 关系未订阅外键宿主实体及其 `fk_property` 变更（`ERStorage` 对内联外键仅发射宿主实体事件），对 `JoinTable`/关系记录未在 `Unbound` 中水合 `source`/`target` 端点行或订阅端点实体，且 `analyze_agg_filter` 将 `target.label` 剥离为局部键 `label` 误判 `filter_is_local = true`）。
- **能否在任务基线上复现**：是（经 `git show 40e6404:src/computations/count.mbt:332` 核实基线 `CountRelationBinding::None` 已将 `Global` 实体与关系混同，经 `agg_common.mbt` 扩散至全部 6 个聚合算子）。
- **逃逸证明**：在修复前代码（`b0a91d8` / `3c11b59`）运行工作者全部既有测试 `check_q04_contracts.mjs . --contract 1`（`42/42`）与 `bash scripts/ci.sh`（`168/168`）均未暴露该失败，因既有 `Global` 关系聚合测试未覆盖 `InlineForeignKey` 关系与 `JoinTable` `source.*`/`target.*` 端点过滤。
- **逃逸类别**：**B（用例不足）**。
- **同类普查**：核查 `src/computations/agg_common.mbt` 全文 `AggRelationBinding::Unbound` 全部 6 处分派（`resolve_agg_binding`、`analyze_agg_filter`、`collect_agg_data_dep_sources`、`plan_agg_incremental`、`plan_bool_agg_incremental`、`compute_agg_full_summary`、`compute_agg_incremental_step`），确认 `Unbound` 对 `InlineForeignKey` 关系与 `JoinTable` 关系端点引用均缺少对应绑定建模，统一影响全部 6 个聚合算子。
- **补救与结构性修改判断**：与 `D-C2-01`、`D-C8-01` 同属 **`状态模型缺维度 · src/computations`**；须在结构上消除 `AggRelationBinding::Unbound` 对「实体」与「`InlineForeignKey` / `JoinTable` 关系」的混同，使 `Global`/未绑定关系聚合正确订阅物理外键宿主与端点实体并按需水合 `source.*`/`target.*`（具体推进与范围口径交运行期独立评审一并审定）。
- **阻塞判断与依据**：**阻塞（范围内）**——位于本任务为 `M-01` 新建/维护的产品文件 `src/computations/agg_common.mbt` 中，直接导致 `REQ-01`/`REQ-02`（「支持 `Global` 与 `Property`（覆盖实体与关系宿主、`1:1` / `1:n` / `n:1` / `n:n` ...）」）在合法 `@core.Schema` 下失效，按概念 8 属当前里程碑范围内阻塞缺陷。

### 当前里程碑已闭合缺陷历史（保留用于复现跟踪）
- **`D-C1-01`（`已闭合` · Cycle 2 复验通过）**：`多副本漂移` · `src/computations`——Cycle 1 的 4 类 `JoinTableLink` 过滤/方向前缀/混合谓词/`FilteredEntity` 目标+非同名连接表谓词复现及 `CountHandle` 重复实现已在 commit `4b89abd` 统一收口并复验通过。
- **`D-C1-02`（`已闭合` · Cycle 2 复验通过）**：`跨边界丢字段` · `src/computations`——`Int` 目标列上的 `Summation`/`WeightedSummation` 浮点累加、负数、删除、事务回滚与全量重算对账已在 commit `4b89abd` 闭合且在 SQLite & 真实 PG × `native` & `js` 复验通过。
- **`D-C2-01`（`已闭合` · Cycle 3 复验通过）**：`状态模型缺维度` · `src/computations`——`JoinTableLink` 视图对端加载需求（`needs_target`）与未加前缀同名字段归属（`prefer_target`）混淆已在 commit `a45c36d` 解耦修复并在 SQLite & 真实 PG × `native` & `js` 复验通过。
- **`D-C4-01`（`已闭合` · Cycle 6 复验通过）**：`多副本漂移` · `src/computations`——跨实体 `JoinTableLink` 每边事务持久化状态（`__axiom_agg_item__`）与全量/增量引擎已在 commit `aaf1792` 统一收口至 `agg_common.mbt` 单一权威路径并复验闭合。
- **`D-C6-01`（`已闭合` · Cycle 7 复验通过）**：`多副本漂移` · `src/computations`——`agg_common.mbt` 内部 `InlineFkHost` 布尔专用宿主/对端分叉与 `exact_single_on_inline_host_target` 旁路已在 commit `2ae60c1` 彻底消除并经 `Q04-C1-A4`、结构门禁 `EXP-C7-2..5` 与独立 `ADV-C7 Probe 1` 复验闭合。
- **`D-C6-02`（`已闭合` · Cycle 7 复验通过）**：`多副本漂移` · `src/computations`——`expr_eval.mbt` `MatchOp::In` / `NotIn` 3VL 偏离已在 commit `2ae60c1` 修复并经 `Q04-C1-A4` 与独立 `ADV-C7 Probe 2` 复验闭合。
- **`D-C7-01`（`已闭合` · Cycle 8 复验通过）**：`多副本漂移` · `src/computations`——`expr_eval.mbt` Q-01 手工 `BoolExp -> MatchExp` 翻译副本已在 commit `3c11b59` 彻底删除并统一委托 `@storage.bool_exp_to_match_exp`，同步固化 `SINGLE_BOOL_EXP_MATCH_COMPILER` 及收紧 `SINGLE_INLINE_FK_HOST_*`（拦截 `EXP-C7-6/7`），经干净克隆 `Q04-C1-A4`、`EXP-C8-1..6` 全红及独立 `ADV-C8 Probe 1`（`Not(And)`/`Not(Or)`/`Not(Not)`/反向 `TargetToSource` `NotIn([..., Null])`/`StartsWith`/`Unbound` `Not(Contains)` SQL 3VL，SQLite & PG × `native` & `js`）复验闭合。

## 根因与范围

1. **复现与结构性判断（`状态模型缺维度 · src/computations` 累计 3 张卡片：`D-C2-01`、`D-C8-01`、`D-C8-02`，叠加 Cycle 9 源码普查同源项 `N-04`）**：
   - `多副本漂移 · src/computations` 全部 5 张卡片（`D-C1-01`/`D-C4-01`/`D-C6-01`/`D-C6-02`/`D-C7-01`）均已结构性闭合；
   - 当前剩余未闭合机制集中于 `状态模型缺维度 · src/computations`：`agg_common.mbt` 中 `NestedDepRule` 缺失中间跳实体生命周期维度（`D-C8-01`）且对关系跳后接 JSON 列取错叶段索引（`N-04(1)`：`agg_common.mbt:558-564`），`analyze_agg_filter` 漏将本地 JSON 点路径顶层列纳入 `locals` 导致更新误 `Skip`（`N-04(2)`：`agg_common.mbt:621-626`），以及 `AggRelationBinding::Unbound` 混同了「实体/实体视图」与「`JoinTable`/`InlineForeignKey`/`FilteredRelation`/`MergedRelation` 关系」（`D-C8-02`）。
2. **结构门禁未列出构造形态处置（Cycle 9 复评裁定 `N-03`）**：
   - Cycle 8 备忘 `EXP-C8-7` 经全包检索 `MatchExp::` 证实掩盖当前生产树 `0` 成员，Cycle 9 独立评审已按「复现与结构性修改」关闭为有界残余，不再在 `check_q04_gates.mjs` 中追逐开放文本人口的合成 AST 写法；验证重心转为行为级差分全量预言机。
3. **Cycle 9 运行期复评裁决（`继续`，`C` 校准为 `16`）**：
   - 9/9 历史卡片均属 B 类（用例不足），根因为差分全量预言机被推迟至 `M-03` 导致 `M-01` 陷入逐圈手工排雷；本轮起新工作者一次性结构闭合上述全部 `状态模型缺维度` 同类，并前移 **`M-01` 聚合差分全量预言机扫雷套件** 终结串行打地鼠。

## 下一步要达成的结果

- **归属与派发要求**：**`M-01 Step 1.2`**（**必须派发全新工作者**：原 `M-01 Step 1.2` 工作者已达同一步续用 2 次上限；`M-01` 当前 `开放`，完成后标为 **`待审`**）。
- **必须成立的不变量与覆盖范围（一次性闭合 `状态模型缺维度 · src/computations` 全部同类）**：
  1. **多跳嵌套路径中间跳与叶段完备性（闭合 `D-C8-01` 与 `N-04(1)`）**：对任意 `>= 2` 跳嵌套关系谓词路径，凡经由中间 `Entity` / `FilteredEntity` / `MergedEntity`（无论后续一跳为 `ManyToMany` `JoinTable`、`OneToMany` 子表外键、`ManyToOne`/`OneToOne` 或 `FilteredRelation`/`MergedRelation`），翻转中间实体成员资格或增删中间实体后，全部 6 个聚合算子（`Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any`，覆盖 `Global` 与 `Property` 全部绑定）均准确重算并与权威 `ERStorage::find` SQL 及全新库全量重算 100% 一致；关系跳后接 JSON 点路径（如 `customer.meta.tag`）准确追踪该实体 JSON 顶层列变更，不漏触发。
  2. **本地 JSON 点路径监听完备性（闭合 `N-04(2)`）**：在任意绑定形态上使用本地 JSON 点路径谓词（如 `meta.tag = "vip"`）时，更新该 JSON 顶层列绝不误 `Skip`，增量/重算结果与全新库全量重算 100% 一致。
  3. **未绑定（`Global` 与 `Property(property_name=None)`）关系聚合完备性（闭合 `D-C8-02`）**：消除 `Unbound` 对实体与关系的混同，使全部 6 个聚合算子直接以关系为 `record_name` 时覆盖 `JoinTable` 关系、`InlineForeignKey` 关系（`1:1`/`1:n`/`n:1`）、`FilteredRelation` 与 `MergedRelation`：
     - 对 `InlineForeignKey` 关系，经实体创建/更新外键/删除或关系写接口增删改边后实时收敛，与 `ERStorage::find_relations` 及全新库全量重算一致；
     - 对上述关系上的 `source.*`、`target.*`、`link.*`/`&.` 谓词与取值字段（含嵌套端点路径及端点为 `FilteredEntity`/`MergedEntity` 视图），正确订阅并水合对应端点记录且与全新库全量重算一致；
     - 严格遵守 `D-02` 与 `REQ-01`/`REQ-02`：纯本地/纯连接表列保持严格 `Incremental`（`ExecutionTrace` 增量计数递增、全量计数不递增），跨实体/端点全局关系或不可安全局部增量场景显式返回 `IncrementalPlan::FullRecompute`（严禁在 `compute_incremental` 内偷查全表）。
  4. **前移 `M-01` 聚合差分全量预言机扫雷套件（终结手工排雷，同时复用为 `M-03` 底座）**：
     - 新增确定性聚合差分预言机套件（归入 `[Q04-C1-A4]` 或 `Q04-C1-A1..A4`，零未知标签），用确定性种子驱动多步增删改/FK 改绑/视图成员翻转/关系增删/单事务多写与回滚，系统覆盖全部绑定形态（`Unbound` 实体/视图、`Global` `JoinTable`/`InlineForeignKey`/`FilteredRelation`/`MergedRelation`、`InlineFkChild`、`InlineFkHost` 含自引用、`JoinTableLink` 正向/反向/对称/视图）× 全部 6 个聚合算子 × 关键谓词形态（3VL `Null`、全 13 个 `MatchOp`、JSON 点路径、1–2 跳含中间 `FilteredEntity`、`source.*`/`target.*` 前缀、`Not`/`And`/`Or`）；
     - 每步将增量调度后的持久化结果与**独立全新库从零回放相同事实并执行全量重算**的预言机逐字段对账，在 **SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` 与 `--target js`** 上零漂移、零孤儿库；
     - 留存覆盖 `D-C8-01`、`D-C8-02`、`N-04` 及差分预言机的先红后绿 / 生产代码坏真值敏感性自查日志至 `docs/axiom-computations-full/evidence/cycle-10/`。
  5. **边界与门禁**：严守 `src/computations/**` 与 `docs/axiom-computations-full/**` 独占写边界；无需为 `EXP-C8-7` 这类合成 AST 写法继续扩写 `check_q04_gates.mjs` 正则规则，保持现有 `check_q04_gates.mjs` `9/9`、全量 `bash scripts/ci.sh`、跨端 `.mbti` 零分歧与 `Q04-C1-A1..A4` 全绿；检查点提交并推送至 `origin axiom-computations-full`，将设计文档 §6 中 `M-01` 标为 **`待审`**（不标 `已完成`）。
- **Cycle 10 独立验收者核验口径**：在干净克隆上复验上述全部不变量、全量门禁与 `M-01` 聚合差分预言机套件覆盖度及敏感性；核验聚焦真实语义漂移，不以 `EXP-C8-7` 类零掩盖合成正则构造作为拒绝理由；全部通过且无阻塞实现缺陷时将 `M-01` 标为 `已完成`、退休 `R-03` 并推进至 `M-02 Step 2.1`（若 Cycle 10 仍未闭合 `M-01`，须按 §7 核对点 1 再次提请独立评审）。
- **下一圈（Cycle 10）可二元判定的预期**：
  1. **推进与收口预期 1**：`D-C8-01`、`D-C8-02`、`N-04`（关系跳后接 JSON 列 + 本地 JSON 点路径）及前移的 `M-01` 聚合差分全量预言机扫雷套件在 SQLite & 真实 PG × `native` & `js` 上全部通过且零漂移（附先红后绿与坏真值敏感性证据），`Q04-C1-A1..A4` `4/4 pass`（`nativeOk == jsOk >= 1`，`unknownCount == 0`），`M-01` 标为 `待审` 并在 Cycle 10 独立验收闭合为 **`已完成`**（`milestones: 0/3 -> 1/3`、`risks: 2/6 -> 3/6` 退休 `R-03`、`next-step -> M-02 Step 2.1`）。
  2. **门禁预期 2**：全量 `bash scripts/ci.sh`、`node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`9/9` exit 0、`writeBoundary.violations == []`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`）与 `moon info --target native/js` 零 `.mbti` 跨端分歧全部退出码 `0`。
- **预计投入**：全新工作者 1 步 `18–25 min` + 独立验收者 1 圈 `10–14 min`。

## 门禁

- **当前应红（未闭合缺陷及同源隐患，修复后应绿）**：
  - `D-C8-01`（2 跳经过中间 `FilteredEntity` + `ManyToMany`/`OneToMany` 的嵌套路径聚合在翻转中间实体过滤字段后与 `ERStorage::find` SQL 漂移，SQLite & PG × `native` & `js`）
  - `D-C8-02`（`Global` / `Property(property_name=None)` 聚合直接作用于 `JoinTable` 关系含 `source.*`/`target.*` 过滤、`InlineForeignKey` 关系与 `FilteredRelation`/`MergedRelation`，SQLite & PG × `native` & `js`）
  - `N-04`（关系跳后接 JSON 点路径如 `customer.meta.tag` 与本地 JSON 点路径如 `meta.tag` 更新后漏重算/误 `Skip`，SQLite & PG × `native` & `js`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`Q04-C1-T1/R1/D1` 属 `M-02`，整条契约退出码仍非 0；`Q04-C1-A1..A4` 当前 `4/4 pass`）
- **当前已绿且不得退化**：
  - `bash scripts/ci.sh`（退出码 `0`：`wasm-gc 10/10`、`native 168/168`、`js 168/168`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`9/9 pass`，退出码 `0`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 跨端分歧
  - `D-C1-01`、`D-C1-02`、`D-C2-01`、`D-C4-01`、`D-C6-01`、`D-C6-02`、`D-C7-01` 全部已闭合回归及 `Q04-C1-A1..A4` 全部场景

## 工作者提案

- **提交标识**：代码、测试与证据提交 `ff3c86f`（随后补充本提案、`M-01` 标 `待审` 与 `retro.md` 文档提交并推送至 `origin axiom-computations-full`）。
- **本步做了什么**：
  1. **先红后绿复现**：在修改任何生产代码前，在 `src/computations/agg_differential_oracle_test.mbt` 建立覆盖 `D-C8-01` + `N-04(1)`、`N-04(2)`、`D-C8-02` 的 3 组双库（SQLite & 真实 PG）测试共 6 项，于 `--target native` 与 `--target js` 均稳定复现 6/6 RED（日志：`docs/axiom-computations-full/evidence/cycle-10/pre_fix_repro.log`）。
  2. **一次性结构闭合 `状态模型缺维度 · src/computations` 全部同类（`src/computations/agg_common.mbt`）**：
     - **闭合 `D-C8-01` 与 `N-04(1)`**：在 `NestedDepRule` 中新增 `EntityLifecycle(String)` 变体，`walk_nested_relation_path` 对路径上每个中间跳 `ep.target_entity` 统一发射 `EntityLifecycle` 依赖并纳入 `collect_agg_data_dep_sources` 与 `nested_deps_trigger_event`（响应 `Create`/`Delete`，含中间 `FilteredEntity`/`MergedEntity` 成员进出）；将最终叶段列从 `segs[segs.length() - 1]` 修正为 `segs[walked_hops]`，使关系跳后接 JSON 点路径（如 `customer.meta.tag`）准确追踪顶层 JSON 列 `meta`。
     - **闭合 `N-04(2)`**：在 `analyze_agg_filter` 中当 `walk_nested_relation_path` 确认路径并非关系跳（即本地 JSON 点路径如 `meta.tag`）时，将 `top_level_segment(inner)` 压入 `locals` 并保持 `filter_is_local = true`；引入 `EntityPathKind`（`DirectColumn`/`LocalJsonPath`/`RelationScalar`/`RelationJsonPath`）与 `bool_exp_all_atoms_sql_compilable`，使本地 JSON 点路径在 SQLite & PG 上保持 O(1) 增量求值且永不因误走 SQL 编译而报错或误 `Skip`；对关系+JSON 叶子路径统一通过 `@storage.AttributeQuery::Tree` 树水合（`hydrate_relation_path_atom`）配合严格 SQL 3VL（to-one `LEFT JOIN` 三值、to-many 二值 `EXISTS`）在 `eval_entity_rows`、`JoinTableLink`、`UnboundRelation` 间共享单一权威求值逻辑。
     - **闭合 `D-C8-02`**：新增 `AggRelationBinding::UnboundRelation(...)` 彻底消除 `AggRelationBinding::Unbound` 对实体/实体视图与关系/关系视图（`JoinTable`、`InlineForeignKey` `1:1`/`1:n`/`n:1`、`FilteredRelation`、`MergedRelation`）的混同，覆盖 `Global` 与 `Property(property_name=None)` 两种挂载形态：按需订阅外键物理宿主列及 `source`/`target` 端点实体、水合 `source.*`/`target.*`/`link.*`/`&.` 及嵌套端点路径与 `FilteredEntity`/`MergedEntity` 端点；纯连接表/纯内联外键存在性保持严格 `Incremental`（`ExecutionTrace` 增量计数递增、全量计数不递增），跨实体/端点或嵌套路径显式返回 `IncrementalPlan::FullRecompute`（零隐藏全表扫描）。同时在 `canonical_link_id` 中统一物理 `JoinTable` `id` 与内联外键 `FilteredRelation` 键 `source_id->target_id`，修复跨更新每边状态关联；在 `wrap_link_record_prefixes` 统一纯连接表记录的 `&.`/`link.` 别名并修正 `extract_numeric_field` 禁止 `source.*`/`target.*` 错误回退到连接表同名列。
  3. **前移建成 `M-01` 聚合差分全量预言机扫雷套件（`src/computations/agg_differential_oracle_test.mbt`，归入 `[Q04-C1-A4]`）**：
     - 确定性 `mulberry32` 扫雷（SQLite 8 种子 × 25 步 + 真实 PG 4 种子 × 20 步），覆盖 47 项并发维护的聚合计算（16 全局字典 + 31 实体属性），横跨全部绑定形态（`Unbound` 实体/`FilteredEntity`/`MergedEntity`/本地 JSON/2 跳中间视图+JSON/`Agg-over-Agg`、`UnboundRelation` `InlineFK`/`FilteredRelation`/`JoinTable`/`MergedRelation`、`InlineFkChild` 含 `FilteredRelation` over `InlineFK` 与自引用 `reports`、`InlineFkHost` 含 `FilteredEntity` 与自引用自环 `manager=self`、`JoinTableLink` 正向/反向/对称/`FilteredRelation`/嵌套 2 跳+JSON、`Property(property_name=None)` 全局关系聚合）× 全部 6 个算子 × 全 13 个 `MatchOp`（含 3VL `Null`、`Not`/`And`/`Or`）× 单事务多写（`run_in_business_transaction`）与失败事务回滚（`DiffAbortTx` 零泄漏）。
     - 每步将增量调度结果与**独立全新库经原始 `ERStorage`（零计算）回放同等已提交事实并执行 `Controller::setup()` 全量重算**的预言机逐字段对账，同时断言纯增量句柄在整轮扫雷中 `full_recompute_count <= 1` 且 `incremental_count > 0`，在 SQLite & 真实 PG × `native` & `js` 上全部零漂移通过（日志：`docs/axiom-computations-full/evidence/cycle-10/post_fix_verification.log`）。
  4. **生产代码坏真值敏感性自检（5 组探针）**：在 `src/computations/agg_common.mbt` 依次注入 `BT-1`（去除 `EntityLifecycle` 复现 `D-C8-01`）、`BT-2`（叶段退回 `segs[segs.length()-1]` 复现 `N-04(1)`）、`BT-3`（本地 JSON 点路径不取顶层列复现 `N-04(2)`）、`BT-4`（`resolve_unbound_binding` 短路退回 `Unbound` 复现 `D-C8-02`）、`BT-5`（`InlineFkChild` 更新漏扣 `old_rec` 增量漂移），5/5 探针均在 SQLite & PG × `native` & `js` 上被对应专项测试与差分预言机扫雷 100% 精准捕获并定位精确 `seed + step`，随后字节级还原并通过全量测试（日志：`docs/axiom-computations-full/evidence/cycle-10/bad_truth_sensitivity.log`）。
- **实际投入**：活动墙钟约 `56 min`（预计 `18–25 min`，超出原因：在统一 `AttributeQuery::Tree` 关系+JSON 树水合与 `UnboundRelation` 全布局状态建模外，前移落地覆盖全部 47 项派生聚合的双库双后端差分全量预言机扫雷，并执行 5 组双端生产坏真值对照与全仓 CI）。
- **对照预期的完成情况**（自查，最终裁定交独立验收者）：
  - 预期 1（闭合 `D-C8-01`、`D-C8-02`、`N-04(1)/(2)` + 建成 `M-01` 聚合差分全量预言机扫雷，SQLite & 真实 PG × `native` & `js` 零漂移 + 先红后绿与坏真值证据，`Q04-C1-A1..A4` `4/4 pass`、`unknownCount == 0`、`M-01` 标 `待审`）：自测全部达成——`check_q04_contracts.mjs . --contract 1` 报告 `Q04-C1-A1..A4` `4/4 pass`（`nativeOk == jsOk`: `6, 6, 6, 20`，`src/computations` 双端均 `50/50`，`unknownCount = 0`，`gatesExit = 0`；证据：`docs/axiom-computations-full/evidence/cycle-10/contracts_c1.json`）；设计文档 §6 已将 `M-01` 标为 **`待审`**。
  - 预期 2（全量 `bash scripts/ci.sh`、`check_q04_gates.mjs .` `9/9`、`writeBoundary.violations == []`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`、`moon info --target native/js` 零 `.mbti` 跨端分歧）：自测全部退出码 `0`——`bash scripts/ci.sh` `wasm-gc 10/10`、`native 176/176`、`js 176/176`、`moon fmt --check` 与 `moon check --deny-warn` 双端零警告、`.mbti` 零变更零分歧（证据：`docs/axiom-computations-full/evidence/cycle-10/ci_full.log`、`docs/axiom-computations-full/evidence/cycle-10/gates.json`）。
  - 独占写边界：仅改动 `src/computations/{agg_common.mbt,agg_differential_oracle_test.mbt}` 与 `docs/axiom-computations-full/**`，`writeBoundary.violations = []`；未扩写 `check_q04_gates.mjs` 合成 AST 正则（遵循 `N-03`）。
- **进度量的本步值及来源**：`q04-contract-cells-passing(up) = 4`（`4/18`，来源：`docs/axiom-computations-full/evidence/cycle-10/contracts_c1.json`，`Q04-C1-A1..A4` 4 单元全绿，`Q04-C1-T1/R1/D1` 属 `M-02`）。
- **下一步提案及理由**：请独立验收者在干净克隆上执行 Cycle 10 `M-01` 待审验收；若无阻塞实现缺陷，将 `M-01` 标为 **`已完成`**、退休 `R-03`（`milestones: 0/3 -> 1/3`、`risks: 2/6 -> 3/6`）并推进 `next-step` 至 **`M-02 Step 2.1`**（实现 `Transform` `DataTrack`/`EventTrack`、`RealTime`、`RealDictionary`、`Custom` 与组合参考自扫，推进 `q04-contract-cells-passing: 4 -> 8`）。
- **复评或换量提案**：无（Cycle 9 已校准 `C = 16` 并保留 `q04-contract-cells-passing(up)`；本次前置差分全量预言机扫雷已可直接复用于 `M-03` `computation_generative_fuzz`）。
- **向主 agent 提过的问题及得到的回答**：无（设计文档、验收记录与既有只读 `src/storage`/`src/runtime`/`src/core` 契约已充分明确全部语义）。
