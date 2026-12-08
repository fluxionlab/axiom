# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

### 缺陷卡片 `D-C1-01`（阻塞 · 实现缺陷）
- **现象**：在 `Schema::new` 合法放行的 `JoinTableLink`（`n:n` 连接表关系）过滤场景下，`Count`、`Summation`、`WeightedSummation` 与 `Average` 存在三类同源故障：
  1. 当 `record_name` 为关系名且 `match_exp` 使用关系端点前缀 `target.<field>`（如 `target.active == true`）或同时包含连接表字段与目标实体字段的混合谓词（如 `enabled == true && target.active == true`）时，`WeightedSummation` / `Summation` / `Average` 在已有数据的 `compute_full`（如预填充库 `ctrl.setup()`、新鲜库预言机对账或 `FullRecompute`）抛出 `RuntimeError::Storage` 崩溃；`Count` 在 `compute_full` 同样抛出 `RuntimeError::Storage` 崩溃，且在 `plan_incremental` 静默 `Skip` 全部连接表属性更新。
  2. 当 `Count` 挂载于目标为 `FilteredEntity` 的 `JoinTableLink` 且同时带有连接表属性过滤或回调（经 `attribute_query` 读取目标字段）时，`CountHandle` 仍按旧 `filter_on_target` 分支将连接表谓词发往目标实体查询或在仅设 `needs_target_record` 时漏读目标实体并漏订目标变更。
  3. 当 `JoinTableLink` 沿反向（`TargetToSource`，例如从目标实体沿 `target_property` 聚合源实体）且 `match_exp` 或值字段引用 `Schema::new` 合法放行的 `source.<field>` 前缀（如 `source.paid == true`）时，系统未能将该前缀识别为对端实体字段，导致静默返回 `0.0`（实测 `Some(Float(0)) != Some(Float(7))`）。
