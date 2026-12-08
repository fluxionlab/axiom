# Activity 多步交互工作流、Gateway 编排与工作流生成式模糊测试（Q-05）— 验收记录

> 每圈覆盖，保留四个常设段落与末尾「工作者提案」段。本版本由 **Cycle 1 独立验收者**（结论：**`接受`**，`M-01` 已标为 `已完成`，`R-03` 已退休，推进至 `M-02 Step 2.1`）写入。

## 未闭合缺陷

无（Cycle 1 独立验收在 commit `9be74ed` 干净克隆上复验 `M-01` 全部 4 项契约单元与 `G1..G7`、全量 `bash scripts/ci.sh` 全绿，零阻塞缺陷）。

## 根因与范围

- **Cycle 1 独立复验摘要**：
  - 验证对象：commit `9be74ed4813bf4b763f4b1dc75156235cc5454c8`（`src/activity/**` 代码检查点 `d820bdb` + 文档证据提交 `9be74ed`）的隔离干净克隆，基线 `origin/main` = `2a88bf4dbef9e4ee85428bcb06c5ef9296cfc939`。
  - 实测结果：`check_q05_gates.mjs` `7/7 passed`（退出码 `0`）；`check_q05_contracts.mjs --contract all` `passedCount = 4`（`Q05-C1-Z1` `1/1`、`Q05-C2-Z1` `2/2`、`Q05-C2-Z4` `2/2`、`Q05-C3-Z4` `passed`），`failedCount = 0`，`unknownCount = 11`，`runHealth.healthy = true`，`unknownTaggedTests = []`；双判定器 `--self-test-negative` 退出码均为 `0`；全量 `bash scripts/ci.sh` 退出码 `0`（`wasm-gc 10/10`、`native 118/118`、`js 118/118`）；`psql` 确认 `127.0.0.1:55439` 上 `axiom_test_*` 孤儿库为 `0`。
  - 预验收与对抗审查边界提示（均属 `M-02` 范围、不阻塞 `M-01`，已纳入下方 `M-02 Step 2.1` 输入范围与不变量）：
    1. `REQ-02` 跨层转移识别须同时覆盖：父层→子分支、子分支→父层交互、子分支→父层网关、以及兄弟分支 A→兄弟分支 B，均应准确归类为 `CrossLevelTransfer`（而非因编译顺序漏判为 `UnknownTransferEndpoint`）。
    2. `REQ-02`/`REQ-03` 当 `ParallelSplit` 作为根入口且其某分支直接连向 `ExclusiveSplit`（无前置交互提供 `InteractionContext`）或网关出现重复边/悬空/非良构配对时，必须有明确一致的编译期拒绝或语义收敛，不得在 `initial_state()` 静默产生 `None` 丢失分支。
    3. 非阻塞测试卫生提醒：`src/activity/activity_vertical_test.mbt` 中 `run_c2_z4_cas_contract` 残留了一段未使用的 `not_self_approver` 条件注册，可在后续顺手清理。

## 下一步要达成的结果

