# Activity 多步交互工作流、Gateway 编排与工作流生成式模糊测试（Q-05）— 验收记录

> 每圈覆盖，保留四个常设段落与末尾「工作者提案」段。本初始版本由首次立项独立评审（Design d1 `通过`）写入，作为 M-01 Step 1.1 的唯一展开依据。

## 未闭合缺陷

无（首次立项刚通过，尚未进入实现圈）。

## 根因与范围

无（首次立项刚通过，尚未进入实现圈）。

## 下一步要达成的结果

- **所属里程碑与步**：`M-01` — **Step 1.1**：端到端竖切片（Arena 基础声明/编译 → `ActivityManager` → `Controller::dispatch` → SQLite/PG 持久化、CAS 与幂等重放 + `G1..G7` 门禁）。
- **要成立的不变量**：
  1. **零环 Arena 与纯声明隔离（`REQ-01`、`REQ-09`、`D-01`）**：`src/activity/` 下全部声明构造器（`Activity`、`ActivityGroup`、`Gateway`、`Transfer`、`ActivityEvent`）不可变且无全局可变注册表；编译产物 `ActivityCall` 以 Arena 数组下标（`NodeId(Int32)` / `SeqId(Int32)` / `TransferId(Int32)`）表达图边，无任何双向指针或 `Ref[...]` 引用环；`src/activity/moon.pkg` 严禁依赖 `fluxionlab/axiom/computations` 及更上层包，且无 FFI 泄漏。
  2. **零侵占事务持久化与事件绑定（`REQ-04`、`D-03`、`D-04`、`R-03`）**：不修改 `src/activity/**` 与 `docs/axiom-activity-workflows/**` 之外的任何仓库文件；`ActivityManager` 产出 `_Activity_`（含规范化 JSON `state` 与整型 `stateVersion`）、`_InteractionEvent_`、`activityInteraction`（`1:n`）及 `<activityName>:<interactionName>` 命名空间 `EventSource`/`Interaction`（生成的准入 `Condition.name` 为合法无冒号标识符），在单次 `Controller::dispatch` 事务内完成基础线性与基础 `Any` 工作流推进、`_InteractionEvent_` 唯一绑定至 `activityInteraction`（验证并退休 `R-03`）、`after_dispatch` 返回 `activityId`/`nextState`/`stateVersion`/`completed`，且持久化 `state` 回读始终经 `@json.parse` 结构化解析以跨 SQLite `TEXT` 与 PostgreSQL `JSONB` 一致；已完成步骤携带相同幂等键重放命中幂等结果而不误报 `ActivityStateError`。
  3. **CAS 版本单调性与原子回滚（`REQ-06` 单步部分、`D-04`、`D-05`）**：每次成功推进经 `ActionWriteContext::atomic_compare_and_set` 将 `_Activity_.stateVersion` 原子递增 `+1`；陈旧版本号触发 CAS 返回 `false` 时，返回可经 `classify_runtime_error` 精确解码为 `ActivityStateError::ConcurrentModification` 的错误，并原子回滚当次业务实体与 `_InteractionEvent_` 写入。
  4. **独占目录与双后端双库卫生（`REQ-09`）**：全部改动严格落在 `src/activity/**` 与 `docs/axiom-activity-workflows/**`；`moon fmt --check`、`moon info`（`native`/`js` `.mbti` 零漂移）、`moon check --deny-warn`（`native`/`js`）、`src/core` `wasm-gc` 与本 worktree PostgreSQL（`127.0.0.1:55439`）零 `axiom_test_<wt_hash>_*` 孤儿库残留全部通过。
- **输入范围**：
  - 基础线性多步工作流与基础 `Any` 分支工作流；
  - 覆盖 SQLite 与真实隔离 PostgreSQL（`127.0.0.1:55439`，隔离库前缀 `axiom_test_<wt_hash>_<seq>`），以及 `--target native` 与 `--target js` 双后端；
  - 涵盖正常推进、幂等重放、基础准入拒绝与陈旧版本 CAS 回滚。
