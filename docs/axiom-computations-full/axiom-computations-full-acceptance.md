# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

当前里程碑 **`M-02`** 累计 **7 张**缺陷卡片：前序 `Step 2.1` 的 3 张卡片（`D-C11-01`、`D-C11-02`、`D-C12-01`）与 Cycle 14 检出的 `D-C14-01`、`D-C14-02` 均已于本圈干净克隆复验闭合无退化；本圈（Cycle 15，`M-02` 待审复验 / `Step 2.2` 第 1 次续用）干净克隆全量门禁与契约（`--contract 1` `7/7`、`--contract 2` `5/5`、`q04ContractCellsPassing = 12/18`、`unknownCount = 0`、全仓 `bash scripts/ci.sh` `228/228`、`check_q04_gates.mjs` `10/10`、跨端 `.mbti` 零分歧）全部通过，但独立对抗性审查在 `D-C14-03` 本步新增的 `p:<allocated>` / `c:<allocated>` 视图分配标记状态机（`src/computations/scoped_sequence.mbt:1041-1043, 1076-1091`）中检出 **1 张范围内阻塞实现缺陷卡片 `D-C15-01`**（承续并复现 `D-C14-03` 的同一机制与模块 `状态模型缺维度 · src/computations`），在 SQLite & 真实 PostgreSQL × `native` & `js` 四组合上 **12/12 稳定复现**。按协议 `M-02` 由 `待审` 恢复为 **`开放`**；因 `M-02` 已历 5 圈（原估算 2–3 圈）、`cycle` 已达 `15/16`（估算 `C = 16` 已失真）、`状态模型缺维度 · src/computations` 在 `M-02` 累计第 4 张卡片且直接复现于 `D-C14-03` 修复代码、并触发 Cycle 14 预置的「若 Cycle 15 仍未一次性闭合 `M-02` 即提请独立评审校准」条件，本圈结论为 **`提请复评`**。

### 缺陷卡片 `D-C15-01`（`阻塞` · `开放` · Cycle 15 检出，承续 `D-C14-03`）
- **现象**：`ScopedSequence` 挂载在任意以视图表示的实体/关系宿主（覆盖 `FilteredEntity`、`FilteredRelation` 及 `MergedEntity` 的具体输入实体，因其由 `EntityToTableMap::get_view` 映射为视图）且配置 `allow_manual_value = false` 时，凡在 `Controller::setup()`（`Scheduler::initialize_all`）期间完成序号初始化的已有记录，在后续事务中发生以下两类操作均会绕过 `allow_manual_value = false` 校验并静默接受非法手工值：
  1. **同事务删除 + 手工重建绕过（`ADV-C15-P1a` `FilteredEntity`、`ADV-C15-P1d` `MergedEntity` 具体输入实体）**：`setup()` 为预置记录分配 `seq = 1` 后，后续事务在同事务内物理删除该记录并以相同 ID 经 `ERStorage::create_in_tx` + `Scheduler::propagate` 重建且塞入非法手工值 `seq = 1`，Phase B 静默 `Skip` 放行并落库；
  2. **跨事务删后视图外重建 -> 另起事务手工进入视图绕过（`ADV-C15-P1b` `FilteredEntity`）**：`setup()` 为预置记录 `b2` 分配 `vseq = 2` 后，Tx 2 物理删除 `b2` 并在视图外（`active = false`）以相同 ID 重建 `b2`；随后**完全独立的 Tx 3** 将 `b2` 更新为 `active = true` 并塞入非法手工值 `vseq = 2`，Phase B 依然静默 `Skip` 放行并落库。
