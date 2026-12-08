# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

当前里程碑 **`M-02`** 累计 **10 张**缺陷卡片：前序 `Step 2.1` 的 3 张卡片（`D-C11-01`、`D-C11-02`、`D-C12-01`）、Cycle 14 的 `D-C14-01`/`D-C14-02`、Cycle 15 的 `D-C15-01`（承续 `D-C14-03`）以及 Cycle 17 的 **`D-C17-01`**（违背 `D-01` 的 Handle 内存容器 `phase_a_view_allocs`）均已于 Cycle 19 干净克隆复验闭合；`check_q04_gates.mjs` `10/10`（含全 Handle `D-01` 机检）、Contract 1 `7/7`、Contract 2 `5/5`（`12/18`）与全仓 `bash scripts/ci.sh`（`238/238`）保持全绿。

Cycle 19 检出的 **2 张范围内阻塞实现缺陷卡片 `D-C19-01` 与 `D-C19-02`**（均位于 `src/computations/scoped_sequence.mbt` 为动态可重入视图引入的 `__axiom_seq_pa__` / `tx_id()` 持久化隔离层与 7 态 `ViewPhaseAState` 状态机，机制均为 `状态模型缺维度 · src/computations`）经 Cycle 20 独立复评形式化证伪并触发 **`再设计`**（`reentries: 1`、`B-03`、`O-03`）；主 agent 已完成 **`design-r1`** 实质修订 **`D-05`**，且 **Cycle 21 运行期独立复评已核验通过 `diff design-r1` 与源码证据并裁定 `继续`**（确认 `C = 25`，推进 `cycle: 21/25`、`next-step: M-02 Step 2.2`）。待 Cycle 22 全新工作者按 `design-r1` `D-05` 彻底删除 `__axiom_seq_pa__` / `__axiom_seq_alloc__` / `ViewPhaseAState` / `tx_id()` 持久化逻辑并落地单一权威 `is_dynamic_reenterable_view_host` 双入口 `ComputationFailed` 守卫、经干净克隆独立验收后，两张卡片连同 `R-04` 与 `M-02` 一次性结构闭合。

### 缺陷卡片 `D-C19-01`（`阻塞` · `开放` · Cycle 19 检出 · 待 Cycle 22 按 `design-r1` `D-05` 根除）
- **现象**：`src/computations/scoped_sequence.mbt:1040-1042,1271-1276` 写入 `_RealDictionary_` 持久化协调键 `__axiom_seq_pa__:<handle_id>:<rid>` 并以进程内非持久计数器 `ctx.tx.tx_id()` 做隔离，在双 OS 进程重启/多副本连接同一持久化 SQLite 文件或真实 PG 时，进程 2 的 `tx_id = 1` 与进程 1 `Controller::setup()` 残留记录精确碰撞，引发 `ADV-C19-P1a`（纯公开 `Controller` API 崩溃）与 `ADV-C19-P1b`（安全绕过）。
- **证据**：`docs/axiom-computations-full/evidence/cycle-19/verifier_cycle19.log` 第 2a、3b 节（SQLite 文件 & 真实 PG × `native` & `js` `8/8` 稳定复现；`ADV-BT-C19` 删守卫后既有 `20/20` 测试全绿）。
- **根因机制与模块**：`状态模型缺维度 · src/computations`（衔接上游冻结边界 `O-03`）。
- **能否在任务基线上复现**：否（commit `aa3344b` 新建代码）。
- **阻塞判断与依据**：**阻塞（范围内）**。违背 `D-01` 跨实例一致性与 `REQ-05`；按 `design-r1` `D-05` 通过彻底删除 `__axiom_seq_pa__` / `__axiom_seq_alloc__` / `tx_id()` 持久化协调层根除。