- **所属里程碑与步**：`M-02` — **Step 2.1**：编译期 fail-fast 非法拓扑拒绝矩阵 + 完整 `ActivityGroup`（`Any`/`Every`/`Race`/多级嵌套/group-as-root）+ 完整 `Gateway`（`ExclusiveSplit`/`ExclusiveJoin` 与 `ParallelSplit`/`ParallelJoin` 编排及混合嵌套），达成契约 1 `5/5` 全绿（同步推进退休 `R-02`）。
- **要成立的不变量**：
  1. **编译期 fail-fast 非法拓扑拒绝全集（`REQ-02`、`D-02`、`R-02`）**：`ActivityCall::compile` 与 `ActivityManager::new` 对全部非法定义均返回具名结构化 `ActivityError`（绝不静默编译或运行时卡死）：
     - 非法标识符（含冒号/空白等）、空活动（`EmptyActivity`）、重复活动名（`DuplicateActivityName`）、重复节点名（`DuplicateNodeName`）、重复交互名（跨层/同层 `DuplicateInteractionName`）、空 `ActivityGroup`（`EmptyGroup`）；
     - 未知转移端点（`UnknownTransferEndpoint`）与全部方向的跨层/穿透子组转移（父→子、子→父交互、子→父网关、兄弟分支间，均精确返回 `CrossLevelTransfer`）；
     - 非网关节点多出边（`MultipleOutgoingTransfers`）与非网关节点多入边（`InvalidGateway`）、有向环（含自环、二元环、多跳环、子组内环与网关环，返回 `CyclicGraph` 且含环路径）、入口/出口不唯一（`InvalidStartNodeCount` / `InvalidEndNodeCount`）、不可达/悬空节点（`UnreachableNode`）；
     - 全部非法网关拓扑（`InvalidGateway`）：`Unconfigured` 网关、`ExclusiveSplit` 入度不为 1 / 出度 `< 2` / 含 `Unconditional` 出边 / 超过 1 条 `DefaultBranch`、`ExclusiveJoin` 入度 `< 2` / 出度 `> 1`、`ParallelSplit` 入度 `> 1` / 出度 `< 2` / 含非 `Unconditional` 出边 / 缺少匹配 `ParallelJoin` / 分支收敛到不同 `ParallelJoin` / 分支间共享内部节点 / 外部边穿透进入并行区或 `ParallelJoin` / 作为根入口时分支首节点直接进入无上下文的 `ExclusiveSplit`、`ParallelJoin` 入度 `< 2` / 出度 `> 1` / 入边数与配对 `ParallelSplit` 出边数不等 / 悬空未配对或被多个 `ParallelSplit` 共享。
  2. **完整 `ActivityGroup` 语义与多级嵌套（`REQ-03`、`D-03`、`R-02`）**：
     - `Any`：单步分支完成即整组完成；多步分支首步完成后立即剪枝全部兄弟分支（兄弟分支不可再调），仅余活跃分支走完后组完成并推进后继；
     - `Every`：全部子分支（含多步与不等长分支）均完成后组才完成，任一分支完成后其余未完分支仍保持可用且互不干扰；
     - `Race`：任一子分支尾节点完成后组立即完成并推进后继，其余分支（无论是否已部分推进）立即失效不可再调；
     - 多级嵌套组（如 `Any` 内嵌 `Every`/`Race`、`Every` 内嵌 `Any`、`Race` 内嵌多步序列与子组）及 `Group` 作为活动根入口（`group-as-root`）的初始状态、`is_head_interaction`、`available_interactions`、规范化 JSON 往返与推进收敛完全一致。
  3. **完整 `Exclusive` 与 `Parallel` `Gateway` 编排与混合嵌套（`REQ-03`、`D-03`、`R-02`）**：
     - `ExclusiveSplit` 按声明顺序求值 `Predicate(@core.BoolExp)`（覆盖 `Eq`/`Ne`/`Gt`/`Gte`/`Lt`/`Lte`/`In`/`NotIn`/`Contains`/`StartsWith`/`EndsWith`/`IsNull`/`IsNotNull`/`And`/`Or`/`Not` 及 `payload.`/`metadata.`/`user_id` 键路径）与 `NamedGuard`，路由至首个命中的目标节点；无条件命中时回落至 `DefaultBranch`；既无命中又无 `DefaultBranch` 时报错 `NoMatchingGatewayBranch` 且状态不推进；支持级联 `ExclusiveSplit` 与 `ExclusiveJoin` 汇合（含汇合后继续后续步骤或汇合即终态）；
     - `ParallelSplit` 同步激活全部出边分支，`available_interactions` 精确包含全部未完成分支的当前交互；各分支独立推进至 `ParallelJoin` 停等，直至全部入边分支均到达 `ParallelJoin` 后一次性释放并推进至 `ParallelJoin` 后继（或终态）；
     - 支持嵌套 `ParallelSplit/ParallelJoin`、`Parallel` 内含 `ExclusiveSplit/ExclusiveJoin`、`Parallel` 内含 `ActivityGroup`（`Any`/`Every`/`Race`）以及 `ActivityGroup` 分支内含 `Exclusive`/`Parallel` `Gateway`；支持对损坏或漂移的 `Group`/`Parallel` 持久化状态精确报 `DefinitionDrift` / `CorruptedState`。
  4. **独占目录与零退化卫生（`REQ-09`）**：改动严格限于 `src/activity/**` 与 `docs/axiom-activity-workflows/**`；不新增 `computations` 依赖与 FFI；`moon fmt --check`、`moon info` 双目标零漂移、`moon check --deny-warn` 零警告、`check_q05_gates.mjs` `G1..G7` 全绿且 M-01 已有测试零退化。
