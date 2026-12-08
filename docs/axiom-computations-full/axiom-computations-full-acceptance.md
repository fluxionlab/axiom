# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

当前里程碑 **`M-02`** 累计 **6 张**缺陷卡片：前序 `Step 2.1` 的 3 张卡片（`D-C11-01`、`D-C11-02`、`D-C12-01`）均保持已闭合无退化；本圈（Cycle 14，`M-02` 待审复验）干净克隆全量门禁与契约（`--contract 1` `7/7`、`--contract 2` `5/5`、`q04ContractCellsPassing: 8 -> 12`、全仓 `bash scripts/ci.sh` `222/222`、`check_q04_gates.mjs` `10/10`、跨端 `.mbti` 零分歧）全部通过，但独立对抗性审查在 `Step 2.2` 新建/修改的生产代码中检出 **3 张范围内阻塞实现缺陷卡片**（`D-C14-01`、`D-C14-02`、`D-C14-03`），均在 SQLite & 真实 PostgreSQL × `native` & `js` 四组合上 100% 稳定复现。按协议 `M-02` 由 `待审` 恢复为 **`开放`**，结论为 **`不接受`**，`next-step` 维持 **`M-02 Step 2.2`**（交由同一步工作者第 1 次续用一次性闭合）。

### 缺陷卡片 `D-C14-01`（`阻塞` · `开放` · Cycle 14 检出）
- **现象**：`StateMachine` 关系触发器在 `trigger_match` 中使用合法的 `source.id` 或 `target.id` 过滤关系端点 ID 时（如 `trigger_record = "A14ParentChild"`，`trigger_match = Some(Eq("target.id", "child_special"))`），`Schema::new` 正常通过校验，但运行期 `trigger_match` 恒求值为 `false`，该转移成为 100% 静默死转移（`A14Parent.state` 停留在 `"empty"` 而非 `"linked"`）。值得注意的是，冻结的 `src/core/schema.mbt:288-290`（`collect_relation_known_fields`）仅允许关系 `trigger_match` 引用 `"id"`、`"source"`、`"target"` 与关系用户属性而拒绝 `"source_id"`/`"target_id"`，故 `source.id`/`target.id` 是合法 `Schema` 中唯一能按端点 ID 过滤关系触发器的声明形式。
- **证据**：干净克隆 commit `cf43c57`（代码 `9c8fc3a`）独立对抗探针 `ADV-C14-P1b` 在 SQLite & 真实 PG × `native` & `js` 四组合 4/4 失败：`FAILED: Some(Text("empty")) != Some(Text("linked"))`（日志 `docs/axiom-computations-full/evidence/cycle-14/verifier_cycle14.log` 第 2 节）。对照源码：`src/computations/expr_eval.mbt:215-233`（`extract_ids_from_record_path`，供 `target_id_path` 使用）映射了 `source.id -> source_id` 与 `target.id -> target_id`，而同文件 `src/computations/expr_eval.mbt:102-153`（`extract_field_from_record`，供 `eval_event_bool_exp` / `StateMachine.trigger_match` 使用）缺失该映射。
- **根因机制与模块**：`跨边界丢字段 · src/computations`（关系事件跨存储边界以扁平 `source_id`/`target_id` 携带端点 ID，而 `expr_eval.mbt` 中 `extract_field_from_record` 与 `extract_ids_from_record_path` 两处字段解析路径未收口导致映射丢失）
- **能否在任务基线上复现**：否（`StateMachine` 关系触发器与 `expr_eval.mbt` `source.id`/`target.id` 增强属本任务 `Step 2.2` 改动）
- **阻塞判断与依据**：**阻塞（范围内）**。违反 `REQ-04`（承重核心目标 2：`StateMachine` 完整支持 `StateTransfer.trigger_match`），且位于本步修改的 `src/computations/expr_eval.mbt` 与 `src/computations/state_machine.mbt` 中。