- **判定标准与完成条件**：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 中 `Q05-C1-Z1`、`Q05-C2-Z1`、`Q05-C2-Z4`、`Q05-C3-Z4` 全部为 `passed`（双目标测试数一致且均 `>= 1`），`runHealth.healthy == true`，`unknownTaggedTests == []`；
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .` 返回退出码 `0`（`G1..G7` 全部 `passed`，`failedCount == 0`，`unknownCount == 0`）；
  - 全量 `bash scripts/ci.sh` 返回退出码 `0`；
  - 在 `evidence/cycle-1/` 保存本步验收命令输出，并在 `axiom-activity-workflows` 分支留下检查点提交（标 `M-01` 为 `待审` 时满足以上全部条件）。
- **下一圈可二元判定的预期（Cycle 1）**：
  1. **预期 1（进度推进）**：`check_q05_contracts.mjs . --contract all` 测得 `passedCount >= 4`（至少 `Q05-C1-Z1`、`Q05-C2-Z1`、`Q05-C2-Z4`、`Q05-C3-Z4` 均为 `passed`）且 `runHealth.healthy == true`，进度量从 `0` 推进至 `4`。
  2. **预期 2（风险退休）**：`R-03`（事务内 `interaction_name = scoped_name AND activity IS NULL` 事件唯一绑定与 `activityInteraction` 关联在 SQLite 与真实 PG 双库双后端的行为）经真实竖切测试验证通过，无未闭合阻塞缺陷。
  3. **预期 3（门禁卫生）**：`check_q05_gates.mjs .`（`G1..G7` 全绿）与全量 `bash scripts/ci.sh` 均以退出码 `0` 通过，且 `src/activity/pkg.generated.mbti` 双目标零漂移、PG 零孤儿库。
- **预计投入**：工作者 Step 1.1 约 `20–25 分钟`（参考 Q-03 新功能步均值 `22.3 min/步`）；验收者 Cycle 1 约 `8–10 分钟`（参考 Q-03 均值 `8.3 min/圈`）。

## 门禁

- **当前应红（M-01 Step 1.1 完成后应转绿的检查项）**：
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .`（当前 `G2` 因 `src/activity/` 尚未建立为 `unknown` → 完成后 `G1..G7` 全部 `passed`、退出码 `0`）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 中的 `Q05-C1-Z1`、`Q05-C2-Z1`、`Q05-C2-Z4`、`Q05-C3-Z4` 与 `runHealth.healthy`（当前 `0 passed`、`runHealth.healthy == false` → 完成后上述 4 单元全部 `passed` 且 `runHealth.healthy == true`；其余 11 个 M-02/M-03 单元允许仍为 `unknown`）
- **不得退化的命令**：
  - `bash scripts/ci.sh`（退出码 `0`，`wasm-gc`、`native`、`js` 零失败零警告零 `.mbti` 漂移）
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs . --self-test-negative`（退出码 `0`，8/8 负向探针通过）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --self-test-negative`（退出码 `0`，8/8 探针通过）

## 工作者提案

- **本步完成内容（M-01 Step 1.1，已标 `M-01` 为 `待审`）**：
  1. 新建独占子包 `src/activity/moon.pkg`（仅依赖 `core`、`driver`、`storage`、`runtime`、`json`，测试附加 `async`，零 `computations` 依赖、零 FFI）并生成零漂移公共接口 `src/activity/pkg.generated.mbti`。
  2. 实现 `src/activity/errors.mbt`（`ActivityError` 编译期错误、`ActivityStateError` 运行期错误、机器可读 `[AXIOM_ACTIVITY:<Variant>]` 编解码与 `classify_runtime_error` 双入口分类器）与 `src/activity/types.mbt`（纯不可变 `Activity`、`ActivityGroup`、`Gateway`、`Transfer`、`ActivityEvent` 及 `NodeId`/`SeqId`/`TransferId` Arena 索引）。
  3. 实现 `src/activity/graph.mbt`（无环 Arena `ActivityCall::compile`、DFS 判环、起终点唯一性、跨层转移与网关度/并行配对校验）与 `src/activity/state.mbt`（无父指针 `ActivityStateData`、确定性规范化 JSON 序列化、`@json.parse` 结构化回读兼容 SQLite `TEXT` / PG `JSONB`、漂移校验及纯函数 `advance_state`）。
  4. 实现 `src/activity/manager.mbt`（`ActivityManager` 自动生成 `_Activity_`、`_InteractionEvent_`、`activityInteraction` (`1:n`) 与 `<activityName>:<interactionName>` 命名空间 `EventSource`/`Interaction`、合法无冒号 `Condition.name`、零侵占 `bind_controller` 事务准入/动作重查/唯一事件绑定/用户步动作/`atomic_compare_and_set` 递增 `stateVersion`/`after_dispatch` 输出及幂等重放转发、`ActivityManager::dispatch` 便捷封装与 `find_activity_events_in_condition`）。
  5. 交付黑盒竖切测试 `src/activity/activity_vertical_test.mbt`（5 个测试覆盖 `[Q05-C1-Z1]`、`[Q05-C2-Z1]`、`[Q05-C2-Z4]`，同时在 SQLite 与真实隔离 PostgreSQL `127.0.0.1:55439`、双后端 `--target native` 与 `--target js` 运行，包含跨步 `userRef` 守卫、多步 `BusinessTransactionScope` 事件唯一绑定验证 `R-03`、幂等重放与陈旧版本 CAS 回滚）。
  6. 预验收自查：在 `src/activity/manager.mbt` 注入 CAS 失灵变异（跳过 `!cas_won` 检查），`moon test --target native ./src/activity` 立即在 SQLite 与 PG 两个 `[Q05-C2-Z4]` 用例变红（`failed: 2`）；还原后 5/5 全绿。
