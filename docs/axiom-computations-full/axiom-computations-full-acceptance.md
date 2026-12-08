# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

### `D-C6-01`（`阻塞` · `M-01 Step 1.2`）
- **现象**：在自引用 `InlineFkHost`（`host_entity == target_entity`，例如本仓既有用例 `Employee.manager -> Employee`）拓扑下，`Every(not_empty=false)`、`Every(not_empty=true)` 与 `Any` 的增量计算在全部 4 类基础操作（更新对端属性、绑定 FK 至活跃对端、绑定 FK 至非活跃对端、自环绑定与翻转）均系统性滞留陈旧布尔值，与全量重算结果相反；同一实体上的 `Count`、`Summation(Int)`、`WeightedSummation`、`Average` 全部计算正确。
- **证据**：干净克隆 commit `07b9e32`（代码 `aaf1792`）上运行独立对抗探针 `ADV-C6 Probe 1`（日志：`docs/axiom-computations-full/evidence/cycle-6/verifier_cycle6.log` 第 3.2 节），在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` 与 `--target js` 四组合上 100% 稳定复现以下全部 10 项失败（而同表 `mgr_cnt` 与独立 Sweep 的 `mgr_sum_int`/`mgr_wsum`/`mgr_avg` 全部通过）：
  1. **Case A（`boss.active: false -> true`，未改 `boss.manager`）**：`emp1`（`manager = boss`）的 `mgr_any` 实测 `Bool(false)`（期望 `Bool(true)`）、`mgr_every_vac` 实测 `Bool(false)`（期望 `Bool(true)`）、`mgr_every_ne` 实测 `Bool(false)`（期望 `Bool(true)`）；同表 `mgr_cnt` 为 `1L` 正确；
  2. **Case B（`jr.manager: null -> ceo`，`ceo.active = true`、`jr.active = false`）**：`jr` 的 `mgr_any` 实测 `Bool(false)`（期望 `Bool(true)`）、`mgr_every_ne` 实测 `Bool(false)`（期望 `Bool(true)`）；同表 `mgr_cnt` 为 `1L` 正确；
  3. **Case C（`jr2.manager: null -> inact`，`inact.active = false`、`jr2.active = true`）**：`jr2` 的 `mgr_every_vac` 实测 `Bool(true)`（期望 `Bool(false)`）；同表 `mgr_cnt` 为 `0L` 正确；
  4. **Case D（自环 `solo.manager = solo` 后翻转 `solo.active: false -> true -> false`）**：绑定后 `mgr_every_vac` 滞留 `Bool(true)`（期望 `Bool(false)`），`active = true` 后 `mgr_any`/`mgr_every_ne` 滞留 `Bool(false)`（期望 `Bool(true)`），`active = false` 后 `mgr_every_vac` 滞留 `Bool(true)`（期望 `Bool(false)`）。
- **根因机制与模块**：`多副本漂移` · `src/computations`（`src/computations/agg_common.mbt:2051-2095`、`src/computations/agg_common.mbt:2767-2799` 与 `src/computations/bool_agg.mbt:203`）。
- **能否在任务基线上复现**：否（`Every`/`Any` 与 `plan_bool_agg_incremental`、`compute_agg_incremental_step` 均新建于本任务）。
- **逃逸证明**：在修复前代码（`07b9e32` / `aaf1792`）运行工作者全部既有测试 `check_q04_contracts.mjs . --contract 1`（`native 36/36`、`js 36/36`，`Q04-C1-A4` `6/6` pass）、`bash scripts/ci.sh`（`162/162`）与 `bad_truth_and_structural_gate_c6.log` 均未暴露该失败，因 `bool_agg_contract_test.mbt` 仅测试了异表 `InlineFkHost`（`Member -> Badge`），未覆盖自引用 `InlineFkHost`（`host_entity == target_entity` 及自环）。
- **逃逸类别**：**B（用例不足）**。
- **同类普查**：
  - `Count`/`Summation`/`WeightedSummation`/`Average` 在自引用 `InlineFkHost`（`Employee.manager -> Employee`，含自环与 `Int` 目标列）：经 `ADV-C6 Probe 1` 与 `ADV-C6 Complete Sweep`（SQLite & PG × `native` & `js`）实测全部通过（`plan_agg_incremental:1556-1579` 联合判定 `touches_host_fk` 与 `touches_target`，且 `compute_agg_delta:3074` 传 `exact_single_on_inline_host_target = true` 走统一 `ExactSingle` 路径）；
  - 自引用 `InlineFkChild`（`Employee.reports`）与 3 级 `FilteredEntity` 套 `Every`：经 `ADV-C6 Extra 1`（SQLite & PG × `native` & `js`）实测全部通过；
  - `JoinTableLink`（含单事务多操作、双向写序 `FilteredRelation` 进出、`MergedEntity` + `MergedRelation` 单事务双写、`Any` 回调）：经 `ADV-C6 Probe 3` 与 `ADV-C6 Complete Sweep` 实测全部通过；
  - `Every` & `Any` 的自引用 `InlineFkHost`（`host_entity == target_entity`，含 `not_empty = false/true`、带 `match_exp` 或回调、普通绑定与自环）：全部受 `agg_common.mbt:2051-2095`（`if is_host { ... } else { ... }` 互斥分支遮蔽 `is_target`）与 `agg_common.mbt:2767-2799`（布尔专用旁路 `exact_single_on_inline_host_target = false` 在 `event.record_name == target_entity` 时将宿主记录误作对端记录）影响。
- **补救与结构性修改要求**：因本卡片与 `M-01` 既有已闭合卡片 `D-C1-01`、`D-C4-01` 具有**相同「机制·模块」（`多副本漂移 · src/computations`）**，按「复现与结构性修改」确认原因在结构上（虽然 `D-C4-01` 消除了跨文件的 `JoinTableLink` 副本，但 `agg_common.mbt` 内部仍对 `InlineFkHost` 保留了两套分叉：一套是 `plan_agg_incremental` 与 `plan_bool_agg_incremental` 各自独立实现宿主/对端事件路由，另一套是 `compute_agg_incremental_step` 为布尔聚合保留的 `exact_single_on_inline_host_target = false` 专用旁路）。补救须在结构上消除 `InlineFkHost` 在规划层与增量执行层的布尔专用分叉，使全部 6 个聚合算子共享单一权威的 `InlineFkHost` 宿主/对端事件相关性判定与单目标解析路径，并维持 `REQ-02` 不可逆边界显式 `FullRecompute` / `FullRecomputeFallback` 与 `ExecutionTrace` 契约，在 `Q04-C1-A4` 补齐自引用 `InlineFkHost`（Case A/B/C/D、含回滚与全新库全量重算对账，SQLite & PG × `native` & `js`）回归。
- **阻塞判断与依据**：**阻塞（范围内）**——位于本任务新建并修改的 `src/computations/agg_common.mbt` 与 `bool_agg.mbt`，直接违反核心目标 1、`REQ-02` 及 Task 价值判断（增量调度与从零全量重算 0 残余等价）。

### `D-C6-02`（`阻塞` · `M-01 Step 1.2`）
- **现象**：当聚合 `match_exp` 包含带 `Null` 元素的 `MatchOp::In`（如 `In("score", [10, Null])` 或 `Not(In("score", [10, Null]))`）时，增量计算结果与独立全新库 SQL 全量重算结果出现漂移（插入 `score = Null` 与 `score = 20` 后，增量 `Count` 计为 `1`，而 SQL 全量重算为 `0`），同时违反 SQL 三值逻辑（3VL）权威契约。
- **证据**：干净克隆 commit `07b9e32`（代码 `aaf1792`）上运行独立对抗探针 `ADV-C6 Extra 2`（日志：`docs/axiom-computations-full/evidence/cycle-6/verifier_cycle6.log` 第 3.3 节），在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` 与 `--target js` 四组合上 100% 稳定复现：
  - `cnt_in_null DRIFT: inc=Int(1) vs full=Int(0)`（`NULL IN (10, NULL)` 在 SQL 3VL 中为 `UNKNOWN`，`expr_eval.mbt` 误判 `TriBool::True`）
  - `cnt_not_in_null DRIFT: inc=Int(1) vs full=Int(0)`（`20 IN (10, NULL)` 在 SQL 3VL 中为 `UNKNOWN`、`NOT UNKNOWN` 为 `UNKNOWN`，`expr_eval.mbt` 误判 `20 IN (10, NULL)` 为 `TriBool::False` 致 `Not(...)` 翻转成 `TriBool::True`）