### 缺陷卡片 `D-C14-02`（`阻塞` · `开放` · Cycle 14 检出）
- **现象**：`Custom` `EventBased` 计算声明 `use_last_value = false` 时（`Global` 与 `Property` 作用域均复现），当触发事件调用 `apply_event(ctx, event, host_id, current_value)` 时，回调收到数据库中已持久化的旧值（如 `Some(Int(77))` / `Some(Int(42))`），而非按 `use_last_value = false` 契约钳位为 `None`。
- **证据**：干净克隆 commit `cf43c57`（代码 `9c8fc3a`）独立对抗探针 `ADV-C14-P3` 在 SQLite & 真实 PG × `native` & `js` 四组合 4/4 失败：`FAILED: Some(Int(77)) != None`（日志 `docs/axiom-computations-full/evidence/cycle-14/verifier_cycle14.log` 第 2 节）。对照源码：`src/computations/custom.mbt:364-368`（`compute_incremental`）对 `last_value` 执行了 `if self.spec.use_last_value { last_value } else { None }` 钳位，而同文件 `src/computations/custom.mbt:405-406`（`apply_event`）直接透传了 `Scheduler::propagate`（`src/runtime/scheduler.mbt:1122-1123`）传入的 `current_value`。
- **根因机制与模块**：`多副本漂移 · src/computations`（`CustomHandle` 的 `DataBased` 与 `EventBased` 两条回调调用路径对同一 `spec.use_last_value` 契约各自实现，后者漏钳位）
- **能否在任务基线上复现**：否（`src/computations/custom.mbt` 为本任务 `M-02` 新建文件）
- **阻塞判断与依据**：**阻塞（范围内）**。直接违反 `REQ-07`（承重核心目标 1、2：`Custom` 遵循 `use_last_value`）与 `D-06`（严格遵守 `spec.use_last_value`），且位于本步修改的 `src/computations/custom.mbt` 中。

### 缺陷卡片 `D-C14-03`（`阻塞` · `开放` · Cycle 14 检出）
- **现象**：`ScopedSequence` 挂载在 `FilteredEntity`（及同类 `FilteredRelation`）视图属性且配置 `allow_manual_value = false` 时，存在两类绕过非法手工值拦截的漏洞：
  1. **视图外篡改重入绕过（无需 ID 复用）**：记录进入视图并合法分配 `vseq = 1` 后离开视图；随后在 `ERStorage::update_in_tx` + `Scheduler::propagate` 中将 `vseq` 篡改为非法手工值 `999` 并重新进入视图，Phase B 静默 `Skip` 放行并落库 `999`；
  2. **删后同 ID 重建绕过**：记录分配 `vseq = 1` 后被物理删除，再以同一显式 ID 经 `ERStorage::create_in_tx` + `Scheduler::propagate` 创建并塞入非法手工值 `999`，Phase B 因陈旧永久标记仍为 `Bool(true)` 直接放行。
- **证据**：干净克隆 commit `cf43c57`（代码 `9c8fc3a`）独立对抗探针 `ADV-C14-P2e`（视图外篡改重入）与 `ADV-C14-P2a`（删后同 ID 手工重建）在 SQLite & 真实 PG × `native` & `js` 四组合全部 8/8 失败：`FAILED: false is not true`（日志 `docs/axiom-computations-full/evidence/cycle-14/verifier_cycle14.log` 第 2、3 节）。对照源码：`src/computations/scoped_sequence.mbt:904-910, 970-975` 仅在 `_RealDictionary_` 中持久化单比特永久布尔标记 `__axiom_seq_alloc__:<handle_id>:<rid> = Bool(true)`，既未记录/比对实际分配值，也未在物理记录删除时清理该标记。
- **根因机制与模块**：`状态模型缺维度 · src/computations`
- **能否在任务基线上复现**：否（`src/computations/scoped_sequence.mbt` 为本任务 `Step 2.2` 新建文件）
- **阻塞判断与依据**：**阻塞（范围内）**。违反 `REQ-05`（承重核心目标 2：`allow_manual_value = false` 拒绝非空手工值并回滚）与 `D-05` Phase B 协议，且位于本步新建的 `src/computations/scoped_sequence.mbt` 中。