### 缺陷卡片 `D-C19-02`（`阻塞` · `开放` · Cycle 19 检出 · 待 Cycle 22 按 `design-r1` `D-05` 根除）
- **现象**：单进程内 7 态启发式状态机 `ViewPhaseAState`（`src/computations/scoped_sequence.mbt:1350-1725`）在 `ADV-C19-P2`（`Dv(1)->Cv(1)->Uv(1->Null)` 绕过 `allow_manual_value = false`）、`ADV-C19-P3a`（同 `tx_id` `initialize_all` + `match_exp` 误杀）与 `ADV-C19-P3b`（同 `tx_id` `initialize_all` + `Uv->Dv->Cv` 与跨事务 `setup()` 分歧）上 `12/12` 稳定失败；Cycle 20 定理 1 形式化证明在冻结 `Scheduler` 下信息论不可判定。
- **证据**：`docs/axiom-computations-full/evidence/cycle-19/verifier_cycle19.log` 第 2b 节（`12/12` 稳定复现）与 Cycle 20 评审账本 `B-03`。
- **根因机制与模块**：`状态模型缺维度 · src/computations`（衔接上游冻结边界 `O-03`）。
- **能否在任务基线上复现**：否（commit `aa3344b` 新建代码）。
- **阻塞判断与依据**：**阻塞（范围内）**。违背 `REQ-05`；按 `design-r1` `D-05` 通过彻底删除 `ViewPhaseAState` 启发式反推层并对动态可重入视图双入口 fail-fast `RuntimeError::ComputationFailed` 根除。

### 当前里程碑 `M-02` 已闭合卡片汇总（Cycles 12–19 干净克隆复验闭合无退化）
- **`D-C17-01`（`多副本漂移 · src/computations`，`已闭合`）**：`phase_a_view_allocs` 已删除，全包 12 算子 `*Handle` 经 `check_q04_gates.mjs` `D-01` 机检与未列出变体 `ADV-GATE-V1..V3` 拦截验证通过；`ADV-GATE-V4` 已于 Cycle 20 登记 `N-09` 关闭为有界残余。
- **`D-C14-01`、`D-C14-02`、`D-C12-01`、`D-C11-01`、`D-C11-02`**：Cycle 19 干净克隆复验零退化。

### 前序已完成里程碑 `M-01` 闭合汇总（Cycle 10 `已完成`，`R-03` `已退休`）
- `M-01` 全部 9 张历史阻塞卡片与 `N-04(1)/(2)` 已于 Cycle 10 闭合；Cycle 19 干净克隆全量 `bash scripts/ci.sh` 与 `--contract 1` 复验零退化。

## 根因与范围

1. **Cycle 20 形式化证伪与 `design-r1` 根因闭合（`B-03` 已于 Cycle 21 复评核验闭合）**：
   - Cycle 20 独立评审证实动态可重入视图（`FilteredEntity` / `FilteredRelation`）上的 `ScopedSequence` 在冻结 `src/runtime/scheduler.mbt`（`initialize_all` 与 Phase A 共用 `compute_full`、Phase A 先于 Phase B、无批次终结钩子）、冻结 `src/driver/`（`tx_id()` 仅为进程局部自增计数器）及冻结 `DerivedFieldGuard`（未把过滤视图派生属性传播至基表）三重边界下不可靠单文件启发式状态机求解（定理 1 + `Case X1` + `D-C19-01`），并将该三项上游契约缺口登记为范围外项 **`O-03`**（与 `O-01` 并列）。
   - `design-r1` 按 `interaqt` 创建期一次性单调发号语义、Task `REQ-05`/`REQ-07`/`REQ-10` 与 `D-01` 实质修订了 **`D-05`**，经双端最小验证实验（`evidence/r1/d05_redesign_taxonomy_experiment.log`）及 Cycle 21 独立复评全链路源码复核确认成立：
     - 全部允许宿主（普通物理实体/关系、`Transform` 派生实体/关系、`MergedEntity`/`MergedRelation` 具体输入、以及纯不可变判别列 `"__type"` 构成的顶层与嵌套 `MergedEntity`/`MergedRelation`）均具有不可变创建期成员身份，零需任何视图标记或 `tx_id()` 协调态；
     - 全部动态可重入/过滤视图在构造期与运行期双入口共享单一权威 `is_dynamic_reenterable_view_host` 判定并统一抛 `RuntimeError::ComputationFailed`（绝不抛 `Unsupported`，保持 `REQ-07` 零 `Unsupported`）。
2. **同类普查与门禁观察**：
   - 全包 12 个算子源码检索证实仅 `src/computations/scoped_sequence.mbt` 存在 `ctx.tx.tx_id()` 持久化依赖与 `ViewPhaseAState`，彻底删除后全包零 `tx_id` 持久化键与零 Handle 内存事务状态；
   - Cycle 19 备忘 `ADV-GATE-V4` 已于 Cycle 20 登记为 `N-09` 关闭为有界残余，维持现有 `check_q04_gates.mjs` `10/10` 机检不再扩写开放文本正则。