- **证据**：干净克隆 commit `091cdd7`（代码 `21fd907`）独立对抗探针 `ADV-C15-P1a`、`ADV-C15-P1b`、`ADV-C15-P1d` 在 SQLite & 真实 PG × `native` & `js` 四组合 **12/12 全部失败**：`FAILED: true is not false`（完整日志 `docs/axiom-computations-full/evidence/cycle-15/verifier_cycle15.log` 第 2 节）。对照源码：`src/computations/scoped_sequence.mbt:1041-1043` 在 `compute_full` 中总是写入 pending 状态 `p:<allocated>`（`is_pending = true`），但 `Controller::setup()` 调用 `Scheduler::initialize_all` 仅执行 `compute_full` 而**永不调用 `apply_event`**，导致所有经 `setup()` 初始化的视图/合并输入记录在数据库提交后永久滞留 `is_pending = true`；同时 `src/computations/scoped_sequence.mbt:1076-1091` 在处理物理 `Delete` 时既用 `is_pending` 误把跨事务残留的 `setup()` 标记当作当前事务 Phase A 新分配，又将 `still_exists` 查向 `base_rec` 而非 `self.host_entity`，致使 `if !still_exists || !is_pending` 跳过清理，把已删除旧记录的分配标记泄漏给全新重建记录。
- **根因机制与模块**：`状态模型缺维度 · src/computations`（视图分配标记将「跨事务 `setup()`/`initialize_all` 持久化状态」与「单次 `propagate()` 事务内 Phase A 与 Phase B 的事件时序」混为同一持久化 `p:` 比特，导致生命周期状态跨事务粘连失真）
- **能否在任务基线上复现**：否（`src/computations/scoped_sequence.mbt` 及 `p:`/`c:` 视图标记机制均为本任务 `Step 2.2` Cycle 14–15 新建/修改代码）
- **阻塞判断与依据**：**阻塞（范围内）**。直接违反 `REQ-05`（承重核心目标 2：`allow_manual_value = false` 拒绝非空手工值并回滚）、`D-05` Phase B 协议及 Cycle 14 不变量 #3（物理删除后同 ID 手工重建无论是否等于旧序号均必须拒绝并回滚），且直接由本步 commit `21fd907` 新增的 `p:`/`c:` 状态机引入并影响普通 `MergedEntity` 具体输入实体。

### 当前里程碑 `M-02` 已闭合卡片汇总（Cycle 12–15 干净克隆复验闭合无退化）
- **`D-C14-01`（`跨边界丢字段 · src/computations`，`已闭合`）**：`expr_eval.mbt` 单一权威 `relation_endpoint_storage_key` 收口 `source.id`/`target.id` 及 `link.`/`&.` 别名并删除重复副本，经 `Q04-C2-S1`（`6/6`）、独立对抗探针 `ADV-C15-P3`（对称 `JoinTable` 关系 + 关系宿主 `StateMachine` `trigger_keys` + `source.id`/`target.id` 无环，SQLite & PG × `native` & `js` `4/4` 通过）及独立坏真值 `ADV-BT-C15-B`（双端 `exit=2` 捕获）复验闭合。
- **`D-C14-02`（`多副本漂移 · src/computations`，`已闭合`）**：`custom.mbt` 单一权威 `CustomHandle::clamp_last_value` 统一收口 `DataBased` 与 `EventBased` 全轨道，经 `Q04-C2-Q2`（`4/4`）、独立对抗探针 `ADV-C15-P3`（含 `compute_full` 初始化值 `42` + `FullRecomputeFallback` `99` 均稳定钳位为 `[None, None]`，SQLite & PG × `native` & `js` `4/4` 通过）及独立坏真值 `ADV-BT-C15-A`（双端 `exit=2` 捕获）复验闭合。
- **`D-C14-03`（`状态模型缺维度 · src/computations`，`部分闭合 / 遗留缺口转入 D-C15-01`）**：原 Cycle 14 报告的非 `setup()` 场景（视图外篡改重入、非 `setup()` 删后同 ID 重建、`FilteredEntity` over `MergedEntity`、2 级 `FilteredEntity`、`JoinTable` 端点级联删及视图外预塞手工值进入视图）经 `Q04-C2-Q1`（`6/6`）与 `ADV-C15-P2`（双库双端 `4/4` 通过）复验有效，但其引入的 `p:`/`c:` + `still_exists` 状态机在 `setup()`/`initialize_all` 路径留下跨事务粘连漏洞，记为 `D-C15-01` 阻塞闭环。
- **`D-C12-01`（`多副本漂移 · src/computations`，`已闭合`）**、**`D-C11-01`（`状态模型缺维度 · src/computations`，`已闭合`）**、**`D-C11-02`（`状态模型缺维度 · src/computations`，`已闭合`）**：Cycle 15 干净克隆复验 Contract 1 `7/7`（`native 89/89`、`js 89/89`）及全仓 `bash scripts/ci.sh`（`228/228`）零退化。