### 当前里程碑 `M-02` 前序已闭合卡片汇总（Cycle 12–14 复验无退化）
- **`D-C12-01`（`多副本漂移 · src/computations`，`已闭合`）**：`deps_common.mbt` 限定 `PropertyDep` 生命周期订阅对称性与零裸键无环守卫，Cycle 14 干净克隆复验 Contract 1 `7/7`（`native 83/83`、`js 83/83`）无退化。
- **`D-C11-01`（`状态模型缺维度 · src/computations`，`已闭合`）**：`deps_common.mbt` 4 处共享依赖/水合/3VL 缺口，Cycle 14 复验无退化。
- **`D-C11-02`（`状态模型缺维度 · src/computations`，`已闭合`）**：自引用关系跳非互斥与单一权威 `Property` 宿主解析收口，Cycle 14 复验无退化。

### 前序已完成里程碑 `M-01` 闭合汇总（Cycle 10 `已完成`，`R-03` `已退休`）
- `M-01` 全部 9 张历史阻塞卡片与 `N-04(1)/(2)` 已于 Cycle 10 闭合；Cycle 14 干净克隆复验 `Q04-C1-A1..A4`（含 `M-01` 47 项并发聚合差分全量预言机扫雷）零退化。

## 根因与范围

1. **逃逸证明与逃逸类别（`D-C14-01`、`D-C14-02`、`D-C14-03`）**：
   - 在修复前 commit `cf43c57` 干净克隆上运行工作者声称通过的全部验收命令（`check_q04_contracts.mjs --contract 1`、`--contract 2`、`check_q04_gates.mjs`、跨端 `.mbti` 一致性与全仓 `bash scripts/ci.sh`）：全部退出码 `0`（Contract 1 `7/7`、Contract 2 `5/5`、`q04ContractCellsPassing = 12/18`、`unknownCount = 0`、`gates 10/10`、`wasm-gc 10/10`、`native 222/222`、`js 222/222`），说明逃逸原因是**没有覆盖上述 3 类边界组合的相关测试** → 3 张卡片均属 **B 类（用例不足）**。
   - 同时核实工作者 `evidence/cycle-14/bad_truth_sensitivity.log`（`BT-C14-1..6` `6/6`）属实，并在干净克隆上独立注入 2 组额外生产代码坏真值 `ADV-BT-C14-A`（破坏 `ScopedSequence.initialize_from` 按作用域隔离）与 `ADV-BT-C14-B`（破坏 `Entity`/`Relation` `StateMachine.compute_full` 幂等检查），两组均在 `native` & `js` 上以 `exit=2` 立即捕获，证实既有测试机制有效、无 A 类验证体系缺陷。
2. **同类普查与「复现与结构性修改」判断**：
   - **`多副本漂移 · src/computations` 复现分析（`D-C12-01` + `D-C14-02`，含 `D-C14-01` 同源双路径）**：
     - 普查 `src/computations/` 全部生产文件发现：`source.id`/`target.id` 映射目前仅存于 `expr_eval.mbt:215-233`（`extract_ids_from_record_path`）而未收口进 `extract_field_from_record`（导致 `eval_event_bool_exp` 及其它 `record`/`old_record` 读取路径丢失端点 ID；同时需一并普查 `record.source.id`、`old_record.target.id`、`link.*`/`&.*` 别名及 `StateMachine.event_dep_sources` 对应键）；`CustomHandle` 中 `spec.use_last_value` 钳位仅存在于 `custom.mbt:364` 而漏于 `custom.mbt:406`。
     - **结构性结论**：属于局部可一次收口的重复推导副本。要求在 `expr_eval.mbt` 将关系端点字段（`source.id`/`target.id`）及前缀解析收口至单一权威记录字段读取入口（`extract_ids_from_record_path` 直接复用，禁止保留第二份映射副本），并在 `custom.mbt` 将 `spec.use_last_value` 钳位收口至单一权威辅助方法同时覆盖 `DataBased` 与 `EventBased` 全入口（并在白盒/契约测试中覆盖两路径）。
   - **`状态模型缺维度 · src/computations` 复现分析（`D-C11-01`/`D-C11-02` + `D-C14-03`）**：
     - `D-C11-01`/`D-C11-02` 位于 `deps_common.mbt` 依赖图与水合引擎（已结构闭合无复发）；`D-C14-03` 位于新文件 `scoped_sequence.mbt` 的视图重入标记状态模型，将「合法保留原分配值的重入」简化为单比特永久布尔标记，缺失「记录实际已分配值」与「物理记录删除时的生命周期终结」两个维度。
     - **结构性结论**：要求在 `scoped_sequence.mbt` 补全该视图分配状态模型的值与生命周期维度（同时检查 `FilteredEntity` 与 `FilteredRelation` 两类视图的同类路径，以及不引入虚假拓扑环），彻底杜绝任意视图外篡改或物理删除后同 ID 手工写绕过。