## 下一步要达成的结果

- **下一步**：**`M-02 Step 2.2`（`design-r1` `D-05` 收口步，Cycle 22，须起全新工作者）**
- **要成立的不变量与输入范围（严守 `design-r1` 修订后的 `D-05`、`D-01`、`REQ-05`、`REQ-07`、`REQ-10`）**：
  1. **彻底根除 `D-C19-01` 与 `D-C19-02` 的全部代码路径**：
     - 从 `src/computations/scoped_sequence.mbt` 中彻底删除 `__axiom_seq_pa__`、`__axiom_seq_alloc__`、`ViewPhaseAState` / `ViewPhaseANote`、`view_delete_sources_for_host`、`view_delete_sources` / `view_base_is_relation` 及一切对 `ctx.tx.tx_id()` 的读取/持久化隔离逻辑；
     - `ScopedSequenceHandle` 在 `_RealDictionary_` 中唯一持久化的事务态仅为作用域计数器 `__axiom_seq__:<seq_name>:<canonical_scope_json>`（受 `ROLLBACK` 与 `ROLLBACK TO SAVEPOINT` 原子回滚，跨进程/重启 100% 一致），且 `ScopedSequenceHandle` 继续零运行期可变内存状态副本（`D-01` 机检全绿）；
     - `ScopedSequenceHandle::event_dep_sources()` 收敛回 `[self.host_entity]`，`resolve_target_ids` 仅响应 `event.kind == Create && event.record_name == self.host_entity`（对 `Update` / `Delete` 返回 `[]`），`apply_event` 仅检查原始创建快照 `event.record.get(self.host_property)` 执行 `allow_manual_value` 校验与零重复发号。
  2. **单一权威宿主边界判定与双入口一致 fail-fast**：
     - 实现单一权威判定 `is_dynamic_reenterable_view_host(tm, host_entity)` 与 `ensure_non_reenterable_host`，在构造期（`ScopedSequenceHandle::from_table_map`，当 `table_map is Some(tm)`）与运行期（`compute_full`、`resolve_target_ids` 入口先于 `event.kind` 过滤、`apply_event` 入口）完全一致生效：
       - **允许宿主（判定 `false`）**：普通物理 `Entity`（含 `Transform` 派生实体）、普通物理 `Relation`（含 `Transform` 派生关系；注：携带属性的宿主关系在 `table_map` 中编译为 `JoinTable`，`RefScope` 可跨 `JoinTable`/`InlineForeignKey`）、`MergedEntity` / `MergedRelation` 的全部具体输入（含存在过滤兄弟的合并组中的具体输入）、以及纯不可变判别列 `"__type"` 构成的顶层与嵌套 `MergedEntity` / `MergedRelation`（`tm.get_view(host_entity) == None`，或 `v.kind` 为 `MergedEntity` / `MergedRelation` 且 `match_exp_is_pure_discriminator(v.resolved_match_exp) == true`）；
       - **拒绝宿主（判定 `true`）**：全部非具体合并输入的 `FilteredEntity` / `FilteredRelation`（1 级、多级、`BoolExp::True`、`BoolExp::False`、基于 `Merged*` 或具体合并输入），以及包含任意过滤输入（含 `BoolExp::True`/`BoolExp::False`）的 `MergedEntity` / `MergedRelation`；命中一律抛类型化 `RuntimeError::ComputationFailed(computation=id, message=...)`（**绝不抛 `RuntimeError::Unsupported`**，严格保持 `REQ-07` 零 `Unsupported`），且错误消息明确指引改挂具体基实体/基关系并配合 `ScopedSequenceSpec.match_exp`。
  3. **测试套件清理、11 类宿主拓扑双库双端回归与坏真值对照（归入 `[Q04-C2-Q1]` / `[Q04-C2-Q2]`）**：
     - 清理/替换原专测动态可重入视图 `ViewPhaseAState` 的旧测试代码（`scoped_sequence_view_lifecycle_test.mbt`、`scoped_sequence_d_c17_01_test.mbt` 与 `scoped_sequence_contract_test.mbt:3240-3953` 的 `D-C14-03` 过滤视图用例）；
     - 保留并确保既有全部 `ScopedSequence`、`StateMachine`、`Transform`、`RealTime`、`RealDictionary`、`Custom` 与真实 PG 多连接并发测试零退化；
     - 在 SQLite & 真实 PG（`127.0.0.1:55439`）× `native` & `js` 上新增/补齐覆盖全部 11 类宿主拓扑的回归：
       - 允许类端到端验证：普通实体、物理 `JoinTable` 关系、`Transform` 派生实体/关系、`MergedEntity` 具体输入（含混有过滤兄弟的合并组）、`MergedRelation` 具体输入、顶层纯 `MergedEntity`（`SqAllJob`）、嵌套纯 `MergedEntity`（`PureMid`，含嵌套于混合外层合并组）、顶层纯 `MergedRelation`（`PureAllRel`）与嵌套纯 `MergedRelation`（`PureMidRel`）——验证 `Controller::setup()`/`initialize_all`、运行期 `create_fact`/`create_relation`、`match_exp`、`initialize_from`、`ERStorage` + `Scheduler::propagate` 双路径 `allow_manual_value`（`false` 拒绝回滚、`true` 校验合法数值且不耗号）、**`Case X1` 单 `Action` `delete_fact` + 同 ID `create_fact`**、`SAVEPOINT` 提交与回滚、以及跨驱动重连/模拟重启 `tx_id` 重置一致性；
       - 拒绝类双入口验证：全部 1 级/2 级/`BoolExp::True`/`BoolExp::False` `FilteredEntity` / `FilteredRelation`、基于 `Merged*` / 具体合并输入的过滤视图、以及含过滤输入（含 `BoolExp::True`）的 `MergedEntity` / `MergedRelation`，在 `schema = Some(...)`（含 `builtin_computation_registry` 与 `resolve_schema_handles(..., strict=true)`）与 `schema = None` 直调运行期路径上均确定性抛出 `RuntimeError::ComputationFailed`（显式断言非 `RuntimeError::Unsupported`）；
       - 生产代码坏真值敏感性自检（如弱化 `is_dynamic_reenterable_view_host` 或放过混合 `MergedEntity` / 误杀 `PureMid` / 破坏 `allow_manual_value` 校验时双端立即变红，还原后全绿），实证日志写入 `docs/axiom-computations-full/evidence/cycle-22/`。