### 前序已完成里程碑 `M-01` 闭合汇总（Cycle 10 `已完成`，`R-03` `已退休`）
- `M-01` 全部 9 张历史阻塞卡片与 `N-04(1)/(2)` 已于 Cycle 10 闭合；Cycle 15 干净克隆全量 `bash scripts/ci.sh` 与 `--contract 1` 复验零退化。

## 根因与范围

1. **逃逸证明与逃逸类别（`D-C15-01`）**：
   - 在修复前 commit `091cdd7` 干净克隆上运行工作者声称通过的全部验收命令（`check_q04_contracts.mjs --contract 1`、`--contract 2`、`check_q04_gates.mjs`、跨端 `.mbti` 一致性与全仓 `bash scripts/ci.sh`）：全部退出码 `0`（Contract 1 `7/7`、Contract 2 `5/5`、`q04ContractCellsPassing = 12/18`、`unknownCount = 0`、`gates 10/10`、`wasm-gc 10/10`、`native 228/228`、`js 228/228`），说明逃逸原因是**回归测试只覆盖了 `create_fact` 创建路径而漏测 `Controller::setup()`（`Scheduler::initialize_all`）预置数据路径及删除后视图外重建路径** → 属 **B 类（用例不足）**。
   - 同时核实工作者 `evidence/cycle-15/pre_fix_repro.log` 与 `bad_truth_sensitivity.log`（`BT-C15-1..4` `4/4`）属实，并在干净克隆上独立注入 `ADV-BT-C15-A`（绕过 `CustomHandle::clamp_last_value`）与 `ADV-BT-C15-B`（破坏 `relation_endpoint_storage_key` `source.id`），双端均以 `exit=2` 立即捕获，验证体系本身无 A 类缺陷。
2. **同类普查与「复现与结构性修改」判断**：
   - **`状态模型缺维度 · src/computations` 复现分析（`M-02` 第 4 张同类卡片：`D-C11-01`、`D-C11-02`、`D-C14-03`、`D-C15-01`）**：
     - 普查 `src/computations/` 中所有在 `_RealDictionary_` 持久化内部状态的算子（`D-01` 全部 5 类：`Average`/`Summation` 累加、`Transform` 映射、`StateMachine` 当前状态、`RealTime` 时间戳、`ScopedSequence` 计数器与视图分配标记）：仅 `ScopedSequence` 在 `scoped_sequence.mbt` 引入了持久化 `p:`（pending）与 `c:`（committed）两态标记并依赖 `apply_event` 事后晋升——该设计与 `Scheduler::initialize_all`（只调 `compute_full` 不调 `apply_event`）存在结构性不匹配；其余 4 类算子（含 `StateMachine`、`RealTime`、`Transform`、`Average`）均无「跨事务待确认 pending 标记」。
     - **结构性结论**：原因确在结构上——视图分配标记不应把「单次 `propagate()` 内 Phase A 刚分配 vs 旧记录」编码为需要 Phase B 事后晋升的跨事务持久化 pending 标志，而应使物理记录删除无条件终结旧记录的视图分配权限、且 `compute_full` / `initialize_all` 产出的状态本身即处于已完备终态（无跨事务 pending 粘连），同时在全部视图/合成基表/合并具体输入实体宿主上统一生效。
3. **独立对抗审查通过项（确认 `D-C14-01` / `D-C14-02` 与 `D-C14-03` 其余路径均稳固）**：
   - 完整日志 `docs/axiom-computations-full/evidence/cycle-15/verifier_cycle15.log` 第 2 节：
     - `ADV-C15-P2`（`FilteredEntity` over `MergedEntity`、`JoinTable` 端点删除级联清理 `FilteredRelation` 标记、2 级 `FilteredEntity`、视图外预塞非法手工值后进入视图）：SQLite & PG × `native` & `js` `4/4` 通过；
     - `ADV-C15-P3`（对称 `JoinTable` 关系 `Create`/`Update`/`Delete` `StateMachine` + 关系宿主 `StateMachine` `trigger_keys` + `source.id`/`target.id` 零环 + `Custom EventBased` `use_last_value=false/true` 含 `compute_full` 初始化值 `42` 与 `FullRecomputeFallback` `99` 钳位）：SQLite & PG × `native` & `js` `4/4` 通过。