- **证据**：独立验收在 commit `7075bb0` 干净克隆上复现 4 组黑盒测试全部失败（`docs/axiom-computations-full/evidence/cycle-1/verifier_cycle1.log` 第 2 节 Repro 1a–1d）；对应源码缺陷位置：[agg_common.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/agg_common.mbt#L175-L185)、[agg_common.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/agg_common.mbt#L230-L307)、[agg_common.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/agg_common.mbt#L881-L901)、[agg_common.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/agg_common.mbt#L1600-L1626)、[count.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/count.mbt#L178-L200)、[count.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/count.mbt#L343-L386)、[count.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/count.mbt#L611-L671)。
- **根因机制与模块**：`多副本漂移` · `src/computations`。
- **阻塞判断与依据**：**阻塞**（概念 8）。直接位于本步新建/重构的 `src/computations/agg_common.mbt` 与 `src/computations/count.mbt` 中，违反核心目标 1、`REQ-01`、`D-02` 及 `M-01 Step 1.1` 不变量 1/2（增量调度与从零全量重算 100% 等价），且后续 `Step 1.2`（`Every`/`Any`）与 `M-03` 模糊预言机均直接依赖 `agg_common.mbt` 的 `JoinTableLink` 过滤与全量重算口径。

### 缺陷卡片 `D-C1-02`（阻塞 · 实现缺陷）
- **现象**：当 `Summation` 或 `WeightedSummation` 挂载在 `Int` 类型的目标 `Property`（如 `Property::int("weighted_int_total", ...)`）上且源字段、权重字段或回调产出非整数 `Double`（如两条 `weight=0.5, score=3` 的记录，单项 `1.5`）时，`compute_incremental` 与 `compute_full` 发生累积截断漂移——全量重算产出 `(1.5 + 1.5).to_int64() = 3L`，而增量路径从目标列读回已被截断的 `Int(1L)` 作为基线再累加 `1.5` 得到 `2.5 -> Int(2L)`，造成持久化结果永久偏离真值。
- **证据**：独立验收在 commit `7075bb0` 干净克隆上复现黑盒测试失败：`Some(Int(2)) != Some(Int(3))`（`docs/axiom-computations-full/evidence/cycle-1/verifier_cycle1.log` 第 2 节 Repro 2）；对应源码位置：[summation.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/summation.mbt#L222-L269)、[summation.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/summation.mbt#L526-L573)。
- **根因机制与模块**：`跨边界丢字段` · `src/computations`。
- **阻塞判断与依据**：**阻塞**（概念 8）。位于本步新建的 `src/computations/summation.mbt` 中，直接违反核心目标 1、`REQ-01`、Task 价值判断第 1 条（增量与全量等价残余容忍度为 0）及 `M-01 Step 1.1` 不变量 2。

## 根因与范围

### `D-C1-01`（`多副本漂移` · `src/computations`）
- **能否在任务基线上复现**：`Summation` / `WeightedSummation` / `Average` 在任务基线 `40e6404` 尚未实现（返回 `Unsupported`），无法在基线复现；`Count` 在 `0167913` 重构引入 `classify_join_table_fields` 与 `target.` 前缀解析后未同步迁移 `CountHandle` 的 `JoinTableLink` 路径，属本步新引入/未收口缺陷。
- **逃逸证明**：在修复前 commit `7075bb0` 上运行工作者声称通过的验收命令（`check_q04_contracts.mjs . --contract 1`、`moon test --target native/js ./src/computations`）全部通过（`18/18`、`Q04-C1-A1/A2/A3` 全绿），原因是 `numeric_agg_contract_test.mbt` 与 `computations_test.mbt` 没有任何 `JoinTableLink` 组合使用 `target.*`/`source.*` 前缀、混合连接表+目标过滤或 `FilteredEntity` 目标+连接表过滤的测试用例，也没有在 `Q04-C1-A2` / `Q04-C1-A3` 中执行预填充库 `compute_full` 全量重算对账。
- **逃逸类别**：**B（用例不足）**。
- **同类普查**：全部 4 个已实现的聚合算子（`Count`、`Summation`、`WeightedSummation`、`Average`）及 `agg_common.mbt` 中所有 `JoinTableLink` 字段分类、前缀归一化、本地性判定（`extract_filter_metadata` vs `bool_exp_is_local`）、嵌套关系路径编译（含目标实体 `relation_endpoints` 识别与前缀剥离）以及 `TargetToSource` 反向连接表合并均受同类口径分歧影响，须在共享层与 4 个算子中一次收口。
- **复现判断**：当前里程碑首次出现 `多副本漂移 · src/computations`（无既往同机制·同模块卡片）。
- **补救**：在 `src/computations/` 统一 `JoinTableLink` 的端点前缀（`source.`/`target.`/`link.`/`&.`）、本地/嵌套过滤判定与链接+对端合并求值语义，并在 `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3`（SQLite + 真实 PG × `native` + `js`）补充覆盖正向 `target.*`、反向 `source.*`、混合连接表+对端谓词、`FilteredEntity` 目标+连接表谓词以及预填充库 `compute_full` 对账的回归用例。

### `D-C1-02`（`跨边界丢字段` · `src/computations`）
- **能否在任务基线上复现**：否（`Summation` 与 `WeightedSummation` 在基线 `40e6404` 尚未实现）。
- **逃逸证明**：在 commit `7075bb0` 上运行全部验收命令通过（`18/18`），原因是 `Q04-C1-A2` 中挂载在 `Int` 列上的 `Summation`（`link_qty_sum`、`int_qty_total`）仅使用了整数输入，未覆盖 `Int` 目标列叠加浮点值/浮点权重或 `Double` 回调的增删改与全量重算对账。
- **逃逸类别**：**B（用例不足）**。
- **同类普查**：核查全部数值聚合算子——`Count` 恒为 `Int64` 无截断问题；`Average` 已通过 `_RealDictionary_` 持久化精确 `Double` 分子与 `Int64` 分母无截断漂移；`Summation` 与 `WeightedSummation` 在 `output_is_int == true` 时均存在同等截断漂移（含新增、更新、删除与回滚路径），需两算子一次同步修复。
- **复现判断**：当前里程碑首次出现 `跨边界丢字段 · src/computations`（无既往同机制·同模块卡片）。
- **补救**：保证 `Summation` 与 `WeightedSummation` 在 `Int` 目标列上多次增量增删改（含事务回滚）后与从零全量重算 100% 精确一致且维持 `ExecutionTrace.incremental_count` 递增与零全表扫描，并在 `Q04-C1-A2`（SQLite + 真实 PG × `native` + `js`）补充浮点权重/值写入 `Int` 目标列的增删改、回滚及全量对账测试。

## 下一步要达成的结果

- **目标步**：`M-01 Step 1.1`（续用同一步工作者闭合 `D-C1-01` 与 `D-C1-02`；`M-01` 保持 `开放`，本步不标 `待审`）。
- **要成立的不变量**：
  1. **`JoinTableLink` 全方向与全过滤形式等价性（闭合 `D-C1-01`）**：对于 `Count`、`Summation`、`WeightedSummation` 与 `Average`，在 `JoinTableLink` 正向（`SourceToTarget`）、反向（`TargetToSource`）与自对称关系上，无论 `match_exp` / `value_field` / `weight_field` / `attribute_query` 使用未加前缀字段、显式 `target.<field>`（正向对端）、`source.<field>`（反向对端）、混合连接表+对端谓词、目标实体嵌套关系路径、或目标为 `FilteredEntity` 视图叠加连接表谓词/回调，增量调度（新增、连接属性更新、对端属性更新、删除、视图出入）与预填充库从零 `compute_full` 全量重算均不得报错且收敛值 100% 一致；连接表与对端相关变更均精确触发、无关字段更新均正常 `Skip`。
  2. **`Int` 目标列高精度无漂移等价性（闭合 `D-C1-02`）**：对于挂载在 `Int` 目标 `Property` 上的 `Summation` 与 `WeightedSummation`，当输入值、权重或回调产出任意非整数有限浮点值（含正数、负数、连续累加跨越整数边界、更新与删除、以及事务中止回滚）时，增量更新收敛值与从零 `compute_full` 产出的结果 100% 相等，且保持 `ExecutionTrace.incremental_count` 严格递增、`full_recompute_count` 不递增、事务回滚零残留。
  3. **既有 Step 1.1 全部不变量与门禁零退化**：`Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3` 及既有 12 项基线测试在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）× `native` 与 `js` 全绿，独占写边界（仅 `src/computations/**` 与 `docs/axiom-computations-full/**`）、`.mbti` 跨端零分歧与零 `axiom_test_*` 孤儿库持续成立。
- **输入范围**：
  - 双数据库（SQLite + 隔离容器真实 PostgreSQL `127.0.0.1:55439`）× 双后端（`--target native` + `--target js`）。
  - 覆盖 `D-C1-01` 全部 4 个子场景（正向 `target.*`、混合连接表+`target.*`、反向 `TargetToSource` `source.*`、`FilteredEntity` 目标+连接表谓词，覆盖 `Count`/`Summation`/`WeightedSummation`/`Average` 含预填充库 `compute_full` 对账）及 `D-C1-02`（`Int` 列上的 `Summation` 与 `WeightedSummation` 浮点输入增删改、回滚与全量对账）。
- **判定标准与完成条件**：
  1. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 报告 `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3` 三项均为 `pass`（`nativeOk == jsOk >= 1`、`nativeFail == 0`、`jsFail == 0`、`unknownCount == 0`、`gatesExit == 0`），且新增回归断言全部包含于上述契约套件内并在双库双后端通过。
  2. `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`、`moon fmt --check ./src`、`moon check --deny-warn --target native ./src`、`moon check --deny-warn --target js ./src` 与 `moon info --target native/js` 零 `.mbti` 分歧全部退出码 `0`。
  3. 交验前对 `D-C1-01` 与 `D-C1-02` 修复点完成“先红后绿”或坏真值注入自查并留存日志至 `docs/axiom-computations-full/evidence/cycle-2/`；提交检查点并推送至 `origin axiom-computations-full`；填写本文末尾「工作者提案」并在 `retro.md` 追加记录。
- **下一圈可二元判定的预期**：
  1. **缺陷闭合预期 1**：`D-C1-01`（4 类 `JoinTableLink` 过滤/反向前缀/混合谓词场景在 `Count`/`Summation`/`WeightedSummation`/`Average` 的增量与预填充 `compute_full` 对账）与 `D-C1-02`（`Int` 目标列 `Summation`/`WeightedSummation` 浮点累加与回滚无漂移）在 SQLite & 真实 PG × `native` & `js` 全部通过且保持 `ExecutionTrace` 增量断言成立。
  2. **门禁预期 2**：`check_q04_contracts.mjs . --contract 1`（`Q04-C1-A1..A3` `3/3` pass、`unknownCount == 0`）、`check_q04_gates.mjs .`（`8/8` exit 0、`writeBoundary.violations == []`、`orphanDbsForWorktree == []`）、`moon fmt --check`、`moon check --deny-warn`（`native`/`js`）与 `.mbti` 跨端零分歧全部通过。
- **预计投入**：工作者续用修复预计活动墙钟 `8–12 min`（参考 `Q-03` 修复续用均值 `10.3 min`）；验收者 1 圈预计活动墙钟 `6–8 min`。

## 门禁

- **当前应红（待后续步达成）**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`Q04-C1-A4/T1/R1/D1` 尚未实现，整条契约退出码仍非 0；但 `Q04-C1-A1/A2/A3` 须全为 `pass` 且包含 `D-C1-01`/`D-C1-02` 回归用例）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`
- **本步完成应绿**：
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（退出码 `0`）
  - `moon fmt --check ./src`
  - `moon check --deny-warn --target native ./src`
  - `moon check --deny-warn --target js ./src`
  - `moon test --target native ./src/computations`
  - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/computations`
- **不得退化**：
  - `src/computations` 既有 12 项基线测试与 `Q04-C1-A1/A2/A3` 既有场景全量保持 `failed == 0`
  - 独占写边界（仅 `src/computations/**` 与 `docs/axiom-computations-full/**`）与 `axiom_test_<wt_hash>_*` 零孤儿库

## 工作者提案

- **目标步与里程碑状态**：`M-01 Step 1.1`（续用修复 `D-C1-01` 与 `D-C1-02` 完成；`M-01` 保持 `开放`，待 `Step 1.2` 完成 `Every`/`Any` 与 `bash scripts/ci.sh` 后标 `待审`）。
- **本步做了什么**：
  1. **结构性闭合 `D-C1-01`（`多副本漂移 · src/computations`）**：
     - 在 [agg_common.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/agg_common.mbt) 统一方向感知前缀解析（`target.*`、`source.*`、`link.*`、`&.`）、对端端点识别（`SourceToTarget -> target.*`，`TargetToSource -> source.*`，`is_symmetric -> target.* | source.*`）、单一权威过滤分析器 `analyze_agg_filter`（彻底删除 `expr_eval.mbt` 中分歧的旧 `bool_exp_is_local`）与链接+对端合并记录 `merge_link_and_target_record`（同时在 [expr_eval.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/expr_eval.mbt) 增强三段前缀 JSON 路径查找与 `eval_bool_exp_with_atom_eval` 3VL 组合求值）。
     - 在 `compute_agg_full` 对 `JoinTableLink` 彻底禁止向对端表下推含连接表列或 `target.*`/`source.*` 前缀的原始 `match_exp`；当存在对端嵌套关系路径原子（如 `target.category.name`）时通过 `precompute_join_nested_atoms` 仅剥离前缀后按原子批量 `IN` 预求值，再与连接表及对端本地原子在内存中按精确 3VL 组合求值，完全兼容正向/反向/自对称、混合谓词与 `FilteredEntity` 目标+连接表谓词/回调。
     - 将 [count.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/count.mbt)、[summation.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/summation.mbt) 与 [average.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/average.mbt) 全部收敛至单一权威 `plan_agg_incremental` / `compute_agg_full` / `compute_agg_delta`，移除旧 `filter_on_target` 分支及 `CountHandle` 重复实现，连接表与对端相关更新精确增量触发、无关更新准确 `Skip`。
  2. **结构性闭合 `D-C1-02`（`跨边界丢字段 · src/computations`）**：
     - 在 [summation.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/summation.mbt) 为 `SummationHandle` 与 `WeightedSummationHandle` 统一实现 `execute_sum_full` / `execute_sum_incremental`：当目标列 `output_is_int == true` 时，按 `D-01` 在事务内将精确未截断的 `(sum, count)` 持久化于 `_RealDictionary_` 的 `__axiom_sum__:<handle_id>:<host_key>` 键（空集归零防浮点漂移、中止回滚原子回滚），增量路径基于精确 `Double` 累加后再转换写回 `Int` 列，彻底消除累积截断漂移并维持严格 O(1) 增量与零全表扫描。
  3. **补充双库双后端回归测试与坏真值自查**：
     - 在 [numeric_agg_contract_test.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/numeric_agg_contract_test.mbt) 为 `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3` 各新增 SQLite + 真实 PG 回归套件（总测试数 `18 -> 24`，每项 `nativeOk = jsOk = 4`），覆盖正向 `target.*`、混合连接表+`target.*`、反向 `TargetToSource` `source.*`、`FilteredEntity` 目标+连接表谓词+回调、混合连接表+嵌套 `target.category.name`、预填充库 `compute_full` 全量对账，以及 `Int` 目标列 `Summation`/`WeightedSummation` 浮点累加/负数/更新/删除/事务回滚与全量对账。
     - 完成 `D-C1-01`（屏蔽 `source.*` 前缀导致 `Q04-C1-A1/A2/A3` 6 项立即变红）与 `D-C1-02`（绕过 `output_is_int` 精确状态导致 `Q04-C1-A2` 2 项立即变红）双端生产代码坏真值自查并还原全绿（`docs/axiom-computations-full/evidence/cycle-2/self_check_d_c1_01_02.log`）。
- **检查点提交**：`4b89abd`（代码与 Cycle 2 证据，随同本提案与 `retro.md` 提交一并推送至 `origin axiom-computations-full`）。
- **实际投入**：本轮修复续用活动墙钟约 `14 min`（预计 `8–12 min`，略多 2 min 用于彻底消除 `CountHandle` 重复路径并补齐嵌套 `target.category.name` 3VL 组合求值与双库回归）；用量：无。
- **对照预期的完成情况**：
  1. 缺陷闭合预期 1（`D-C1-01` 4 类 `JoinTableLink` 场景在 4 个算子的增量与预填充 `compute_full` 对账、`D-C1-02` `Int` 目标列浮点累加与回滚无漂移，SQLite & PG × `native` & `js` 全过且 `ExecutionTrace` 成立）：已达成（`native 24/24`、`js 24/24`，证据 `evidence/cycle-2/contracts_c1_step1_1_fix.json`、`evidence/cycle-2/self_check_d_c1_01_02.log`）。
  2. 门禁预期 2（`check_q04_contracts.mjs . --contract 1` 3/3 pass、`check_q04_gates.mjs .` 8/8 exit 0、`moon fmt --check`、`moon check --deny-warn` 双后端与 `.mbti` 跨端零分歧）：已达成（`Q04-C1-A1/A2/A3` 均 `nativeOk=4, jsOk=4, fail=0`，`unknownCount=0`，`gates 8/8`，`writeBoundary.violations=[]`，`orphanDbsForWorktree=[]`，`.mbti` 零变动零分歧，证据 `evidence/cycle-2/gates_step1_1_fix.json`、`evidence/cycle-2/checks_step1_1_fix.log`）。
- **进度量的本步值及来源**：`q04-contract-cells-passing = 3`（来源：`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`，保存于 `docs/axiom-computations-full/evidence/cycle-2/contracts_c1_step1_1_fix.json`）。
- **下一步提案及理由**：按圈计划进入 **`M-01 Step 1.2`**——基于现已完全统一的 `agg_common.mbt` 实现 `Every`（`not_empty=false/true`）与 `Any`（严格短路 `Incremental` vs 不可逆边界显式 `IncrementalPlan::FullRecompute` / `FullRecomputeFallback` 与 FK 改绑安全），完成 `Q04-C1-A4` 双库双后端测试与 `M-01` 坏真值自查，跑通全量 `bash scripts/ci.sh` 后将 `M-01` 标为 `待审` 并退休 `R-03`。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及得到的回答**：无。
