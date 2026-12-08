# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

无未闭合阻塞缺陷。

### 当前里程碑已闭合缺陷历史（保留用于复现跟踪）
- **`D-C1-01`（`已闭合` · Cycle 2 复验通过）**：`多副本漂移` · `src/computations`——Cycle 1 的 4 类 `JoinTableLink` 过滤/方向前缀/混合谓词/`FilteredEntity` 目标+非同名连接表谓词复现及 `CountHandle` 重复实现已在 commit `4b89abd` 统一收口并复验通过。
- **`D-C1-02`（`已闭合` · Cycle 2 复验通过）**：`跨边界丢字段` · `src/computations`——`Int` 目标列上的 `Summation`/`WeightedSummation` 浮点累加、负数、删除、事务回滚与全量重算对账已在 commit `4b89abd` 闭合且在 SQLite & 真实 PG × `native` & `js` 复验通过。
- **`D-C2-01`（`已闭合` · Cycle 3 复验通过）**：`状态模型缺维度` · `src/computations`——`JoinTableLink` 视图对端加载需求（`needs_target`）与未加前缀同名字段归属（`prefer_target`）混淆已在 commit `a45c36d` 解耦修复，并在 SQLite & 真实 PG × `native` & `js` 经 6 项双库双后端回归及 `MergedEntity` / 对称自环 / `Null` 对端对抗探针复验通过。

## 根因与范围

本圈（Cycle 3）无新增实现缺陷或验证缺口；`M-01 Step 1.1` 全部既有阻塞缺陷（`D-C1-01`、`D-C1-02`、`D-C2-01`）已全部闭合且三者分属不同根因机制（`多副本漂移`、`跨边界丢字段`、`状态模型缺维度`），无同机制·同模块复现。`M-01 Step 1.1` 验收通过，接受工作者提案推进至 `M-01 Step 1.2`。

## 下一步要达成的结果

- **目标步**：`M-01 Step 1.2`（完成 `Every` 与 `Any`、`Q04-C1-A4`、清理过时 Q-01 `Average` `Unsupported` 占位断言、完成 `M-01` 生产代码坏真值自查并跑通全量 `bash scripts/ci.sh` 后将 `M-01` 标为 `待审`，以退休 `R-03`）。
- **要成立的不变量**：
  1. **`Every` 与 `Any` 语义及严格 `plan_incremental` 协议（`REQ-02`、`D-02`）**：
     - 完整支持 `Global` 与 `Property` 作用域（覆盖实体与关系宿主、`InlineFkChild`、`InlineFkHost`、`JoinTableLink`、对称关系与 `FilteredEntity`/`FilteredRelation`/`Merged*` 视图）、声明式 `match_exp` 与自定义回调谓词，复用 `agg_common.mbt` 共享关系绑定与方向/同名字段分类契约（杜绝多副本漂移）。
     - `Every` 精确区分 `not_empty = false`（空集为 `true`）与 `not_empty = true`（空集为 `false`）；`Any` 空集为 `false`。
     - **短路增量路径**（`ExecutionTrace.incremental_count` 递增且 `full_recompute_count` 不递增，且 `compute_incremental` 内严禁执行全表扫描）：
       - `Every`：新增 `false` 成员或 `true -> false` 更新直接短路置 `false`；新增 `true` 成员在 `not_empty = false` 或 `not_empty = true && last_value == true` 时保值；删除 `true` 成员在 `not_empty = false` 时保值；无关字段更新精确 `Skip`。
       - `Any`：新增 `true` 成员或 `false -> true` 更新直接短路置 `true`；新增 `false` / 删除 `false` / 同真值更新精确 `Skip` 或保值。
     - **不可逆边界显式退化全量重算**（显式返回 `IncrementalPlan::FullRecompute(...)` 或 `ComputationOutput::FullRecomputeFallback(...)`，使 `ExecutionTrace.full_recompute_count` 递增，严禁在 `compute_incremental` 内偷查全表冒充 `Incremental`）：
       - `Every`：删除 `false` 成员、`false -> true` 更新、`not_empty = true` 下删除 `true` 成员或 `last_value == false` 时新增 `true` 成员（区分空集转非空 vs 仍有其它 `false`）、以及 FK 改绑可能移出 `false` 或清空原宿主；
       - `Any`：删除 `true` 成员、`true -> false` 更新、以及 FK 改绑移出 `true` 成员。
     - 事务回滚时布尔派生结果完整回滚零漂移；增量调度终态与独立从零全量重算 100% 等价。
  2. **清理旧占位断言与 `M-01` 全量门禁收敛**：
     - 更新 `src/computations/computations_test.mbt` 中过时的 Q-01 `Average` 返回 `Unsupported` 占位断言（改测尚未实现的 Q-04 算子如 `RealTime`/`ScopedSequence` 或保持其原测试意图覆盖未实现算子错误），使全部已有及新增测试 100% 真实反映当前算子注册表状态。
     - 严格遵守独占写目录边界（仅修改 `src/computations/**` 与 `docs/axiom-computations-full/**`）、`.mbti` 跨 `native`/`js` 零分歧、`moon fmt --check`、`moon check --deny-warn` 双后端零警告、零 `axiom_test_*` 孤儿库，且全量 `bash scripts/ci.sh` 通过。