4. **为何本圈判 `提请复评` 而非继续直接 `不接受`**：
   - 同时命中「何时复评」多项情形：（1）**估算 `C = 16` 已不再可信**——`cycle` 已推进至 `15/16` 而 `M-02` 历 5 圈仍为 `开放`（原预计 Cycles 11–13 闭合）、整个 `M-03`（双轨模糊防线 + `150` 种子 + `origin/main` 合并与 PR 干净克隆终态复验）尚未开始，须由独立评审依实测重校 `C`；（2）**同类失败在同文件直接复现**——`状态模型缺维度 · src/computations` 在 `M-02` 已累至第 4 张卡片且直接复发于 `D-C14-03` 的修复代码中；（3）**触发 Cycle 14 明确约定的复评线**（Cycle 14 明确约定若 Cycle 15 仍无法一次性闭合 `M-02` 即提请独立评审校准）。
   - 同时向独立评审清晰呈报有利事实：`M-02` 主体已 99% 收口（Contract 1 `7/7` + Contract 2 `5/5`、全仓 CI `228/228`、`gates 10/10`、`D-C14-01`/`D-C14-02` 闭合、`R-04` 全部高风险点经双库双端与并发压测通过），核心决定 `D-01..D-07` 无被证伪之处，唯一残余阻塞仅为局部的 `D-C15-01`（`scoped_sequence.mbt` 视图分配标记状态模型），无需推倒架构再设计，1 步即可有界收口并闭合 `M-02`。

## 下一步要达成的结果

- **当前步（Cycle 16 运行期独立评审裁定：`继续`）**：**`M-02 Step 2.2`**（`M-02` 收口步，**起全新工作者**，目标在 **Cycle 17** 一次性闭合 `M-02` 并退休 `R-04`）。
- **必须成立的不变量、输入范围与判定标准（只写要达成什么，不替工作者设计实现）**：
  1. **不变量 #1（结构性闭合 `D-C15-01` / `D-C14-03`：消除跨事务持久化 pending 标记粘连，统一视图宿主生命周期）**：
     - **输入范围**：挂载在任意视图宿主（全部 5 类：`FilteredEntity`、2 级 `FilteredEntity`、`FilteredRelation`、`MergedEntity` 具体输入实体、`FilteredEntity` over `MergedEntity`）上且配置 `allow_manual_value = false`（及 `allow_manual_value = true` 对照）的 `ScopedSequence`，同时覆盖 **经 `Controller::setup()`（`Scheduler::initialize_all`）初始化的预置记录** 与 **运行期经 `Controller`/`ERStorage` 创建的记录**，并核对 `N-06`（`ScopedSequenceHandle::new` `schema=None` 与运行期 `table_map.get_view` 视图判定口径一致）。
     - **必须成立的性质**：
       - `compute_full` / `Scheduler::initialize_all` 产出的内部状态必须本身即处于已完备终态，**严禁残留依赖 Phase B 事后晋升的跨事务 pending 状态**（全包 12 算子均无跨事务 pending 比特）；
       - 底层物理记录发生物理删除（无论删除时位于视图内还是视图外，也无论同事务是否重建于视图内或视图外、亦或经 `JoinTable` 端点删除触发级联删除）必须彻底终结旧记录的视图分配权限：随后以相同显式 ID 在同事务或后续任意事务中带非空手工值（含等于旧分配值）进入或重建于视图时，Phase B 均必须拒绝并抛 `RuntimeError::ComputationFailed` 原子回滚事务；
       - 同事务「物理删除 + 空值重建于视图」须正常分配新序号并立即具备完整后续保护（后续离开视图未篡改重入不耗号、后续视图外篡改重入拒绝、后续再删后手工重建拒绝）；同事务「物理删除 + 空值重建 + 再删除」或「创建后离视图」不残留无效授权标记；
       - 既有不变量零退化：合法离开视图后未篡改重入保留原序号不耗号、视图外篡改重入拒绝回滚、视图外预塞非法手工值进入视图拒绝回滚、`allow_manual_value = true` 合法数值放行不耗号且非法非数值拒绝、以及在基表/视图兄弟派生属性与全局聚合镜像反馈下零 `CyclicComputationDependency` 环。
     - **判定标准**：
       - **先红后绿**：在修改生产代码前先建立覆盖上述 5 类视图宿主 × 双初始化路径（`setup()` 预置 + 运行期创建）× 全生命周期序列（含 `ADV-C15-P1a`/`P1b`/`P1d` 与 `FilteredRelation` `setup()` 同类场景）的回归与组合矩阵用例，确认修复前在 `native` & `js` 双端复现红测，修复后在 SQLite & 真实 PostgreSQL（`127.0.0.1:55439`）× `native` & `js` 上 100% 通过（证据写入 `evidence/cycle-17/`）；
       - **坏真值敏感性自查**：至少执行 2 组针对性生产坏真值注入对照（例如破坏物理删除清理或引入 `setup()` 跨事务滞留条件），确认在 SQLite & 真实 PG × `native` & `js` 双端均立即变红，还原后全绿；
       - **标 `待审` 门禁**：全量通过 `check_q04_contracts.mjs . --contract 1`（`7/7`）、`--contract 2`（`5/5`，`q04ContractCellsPassing == 12/18`，`unknownCount == 0`）、`check_q04_gates.mjs .`（`10/10`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）、`moon info --target native/js` 零 `.mbti` 跨端分歧（相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）与全仓 `bash scripts/ci.sh`（退出码 `0`），推送检查点至 `origin axiom-computations-full`，将设计文档 §6 `M-02` 重标为 **`待审`** 并填写「工作者提案」。
