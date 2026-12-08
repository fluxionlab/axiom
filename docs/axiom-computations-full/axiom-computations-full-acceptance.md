# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

### 缺陷卡片 `D-C2-01`（阻塞 · 实现缺陷）
- **现象**：当 `JoinTableLink` 关系（正向 `SourceToTarget`、反向 `TargetToSource` 或自对称）的对端实体为视图（`FilteredEntity` 或 `MergedEntity`）、聚合算子的 `record_name` 指向该**关系名**（如 `F5Line`、`AdvPaidLine`），且连接表与对端实体声明了**同名字段**（如 `active`、`score`、`status`）时，`Count`、`Summation`、`WeightedSummation` 与 `Average` 同时出现两类静默错误：
  1. **未加前缀的连接表字段被对端实体同名字段静默覆盖**：例如反向连接 `AdvPaidLine(PaidAdvOrder[FilteredEntity] -> AdvProd)` 中 `link.score = 3.0`、`source.score = 10.0`，`WeightedSummation(record_name="AdvPaidLine", weight_field="score", value_field="source.score")` 返回 `100.0`（误用 `source.score * source.score`）而非 `30.0`；正向连接 `F5Line(F5Cart -> ActiveF5Sku[FilteredEntity])` 中 `link.active = false, link.score = 7.0`、`target.active = true, target.score = 100.0`，`Count(record_name="F5Line", match_exp=Eq("active", false))` 返回 `0` 而非 `1`，`Summation`/`Average`（`value_field="score"`）均误读 `target.score = 100.0` 而非 `7.0`。
  2. **连接表同名字段更新被静默跳过**：同名字段仅归入 `target_watched_fields` 而未归入 `link_watched_fields`，导致更新连接表同名字段（如 `F5Line.score: 7.0 -> 9.0`、`AdvPaidLine.score: 3.0 -> 4.0`）时 `plan_incremental` 静默返回 `Skip`。