- **根因机制与模块**：`多副本漂移` · `src/computations`（`src/computations/expr_eval.mbt:443-469` 内存 3VL 求值器与权威 SQL 编译器 `src/storage/sql_compiler.mbt:1252-1262` / `src/storage/match_semantics_fuzz_test.mbt:577-600` 在 `MatchOp::In` 含 `Null` 语义上分歧）。
- **能否在任务基线上复现**：是（经 `git show 40e6404:src/computations/expr_eval.mbt` 核实该段逻辑自基线已存在）。
- **逃逸证明**：在修复前代码（`07b9e32`）运行 `bash scripts/ci.sh`（`162/162`）与 `check_q04_contracts.mjs . --contract 1`（`36/36`）均未暴露该失败；全包 `grep MatchOp::In src/computations/` 显示现有测试套件零用例覆盖 `MatchOp::In`。
- **逃逸类别**：**B（用例不足）**。
- **同类普查**：已逐项核对 `src/computations/expr_eval.mbt:365-530` 全部 13 个 `MatchOp` 分支与 `src/storage/sql_compiler.mbt`：
  - `IsNull`、`IsNotNull`、`Eq(Null)`（`IS NULL`）、`Ne(Null)`（`IS NOT NULL`）、`Eq`/`Ne`/`Gt`/`Gte`/`Lt`/`Lte`、`NotIn`（已正确对 `Null` 与含 `Null` 列表返回 `TriBool::Unknown`）、`Contains`/`StartsWith`/`EndsWith` 均与 SQL 3VL 一致；
  - 仅 `MatchOp::In`（`expr_eval.mbt:443-469`）存在上述两处 3VL 偏离，同时影响 `Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any` 全部 6 个聚合算子。