- **下一圈（Cycle 17 · 刚性核对点 2）可二元判定的预期**：
  1. **缺陷闭合与 `M-02` 收口预期 1（刚性核对点 2）**：新起工作者在 `src/computations/scoped_sequence.mbt` 彻底消除跨事务 pending 比特并先红后绿通过 5 类视图宿主 × `setup()`/运行期组合矩阵与坏真值自查，经 Cycle 17 独立验收干净克隆复验闭合 `D-C15-01`、`M-02` 达成 **`已完成`**、`R-04` 标为 **`已退休`**（`milestones: 1/3 -> 2/3`、`risks: 3/6 -> 4/6`、`next-step -> M-03 Step 3.1`）。若 Cycle 17 仍未闭合 `M-02`，必须立即再次提请独立评审。
  2. **全量门禁与边界预期 2**：`check_q04_contracts.mjs . --contract 1`（`7/7`）、`--contract 2`（`5/5`，`q04ContractCellsPassing == 12/18`，`unknownCount == 0`）、`check_q04_gates.mjs .`（`10/10`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）、`moon info --target native/js` 零 `.mbti` 跨端分歧及全仓 `bash scripts/ci.sh` 全部退出码 `0`。
- **预计投入**：全新工作者修复与组合自扫 1 步 `14–22 min` + 独立验收者干净克隆全量复验 1 圈 `12–16 min`。

## 门禁

- **当前应红（本步闭合 `D-C15-01` 后应转绿，`M-03` 项待后续步骤转绿）**：
  - 5 类视图宿主 × `setup()` 预置与运行期删后重建/视图外重入回归矩阵（覆盖 `ADV-C15-P1a`/`P1b`/`P1d` 与 `FilteredRelation` `setup()`，修复前应红，修复后 SQLite & PG × `native` & `js` 全绿）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3`（`Q04-C3-F1..E3` 属 `M-03 Step 3.1`）
- **当前已绿且不得退化**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`7/7 pass`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2`（`5/5 pass`，`q04ContractCellsPassing = 12/18`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10 pass`，退出码 `0`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 跨端分歧（相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）
  - 全仓 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native >= 228`、`js >= 228`，退出码 `0`）

## 工作者提案