3. **独立对抗审查通过项（排除误报与非缺陷确认）**：
   - 以下独立双库（SQLite & 真实 PG）× 双后端（`native` & `js`）对抗探针均 **100% 通过**（完整日志 `docs/axiom-computations-full/evidence/cycle-14/verifier_cycle14.log` 第 2–3 节）：
     - `ADV-C14-P1a`（`FilteredEntity` 视图属性 `StateMachine` 离开-视图外跳过-重入保状态-再转移）；
     - `ADV-C14-P1c`（关系 `Delete` 触发 `StateMachine` + `SM1 -> SM2` 单事务级联 + 删后同 ID 重建重置 `initial_state`）；
     - `ADV-C14-P2b`（`Float` 属性 `ScopedSequence` + 2 跳 `JoinTable` `RefScope` `dept.org` + JSON 对象键序规范化 `ScalarScope` + `initial_value=0` 负种子）；
     - `ADV-C14-P2c`（`MergedEntity` 合成基表 `ScopedSequence` + 预填充 `setup()` `initialize_all` 跨输入实体批量种子化）；
     - `ADV-C14-P2d`（`Relation`-hosted `ScopedSequence` + `initialize_from` 跨实体 + 3VL `Not(Eq(kind, "draft"))` 对 `Null` 不耗号 + `source.ok` 关系端点跳）；
     - `ADV-C14-P4`（`Custom EventBased` 挂载在 `JoinTable` 关系属性 + 默认目标解析 + `FullRecomputeFallback`）；
     - `ADV-C14-P5a`（`FilteredRelation` over `InlineForeignKey` 触发 `StateMachine` `Create`/`Delete` + 多宿主 `compute_target` 中单宿主歧义触发全事务回滚）；
     - `ADV-C14-P5b`（`ScalarScope` 覆盖 `Id`/`Timestamp`/`Bytes`/`Float(+0.0/-0.0)` 全标量类型）；
     - `ADV-C14-P5c`（`FilteredRelation` 视图属性宿主 `StateMachine`）。
   - **非缺陷确认**：`src/core/schema.mbt:1592` 明确约束 `ScopedSequenceInitializer.record_name` 仅指向实体，不属于 `src/computations/` 缺陷；`StateMachine.trigger_keys` 对 `Delete`（`changed_keys = []`）不匹配符合 `interaqt` `TransitionFinder.ts` `keys` 仅适用于 `Update` 的契约。
4. **为何判 `不接受` 而非 `提请复评`**：
   - 本圈核心推进显著（`progress: 8 -> 12`，全部 Contract 1 `7/7` + Contract 2 `5/5`、7 组真实 PG 多连接并发 `ScopedSequence` 与全仓 CI `222/222` 全绿），设计方案 `D-01..D-07` 无任何被证伪之处；检出的 3 张卡片均为 `Step 2.2` 首轮交付中的局部清晰缺陷，且 `Step 2.2` 尚未消耗任何续用次数，由原工作者第 1 次续用即可在单步内一次性闭合后重新标 `M-02` `待审`。若下一圈（Cycle 15）仍无法一次性闭合 `M-02`，届时按协议立即提请独立评审校准。