- **输入范围**：
  - 双数据库（SQLite + 隔离容器真实 PostgreSQL `127.0.0.1:55439`）× 双后端（`--target native` + `--target js`）。
  - 覆盖 `Global` 与 `Property`（`InlineFkChild` 含 FK 改绑、`InlineFkHost`、`JoinTableLink` 含正向/反向/对端视图与同名字段）、`Every(not_empty=false)`、`Every(not_empty=true)`、`Any`、声明式 3VL `match_exp`（含 `NULL` 比较）、自定义回调谓词、短路增量与全部不可逆边界退化、事务回滚及预填充库 `compute_full` 对账。
- **判定标准与完成条件**：
  1. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 报告 `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3`、`Q04-C1-A4` 四项全部 `pass`（`q04ContractCellsPassing == 4`，`nativeOk == jsOk >= 1`，`nativeFail == 0`，`jsFail == 0`，`unknownCount == 0`，`gatesExit == 0`）。
  2. 全量门禁 `bash scripts/ci.sh` 退出码 `0`；`node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`（`writeBoundary.violations == []`、`orphanDbsForWorktree == []`）；`moon info --target native ./src` 与 `moon info --target js ./src` 零 `.mbti` 分歧且仅 `src/computations/pkg.generated.mbti` 存在预期增量。
  3. 交验前完成 `M-01` 生产代码坏真值注入自查（覆盖 `Every`/`Any` 短路或退化边界坏真值在 `native` & `js` 变红、还原后全绿）并留存日志至 `docs/axiom-computations-full/evidence/cycle-4/`；将设计文档中 `M-01` 状态标为 `待审`（不标 `已完成`）；提交检查点并推送至 `origin axiom-computations-full`；填写本文末尾「工作者提案」并在 `retro.md` 追加记录。
- **下一圈可二元判定的预期**：
  1. **推进预期 1**：`Q04-C1-A1..A4` 在 `check_q04_contracts.mjs . --contract 1` 中 `4/4` 全部 `pass`（`q04ContractCellsPassing: 3 -> 4`，`nativeOk == jsOk >= 1`，`unknownCount == 0`），覆盖 SQLite 与真实 PG、`ExecutionTrace` 短路增量与不可逆 `FullRecompute` 显式断言，且 `M-01` 标为 `待审` 并附 `M-01` 生产代码坏真值自查日志。
  2. **门禁预期 2**：全量 `bash scripts/ci.sh`、`check_q04_gates.mjs .`（`8/8` exit 0、`writeBoundary.violations == []`、`orphanDbsForWorktree == []`）与 `moon info --target native/js` 零 `.mbti` 跨端分歧全部退出码 `0`。
- **预计投入**：工作者 1 步预计活动墙钟 `15–22 min`；验收者 1 圈（`M-01` 待审全量复验含 `bash scripts/ci.sh` 与对抗审查）预计活动墙钟 `8–12 min`。

## 门禁