- **输入范围**：
  - 覆盖全部 `ActivityError` 编译拒绝变体与网关拓扑反例矩阵（含跨层转移四方向与 `ParallelSplit` 根入口直连 `ExclusiveSplit` 等对抗构造）；
  - 覆盖 `Any`/`Every`/`Race` 单步/多步/不等长/多级嵌套/group-as-root 全部合法组合；
  - 覆盖 `ExclusiveSplit`/`ExclusiveJoin`（Predicate/NamedGuard/DefaultBranch/级联/无命中拒绝）与 `ParallelSplit`/`ParallelJoin`（2 路/3 路/嵌套并行/并行+条件/并行+组混合，含纯 `ActivityCall` 与经 `ActivityManager` + `Controller::dispatch` 端到端驱动验证）；
  - 全部新增契约测试在 `--target native` 与 `--target js` 双后端执行且测试数一致。
- **判定标准与完成条件**：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 1` 退出码 `0`（`Q05-C1-Z1`..`Q05-C1-Z5` **5/5 `passed`**，`failedCount == 0`，`unknownCount == 0`，`runHealth.healthy == true`，`unknownTaggedTests == []`）；
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 测得 `passedCount >= 8`（`Q05-C1-Z1..Z5` + `Q05-C2-Z1` + `Q05-C2-Z4` + `Q05-C3-Z4` 全部 `passed`，`failedCount == 0`，`runHealth.healthy == true`）；
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .` 退出码 `0`（`G1..G7` 7/7 `passed`）；
  - 交验收前对核心校验/状态转移至少做一次生产代码负向自查（破坏一条核心校验或 `Gateway`/`Group` 转移语义确认对应契约测试立即变红，还原后全绿）；
  - 在 `docs/axiom-activity-workflows/evidence/cycle-2/` 保存本步验收命令输出，留下检查点提交并推送 `origin axiom-activity-workflows`（本步为 `M-02` 第一步，`M-02` 保持 `开放`，待 Step 2.2 全部完成后再标 `待审`）。
- **下一圈可二元判定的预期（Cycle 2）**：
  1. **预期 1（契约 1 全绿）**：`check_q05_contracts.mjs . --contract 1` 退出码 `0`（`Q05-C1-Z1..Z5` 5/5 `passed`，`native`/`js` 测试数一致且 `runHealth.healthy == true`），总进度量从 `4` 推进至 `8`（`failedCount == 0`）。
  2. **预期 2（风险 `R-02` 退休）**：复杂嵌套 `Gateway`（`Exclusive`/`Parallel`）与 `ActivityGroup` 混编及全非法拓扑矩阵（含四方向跨层转移与非法并行配对）全部通过双后端验证，无未闭合阻塞缺陷，可退休 `R-02`。
  3. **预期 3（门禁零退化）**：`check_q05_gates.mjs .` 退出码 `0`（`G1..G7` 全绿，零 `.mbti` 漂移、零越界、零警告、PG 零孤儿库）且 M-01 已有单元（`Q05-C2-Z1`、`Q05-C2-Z4`）零退化。
- **预计投入**：工作者 `M-02 Step 2.1` 约 `15–20 分钟`；独立验收者 `Cycle 2` 约 `6–8 分钟`（Step 2.1 未标 `待审`，验收聚焦受影响契约 1 + 门禁与对抗审查）。