## 下一步要达成的结果

- **归属与里程碑状态**：**`M-02 Step 2.2`（第 1 次续用）**——一次性闭合全部 3 张阻塞卡片 `D-C14-01`、`D-C14-02`、`D-C14-03` 并完成先红后绿双库回归、生产坏真值校验与全仓 `bash scripts/ci.sh` 后，将 **`M-02`** 重新标为 **`待审`** 交由独立验收者复验闭合 `M-02` 并退休 `R-04`。
- **必须成立的不变量、输入范围与判定标准**：
  1. **不变量 #1（闭合 `D-C14-01`，关系端点 ID 字段单一权威解析）**：
     - **输入范围**：任意由 `Relation`、`FilteredRelation` 或 `MergedRelation`（`Create`、`Update`、`Delete` 事件）触发的 `StateMachine`（`Property`、`Global`、`Entity`、`Relation` 作用域），其 `trigger_match` 使用合法的 `source.id`、`target.id`（以及 `record.source.id`、`old_record.target.id` 及复合 `And`/`Or`/`Not` 组合），并与 `target_id_path` 中的 `source.id`/`target.id` 保持单一权威字段解析路径（不得在 `expr_eval.mbt` 中保留两份独立的 `source.id`/`target.id` 映射副本）。
     - **判定标准**：先在修复前代码建立可复现红测（SQLite & 真实 PG × `native` & `js`），修复后上述关系端点 `trigger_match` 准确触发/跳过（含匹配与不匹配正负对照），且不破坏既有 `StateMachine` 与 `expr_eval` 全部测试。
  2. **不变量 #2（闭合 `D-C14-02`，`Custom` 全轨道 `spec.use_last_value` 单一权威钳位）**：
     - **输入范围**：`Custom` `EventBased` 计算（覆盖 `Global`、`Property` 含实体与关系宿主、`Entity`、`Relation` 作用域）与 `DataBased` 计算，在 `use_last_value = false` 与 `use_last_value = true` 两种配置下；`custom.mbt` 对 `spec.use_last_value` 的钳位逻辑收口为单一权威辅助路径，不存在 `DataBased` 与 `EventBased` 各自处理的副本漂移。
     - **判定标准**：先建立可复现红测，修复后 `use_last_value = false` 时 `apply_event` 收到的 `current_value` 恒为 `None`（无论数据库中是否已有持久化初始值或历史值），`use_last_value = true` 时准确收到当前持久化值，SQLite & 真实 PG × `native` & `js` 全绿。
  3. **不变量 #3（闭合 `D-C14-03`，视图 `ScopedSequence` 分配状态的值与物理删除生命周期完备性）**：
     - **输入范围**：挂载在 `FilteredEntity` 与 `FilteredRelation` 视图属性上、配置 `allow_manual_value = false`（及 `allow_manual_value = true` 对照）的 `ScopedSequence`，覆盖：
       - 合法进入视图自动分配序号 -> 离开视图 -> 未修改原序号值重新进入视图（必须保留原序号、不重复发号、不报错）；
       - 进入视图自动分配序号 -> 离开视图 -> 视图外经 `ERStorage::update_in_tx` 篡改为其它非空值后重新进入视图（Phase B 必须按 `allow_manual_value = false` 拒绝并抛 `RuntimeError::ComputationFailed` 回滚事务）；
       - 进入视图自动分配序号 -> 底层物理记录被 `delete_fact`/`delete_relation` 彻底删除 -> 以同一显式 ID 经 `ERStorage::create_in_tx` + `Scheduler::propagate` 创建并塞入非空手工值（无论该手工值等于还是不等于此前删除记录的旧序号，Phase B 均必须拒绝并回滚事务）；
       - 上述视图监听/清理机制不得在宿主实体或视图上引入任何虚假 `CyclicComputationDependency` 环（包括同实体含兄弟派生属性与镜像反馈场景）。
     - **判定标准**：先建立可复现红测，修复后上述全部场景在 SQLite & 真实 PG × `native` & `js` 100% 通过，且无孤儿/残留脏状态。
  4. **完成条件与交验门槛（重标 `M-02` `待审` 前置）**：
     - 留存 `D-C14-01`/`D-C14-02`/`D-C14-03` 先红后绿复现日志与针对性生产代码坏真值敏感性对照日志至 `docs/axiom-computations-full/evidence/cycle-15/`；
     - 运行并留存 `check_q04_contracts.mjs . --contract 1`（`7/7` exit 0）、`--contract 2`（`5/5` exit 0，`q04ContractCellsPassing == 12`，`unknownCount == 0`）、`check_q04_gates.mjs .`（`10/10` exit 0，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）、`moon info --target native/js` 零 `.mbti` 跨端分歧（相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）及全仓 **`bash scripts/ci.sh`**（退出码 `0`）；
     - 推送检查点至 `origin axiom-computations-full`，将设计文档 §6 中 `M-02` 重新标为 **`待审`** 并填写「工作者提案」。