- **补救**：将 `expr_eval.mbt` 的 `MatchOp::In` 严格对齐 SQL 三值逻辑（空列表为 `False`；`actual` 为 `None`/`Null` 返回 `Unknown`；非空 `actual` 未命中非空项且列表含 `Null` 时返回 `Unknown`，否则 `False`），并在双库双后端测试中补齐 `In(..., Null)` 与 `Not(In(..., Null))` 在数值与布尔聚合上的增量 vs 全量重算对账回归。
- **阻塞判断与依据**：**阻塞（范围内）**——虽基线已存在，但位于本任务 `M-01` 已修改的 `src/computations/expr_eval.mbt` 中，直接导致 `M-01` 交付的 `Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any` 违背核心目标 1、`REQ-01`/`REQ-02` 与 Task 价值判断（「`plan_incremental` 增量更新与从零全量重算等价残余缺陷容忍度为 0」），按概念 8 属当前里程碑范围内阻塞缺陷。

### 当前里程碑已闭合缺陷历史（保留用于复现跟踪）
- **`D-C1-01`（`已闭合` · Cycle 2 复验通过）**：`多副本漂移` · `src/computations`——Cycle 1 的 4 类 `JoinTableLink` 过滤/方向前缀/混合谓词/`FilteredEntity` 目标+非同名连接表谓词复现及 `CountHandle` 重复实现已在 commit `4b89abd` 统一收口并复验通过。
- **`D-C1-02`（`已闭合` · Cycle 2 复验通过）**：`跨边界丢字段` · `src/computations`——`Int` 目标列上的 `Summation`/`WeightedSummation` 浮点累加、负数、删除、事务回滚与全量重算对账已在 commit `4b89abd` 闭合且在 SQLite & 真实 PG × `native` & `js` 复验通过。
- **`D-C2-01`（`已闭合` · Cycle 3 复验通过）**：`状态模型缺维度` · `src/computations`——`JoinTableLink` 视图对端加载需求（`needs_target`）与未加前缀同名字段归属（`prefer_target`）混淆已在 commit `a45c36d` 解耦修复并在 SQLite & 真实 PG × `native` & `js` 复验通过。
- **`D-C4-01`（`已闭合` · Cycle 6 复验通过）**：`多副本漂移` · `src/computations`——跨实体 `JoinTableLink` 每边事务持久化状态（`__axiom_agg_item__`）与全量/增量引擎已在 commit `aaf1792` 统一收口至 `agg_common.mbt` 单一权威路径，经 `Q04-C1-A4`、结构门禁 `S-NEG-1..4`、独立 `ADV-C6 Probe 3` 与 `ADV-C6 Complete Sweep`（SQLite & 真实 PG × `native` & `js`）复验闭合。