- **检查点提交**：
  - 代码检查点：`d820bdb615373603a4715d34cf31a488e13c61a9`（`src/activity/**`，含 `pkg.generated.mbti`）；后续附 docs/evidence 提交并推送至 `origin axiom-activity-workflows`。
- **实际投入**：约 18 分钟（在预计 `20–25 分钟` 内完成）。
- **对照预期的完成情况**：
  - 预期 1（进度推进）：`check_q05_contracts.mjs . --contract all` 实测 `passedCount = 4`（`Q05-C1-Z1` `1/1`、`Q05-C2-Z1` `2/2`、`Q05-C2-Z4` `2/2`、`Q05-C3-Z4` `passed`），`failedCount = 0`，`runHealth.healthy = true`，`unknownTaggedTests = []`（`evidence/cycle-1/contracts.json`）。
  - 预期 2（风险退休 `R-03`）：SQLite 与真实 PG 双库双后端在单步 `Controller::dispatch` 与多步 `BusinessTransactionScope` 下均通过 `interaction_name = scoped_name AND activity IS NULL` 严格唯一绑定（`unbound.length() == 1`）且事后零未绑定事件残留。
  - 预期 3（门禁卫生）：`check_q05_gates.mjs .` 返回 `0`（`G1..G7` 7/7 `passed`，零越界、零静态违规、`.mbti` 双目标零漂移、`axiom_test_7cee2017_*` 孤儿库为 `0`，`evidence/cycle-1/gates.json`）；全量 `bash scripts/ci.sh` 返回 `0`（`wasm-gc 10/10`、`native 118/118`、`js 118/118`，`evidence/cycle-1/ci.log`）；双判定器 `--self-test-negative` 保持 `0` 退出码。
- **进度量本步值及来源**：`q05-contract-cells-passing = 4`（来源：`docs/axiom-activity-workflows/evidence/cycle-1/contracts.json`，待验收者独立复跑记账）。
- **下一步提案及理由**：建议验收者独立核验 M-01（退休 `R-03`，将 `M-01` 标为 `已完成`）后，按圈计划进入 **`M-02 Step 2.1`**（补全编译期 fail-fast 非法拓扑拒绝矩阵 `[Q05-C1-Z2]`、完整 `ActivityGroup` `Any`/`Every`/`Race`/嵌套/group-as-root `[Q05-C1-Z3]` 与完整 `Exclusive`/`Parallel` `Gateway` 编排 `[Q05-C1-Z4]`、`[Q05-C1-Z5]`，达成契约 1 `5/5`）。由于 `graph.mbt` 与 `state.mbt` 已在 Step 1.1 搭好完整骨架，Step 2.1 可聚焦于全矩阵对抗用例与边界收紧（预计 15–20 分钟）。
- **复评或换量提案**：无（进度量与计划均健康，无决定被证伪）。
- **向主 agent 提过的问题及得到的回答**：无。