- **完成条件（标 `M-02` 为 `待审` 的充分必要条件）**：
  1. `src/computations/scoped_sequence.mbt` 中零 `__axiom_seq_pa__`、零 `__axiom_seq_alloc__`、零 `ViewPhaseAState`、零 `tx_id` 依赖，且 `src/computations/**` 独占写边界零越界；
  2. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`7/7`）与 `--contract 2`（`5/5`，`q04ContractCellsPassing = 12/18`，`unknownCount = 0`）全绿；
  3. `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10`，`D-01` 机检绿、`writeBoundary.violations == []`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`）全绿；
  4. `moon fmt --check ./src`、`moon info --target native/js` 零跨端 `.mbti` 分歧（相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）与全仓 `bash scripts/ci.sh` 退出码 `0`；
  5. 提交检查点推送至 `origin axiom-computations-full`，将设计文档 §6 `M-02` 状态更新为 `待审`（不改状态头、不标 `已完成`），留存 `evidence/cycle-22/` 实证并在本文末尾填写「工作者提案」。
- **可二元判定的预期（Cycle 22 `M-02 Step 2.2` 收口与独立验收）**：
  1. **推进预期（刚性核对点 2）**：Cycle 22 独立验收者在干净克隆上核验 `D-C19-01` 与 `D-C19-02` 彻底根除、11 类宿主拓扑（允许类端到端含 `Case X1` / `SAVEPOINT` / 跨重启一致性 + 拒绝类构造期/运行期 `ComputationFailed` 零 `Unsupported`）双库双端全通且无新阻塞缺陷，将 **`M-02` 正式标为 `已完成`**、**`R-04` 退休**（`milestones: 2/3`、`risks: 4/6`、`progress = 12/18`）并推进 `next-step` 至 `M-03 Step 3.1`；若 Cycle 22 仍未闭合 `M-02`，必须立即提请独立评审。
  2. **门禁预期**：`check_q04_contracts.mjs --contract 1`（`7/7`）、`--contract 2`（`5/5`、`unknownCount = 0`）、`check_q04_gates.mjs`（`10/10`）、跨端 `.mbti` 零分歧与全仓 `bash scripts/ci.sh` 全部退出码 `0`，零 `axiom_test_*` 孤儿库。
- **预计投入**：
  - 工作者（全新会话）：`1` 步，预计活动墙钟 `16–24 min`（净删除旧视图状态机、落地单一权威守卫、重构测试与跑全量 CI/坏真值对照）；
  - 独立验收者（Cycle 22）：`1` 圈，预计活动墙钟 `12–16 min`（干净克隆复验全仓 CI + 11 类宿主对抗探针 + 跨进程重启复核）。

## 门禁

- **当前应红（Cycle 22 完成后必须全部转绿；`M-03` 项待后续步骤转绿）**：
  - `src/computations/scoped_sequence.mbt` 仍含 `__axiom_seq_pa__` / `__axiom_seq_alloc__` / `ViewPhaseAState` / `ctx.tx.tx_id()`（Cycle 22 须彻底归零）
  - 动态可重入视图（`FilteredEntity` / `FilteredRelation` / 含过滤输入的 `Merged*`）在构造期（`schema = Some(...)`）与运行期（`schema = None`）尚未统一 fail-fast `RuntimeError::ComputationFailed`（Cycle 22 须 100% 拦截且零 `Unsupported`）
  - `D-C19-01`（`ADV-C19-P1a`/`P1b` 跨进程重启 `tx_id` 碰撞）与 `D-C19-02`（`ADV-C19-P2`/`P3a`/`P3b` `ViewPhaseAState` 漏洞）随旧状态机删除被结构性根除
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3`（`Q04-C3-F1..E3` 属 `M-03 Step 3.1`）
- **当前已绿且不得退化**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`7/7 pass`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2`（`5/5 pass`，`q04ContractCellsPassing = 12/18`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10 pass` 含 `D-01` 机检，退出码 `0`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 跨端分歧（相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）
  - 全仓 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native` & `js` 全量通过，退出码 `0`）

## 工作者提案

- **本步做了什么（Cycle 22 · `M-02 Step 2.2` `design-r1` `D-05` 收口，代码检查点提交 `558ae72`）**：
  1. **彻底根除 `D-C19-01` 与 `D-C19-02` 全部代码路径（`src/computations/scoped_sequence.mbt`，净删 `602` 行）**：
     - 彻底删除 `ViewPhaseAState`、`ViewPhaseANote`、`view_delete_sources_for_host`、`view_delete_sources`/`view_base_is_relation`、`seq_view_alloc_marker_key`（`__axiom_seq_alloc__:`）、`seq_view_pa_note_key`（`__axiom_seq_pa__:`）及全部读写/清理函数和 `ctx.tx.tx_id()` 持久化隔离逻辑；全包生产源码经 `grep` 核实零残留（`LEGACY_SYMBOL_FOUND=0`）；
     - `ScopedSequenceHandle` 在 `_RealDictionary_` 中唯一持久化的事务态仅为作用域计数器 `__axiom_seq__:<seq_name>:<canonical_scope_json>`（受 `ROLLBACK` / `ROLLBACK TO SAVEPOINT` 原子回滚，跨进程/重启 100% 一致），且保持零 Handle 内存事务状态副本（`D-01` 机检全绿）；
     - `event_dep_sources()` 收敛为 `[self.host_entity]`，`resolve_target_ids` 仅匹配 `Create && record_name == self.host_entity`，`apply_event` 仅检查原始创建快照 `event.record.get(self.host_property)` 执行 `allow_manual_value` 校验并保证零重复发号。
  2. **落地单一权威宿主边界判定与构造期/运行期双入口一致 fail-fast**：
     - 在 `src/computations/scoped_sequence.mbt` 实现 `match_exp_is_pure_discriminator`（严格仅允许不可变 STI 判别列 `@storage.merged_type_column_name` 的 `Eq`/`In`/`Or`，排斥任何过滤分支带来的 `And`、含 `BoolExp::True`/`BoolExp::False` 或过滤 `__type` 的混合合并视图）、`is_dynamic_reenterable_view_host(tm, host_entity)` 与 `ensure_non_reenterable_host`；
     - 在构造期（`from_table_map` 当 `table_map is Some(tm)`）与运行期全部入口（`compute_full`、`resolve_target_ids` 入口先于 `event.record_id`/`event.kind` 过滤、`apply_event` 入口、`compute_incremental` 入口）统一生效，命中动态/过滤视图一律抛类型化 `RuntimeError::ComputationFailed(computation=id, message=...)`（绝不抛 `RuntimeError::Unsupported`，严格保 `REQ-07` 零 `Unsupported`），消息明确指引改挂具体基实体/基关系并配合 `ScopedSequenceSpec.match_exp`。
  3. **测试套件重构、先红后绿、11 类宿主拓扑双库双端回归与 6 组双端坏真值自查**：
     - 删除专测旧动态视图状态机的 `src/computations/scoped_sequence_view_lifecycle_test.mbt` 与 `src/computations/scoped_sequence_d_c17_01_test.mbt`，并清理 `src/computations/scoped_sequence_contract_test.mbt:3237-3953` 的旧 `D-C14-03` 过滤视图用例（完整保留全部既有 `ScopedSequence`、`Custom`、`StateMachine`、`Transform`、`RealTime`、`RealDictionary` 与真实 PG 多连接并发测试）；
     - 新增 `src/computations/scoped_sequence_host_boundary_test.mbt`（6 项 `[Q04-C2-Q1]` SQLite + 真实 PG 回归）：
       - **允许类全宿主端到端**：普通实体、`JoinTable` 关系、`Transform` 派生实体与关系、`MergedEntity`/`MergedRelation` 具体输入（含混有过滤兄弟的合成基表组）、顶层纯 `MergedEntity`/`MergedRelation`、嵌套纯 `MergedEntity`/`MergedRelation`（含嵌套于外层混合合并组内），全面覆盖 `Controller::setup()`/`initialize_all`、运行期创建、`match_exp`、`initialize_from`、`DerivedFieldGuard`、`ERStorage` + `Scheduler::propagate` 双路径 `allow_manual_value`（含同批 `create(manual)+update(Null)` 防绕过）、**`Case X1`** 单 `Action` `delete_fact` + 同 ID `create_fact` 及关系删建、`SAVEPOINT` 提交与回滚、跨驱动重连与 `R1ResetTxDriver` 模拟进程重启 `tx_id` 归 `1L` 一致性，以及 `_RealDictionary_` SQL 级零 `__axiom_seq_pa__`/`__axiom_seq_alloc__` 断言；
       - **拒绝类 20 拓扑双入口 fail-fast**：覆盖 1 级/2 级/`BoolExp::True`/`BoolExp::False` `FilteredEntity` & `FilteredRelation`、基于具体合并输入/纯合并/混合合并的过滤视图，以及含正常过滤/`BoolExp::True`/`BoolExp::False`/隐蔽 `Eq("__type", ...)` 过滤输入的混合 `MergedEntity` & `MergedRelation`，逐一在构造期（`ScopedSequenceHandle::new`、`build_computation_handle`、`builtin_computation_registry` + `resolve_schema_handles(strict=true)`）与运行期（`schema=None` 直调 `compute_full(Some/None)`、`resolve_target_ids(Update/Delete/Create)`、`apply_event(Update/Create)`、`compute_incremental(Update)`）验证抛 `RuntimeError::ComputationFailed` 且非 `Unsupported`；
       - **确定性 `mulberry32` 允许宿主参考模型扫雷**（SQLite 12×30 步、真实 PG 4×25 步）：随机交错创建、更新、删除、`Case X1`、双路径手工值、`SAVEPOINT` 回滚与周期性 `tx_id = 1L` 进程重启，每步与独立内存参考模型全量对账并校验 `_RealDictionary_` 零遗留键；
     - **先红后绿实证**（`evidence/cycle-22/pre_fix_repro.log` → `post_fix_host_boundary.log`）：修复前 `native 0/6 (exit=2)`、`js 0/6 (exit=2)`（直接暴露旧实现污染 `R1PureMid`/`SwPureMid` 的 `__axiom_seq_alloc__`/`__axiom_seq_pa__` 且放行 `RejFilt1`）；修复后 `native 6/6`、`js 6/6` 全绿；
     - **6 组生产代码坏真值敏感性自查**（`evidence/cycle-22/bad_truth_sensitivity.log`）：`BT-C22-1`（放过 `FilteredEntity`/`FilteredRelation`）、`BT-C22-2a`（允许 `MatchExp::And` 放过隐蔽 `__type` 过滤混合合并）、`BT-C22-2b`（跳过混合 `Merged*` 判别检查）、`BT-C22-3`（误杀嵌套纯 `PureMid`/`PureMidRel`）、`BT-C22-4`（移除 `resolve_target_ids` 运行期守卫）与 `BT-C22-5`（破坏 `allow_manual_value=false`）**6/6 `CAUGHT_BOTH_TARGETS`**，还原后 `native 6/6`、`js 6/6`（`OVERALL_BAD_TRUTH_VERDICT=PASS`）。
  4. **状态更新**：所有 `M-02` 验收命令与自查均通过，已将设计文档 §6 `M-02` 标为 **`待审`**（未改状态头、未标 `已完成`）。
- **实际投入**：活动墙钟约 `23 min`（`2026-12-08T15:49:42Z` – `2026-12-08T16:13Z`，落于 Cycle 21 预计 `16–24 min` 区间内）。
- **对照预期的完成情况（自查结果，待独立验收者裁定）**：
  - 推进预期 1（根除 `D-C19-01`/`D-C19-02`、落地单一权威 `is_dynamic_reenterable_view_host` 双入口 `ComputationFailed` 零 `Unsupported` 守卫、完成 11 类宿主拓扑双库双端回归与坏真值对照）：全部达成，证据位于 `docs/axiom-computations-full/evidence/cycle-22/{pre_fix_repro.log,post_fix_host_boundary.log,bad_truth_sensitivity.log}`。
  - 门禁预期 2（`--contract 1` `7/7`、`--contract 2` `5/5`、`unknownCount = 0`、`check_q04_gates.mjs` `10/10`、跨端 `.mbti` 零分歧、全仓 `bash scripts/ci.sh` 退出码 `0`、零孤儿库）：全部达成——`contracts_c1.json`（`7/7 pass`，`native 93/93`，`js 93/93`，`unknownCount = 0`）、`contracts_c2.json`（`5/5 pass`，`Q04-C2-Q1` `10/10`，`Q04-C2-Q2` `4/4`，`q04ContractCellsPassing = 12/18`，`unknownCount = 0`）、`mbti_parity.log`（`FMT_CHECK_EXIT=0`、`INFO_NAT_EXIT=0`、`MBTI_NAT_DRIFT=0`、`INFO_JS_EXIT=0`、`MBTI_JS_DRIFT=0`、`MBTI_CROSS_DIFF=0`、`LEGACY_SYMBOL_FOUND=0`，相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）、`ci_full.log`（`CI_EXIT=0`，`wasm-gc 10/10`、`native 232/232`、`js 232/232`）、`gates.json`（`10/10 pass`，`writeBoundary.violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`）。
- **进度量的本步值及来源**：`q04-contract-cells-passing(up) = 12`（`12/18`，Contract 1 `7/7` + Contract 2 `5/5`，来源 `docs/axiom-computations-full/evidence/cycle-22/contracts_c1.json` 与 `contracts_c2.json`）。
- **下一步提案及理由**：建议 Cycle 22 独立验收者在干净克隆复验 `M-02`（确认 `D-C19-01`、`D-C19-02` 结构性闭合、`M-02` 标为 `已完成`、`R-04` 退休、`milestones: 2/3`、`risks: 4/6`）后，推进 `next-step` 至 **`M-03 Step 3.1`**（复用 `M-01`/`M-02` 预言机底座建成 `computation_generative_fuzz` [含 `N-07` 独立参考真值双保险] 与 `event_computation_generative_fuzz`，在 SQLite & 真实 PG × `native` & `js` 通过 `40` 种子 CI 与 `AXIOM_FUZZ_SEEDS=150` 扩展压测及坏真值对照，推进 `progress: 12 -> 18`）。
- **复评或换量提案**：无（当前方案与进度量 `q04-contract-cells-passing(up)` 均有效且未发现任何决定证伪或估算失准）。
- **向主 agent 提过的问题及得到的回答**：无（`design-r1` 修订后的 `D-05` 与验收记录不变量完全明确无歧义）。