## 根因与范围

1. **复现与结构性判断（`多副本漂移 · src/computations`）**：`D-C6-01` 与 `D-C6-02` 均属 `多副本漂移 · src/computations`，与 `M-01` 既有已闭合卡片 `D-C1-01`、`D-C4-01` 具有相同 `机制·模块`。对全部相关卡片复核表明：
   - `D-C4-01` 的跨文件 `JoinTableLink` 副本已在 `aaf1792` 彻底收口并经多组单事务跨表双写与 `MergedRelation` 探针复验闭合；
   - `D-C6-01` 暴露出 `agg_common.mbt` **内部**仍残留针对 `InlineFkHost` 的布尔专用副本分叉（`plan_bool_agg_incremental:2051-2095` 与 `plan_agg_incremental:1534-1583` 各自重写宿主/对端事件路由，以及 `compute_agg_incremental_step:2767-2799` 的 `exact_single_on_inline_host_target = false` 旁路），在结构上必须消除该内部第二路径分叉，使全部 6 个聚合算子共用单一权威的 `InlineFkHost` 路由与解析路径；
   - `D-C6-02` 则是 `expr_eval.mbt:443-469` 对 `MatchOp::In` 的 3VL 规则漏写与 `sql_compiler.mbt` 偏离，全文件 13 个 `MatchOp` 已普查完毕，仅此 1 处偏差。
2. **结构门禁未列出构造形态备忘（供后续独立评审参考，非本圈不接受理由）**：验收者在干净克隆对 `check_q04_gates.mjs:626-702` 执行第二路径核验时，`EXP 2`（在 `bool_agg.mbt` 直接调用 `ctx.find_relations`）与 `EXP 3`（新建文件匹配 `AggRelationBinding::JoinTableLink`）均立即变红；新构造的未列出变体 `EXP 4`（新建不含 `impl @runtime.ComputationHandle` 且不引用 `AggRelationBinding`/`RelationLayout` 的辅助文件直接调用 `ctx.find_relations` + `ctx.find_one`）被静默放过。经核查当前树中 `src/computations/` 全部 10 个生产 `.mbt` 文件，**没有任何当前成员被 `EXP 4` 掩盖**，按「复现与结构性修改」记入此处交独立评审知悉，不作为本圈不接受理由。
3. **本圈 `不接受` 理由**：两项独立对抗发现（`D-C6-01` 与 `D-C6-02`）均为当前里程碑范围内的阻塞实现缺陷，`M-01` 已恢复为 `开放`，保留 `next-step = M-01 Step 1.2` 续用同一步工作者一次收口后重新标 `待审` 交验。

## 下一步要达成的结果