- **证据**：独立验收在 commit `c36497c`（代码 `4b89abd`）干净克隆上复现 2 组黑盒对抗测试在 `native` 与 `js` 均稳定失败（`docs/axiom-computations-full/evidence/cycle-2/verifier_cycle2.log` 第 2 节 Probe `adv2`：`float mismatch: expected 30, got 100`；Probe `adv5`：`Some(Int(0)) != Some(Int(1))`）；对应源码位置：[agg_common.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/agg_common.mbt#L253-L327)、[agg_common.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/agg_common.mbt#L960-L989)。
- **根因机制与模块**：`状态模型缺维度` · `src/computations`（把“因对端是视图而必须加载对端行以核验成员资格”与“按 `spec.record_name` 决定未加前缀同名字段归属连接表还是对端实体”混为单一布尔条件）。
- **阻塞判断与依据**：**阻塞**（概念 8）。直接位于本步重构的 `src/computations/agg_common.mbt` 中，违反核心目标 1、`REQ-01`、`D-02` 及 `M-01 Step 1.1` 不变量 1（`JoinTableLink` 叠加 `FilteredEntity` 视图与连接表谓词/字段时收敛值精确一致且连接表变更准确触发），且后续 `Step 1.2`（`Every`/`Any`）与 `M-03` 生成式模糊测试均复用该共享分类器。

### 当前里程碑已闭合缺陷历史（保留用于复现跟踪）
- **`D-C1-01`（`已闭合` · Cycle 2 复验通过）**：`多副本漂移` · `src/computations`——Cycle 1 的 4 类 `JoinTableLink` 过滤/方向前缀/混合谓词/`FilteredEntity` 目标+非同名连接表谓词复现及 `CountHandle` 重复实现已在 commit `4b89abd` 统一收口并复验通过。
- **`D-C1-02`（`已闭合` · Cycle 2 复验通过）**：`跨边界丢字段` · `src/computations`——`Int` 目标列上的 `Summation`/`WeightedSummation` 浮点累加、负数、删除、事务回滚与全量重算对账已在 commit `4b89abd` 闭合且在 SQLite & 真实 PG × `native` & `js` 复验通过。

## 根因与范围

### `D-C2-01`（`状态模型缺维度` · `src/computations`）
- **能否在任务基线上复现**：否（`Summation`、`WeightedSummation`、`Average` 与共享 `classify_join_table_fields` 在任务基线 `40e6404` 尚未实现，属本步新引入缺陷）。
- **逃逸证明**：在修复前 commit `c36497c`（代码 `4b89abd`）上运行工作者声称通过的验收命令（`check_q04_contracts.mjs . --contract 1`、`moon test --target native/js ./src/computations`）全部通过（`24/24`，`Q04-C1-A1/A2/A3` 均 `nativeOk=4, jsOk=4`），原因是 `numeric_agg_contract_test.mbt` 中 `ActiveCartLine -> ActiveSku` 仅使用了非同名连接表字段 `enabled`（`Sku` 上无 `enabled` 字段），未覆盖连接表与 `FilteredEntity`/`MergedEntity` 对端存在同名字段（如 `active`、`score`）的读取、过滤与更新。
- **逃逸类别**：**B（用例不足）**。
- **同类普查**：核查 `src/computations/agg_common.mbt` 全量算子共享路径——`Count`、`Summation`、`WeightedSummation`、`Average`（以及下一步将复用的 `Every`、`Any`）全部通过 `classify_join_table_fields` 与 `merge_link_and_target_record` 共享同一 `prefer_target` 判定，且同时需确认 `spec.record_name` 为对端实体（含基础实体名或视图名）与为关系/关系视图名两类情形下的未加前缀字段归属、回调对端加载需求以及 `link_watched_fields`/`target_watched_fields` 订阅均无混淆。
- **复现判断**：当前里程碑首次出现 `状态模型缺维度 · src/computations`（既有卡片机制为 `多副本漂移` 与 `跨边界丢字段`，无同机制·同模块复现）。
- **补救**：使“是否加载对端实体行”与“未加前缀同名字段归属关系还是对端实体”两个维度独立准确判定，并在 `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3`（SQLite + 真实 PG × `native` + `js`）补充覆盖正向与反向 `JoinTableLink` 指向 `FilteredEntity`（且连接表与对端实体存在同名字段如 `active`/`score`）的过滤、求值、连接表同名字段更新、对端同名字段更新及预填充库 `compute_full` 对账用例，同时确认当 `spec.record_name` 指向对端实体（含基实体/视图）时仍以对端实体字段为优先。

## 下一步要达成的结果

- **目标步**：`M-01 Step 1.1`（续用同一步工作者闭合 `D-C2-01`；`M-01` 保持 `开放`，本步不标 `待审`）。
- **要成立的不变量**：
  1. **`JoinTableLink` 视图对端与同名字段归属精确性（闭合 `D-C2-01`）**：对于 `Count`、`Summation`、`WeightedSummation` 与 `Average`，当 `JoinTableLink`（正向 `SourceToTarget`、反向 `TargetToSource`、自对称）的对端为 `FilteredEntity` 或 `MergedEntity` 视图且连接表与对端实体声明了同名字段时：
     - 当 `spec.record_name` 指向关系（或关系视图）时，未加前缀的同名字段严格读取并监听**连接表**字段，显式 `target.<field>`（正向）/ `source.<field>`（反向）严格读取并监听**对端实体**字段，同时仍严格强制对端视图成员资格（离开视图立即归零、重入视图立即恢复）；更新连接表同名字段时精确走增量触发（不得静默 `Skip`），更新对端实体同名字段时仅在被显式引用或改变视图成员资格时触发；
     - 当 `spec.record_name` 指向对端实体（含该视图或其底层基础实体）时，未加前缀的同名字段仍严格读取并监听**对端实体**字段；
     - 增量调度结果与预填充库从零 `compute_full` 全量重算 100% 一致，且维持 `ExecutionTrace.incremental_count` 递增、`full_recompute_count` 不递增。
  2. **既有 Step 1.1 全部不变量与门禁零退化**：`D-C1-01`、`D-C1-02`、`Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3` 及既有 12 项基线测试在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）× `native` 与 `js` 全部通过，独占写边界（仅 `src/computations/**` 与 `docs/axiom-computations-full/**`）、`.mbti` 跨端零分歧与零 `axiom_test_*` 孤儿库持续成立。
- **输入范围**：
  - 双数据库（SQLite + 隔离容器真实 PostgreSQL `127.0.0.1:55439`）× 双后端（`--target native` + `--target js`）。
  - 覆盖正向 `SourceToTarget` 与反向 `TargetToSource` `JoinTableLink` 指向 `FilteredEntity` 且连接表与对端实体存在同名字段（如 `active`、`score`）的 `Count`、`Summation`、`WeightedSummation`、`Average`：包括初始创建、连接表同名字段更新、对端实体同名字段更新、对端视图离开与重入、无关字段更新 `Skip` 及预填充库 `compute_full` 对账；同时覆盖 `spec.record_name` 指向对端实体视图/基实体时的同名字段归属校验。
- **判定标准与完成条件**：
  1. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 报告 `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3` 三项均为 `pass`（`nativeOk == jsOk >= 1`、`nativeFail == 0`、`jsFail == 0`、`unknownCount == 0`、`gatesExit == 0`），且上述 `D-C2-01` 回归用例全部包含于对应契约测试中并在双库双后端通过。
  2. `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`、`moon fmt --check ./src`、`moon check --deny-warn --target native ./src`、`moon check --deny-warn --target js ./src` 与 `moon info --target native/js` 零 `.mbti` 分歧全部退出码 `0`。
  3. 交验前对 `D-C2-01` 修复点完成“先红后绿”或坏真值注入自查并留存日志至 `docs/axiom-computations-full/evidence/cycle-3/`；提交检查点并推送至 `origin axiom-computations-full`；填写本文末尾「工作者提案」并在 `retro.md` 追加记录。
- **下一圈可二元判定的预期**：
  1. **缺陷闭合预期 1**：`D-C2-01`（正向与反向 `JoinTableLink` 指向 `FilteredEntity` 视图且连接表与对端存在同名字段时，`Count`/`Summation`/`WeightedSummation`/`Average` 精准区分关系未加前缀字段与 `target.*`/`source.*` 对端字段、连接表同名字段更新不 `Skip`、且与预填充 `compute_full` 100% 一致）在 SQLite & 真实 PG × `native` & `js` 全部通过并保持 `ExecutionTrace` 增量断言成立。
  2. **门禁预期 2**：`check_q04_contracts.mjs . --contract 1`（`Q04-C1-A1..A3` `3/3` pass、`unknownCount == 0`）、`check_q04_gates.mjs .`（`8/8` exit 0、`writeBoundary.violations == []`、`orphanDbsForWorktree == []`）、`moon fmt --check`、`moon check --deny-warn`（`native`/`js`）与 `.mbti` 跨端零分歧全部通过。
- **预计投入**：工作者续用修复预计活动墙钟 `5–8 min`；验收者 1 圈预计活动墙钟 `5–7 min`。

## 门禁

- **当前应红（待后续步达成）**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`Q04-C1-A4/T1/R1/D1` 尚未实现，整条契约退出码仍非 0；但 `Q04-C1-A1/A2/A3` 须全为 `pass` 且包含 `D-C2-01` 回归用例）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`
- **本步完成应绿**：
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（退出码 `0`）
  - `moon fmt --check ./src`
  - `moon check --deny-warn --target native ./src`
  - `moon check --deny-warn --target js ./src`
  - `moon test --target native ./src/computations`
  - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/computations`
- **不得退化**：
  - `src/computations` 既有 12 项基线测试与 `Q04-C1-A1/A2/A3` 既有场景（含 `D-C1-01`/`D-C1-02` 回归）全量保持 `failed == 0`
  - 独占写边界（仅 `src/computations/**` 与 `docs/axiom-computations-full/**`）与 `axiom_test_<wt_hash>_*` 零孤儿库

## 工作者提案

- **目标步与里程碑状态**：`M-01 Step 1.1`（第 2 次续用闭合 `D-C2-01` 完成；`M-01` 保持 `开放`，待 `Step 1.2` 完成 `Every`/`Any` 与全量 `bash scripts/ci.sh` 后标 `待审`）。
- **本步做了什么**：
  1. **结构性闭合 `D-C2-01`（`状态模型缺维度 · src/computations`）**：
     - 在 [agg_common.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/agg_common.mbt) `classify_join_table_fields` 中将两个正交维度彻底解耦：
       - `needs_target` 仍按 `target_is_view` 及对端字段/前缀/回调需求置 `true`，确保严格核验对端视图成员资格（离开归零、重入恢复）；
       - `prefer_target` 改为 `!tm.is_relation_or_relation_view(spec_record_name) && (spec_record_name == target_entity || same_physical_entity(tm, spec_record_name, target_entity))`，彻底消除因 `target_is_view == true` 而错误把 `record_name` 为关系名时的未加前缀同名字段覆盖为对端字段、以及把连接表同名字段更新误 `Skip` 的根因；同时当 `spec_record_name` 指向对端视图或其基础实体时仍准确归属对端实体。
  2. **先红后绿双库双后端回归测试**：
     - 在 [numeric_agg_contract_test.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/numeric_agg_contract_test.mbt) 新增 6 项 `D-C2-01` 回归测试（分别归入 `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3`，各覆 SQLite + 真实 PG × `native` + `js`），全面验证正向 `SourceToTarget`（`CollCart -> ActiveCollSku[FilteredEntity]`）与反向 `TargetToSource`（`PaidCollOrd[FilteredEntity] -> CollProd`）在连接表与对端视图声明同名字段（`active`、`score`）下的初始值、连接表同名字段增量更新（不 `Skip`）、对端同名字段更新（仅在显式引用时触发、否则 `Skip`）、对端视图离开/重入、对端视图名/基实体名作 `record_name` 归属、`ExecutionTrace` 增量断言与预填充库 `compute_full` 对账。
     - 修复前先跑红（6/6 失败：`Some(Int(0)) != Some(Int(1))`、`expected 7, got 100`），修复后全绿（`native 30/30`、`js 30/30`），对照日志保存于 `docs/axiom-computations-full/evidence/cycle-3/repro_d_c2_01_red_green.log`。
- **检查点提交**：`a45c36d`（代码与 Cycle 3 证据，随同本提案与 `retro.md` 提交一并推送至 `origin axiom-computations-full`）。
- **实际投入**：本轮续用修复活动墙钟约 `3 min`（优于预计 `5–8 min`）；用量：无。
- **对照预期的完成情况**：
  1. 缺陷闭合预期 1（`D-C2-01` 正向与反向 `JoinTableLink` 视图对端同名字段在 `Count`/`Summation`/`WeightedSummation`/`Average` 的增量与预填充 `compute_full` 一致、连接表更新不 `Skip`、`ExecutionTrace` 成立）：已达成（`native 30/30`、`js 30/30`，先红后绿证据 `evidence/cycle-3/repro_d_c2_01_red_green.log`、`evidence/cycle-3/contracts_c1_step1_1_c3.json`）。
  2. 门禁预期 2（`check_q04_contracts.mjs . --contract 1` 3/3 pass、`check_q04_gates.mjs .` 8/8 exit 0、`moon fmt --check`、`moon check --deny-warn` 双后端与 `.mbti` 跨端零分歧）：已达成（`Q04-C1-A1/A2/A3` 均 `nativeOk=6, jsOk=6, fail=0`，`unknownCount=0`，`gates 8/8`，`writeBoundary.violations=[]`，`orphanDbsForWorktree=[]`，`.mbti` 零变动零分歧，证据 `evidence/cycle-3/gates_step1_1_c3.json`、`evidence/cycle-3/checks_step1_1_c3.log`）。
- **进度量的本步值及来源**：`q04-contract-cells-passing = 3`（来源：`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`，保存于 `docs/axiom-computations-full/evidence/cycle-3/contracts_c1_step1_1_c3.json`）。
- **下一步提案及理由**：按圈计划进入 **`M-01 Step 1.2`**——基于已完全统一与加固的 `agg_common.mbt` 实现 `Every`（`not_empty=false/true`）与 `Any`（严格短路 `Incremental` vs 不可逆边界显式 `IncrementalPlan::FullRecompute` / `FullRecomputeFallback` 与 FK 改绑安全），完成 `Q04-C1-A4` 双库双后端测试与 `M-01` 坏真值自查，跑通全量 `bash scripts/ci.sh` 后将 `M-01` 标为 `待审` 并退休 `R-03`。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及得到的回答**：无。
