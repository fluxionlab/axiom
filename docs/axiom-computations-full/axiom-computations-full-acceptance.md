# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

### `D-C4-01`（`阻塞` · `M-01 Step 1.2`）
- **现象**：在 `JoinTableLink` 跨实体布尔聚合（`needs_target_record == true`）下，当单次 `Controller.dispatch` 事务同时更新连接表字段与对端实体字段（含对端退出 `FilteredEntity` 视图）时，`Every` 与 `Any` 的增量计算漏触发转移、永久滞留陈旧布尔值，与全新库全量重算结果相反；同一 Schema 与同一事务下的 `Count`（复用 `agg_common.mbt` 事务内每边状态 `__axiom_agg_item__`）计算完全正确。
- **证据**：干净克隆 commit `fc1b386`（代码 `0094728`）上运行对抗探针 `adv_c4_probe_join_dual_update`（日志：`docs/axiom-computations-full/evidence/cycle-4/verifier_cycle4.log` 第 3 节），在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` 与 `--target js` 四组合上 100% 稳定复现以下全部 3 项失败（而同表 `cnt_and` 返回 `0L` 通过）：
  1. **Case 1（`Any`，`score >= 5 && target.active == true`）**：初始 `(10, true) -> true`；单事务 `dispatch` 同时更新 `link.score: 10 -> 1` 与 `tag.active: true -> false` → 实测 `Bool(true)`，期望 `Bool(false)`；
  2. **Case 2（`Every`，`score >= 5 || target.active == true`）**：初始 `(1, false) -> false`；单事务 `dispatch` 同时更新 `link.score: 1 -> 10` 与 `tag.active: false -> true` → 实测 `Bool(false)`，期望 `Bool(true)`；
  3. **Case 3（`Any` 经 `AdvC4ActiveProjTag` 指向 `FilteredEntity AdvC4ActiveTag`，`score >= 5`）**：初始 `(10, active=true) -> true`；单事务 `dispatch` 同时更新 `link.score: 10 -> 1` 与 `tag.active: true -> false`（对端退出视图）→ 实测 `Bool(true)`，期望 `Bool(false)`。
- **根因机制与模块**：`多副本漂移` · `src/computations`（`src/computations/bool_agg.mbt:827-930,1232-1388` 与 `src/computations/agg_common.mbt:1846-1855,2244-2391`）。
- **能否在任务基线上复现**：否（`Every`/`Any` 新建于本步 commit `0094728`）。
- **逃逸证明**：在修复前代码（`fc1b386`）运行工作者全部既有测试 `check_q04_contracts.mjs . --contract 1`（`native 34/34`、`js 34/34`，`Q04-C1-A4` `4/4` pass）与 `bad_truth_m01.log` 均未暴露该失败，因 `bool_agg_contract_test.mbt` 未覆盖单次 `Controller.dispatch` 事务内同时更新连接表字段与对端实体字段/视图成员的跨实体双写场景。
- **逃逸类别**：**B（用例不足）**。
- **同类普查**：
  - `Count`/`Summation`/`WeightedSummation`/`Average`（`agg_common.mbt:1846-1855,2244-2391`）：已在 `_RealDictionary_` 持久化每边事务内状态 `__axiom_agg_item__:<handle_id>:<host_id>:<link_id>`，同事务 `cnt_and` 实测通过（不受影响）；
  - `InlineFkHost`（`bool_agg.mbt:1064-1170`）：经独立对抗探针 `adv_c4_extra_inline_host`（覆盖 `FilteredEntity` 无 `match_exp` 进出视图与同事务 `host.fk` 改绑 + `target.verified` 双写，SQLite & PG × `native` & `js`）实测 `2/2` 通过（不受影响）；
  - `InlineFkChild` / `Unbound`：单表快照 `old_record`/`record` 自包含，无跨表读库拼接（不受影响）；
  - `Every` & `Any` 的 `JoinTableLink`（`needs_target_record == true`，`bool_agg.mbt:827-930,1232-1388`）：两算子共用 `compute_bool_agg_full` 与 `compute_bool_agg_incremental`，正向、反向、对称、`FilteredEntity` 目标、`FilteredRelation` 与 `MergedEntity` 目标均受影响。
- **补救与结构性修改要求**：因本卡片与 `M-01` 既有已闭合卡片 `D-C1-01` 具有**完全相同的「机制·模块」（`多副本漂移 · src/computations`）**，按「复现与结构性修改」已确认原因为**结构性**（`agg_common.mbt` 将跨实体 `JoinTableLink` 的 `_RealDictionary_` 每边持久化状态写死在数值专用 `compute_agg_full`/`compute_agg_delta` 中，导致 `bool_agg.mbt` 另起一套副本并退回用已变更 DB 行拼接 `old_link`/`old_target`）。补救须将跨实体 `JoinTableLink`（`needs_target_record == true`）的每边事务内状态读写与变更提取统一收口至 `agg_common.mbt` 的单一权威路径，消除 `bool_agg.mbt:1232-1388` 中跨实体快照拼接副本，并在 `Q04-C1-A4` 补齐单事务 `link + target` 双写（`Any AND`、`Every OR`、`Every AND`、`FilteredEntity` 退出 + `link` 更新，SQLite & PG × `native` & `js`）及全新库全量重算对账。
- **阻塞判断与依据**：**阻塞（范围内）**——位于本步新建的 `src/computations/bool_agg.mbt` 中，直接违反核心目标 1、`REQ-02` 及 Task 价值判断（增量调度结果与从零全量重算 0 残余等价）。

### 冻结约束冲突（已于恢复前置步骤闭合）
- **已闭合**：经负责人授权按 Cycle 5 独立评审方案 A 处置，主仓 `origin/main` 提交 `9841612` 已将 `src/vertical_spine_e2e_test.mbt:2611-2764` 解耦为空 `ComputationRegistry` 严格 `Unsupported` 校验并已合并入本分支，`B-02` 闭合、`R-02` 重退休；`check_q04_gates.mjs`（`9/9` 通过，`writeBoundary.violations=[]`）与全仓 `bash scripts/ci.sh` 均恢复绿灯，零越界修改 `src/computations/**` 以外文件。

### 当前里程碑已闭合缺陷历史（保留用于复现跟踪）
- **`D-C1-01`（`已闭合` · Cycle 2 复验通过）**：`多副本漂移` · `src/computations`——Cycle 1 的 4 类 `JoinTableLink` 过滤/方向前缀/混合谓词/`FilteredEntity` 目标+非同名连接表谓词复现及 `CountHandle` 重复实现已在 commit `4b89abd` 统一收口并复验通过。
- **`D-C1-02`（`已闭合` · Cycle 2 复验通过）**：`跨边界丢字段` · `src/computations`——`Int` 目标列上的 `Summation`/`WeightedSummation` 浮点累加、负数、删除、事务回滚与全量重算对账已在 commit `4b89abd` 闭合且在 SQLite & 真实 PG × `native` & `js` 复验通过。
- **`D-C2-01`（`已闭合` · Cycle 3 复验通过）**：`状态模型缺维度` · `src/computations`——`JoinTableLink` 视图对端加载需求（`needs_target`）与未加前缀同名字段归属（`prefer_target`）混淆已在 commit `a45c36d` 解耦修复，并在 SQLite & 真实 PG × `native` & `js` 经 6 项双库双后端回归及 `MergedEntity` / 对称自环 / `Null` 对端对抗探针复验通过。

## 根因与范围

1. **复现与结构性判断（`多副本漂移 · src/computations`）**：`D-C4-01` 与当前里程碑既有已闭合卡片 `D-C1-01` 具有相同 `机制·模块`（`多副本漂移 · src/computations`）。对其全部卡片复核表明：虽然 `D-C1-01` 收口了数值聚合（`Count`/`Summation`/`WeightedSummation`/`Average`）的 `JoinTableLink` 绑定与过滤，但跨实体 `JoinTableLink` 的事务内每边状态追踪仍耦合于数值专用函数，导致新建 `bool_agg.mbt` 时再次复制跨实体 `JoinTableLink` 增量分支并漏掉每边持久化前态。该问题在结构上，后续修复须在 `agg_common.mbt` 建立全部 6 个聚合算子共用的单一跨实体 `JoinTableLink` 每边状态追踪写者/推导位置，使 `bool_agg.mbt` 不再自行用已变更 DB 行拼接跨表旧状态。
2. **提请运行期复评依据（命中「何时复评」多项条件）**：
   - **立项假设被证伪且冻结约束直接互斥**：设计文档 §1 与 `R-02` 漏检根包 `src/vertical_spine_e2e_test.mbt:2597-2765`，导致 `REQ-01..07`、`REQ-10` 独占写边界（禁改 `src/*.mbt`）与 `M-01`/`M-02`/`REQ-10` 的 `bash scripts/ci.sh` 退出码 `0` 三者无法同时满足，必须由独立评审裁决冻结验收口径或写边界豁免/收口时机（同时评估 `M-03 Step 3.2` 合入 `main` 时如何让 `main` 上 `bash scripts/ci.sh` 退出码 `0`）。
   - **估算核对点触发与同类机制复现**：设计文档 §7 约定的估算核对点为 `M-01` 验收结束（预计 `cycle <= 3`，`C = 8`）；当前已达 `cycle = 4/8`、`M-01` 仍为 `开放` 且 `多副本漂移 · src/computations` 出现第 2 张卡片，独立评审应一并审定 `C` 的修正值与 `M-01` 结构性收口完成条件。

## 下一步要达成的结果

- **目标步**：`M-01 Step 1.2`（恢复执行，结构性闭合 `D-C4-01` 并完成 `M-01` 待审交付；完成后将 `M-01` 标为 **`待审`**，不标 `已完成`）。
- **要成立的不变量**：
  1. **结构性闭合 `D-C4-01`（`多副本漂移 · src/computations`）**：将跨实体 `JoinTableLink`（`needs_target_record == true`）的事务内每边持久化状态（`_RealDictionary_` 冒号命名空间 `__axiom_agg_item__`，随事务原子回滚、零全表扫描）与前后状态提取统一收口至 `agg_common.mbt` 单一权威写者与推导位置，彻底消除 `bool_agg.mbt` 中跨实体用已变更 DB 行拼接旧快照的副本路径；在单次 `Controller.dispatch` 事务内同时更新连接表字段与对端实体字段（含对端进出 `FilteredEntity` 视图、`Any AND`、`Every OR`、`Every AND`、`Every(not_empty=true)`、正向/反向/对称 `JoinTableLink`）时，`Every`/`Any` 终态与独立全新库从零全量重算 100% 等价，且 `ExecutionTrace` 严格维持短路增量与不可逆边界显式 `FullRecompute`/`FullRecomputeFallback`。
  2. **`M-01` 全部契约、全量 CI 与坏真值门禁全绿**：`Q04-C1-A1..A4`（含 `D-C4-01` 双库双后端回归及既有 `D-C1-01`/`D-C1-02`/`D-C2-01` 回归）在 SQLite + 隔离容器真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` + `--target js` 全部通过；完整 `bash scripts/ci.sh`、`check_q04_gates.mjs .`（`writeBoundary.violations == []`、`orphanDbsForWorktree == []`）与 `moon info --target native/js` 零 `.mbti` 跨端分歧全部退出码 `0`。
- **输入范围**：
  - 双数据库（SQLite + 真实 PG `127.0.0.1:55439`）× 双后端（`native` + `js`），覆盖 `D-C4-01` 全部单事务跨表双写场景（含 `Any AND`、`Every OR`、`Every AND`、`Every(not_empty=true)`、`FilteredEntity` 视图退出+连接表更新、反向 `TargetToSource` 与事务回滚），并做全新库全量重算对账。
- **判定标准与完成条件**：
  1. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 报告 `Q04-C1-A1..A4` `4/4 pass`（`q04ContractCellsPassing == 4`，`nativeOk == jsOk >= 1`，`unknownCount == 0`，`gatesExit == 0`）。
  2. 完整 `bash scripts/ci.sh` 退出码 `0`；`node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`；`moon info --target native ./src` 与 `moon info --target js ./src` 零 `.mbti` 分歧。
  3. 交验前对 `D-C4-01` 结构性修复完成先红后绿及生产代码坏真值对照并留存证据至 `docs/axiom-computations-full/evidence/cycle-6/`；将设计文档中 `M-01` 状态标为 **`待审`**；提交检查点并推送至 `origin axiom-computations-full`；覆盖填写本文末尾「工作者提案」并在 `retro.md` 追加记录。
- **下一圈可二元判定的预期**：
  1. **结构性闭合与待审预期 1**：`D-C4-01`（全部单事务 `link + target` 双写与视图退出场景）在 SQLite & 真实 PG × `native` & `js` 全部通过且 `agg_common.mbt` 单一权威每边状态被 `Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any` 全部 6 个算子复用；`Q04-C1-A1..A4` `4/4 pass`、`unknownCount == 0`、`M-01` 标为 `待审`。
  2. **全量门禁预期 2**：完整 `bash scripts/ci.sh`、`check_q04_gates.mjs .`（`writeBoundary.violations == []`、`orphanDbsForWorktree == []`）与 `moon info --target native/js` 零 `.mbti` 分歧全部退出码 `0`。
- **预计投入**：工作者 1 步预计活动墙钟 `10–15 min`；验收者 1 圈（`M-01` 待审完整复验 + 结构性修改第二路径验证）预计活动墙钟 `8–12 min`。

## 门禁

- **当前应红（待后续步达成）**：
  - 独立对抗场景：`D-C4-01` 单事务 `JoinTableLink` + 对端实体双写（本步修复后应绿）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`Q04-C1-T1/R1/D1` 属 `M-02`，整条契约退出码仍非 0；`Q04-C1-A1..A4` 须 `4/4 pass`）
- **本步完成应绿（`M-01` 标 `待审` 必跑全量）**：
  - `bash scripts/ci.sh`（退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（退出码 `0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零分歧
- **不得退化**：
  - `Q04-C1-A1..A4` 既有全部场景与仓库全部子包（含刚合入的 `src/activity`）测试保持 `failed == 0`
  - 独占写边界（仅 `src/computations/**` 与 `docs/axiom-computations-full/**`）与 `axiom_test_<wt_hash>_*` 零孤儿库

## 工作者提案

- **本步做了什么（`M-01 Step 1.2` 恢复执行 · 结构性闭合 `D-C4-01` 并交付 `M-01` 待审）**：
  1. **先红后绿复现 `D-C4-01`**：在修改生产代码前，于 `src/computations/bool_agg_contract_test.mbt` 新增 `[Q04-C1-A4] D-C4-01` 单事务跨实体双写回归套件（覆盖正向 `Any AND`、`Every OR (not_empty=false/true)`、`Every AND (not_empty=false/true)`、多边宿主 `Case 3B`、`FilteredEntity` 视图退出与重入（link-first 与 target-first 双向写序）、反向 `TargetToSource`、对称 `JoinTableLink`、`after_dispatch` 阶段事务回滚及回滚后二次双写验证，以及全新库全量重算预言机逐字段对账），在 SQLite & 真实 PG（`127.0.0.1:55439`）× `native` & `js` 上稳定复现失败（`expected Bool(false), got Bool(true)`，日志 `evidence/cycle-6/repro_d_c4_01_red_green.log`）。
  2. **结构性收口消除 `多副本漂移 · src/computations`**：
     - 在 `src/computations/agg_common.mbt` 建立全部 6 个聚合算子（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`）共用的统一每边事务持久化状态 `AggJoinItemState { present, matched, value }`（`_RealDictionary_` 冒号命名空间 `__axiom_agg_item__:<handle_id>:<host_id>:<link_id>`，随事务原子回滚、零表扫描），统一为单一权威 `compute_agg_full_summary`（全量扫描 + 持久化每边状态）、`compute_agg_incremental_step`（O(1) 增量推导 + 持久化每边状态读写）及 `plan_bool_agg_incremental`（含 `plan_agg_incremental` 补齐 `endpoints_changed` 保护）。
     - 在 `src/computations/bool_agg.mbt` 彻底删除 1,214 行重复的跨实体 `JoinTableLink` 全量/增量 DB 查询与旧快照拼接副本；`EveryHandle` 与 `AnyHandle` 仅保留纯布尔短路/不可逆真值表并完全委托 `agg_common.mbt` 单一权威引擎。全包 `src/computations/` 中 `AggRelationBinding::*`、`RelationLayout::JoinTable`、`__axiom_agg_item__`、`merge_link_and_target_record`、`fetch_join_links_*` 与聚合 DB 查询现仅存于唯一文件 `agg_common.mbt`。
  3. **结构性质机检固化与双轨自查**：
     - 在 `docs/axiom-computations-full/reference/check_q04_gates.mjs` 为 `src/computations` 固化 4 项结构性单权威机检规则（`SINGLE_AGG_BINDING_OWNER`、`SINGLE_JOIN_ITEM_STATE_OWNER`、`AGG_OPERATOR_DIRECT_DB_BYPASS`、`AGG_OPERATOR_MISSING_SHARED_ENGINE`），并在隔离临时副本完成 4 组第二路径负向注入资格化（`S-NEG-1..S-NEG-4` 全部返回非零退出码）及 2 组生产代码坏真值对照（`BAD-TRUTH-1` 破坏 `agg_common.mbt` 每边持久化状态、`BAD-TRUTH-2` 破坏 `Every` 不可逆转移，均在 `native` & `js` 同步变红，还原后 `36/36` 全绿；日志 `evidence/cycle-6/bad_truth_and_structural_gate_c6.log`）。
  4. **全量门禁与待审落盘**：`moon fmt --check`、跨后端 `moon info --target native/js` 零 `.mbti` 漂移与分歧、`check_q04_gates.mjs .`（`9/9` pass、`writeBoundary.violations=[]`、`orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`）、`check_q04_contracts.mjs . --contract 1`（`Q04-C1-A1..A4` `4/4 pass`，`nativeOk == jsOk`: `6, 6, 6, 6`）与全仓 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native 162/162`、`js 162/162`）全部退出码 `0`；已将设计文档 §6 中 `M-01` 标为 **`待审`**（代码检查点 `aaf1792`）。
- **实际投入**：活动墙钟约 `19 min`。
- **对照预期的完成情况**：
  - 预期 1（结构性闭合 `D-C4-01`、全部 6 个聚合算子复用 `agg_common.mbt` 单一权威每边状态、`Q04-C1-A1..A4` `4/4 pass`、`unknownCount == 0`、`M-01` 标 `待审`）：自测已全部达成（`native 36/36`、`js 36/36`，`Q04-C1-A1..A4` 均 `nativeOk=jsOk=6`，`unknownCount=0`，证据 `evidence/cycle-6/contracts_c1_c6.json`、`evidence/cycle-6/repro_d_c4_01_red_green.log`、`evidence/cycle-6/bad_truth_and_structural_gate_c6.log`）。
  - 预期 2（完整 `bash scripts/ci.sh`、`check_q04_gates.mjs .` 与 `moon info --target native/js` 零 `.mbti` 分歧全部退出码 `0`）：自测已全部达成（`CI_EXIT=0`、`gates 9/9`、`MBTI_NATIVE_CLEAN=OK`、`MBTI_JS_CLEAN=OK`，证据 `evidence/cycle-6/ci_and_checks_c6.log`、`evidence/cycle-6/gates_c6.json`）。
- **进度量的本步值及来源**：`q04-contract-cells-passing = 4`（来源：`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`，`evidence/cycle-6/contracts_c1_c6.json`，`Q04-C1-A1..A4` 4/4 pass，每单元 `nativeOk=6, jsOk=6, fail=0`；最终数字待独立验收者复跑确认）。
- **下一步提案及理由**：交由独立验收者执行 `M-01` 待审完整干净克隆复验与结构性修改第二路径验证；若验收通过，将 `M-01` 标为 `已完成`、退休 `R-03` 并推进 `next-step` 至 **`M-02 Step 2.1`**（实现 `Transform` `DataTrack`/`EventTrack`、`RealTime`、`RealDictionary`、`Custom` 并交付 `Q04-C1-T1/R1/D1` 与 `Q04-C2-T2`）。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及得到的回答**：无。