- **目标步**：`M-01 Step 1.2`（续用同一步工作者闭合 `D-C6-01` 与 `D-C6-02` 并重新交付 `M-01` 待审；完成后将 `M-01` 标为 **`待审`**，不标 `已完成`）。
- **要成立的不变量**：
  1. **结构性闭合 `D-C6-01`（消除 `InlineFkHost` 内部布尔专用副本分叉）**：
     - 全部 6 个聚合算子（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`）在 `InlineFkHost` 下共享单一权威的宿主/对端事件相关性判定与单目标解析路径，不再存在互斥 `if is_host / else` 遮蔽 `is_target` 或将宿主记录误作对端记录的布尔专用旁路；
     - 在自引用 `InlineFkHost`（`host_entity == target_entity`，如 `Employee.manager -> Employee`）拓扑下，`Every(not_empty=false)`、`Every(not_empty=true)` 与 `Any` 对「对端属性更新而不改对端 FK」「宿主 FK 绑定至活跃对端」「宿主 FK 绑定至非活跃对端」「自环绑定、自环翻转与解绑」以及事务回滚全部 100% 与独立全新库从零全量重算等价，且非自引用与自引用 `InlineFkHost` 均维持 `REQ-02` 短路增量与不可逆边界显式 `FullRecompute` / `FullRecomputeFallback` 的 `ExecutionTrace` 契约（零增量内全表扫描）；
     - 结构性质受机检守护（防止 `bool_agg` 与数值聚合再次分叉出独立 `InlineFkHost` 执行旁路）。
  2. **闭合 `D-C6-02`（`MatchOp::In` 严格 SQL 3VL 一致性）**：
     - `MatchOp::In` 与 `Not(MatchOp::In)` 在列表含 `Null` 时严格遵循 SQL 三值逻辑（`Null IN (..., Null) => Unknown`；非空不匹配值 `IN (..., Null) => Unknown`，故 `Not(In(..., Null))` 亦为 `Unknown`），使 `Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any` 的增量计算结果、内存全量求值与 SQL 全量重算 100% 一致。
  3. **`M-01` 全部契约、全量 CI、结构门禁与跨端 `.mbti` 零漂移全绿**：
     - `Q04-C1-A1..A4`（含 `D-C6-01` 与 `D-C6-02` 双库双后端回归）在 SQLite & 真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` & `--target js` 全部通过；完整 `bash scripts/ci.sh`、`check_q04_gates.mjs .`（`writeBoundary.violations == []`、`orphanDbsForWorktree == []`）与 `moon info --target native/js` 零 `.mbti` 分歧全部退出码 `0`。
- **输入范围**：
  - 双数据库（SQLite + 真实 PG `127.0.0.1:55439`）× 双后端（`native` + `js`）；
  - `D-C6-01`：自引用 `InlineFkHost`（`Employee.manager -> Employee`，`ManyToOne`）的 Case A（更新 `boss.active` 影响 `emp` 而不污染 `boss`）、Case B（`jr.manager: null -> active_ceo`）、Case C（`jr2.manager: null -> inactive_ceo`）、Case D（自环 `solo.manager = solo` + `active` 双翻转 + 解绑）、异表 `InlineFkHost`（含 `FilteredEntity` 目标）及全新库全量重算对账；
  - `D-C6-02`：`In([10, Null])` 与 `Not(In([10, Null]))` 在 `score = Null`、`score = 10`、`score = 20` 增删改下覆盖 `Count`/`Summation`/`Average`/`Every`/`Any` 的增量 vs 全量重算对账。
- **判定标准与完成条件**：
  1. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 报告 `Q04-C1-A1..A4` `4/4 pass`（`q04ContractCellsPassing == 4`，`nativeOk == jsOk >= 1`，`unknownCount == 0`，`gatesExit == 0`）。
  2. 完整 `bash scripts/ci.sh` 退出码 `0`；`node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`；`moon info --target native ./src` 与 `moon info --target js ./src` 零 `.mbti` 分歧。
  3. 交验前对 `D-C6-01` 与 `D-C6-02` 留存先红后绿与生产代码坏真值自查日志至 `docs/axiom-computations-full/evidence/cycle-7/`；将设计文档中 `M-01` 标为 **`待审`**；提交检查点并推送至 `origin axiom-computations-full`；覆盖填写本文末尾「工作者提案」并在 `retro.md` 追加记录。
- **下一圈可二元判定的预期**：
  1. **缺陷闭合与结构性收口预期 1**：`D-C6-01`（自引用 `InlineFkHost` Case A/B/C/D 含自环与 `ExecutionTrace`）与 `D-C6-02`（`In`/`Not(In)` 含 `Null` 3VL 增量与全量对账）在 SQLite & 真实 PG × `native` & `js` 全部通过，`agg_common.mbt` 中 `InlineFkHost` 不再存在布尔专用宿主/对端分叉或旁路；`Q04-C1-A1..A4` `4/4 pass`、`unknownCount == 0`、`M-01` 标为 `待审`。
  2. **全量门禁预期 2**：完整 `bash scripts/ci.sh`、`check_q04_gates.mjs .`（`writeBoundary.violations == []`、`orphanDbsForWorktree == []`）与 `moon info --target native/js` 零 `.mbti` 跨端分歧全部退出码 `0`。
- **预计投入**：工作者续用修复 1 步预计活动墙钟 `6–10 min`；验收者 1 圈（`M-01` 待审完整干净克隆复验）预计活动墙钟 `6–9 min`。