## 门禁

- **当前应红（M-02 Step 2.1 完成后应转绿的检查项）**：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 1`（当前 `1/5 passed`、`4 unknown` → 完成后 `5/5 passed`、退出码 `0`）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 中的 `Q05-C1-Z2`、`Q05-C1-Z3`、`Q05-C1-Z4`、`Q05-C1-Z5`（当前 `unknown` → 完成后全部 `passed`，总 `passedCount >= 8`）
- **不得退化的命令**：
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .`（退出码 `0`，`G1..G7` 7/7 `passed`）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 中的 `Q05-C1-Z1`、`Q05-C2-Z1`、`Q05-C2-Z4`、`Q05-C3-Z4` 与 `runHealth.healthy == true`
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs . --self-test-negative`（退出码 `0`，8/8 负向探针通过）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --self-test-negative`（退出码 `0`，8/8 探针通过）
  - `bash scripts/ci.sh`（退出码 `0`，全包 `wasm-gc`、`native`、`js` 零失败零警告零 `.mbti` 漂移）

## 工作者提案

- **本步做了什么（`M-02 Step 2.1`，代码检查点 `c9383dee6426b48f82e4e211a6747a19b56ce828`）**：
  1. **加固 `src/activity/graph.mbt` 编译期拓扑校验与两遍注册架构**：
     - 将 `ActivityCall::compile` 重构为三阶段编译：Pass 1 全树注册全部 `Interaction`/`Gateway`/`ActivityGroup` 节点（含 `Activity`/`Interaction`/`ActivityGroup`/`Gateway`/`Transfer`/`ActivityEvent` 标识符校验、空活动/空组/重复节点名/重复交互名校验与 `Unconfigured` 网关 fail-fast）；Pass 2 按层处理转移边，确保全部四方向跨层转移（父→子、子→父交互、子→父网关、兄弟分支正反向及跨表亲组）均精确返回 `CrossLevelTransfer` 而非 `UnknownTransferEndpoint`，并拦截非 `ExclusiveSplit` 条件/默认转移、重复 `(source, target)` 边与 `ParallelSplit -> ParallelJoin` 直接空分支；Pass 3 校验根入口可达无前置交互的 `ExclusiveSplit`（覆盖根 `ParallelSplit -> ExclusiveSplit`、根 `Group -> ParallelSplit -> ExclusiveSplit` 与多层嵌套并行根入口），杜绝 `initial_state()` 静默丢分支。
  2. **加固 `src/activity/state.mbt` 状态验证与表达式求值**：
     - `validate_seq_state` / `validate_node_state` 增补 `expected_seq_id` 归属校验、并行分支区域成员校验、`Any`/`Race` 活跃组非 `None` 子分支与无重复分支校验、以及活跃 `Group`/`Parallel` 全 `None` 损坏态拒绝（精确区分 `DefinitionDrift` 与 `CorruptedState`）；`eval_transfer_bool_exp` 补充字符串有序比较（`Gt`/`Gte`/`Lt`/`Lte`）。
  3. **清理 Cycle 1 提示的非阻塞测试卫生项**：
     - 移除 `src/activity/activity_vertical_test.mbt` 中 `run_c2_z4_cas_contract` 残留的未使用 `not_self_approver` 条件注册。
  4. **新增契约 1 全量双后端黑盒测试套件（`11` 个新测试，总计 `16/16`）**：
     - `src/activity/activity_compile_validation_test.mbt`（3 个 `[Q05-C1-Z2]` 测试）：全非法拓扑 fail-fast 拒绝矩阵（全声明类型非法标识符、空活动/空组、重复活动/节点/交互名、未知端点、六种跨层/跨兄弟/跨表亲转移、多出边/多入边、5 类有向环含环路径、起终点计数、`Unconfigured`/`Exclusive`/`Parallel` SESE 违规及根入口无上下文 `ExclusiveSplit`）。
     - `src/activity/activity_group_semantics_test.mbt`（4 个 `[Q05-C1-Z3]` 测试）：`Any` 单步完成与多步首步立即剪枝、`Every` 不等长任意交错全汇合、`Race` 部分推进下首支完成即胜出、多级嵌套（`Any`/`Every`/`Race` 互嵌）+ group-as-root 经 `ActivityManager` + `Controller::dispatch` 端到端闭环 + 组状态漂移/损坏校验。
     - `src/activity/activity_gateway_test.mbt`（4 个测试：2 个 `[Q05-C1-Z4]` + 2 个 `[Q05-C1-Z5]`）：`ExclusiveSplit` 全 `MatchOp` 算子/键路径/声明序优先/`NamedGuard`/`DefaultBranch` 位置无关回落/级联分叉/直达 `ExclusiveJoin` 旁路/终态 `ExclusiveJoin`/`NoMatchingGatewayBranch` 事务回滚；`ParallelSplit`/`ParallelJoin` 3 路不等长/终态汇合/根入口并行端到端/嵌套并行/`Parallel`+`Exclusive`+`Group` 双向混合嵌套及并行状态漂移/损坏校验。
  5. **生产代码负向自查（两项独立探针）**：
     - 探针 1：临时注释 `graph.mbt` 中 Pass 3 `check_no_contextless_exclusive_split` → `check_q05_contracts.mjs . --contract 1` 立即退出码 `1`，`Q05-C1-Z2` 在 `native` 与 `js` 同时变红（`passed: 2, failed: 1`）；还原后全绿。
     - 探针 2：临时移除 `state.mbt` 中 `ExclusiveSplit` 命中首个 `Predicate` 后的 `break` → `check_q05_contracts.mjs . --contract 1` 立即退出码 `1`，`Q05-C1-Z4` 在 `native` 与 `js` 同时变红（`passed: 1, failed: 1`）；还原后全绿。