- **下一圈（Cycle 15）可二元判定的预期**：
  1. **缺陷闭合与契约预期 1**：`D-C14-01`、`D-C14-02`、`D-C14-03`（含对应单一权威收口与 `FilteredEntity`/`FilteredRelation` 视图生命周期无环回归）在 SQLite & 真实 PG × `native` & `js` 上先红后绿 100% 闭合，`check_q04_contracts.mjs . --contract 1`（`7/7 pass`）与 `--contract 2`（`5/5 pass`，`q04ContractCellsPassing == 12`，`unknownCount == 0`）均退出码 `0`，且 `M-02` 经独立验收达成 **`已完成`** 并退休 **`R-04`**。
  2. **全量门禁与边界预期 2**：全仓 `bash scripts/ci.sh`、`check_q04_gates.mjs .`（`10/10` exit 0、`writeBoundary.violations == []`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`）与 `moon info --target native/js` 零 `.mbti` 跨端分歧全部退出码 `0`。
- **预计投入**：第 1 次续用工作者修复 1 步 `8–14 min` + 独立验收者 1 圈 `10–14 min`（若 Cycle 15 仍无法一次性闭合 `M-02`，届时提请独立评审校准）。

## 门禁

- **当前应红（待 `M-02 Step 2.2` 第 1 次续用修复与 `M-03` 实现）**：
  - `D-C14-01` 关系触发器 `source.id`/`target.id` `trigger_match` 回归（修复前应红，修复后应绿）
  - `D-C14-02` `Custom EventBased` `use_last_value = false` 钳位回归（修复前应红，修复后应绿）
  - `D-C14-03` 视图 `ScopedSequence` 视图外篡改重入与删后同 ID 重建回归（修复前应红，修复后应绿）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3`（`Q04-C3-F1..E3` 属 `M-03`）