- **当前应红（待后续步达成）**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`Q04-C1-T1/R1/D1` 属 `M-02`，整条契约退出码仍非 0；但 `Q04-C1-A1..A4` 须 `4/4` 全为 `pass`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`
- **本步完成应绿（`M-01` 标 `待审` 必跑全量）**：
  - `bash scripts/ci.sh`（退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（退出码 `0`）
  - `moon fmt --check ./src`
  - `moon check --deny-warn --target native ./src`
  - `moon check --deny-warn --target js ./src`
  - `moon info --target native ./src && moon info --target js ./src`（零跨后端 `.mbti` 分歧）
- **不得退化**：
  - `Q04-C1-A1/A2/A3` 既有全部场景（含 `D-C1-01`、`D-C1-02`、`D-C2-01` 回归）与仓库其它子包全部测试保持 `failed == 0`
  - 独占写边界（仅 `src/computations/**` 与 `docs/axiom-computations-full/**`）与 `axiom_test_<wt_hash>_*` 零孤儿库

## 工作者提案

- **本步完成了什么**（检查点提交 `0094728`，已推送至 `origin axiom-computations-full`）：
  1. 在 `src/computations/bool_agg.mbt` 中实现统一布尔聚合核心引擎（`BoolAggMode::Every(not_empty~)` / `BoolAggMode::Any`、`apply_bool_transition`、`plan_bool_agg_incremental`、`compute_bool_agg_full`、`compute_bool_agg_incremental`）及 `EveryHandle` / `AnyHandle`，完整复用 `agg_common.mbt` 的单一权威关系绑定、方向/同名字段分类（`D-C1-01` / `D-C2-01`）、过滤分析与目标解析：
     - 严格区分 `Every(not_empty=false)`（空集 `true`）与 `Every(not_empty=true)`（空集 `false`）及 `Any`（空集 `false`）；
     - 短路增量零表扫描：`Every` 新增 `false` / `true->false` 直接短路置 `false`，新增 `true`（`not_empty=false` 或 `not_empty=true && last==true`）与删除 `true`（`not_empty=false`）保值；`Any` 新增 `true` / `false->true` 短路置 `true`，新增 `false` / 删除 `false` / 同真值更新精确 `Skip`；
     - 不可逆边界显式返回 `IncrementalPlan::FullRecompute(...)` 或 `ComputationOutput::FullRecomputeFallback(...)`：`Every` 删除 `false`、`false->true` 更新、`not_empty=true` 删除 `true` 或 `last==false` 新增 `true`、FK 改绑移出 `false` 或清空 `not_empty` 宿主；`Any` 删除 `true`、`true->false` 更新、FK 改绑移出 `true`。
  2. 在 `src/computations/trace_and_callbacks.mbt` 新增 `BoolPredicateFn` 与 `register_every_predicate` / `register_any_predicate`；在 `src/computations/computations.mbt` 注册 `"Every"` 与 `"Any"` 工厂；更新 `src/computations/computations_test.mbt` 的 strict registry 断言覆盖 `Average` + `Every` + `Any`（`RealTime` 保留为 M-02 未实现 `Unsupported` 检查）；通过 `moon info && moon fmt` 更新 `src/computations/pkg.generated.mbti`（跨 `native`/`js` 零分歧，仅 `src/computations/pkg.generated.mbti` 变更）。
  3. 在 `src/computations/bool_agg_contract_test.mbt` 新增 4 项双库（SQLite + 隔离容器真实 PostgreSQL `127.0.0.1:55439`）× 双后端（`native` + `js`）`[Q04-C1-A4]` 契约测试，覆盖 `Global`、`InlineFkChild`（含 FK 改绑/附着/解绑）、`InlineFkHost`、关系宿主 `Property`、`JoinTableLink`（纯链接/正向 `target.*`/反向 `source.*`/混合/嵌套 `target.cat.active`/对称自环/`D-C2-01` 视图同名字段碰撞）、`FilteredEntity`/`FilteredRelation`/`MergedEntity`、3VL `NULL`、自定义回调及未注册 fail-fast、事务回滚、3 级聚合套聚合（`Summation -> Every -> Any`）、`ExecutionTrace` 与 `plan_incremental` 显式断言及全新库全量重算预言机对账。
  4. 完成 `M-01` 生产代码坏真值注入自查（`evidence/cycle-4/bad_truth_m01.log`）：`BAD-TRUTH-1`（抑制 `Every(not_empty)` `last==false` 退化）与 `BAD-TRUTH-2`（`Any Delete(true)` 静默 `Skip`）在 `native` 与 `js` 均立即导致 4/4 `[Q04-C1-A4]` 测试失败，还原后 `34/34` 全绿。
- **实际投入**：活动墙钟约 `22 min`（在预计 `15–22 min` 范围内）。
- **对照预期的完成情况**：
  - **推进预期 1（部分命中，未标 `待审`）**：`Q04-C1-A1..A4` 在 `check_q04_contracts.mjs . --contract 1` 中 `4/4` 全部 `pass`（`q04ContractCellsPassing: 3 -> 4`，`nativeOk == jsOk`: `6, 6, 6, 4`，`native 34/34`、`js 34/34`，`unknownCount = 0`，`gatesExit = 0`，证据 `evidence/cycle-4/contracts_c1.json`），`M-01` 坏真值自查已留证（`evidence/cycle-4/bad_truth_m01.log`）。因下述全仓 `bash scripts/ci.sh` 冻结约束冲突，按协议保持 `M-01` 为 `开放`（未标 `待审`）。
  - **门禁预期 2（结构/接口门禁全绿，全仓 `bash scripts/ci.sh` 在根包既有 Q-01 占位测试遇阻塞）**：
    - `check_q04_gates.mjs .`：**`8/8` 退出码 `0`**（`writeBoundary.violations = []`、`orphanDbsForWorktree = []`，证据 `evidence/cycle-4/gates.json`）；
    - `bash scripts/ci.sh` 阶段 `[0/6]..[4/6]`（`ensure-deps`、`moon fmt --check`、`moon info` 跨 `native`/`js` `.mbti` 零分歧、`moon check --deny-warn` 双后端、`src/core` `wasm-gc 10/10`）全部通过；
    - 阶段 `[5/6]` (`native`) 与 `[6/6]` (`js`) 均实测 **`134/135` 通过，唯一失败为根包 `src/vertical_spine_e2e_test.mbt:2597`**（第 2728 行失败，证据 `evidence/cycle-4/ci.log`、`evidence/cycle-4/js_all_test.log`）。
- **进度量的本步值及来源**：`q04-contract-cells-passing = 4`（来源：`docs/axiom-computations-full/evidence/cycle-4/contracts_c1.json`，`Q04-C1-A1..A4` `4/4 pass`、`unknownCount = 0`）。
- **发现的冻结假设证伪与阻塞（提请独立复评 / 主 agent 裁决）**：
  - **被证伪的设计假设**：设计文档第 1 节与 `R-02`（第 21、150 行）声明「全仓仅 `src/computations/computations_test.mbt:74` 存在旧 Q-01 `Average` `Unsupported` 占位断言，其它子包零引用」。实测全仓运行 `bash scripts/ci.sh` 证实，根包 `src/vertical_spine_e2e_test.mbt:2597-2765`（提交 `439ed55`，Q-01 遗留）显式断言：
    1. 第 2612–2729 行：`reserved_specs` 中的**全部 10 个 Q-04 算子**（`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`、`Transform`、`RealTime`、`ScopedSequence`、`RealDictionary`、`Custom`）在 `@computations.build_computation_handle` 必须抛出 `RuntimeError::Unsupported`；
    2. 第 2731–2763 行：`Controller::build_source_map(strict=true)` 遇到 `Summation` 必须抛出 `RuntimeError::Unsupported`。
  - **冻结约束直接互斥**：`REQ-10` 与 `check_q04_gates.mjs`（`git:write-boundary`）严格禁止修改根包 `src/vertical_spine_e2e_test.mbt`，而 `M-01` 标 `待审` 与 `REQ-10` 要求全量 `bash scripts/ci.sh` 退出码 `0`（同时 `REQ-01..07` 要求上述 10 个算子正式可用而非返回 `Unsupported`）。两条冻结约束在当前规则下无法同时满足；工作者严格遵守独占写边界，未改动 `src/vertical_spine_e2e_test.mbt`。
- **下一步提案及复评提案**：
  - **提请运行期复评**（触发条件：「方案/假设被证伪」与「需调整冻结的验收口径或写边界豁免」），明确裁决以下二选一：
    1. **选项 A（保持并行期严格独占写边界，调整 `M-01`/`M-02` 分支门禁口径，并在 `M-03 Step 3.2` 合入 `main` 时串行收口 `src/vertical_spine_e2e_test.mbt`）**：在 `M-01`/`M-02` 分支验收阶段，对根包历史占位测试 `src/vertical_spine_e2e_test.mbt:2597` 的失败按范围外已知冲突处理（核验除该单测外全仓 `134/135` 全部子包 `core`/`driver`/`storage`/`runtime`/`computations` 及根包其余测试在 `native`/`js` 100% 通过），并授权在最终合入 `main` 阶段（`M-03 Step 3.2`）统一更新 `src/vertical_spine_e2e_test.mbt`（或确认是否应由主仓预先提交清理 PR 再 `git merge origin/main`）；
    2. **选项 B（显式豁免单文件 `src/vertical_spine_e2e_test.mbt`）**：仅若确认与并行 `Q-05`/`Q-06` 零写冲突且允许修订 `check_q04_gates.mjs` 白名单，允许更新 `src/vertical_spine_e2e_test.mbt:2612-2764` 移除已被 Q-04 实现的算子 `Unsupported` 占位断言，使 `bash scripts/ci.sh` 立即退出码 `0`。
  - 若复评/验收采纳选项 A 且对 `Every`/`Any` 独立复验无阻塞缺陷，即可将 `M-01` 标为 `已完成` 并推进至 `M-02 Step 2.1`。
- **向主 agent 提过的问题及得到的回答**：
  - 尝试经 `send_message` 向主 agent（`e366a573-64f6-40b9-ae42-4dec5474db70` 与 `parent`）实时请示上述冻结约束冲突，但工具返回 `recipient not found`（当前执行环境不支持子 agent 向主 agent 同步等待回答）。按「对话边界」降级规范，已将完整问题、实证与选项写入本提案与 `retro.md`，并结束本步交回主 agent 与独立验收/复评裁决。