- **本步做了什么（`M-02 Step 2.2` · Cycle 17 收口步，代码检查点提交 `ce302d3`）**：
  1. **结构性闭合 `D-C15-01` / `D-C14-03` 并统一 `N-06` 视图判定（`src/computations/scoped_sequence.mbt`）**：
     - **彻底消除跨事务持久化 pending 比特（`p:`/`c:`）**：`_RealDictionary_` 视图分配标记 `__axiom_seq_alloc__:<handle_id>:<rid>` 改为直接写入完备终态 `@driver.SqlValue::Int(allocated)`（清除时写 `@driver.SqlValue::Null`），`compute_full` / `Scheduler::initialize_all`（`Controller::setup()`）落盘即已完备终态，全包 12 个算子均无跨事务 pending 状态。
     - **单一权威动态视图判定（对齐 `N-06`）**：抽取 `view_delete_sources_for_host(tm, host_entity)` 在构造期（`from_table_map`）与运行期（`resolve_target_ids`、`compute_full`、`apply_event`）统一复用——明确排除 `MergedEntity`/`MergedRelation` 具体输入（`get_merged_entity_input` / `get_merged_relation_input`：`__type` 不可变，`Create` 恒为物理新插而非视图重入，不写冗余视图标记、直接按 `allow_manual_value` 校验）；对普通非合成基表返回 `[resolved_base_name]`，对合成合并基表（`__<Top>_base`）解析为底层全部具体输入实体/关系名（确保 `ERStorage::push_mutation_event` 抑制合成表名时仍能捕获物理 `Delete`），且仍严格仅订阅细粒度生命周期键（`<src>.id` / `.source_id` / `.target_id`）保持零虚假 `CyclicComputationDependency` 环。
     - **无条件物理删除清理 + DB 交叉校验的事务内 Phase A→B 协调**：物理 `Delete` 一律无条件执行 `clear_view_alloc_marker_in_tx` 终结旧记录权限；同 `propagate()` 内的「物理删除 + 空值重建于视图」通过 `tx_id` 作用域的瞬时 Phase A 记录（`phase_a_view_allocs`，非持久化缓存）并在每一分支（`Delete`、`Create(empty)`、`Create(manual)`）严格与 `_RealDictionary_` 当前 DB 标记交叉校验，彻底免疫 `SAVEPOINT` 回滚（`ROLLBACK TO SAVEPOINT` 后 DB 标记回滚自动作废残留内存记录）及同 `tx_id` 多次 `propagate()`（如 `run_in_business_transaction`）。
  2. **先红后绿 5 类视图宿主 × 双初始化路径 × 全生命周期组合矩阵（`src/computations/scoped_sequence_view_lifecycle_test.mbt`）**：
     - 覆盖全部 5 类视图宿主（`FilteredEntity`、2 级 `FilteredEntity`、`FilteredRelation` 含 `JoinTable` 端点级联删除、`MergedEntity` 具体输入含普通与合成基表、`FilteredEntity` over 普通/合成基表 `MergedEntity` 及 `FilteredEntity` over 具体合并输入）× 双初始化路径（`Controller::setup()` 预置 + 运行期创建）× 全生命周期（`ADV-C15-P1a`/`P1b`/`P1d`、`FilteredRelation` `setup()` 同事务删+手工/删+空值重建/跨事务删+视图外重建再手工入视图/端点级联删、作用域切换同号重建、`Delete+Create+Delete`、`Create+Update(leave)`、同 `tx_id` 多 `propagate()`、真实 `sched` 实例 `SAVEPOINT` 中断回滚双向校验、`allow_manual_value=true` 对照、`N-06` `schema=None` vs `schema=Some` 一致性及兄弟派生+全局聚合镜像零环）。
     - 修复前在 `HEAD` (`091cdd7`) 上 **6/6 失败**（`native` & `js` 均 `exit=2`，证据 `evidence/cycle-17/pre_fix_repro.log`）；修复后 **6/6 + 10/10 全绿**（`native` & `js` 均 `exit=0`，证据 `evidence/cycle-17/post_fix_verification.log`）。
  3. **4 组针对性生产坏真值敏感性自查（`evidence/cycle-17/bad_truth_sensitivity.log`）**：
     - `BT-C17-1`（跳过物理 `Delete` 无条件清理）、`BT-C17-2`（复现 `D-C15-01` `still_exists` 保护跳过同事务重建清理）、`BT-C17-3`（禁用 `manual_val` 分支 `SAVEPOINT` DB 交叉校验）、`BT-C17-4`（跳过 `restore_after_delete` 同事务删后空值重建标记恢复）在 SQLite & 真实 PostgreSQL × `native` & `js` 上 **`4/4 CAUGHT_BOTH_TARGETS`**，还原后双端 `6/6` 全绿。
  4. **全量 `M-02` 待审门禁与边界复核**：
     - `check_q04_contracts.mjs . --contract 1`：`7/7 pass`（`native 95/95`、`js 95/95`、`unknownCount = 0`、`gatesExit = 0`，`evidence/cycle-17/contracts_c1.json`）；
     - `check_q04_contracts.mjs . --contract 2`：`5/5 pass`（`Q04-C2-S1` 6/6、`S2` 2/2、`T2` 2/2、`Q1` 12/12、`Q2` 4/4，`q04ContractCellsPassing = 12/18`，`unknownCount = 0`，`evidence/cycle-17/contracts_c2.json`）；
     - 跨端 `.mbti` 一致性（`evidence/cycle-17/mbti_parity.log`）：`FMT_CHECK_EXIT=0`、`INFO_NAT_EXIT=0`、`INFO_JS_EXIT=0`、`MBTI_CROSS_DIFF_EXIT=0`、`MBTI_WORKTREE_DRIFT_EXIT=0`，相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更；
     - 全仓 `bash scripts/ci.sh`（`evidence/cycle-17/ci_full.log`）：退出码 `0`（`wasm-gc 10/10`、`native 234/234`、`js 234/234`，零警告，零 `.mbti` 漂移）；
     - 结构与写边界门禁 `check_q04_gates.mjs .`（`evidence/cycle-17/gates.json`）：`10/10 pass`（`writeBoundary.violations = []`、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`）；
     - 已将设计文档 §6 `M-02` 重标为 **`待审`**（未标 `已完成`，未触碰状态头）并推送检查点至 `origin axiom-computations-full`。
- **实际投入**：活动墙钟约 21 分钟（`2026-12-08T13:38Z` – `2026-12-08T13:59Z`，在 Cycle 16 独立评审预计 `14–22 min` 区间内）。
- **对照预期的完成情况**（自查对照，最终裁定交独立验收者）：
  - 缺陷闭合与 `M-02` 收口预期 1（消除 `scoped_sequence.mbt` 跨事务 pending 比特，先红后绿通过 5 类视图宿主 × `setup()`/运行期组合矩阵与坏真值自查，重标 `M-02` `待审`）：自测全部达标（待 Cycle 17 独立验收干净克隆复验闭合 `D-C15-01`、`M-02 -> 已完成`、`R-04 -> 已退休`）。
  - 全量门禁与边界预期 2（`--contract 1` `7/7`、`--contract 2` `5/5`、`q04ContractCellsPassing == 12/18`、`unknownCount == 0`、`check_q04_gates.mjs` `10/10`、`writeBoundary.violations == []`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`、跨端 `.mbti` 零分歧及全仓 `bash scripts/ci.sh` 退出码 `0`）：自测 100% 命中。
- **进度量的本步值及来源**：`q04-contract-cells-passing = 12/18`（来源：`docs/axiom-computations-full/evidence/cycle-17/contracts_c1.json` 与 `contracts_c2.json`，Contract 1 `7/7` + Contract 2 `5/5`，`unknownCount = 0`）。
- **下一步提案及理由**：提请 Cycle 17 独立验收者在干净克隆上复验 `D-C15-01` 闭合与 `M-02` 全量待审验收；通过后将 `M-02` 标为 `已完成`、退休 `R-04`（`milestones: 1/3 -> 2/3`、`risks: 3/6 -> 4/6`）并推进 `next-step` 至 **`M-03 Step 3.1`**（建设 `computation_generative_fuzz` 含 `N-07` 独立参考真值双保险与 `event_computation_generative_fuzz`，40 种子 CI + 150 种子扩展 + 生产坏真值对照，推进 `progress: 12 -> 18`）。
- **复评或换量提案**：无需复评，无需换量（维持连续进度量 `q04-contract-cells-passing(up)`，下一里程碑 `M-03` 立即推进 `12 -> 18`）。
- **向主 agent 提过的问题及得到的回答**：无（本步全部约束与完成条件在任务、设计文档及 Cycle 16 复评结论中均已明确定义）。