- **实际投入**：约 `13 分钟`（低于预计 `15–20 分钟`）。
- **对照预期的完成情况**（本步为 `M-02` 第一步，`M-02` 保持 `开放`，最终由 Cycle 2 独立验收者判定）：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 1` → 退出码 `0`（`Q05-C1-Z1..Z5` **5/5 `passed`**，`failedCount = 0`，`unknownCount = 0`，`runHealth.healthy = true`，`native 16/16` / `js 16/16`；见 `evidence/cycle-2/contracts_c1.json`）。
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` → `passedCount = 8`（`Q05-C1-Z1..Z5` + `Q05-C2-Z1` + `Q05-C2-Z4` + `Q05-C3-Z4` 全绿，`failedCount = 0`，`unknownCount = 7`，`runHealth.healthy = true`；见 `evidence/cycle-2/contracts_all.json`）。
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .` → 退出码 `0`（`G1..G7` **7/7 `passed`**，零越界、零 `.mbti` 漂移、零警告、PG 零孤儿库；见 `evidence/cycle-2/gates.json`）。
- **进度量的本步值及来源**：`q05-contract-cells-passing(up) = 8`（来源：`docs/axiom-activity-workflows/evidence/cycle-2/contracts_all.json`，自 `4` 推进至 `8`）。
- **下一步提案及理由**：建议 Cycle 2 验收通过并退休 `R-02` 后，推进至 **`M-02 Step 2.2`**（补全事务准入拒绝与原子回滚全矩阵 `[Q05-C2-Z2]`、三大经典多角色业务工作流 SQLite + 真实 PG `[Q05-C2-Z3]`、以及真实 PostgreSQL 双连接多轮并发抢占 CAS & `SERIALIZABLE` 测试 `[Q05-C2-Z5]`，达成契约 2 `5/5`、退休 `R-04` 并标 `M-02` 为 `待审`）。
- **复评或换量提案**：无（进度量 `4 -> 8` 精确反映进度，所有决定 `D-01..D-05` 经实测成立）。
- **向主 agent 提过的问题及得到的回答**：无。