## 门禁

- **当前应红（本步修复前可复现，修复后应绿）**：
  - 独立对抗探针 `D-C6-01`（自引用 `InlineFkHost` `Every`/`Any` Case A/B/C/D，SQLite & PG × `native` & `js`）
  - 独立对抗探针 `D-C6-02`（`In([10, Null])` 与 `Not(In([10, Null]))` 3VL 增量 vs 全量重算对账，SQLite & PG × `native` & `js`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`Q04-C1-T1/R1/D1` 属 `M-02`，整条契约退出码仍非 0；`Q04-C1-A1..A4` 须 `4/4 pass`）
- **本步完成应绿（`M-01` 标 `待审` 必跑全量）**：
  - `bash scripts/ci.sh`（退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（退出码 `0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零分歧
- **不得退化**：
  - `D-C1-01`、`D-C1-02`、`D-C2-01`、`D-C4-01` 既有全部回归与 `Q04-C1-A1..A4` 全部场景，以及全仓其它子包（含 `src/activity`）测试保持 `failed == 0`
  - 独占写边界（仅 `src/computations/**` 与 `docs/axiom-computations-full/**`）与 `axiom_test_<wt_hash>_*` 零孤儿库

## 工作者提案

- **本步做了什么（`M-01 Step 1.2` 第 1 次续用 · 结构性闭合 `D-C6-01` 与 `D-C6-02` 并重标 `M-01` 为 `待审`）**：
  1. **先红后绿复现 `D-C6-01` 与 `D-C6-02`**：在修改生产代码前，于 `src/computations/bool_agg_contract_test.mbt` 新增 4 项 `[Q04-C1-A4]` 双库（SQLite + 真实 PG `127.0.0.1:55439`）回归测试：
     - `D-C6-01` 自引用 `InlineFkHost`（`D6Emp.manager -> D6Emp`）覆盖全部 6 个聚合算子及 Cases A（含反向与无关字段跳过）、B、C、D（D1–D5 含自环绑定/双翻转/解绑/同步绑定激活）、E（无过滤自引用 `InlineFkHost` 零误算）、`after_dispatch` 回滚原子性、`ExecutionTrace` 与全新库全量重算对账；
     - `D-C6-02` `MatchOp::In([10, Null])`、`Not(MatchOp::In([10, Null]))` 与 `MatchOp::NotIn([10, Null])` 覆盖全部 6 个聚合算子在 `Null`/`10`/`20` 增删改与全新库 SQL 全量重算对账。
     修复前 4/4 在 `native` 与 `js` 100% 稳定复现失败（`D-C6-01`: `expected Bool(true), got Bool(false)`；`D-C6-02`: `Some(Int(1)) != Some(Int(0))`；日志 `evidence/cycle-7/repro_d_c6_01_02_red_green.log`）。
  2. **结构性闭合 `D-C6-01`（彻底消除 `InlineFkHost` 内部布尔专用分叉与旁路）**：
     - 在 `src/computations/agg_common.mbt` 抽离单一权威 `plan_inline_fk_host_incremental`，独立判定 `host_fk_actually_changed` 与 `touches_target`（彻底消除互斥 `if is_host / else`），供 `plan_agg_incremental` 与 `plan_bool_agg_incremental`（全部 6 个聚合算子）共享，同时保持 `REQ-02` 不可逆边界显式 `FullRecompute` 与短路增量 `ExecutionTrace` 契约；
     - 在 `src/computations/agg_common.mbt` 的 `compute_agg_incremental_step` 中彻底删除 `exact_single_on_inline_host_target` 参数及其布尔专用 `Transitions` 旁路（同步更新 `agg_common.mbt` 与 `bool_agg.mbt` 调用点），使全部 6 个聚合算子在 `InlineFkHost` 下共享同一套 1–2 次 PK 点查 `ExactSingle` 解析路径；并顺手加固无过滤 `!inline_host_needs_target && !target_is_view` 分支的 `hid != event.record_id` 保护，杜绝自引用无过滤聚合误将上司 FK 变更计入下属。
  3. **闭合 `D-C6-02`（`MatchOp::In` / `MatchOp::NotIn` 严格 SQL 三值逻辑对齐）**：
     - 在 `src/computations/expr_eval.mbt` 修复 `MatchOp::In(items)` 严格对齐 SQL 3VL（空集 `False`；`actual` 为 `None`/`Null` 一律返回 `TriBool::Unknown`；非空 `actual` 命中非空项返回 `True`，未命中且列表含 `Null` 返回 `Unknown`，否则 `False`），并将 `MatchOp::NotIn(items)` 直接定义为 `tri_not(eval_match_op_tri(actual, @core.MatchOp::In(items)))`，结构性杜绝 `In`/`NotIn` 再次分歧。
  4. **结构机检守护与双轨自查**：
     - 在 `docs/axiom-computations-full/reference/check_q04_gates.mjs` 新增 `SINGLE_INLINE_FK_HOST_PLANNER` 与 `SINGLE_INLINE_FK_HOST_EXECUTION` 机检规则（守护 `src/computations` 中仅允许 1 个 `InlineFkHost` 规划路由器与 1 个无布尔专用分叉的 `InlineFkHost` 增量执行函数），在隔离副本完成 3 组结构负向注入资格化（`S-C7-NEG-1..3` 全部返回非零退出码）及 2 组生产代码坏真值对照（`BAD-TRUTH-C7-1` 注入 `is_host` 遮蔽 `touches_target` 同步击红 `Count` 与 `D-C6-01`、`BAD-TRUTH-C7-2` 破坏 `MatchOp::In` `Unknown` 击红 `D-C6-02`，`native` & `js` 双端同步变红、还原 `40/40` 全绿；日志 `evidence/cycle-7/bad_truth_and_structural_gate_c7.log`）。
  5. **全量门禁与重标 `待审`**：`moon info --target native/js` 零 `.mbti` 漂移与分歧、`check_q04_gates.mjs .`（`9/9` exit 0、`writeBoundary.violations=[]`、`orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`）、`check_q04_contracts.mjs . --contract 1`（`Q04-C1-A1..A4` `4/4 pass`，`nativeOk == jsOk`: `6, 6, 6, 10`，`native 40/40`、`js 40/40`、`unknownCount=0`）与全仓 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native 166/166`、`js 166/166`、`CI_EXIT=0`）全部通过；已将设计文档 §6 中 `M-01` 重新标为 **`待审`**（代码检查点 `2ae60c1`）。
- **实际投入**：活动墙钟约 `8 min`（预计 `6–10 min`）。
- **对照预期的完成情况**：
  - 预期 1（`D-C6-01` 与 `D-C6-02` 在 SQLite & 真实 PG × `native` & `js` 全绿、`agg_common.mbt` 消除 `InlineFkHost` 布尔专用分叉与旁路、`Q04-C1-A1..A4` `4/4 pass`、`unknownCount == 0`、`M-01` 标 `待审`）：自测全部达成（证据 `evidence/cycle-7/repro_d_c6_01_02_red_green.log`、`evidence/cycle-7/contracts_c1_c7.json`、`evidence/cycle-7/bad_truth_and_structural_gate_c7.log`）。
  - 预期 2（完整 `bash scripts/ci.sh`、`check_q04_gates.mjs .` 与 `moon info --target native/js` 零 `.mbti` 分歧全部退出码 `0`）：自测全部达成（证据 `evidence/cycle-7/ci_and_checks_c7.log`、`evidence/cycle-7/gates_c7.json`）。
- **进度量的本步值及来源**：`q04-contract-cells-passing = 4`（来源：`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`，`evidence/cycle-7/contracts_c1_c7.json`，`Q04-C1-A1..A4` 4/4 pass，`nativeOk == jsOk`: `6, 6, 6, 10`；最终数字待独立验收者复跑确认）。
- **下一步提案及理由**：交由独立验收者执行 Cycle 7（`M-01` 待审）干净克隆复验与 `D-C6-01`/`D-C6-02` 闭合核验；若验收通过，关闭 `M-01`（标 `已完成`）、退休 `R-03` 并推进 `next-step` 至 **`M-02 Step 2.1`**（实现 `Transform` `DataTrack`/`EventTrack`、`RealTime`、`RealDictionary`、`Custom` 并交付 `Q04-C1-T1/R1/D1` 与 `Q04-C2-T2`）。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及得到的回答**：无。