- **当前已绿且不得退化**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`7/7 pass`，`native 83/83`、`js 83/83`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2`（`5/5 pass`，`q04ContractCellsPassing = 12/18`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10 pass`，退出码 `0`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 跨端分歧
  - 全仓 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native 222/222`、`js 222/222`，退出码 `0`）

## 工作者提案

- **本步做了什么（`M-02 Step 2.2` 第 1 次续用 · Cycle 15）**：
  1. **先红后绿复现（`evidence/cycle-15/pre_fix_repro.log`）**：修改任何生产代码前，先在 `state_machine_contract_test.mbt`（`[Q04-C2-S1]` 2 项）与 `scoped_sequence_contract_test.mbt`（`[Q04-C2-Q2]` 2 项、`[Q04-C2-Q1]` 2 项）建立覆盖 `D-C14-01`/`D-C14-02`/`D-C14-03` 的 SQLite & 真实 PG 回归测试，修复前在 `native` & `js` 双端 100% 精准复现全部 3 张阻塞卡片（`D-C14-01`: `Some(Text("empty")) != Some(Text("linked_special"))`；`D-C14-02`: `[Some(Int(77)), Some(Int(88))] != [None, None]`；`D-C14-03`: `true is not false`）。
  2. **闭合 `D-C14-01`（单一权威关系端点 ID 解析：`src/computations/expr_eval.mbt`、`src/computations/state_machine.mbt`、`src/computations/scoped_sequence.mbt`）**：
     - 在 `expr_eval.mbt` 建立单一权威 `relation_endpoint_storage_key`（映射 `source.id`/`link.source.id`/`&.source.id -> source_id` 与 `target.id`/`link.target.id`/`&.target.id -> target_id`）并收口进 `extract_field_from_record`；
     - 彻底删除 `extract_ids_from_record_path` 与 `scoped_sequence.mbt:extract_ref_scope_value` 中重复的关系端点映射副本，使其直接复用 `extract_field_from_record`；
     - 同步在 `eval_event_bool_exp` 补齐 `id`/`record.id`/`old_record.id` 对 `InlineForeignKey` 合成记录的 `event.record_id` 回退，并在 `state_machine.mbt`（`transfer_keys_match_changed` 与 `event_dep_sources`）统一复用 `relation_endpoint_storage_key`。
     - 回归覆盖 `Relation`（`JoinTable` + `InlineForeignKey`）、`FilteredRelation`、`MergedRelation`（`Create`/`Update`/`Delete`）触发 4 作用域 `StateMachine`、`And`/`Or`/`Not` 组合、正负对照及 `record.source.id`/`old_record.target.id` 直调验证。
  3. **闭合 `D-C14-02`（单一权威 `spec.use_last_value` 钳位：`src/computations/custom.mbt`）**：
     - 新增 `CustomHandle::clamp_last_value`，同时收口 `DataBased`（`compute_incremental`）与 `EventBased`（`apply_event`）两条回调调用路径，消除副本漂移；
     - 回归覆盖 `EventBased`（`Global`、实体 `Property`、关系 `Property`、`Entity`、`Relation`）与 `DataBased`（`Global`、`Property`，含 `plan_incremental` 故意请求 `needs_last_value=true` 场景）在 `use_last_value = false` 与 `true` 下的双库双端对照。
  4. **闭合 `D-C14-03`（视图 `ScopedSequence` 分配值与物理删除生命周期完备性：`src/computations/scoped_sequence.mbt`）**：
     - 扩展 `ScopedSequenceHandle` 记录底层物理宿主元信息（`view_base_record`、`view_base_is_relation`），将 `_RealDictionary_` 标记 `__axiom_seq_alloc__:<handle_id>:<rid>` 升级为带两态与精确分配值的 `p:<allocated>`（Phase A 待确认）/ `c:<allocated>`（Phase B 已确认）/ `Null`（物理删除终结），并通过 `sql_value_matches_allocated_int` 同时精确兼容 `Int` 与 `Float` 序号列；
     - 在 `event_dep_sources` 中对视图宿主仅追加细粒度物理生命周期键（实体视图 `<base>.id`；关系视图 `<base>.id`、`<base>.source_id`、`<base>.target_id`，零裸表键），在 `resolve_target_ids` + `apply_event` 中响应物理 `Delete` 事务内原子清理标记（且保护同事务 delete+empty-create 的新鲜 Phase A 分配，同时拦截同事务 delete+manual-create），在兄弟派生属性与 `Global Summation` 镜像反馈下保持零 `CyclicComputationDependency` 环；
     - 回归覆盖 `FilteredEntity`（`Int` + `Float` + `allow_manual_value=true` 对照）与 `FilteredRelation`（`JoinTable`）的离开未篡改重入、视图外篡改重入拒绝回滚、视图内/视图外物理删除后同 ID（含等于旧序号）手工重建拒绝回滚、删除事务中止回滚保护标记、同事务删后重建双分支及基表/视图兄弟镜像零环。
  5. **针对性生产代码坏真值敏感性对照（`evidence/cycle-15/bad_truth_sensitivity.log`）**：
     - 4 组针对性坏真值探针（`BT-C15-1` 破坏 `relation_endpoint_storage_key`、`BT-C15-2` 绕过 `CustomHandle::clamp_last_value`、`BT-C15-3` 退化 `sql_value_matches_allocated_int`、`BT-C15-4` 禁用 `clear_view_alloc_marker_in_tx`）在 SQLite & 真实 PG × `native` & `js` 上 **`4/4 CAUGHT_BOTH_TARGETS`**，还原后 `8/8` 与 `10/10` 双端全绿。
- **代码与证据检查点提交**：
  - 代码检查点提交：`21fd907`（`computations(M-02 Step 2.2): close D-C14-01, D-C14-02, D-C14-03 with single-authority fixes & regressions`）
  - 文档与 Cycle 15 实证提交：随本提案与 `retro.md` 同步提交（含 `git add -f` 追踪全部 `.log`）并推送至 `origin axiom-computations-full`（实证目录 `docs/axiom-computations-full/evidence/cycle-15/`：`pre_fix_repro.log`、`post_fix_verification.log`、`bad_truth_sensitivity.log`、`mbti_parity.log`、`contracts_c1.json`、`contracts_c2.json`、`ci_full.log`、`gates.json`）
- **实际投入**：约 24 分钟活动墙钟（`2026-12-08T12:25Z` – `2026-12-08T12:50Z`）。
- **对照预期的完成情况**：
  1. **缺陷闭合与契约预期 1（自测全部命中）**：
     - `D-C14-01`/`D-C14-02`/`D-C14-03` 全部先红后绿闭合且 `BT-C15-1..4` `4/4` 双端捕获（`pre_fix_repro.log`、`post_fix_verification.log`、`bad_truth_sensitivity.log`）；
     - `check_q04_contracts.mjs . --contract 1`：退出码 `0`，`7/7 pass`，`native 89/89`，`js 89/89`，`unknownCount = 0`（`contracts_c1.json`）；
     - `check_q04_contracts.mjs . --contract 2`：退出码 `0`，`5/5 pass`（`Q04-C2-S1` `6/6`、`Q04-C2-S2` `2/2`、`Q04-C2-T2` `2/2`、`Q04-C2-Q1` `6/6`、`Q04-C2-Q2` `4/4`），`q04ContractCellsPassing = 12/18`，`unknownCount = 0`（`contracts_c2.json`）；
     - 设计文档 §6 中 `M-02` 已重新标为 **`待审`**（未标 `已完成`，未触碰状态头）。
  2. **全量门禁与边界预期 2（自测全部命中）**：
     - 全仓 `bash scripts/ci.sh`：退出码 `0`（`moon fmt --check` 通过、`.mbti` 零漂移、`moon check --deny-warn` `native`/`js` 零警告、`wasm-gc 10/10`、`native 228/228`、`js 228/228`）（`ci_full.log`）；
     - `check_q04_gates.mjs .`：退出码 `0`，`10/10 pass`，`writeBoundary.violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`（`gates.json`）；
     - `moon info --target native` 与 `moon info --target js` 跨后端零 `.mbti` 分歧，相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更（`mbti_parity.log`）。
- **进度量的本步值及来源**：`q04-contract-cells-passing = 12`（来源：`docs/axiom-computations-full/evidence/cycle-15/contracts_c1.json` 与 `contracts_c2.json`）。
- **下一步提案及理由**：由独立验收者在干净克隆上复验 `D-C14-01`/`D-C14-02`/`D-C14-03` 闭合与 `M-02` 全部验收命令（`--contract 1` `7/7`、`--contract 2` `5/5`、全仓 `bash scripts/ci.sh`、`check_q04_gates.mjs` 与跨端 `.mbti` 零分歧）；验收通过后将 `M-02` 标为 `已完成`、退休 `R-04` 并推进 `next-step` 至 **`M-03 Step 3.1`**（建设双轨生成式模糊防线）。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及得到的回答**：无。
