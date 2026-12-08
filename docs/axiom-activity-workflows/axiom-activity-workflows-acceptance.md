# Activity 多步交互工作流、Gateway 编排与工作流生成式模糊测试（Q-05）— 验收记录

> 每圈覆盖，保留四个常设段落与末尾「工作者提案」段。本版本由 **Cycle 2 独立验收者**（结论：**`接受`**，`R-02` 已标为 `已退休`，`M-02` 保持 `开放` 并推进至 `M-02 Step 2.2`）写入。

## 未闭合缺陷

无（Cycle 2 独立验收在 commit `1f260ad` 干净克隆上复验契约 1 全部 5 项单元、`check_q05_contracts.mjs --contract all` 与 `check_q05_gates.mjs` `G1..G7` 全绿，零阻塞缺陷）。

## 根因与范围

- **Cycle 2 独立复验摘要**：
  - 验证对象：commit `1f260ad7e4997c4e2e788fea2c42604a07765f3d`（含代码检查点 `c9383dee6426b48f82e4e211a6747a19b56ce828`）的隔离干净克隆（`origin/main` = `2a88bf4dbef9e4ee85428bcb06c5ef9296cfc939`）。
  - 实测结果：
    - `check_q05_gates.mjs .` → 退出码 `0`（`G1..G7` **7/7 `passed`**，越界改动 `[]`，`src/activity/` 10 文件静态卫生 0 违规，`moon fmt` 零漂移，`moon info` native/js 零漂移，`moon check --deny-warn` native/js 零警告，`src/core` `wasm-gc` 通过，PG 隔离库孤儿数为 `0`）。
    - `check_q05_contracts.mjs . --contract 1` → 退出码 `0`（`Q05-C1-Z1` `1/1`、`Q05-C1-Z2` `3/3`、`Q05-C1-Z3` `4/4`、`Q05-C1-Z4` `2/2`、`Q05-C1-Z5` `2/2` **5/5 `passed`**，`failedCount = 0`，`unknownCount = 0`，`runHealth.healthy = true`，`native 16/16` / `js 16/16` 一致，`unknownTaggedTests = []`）。
    - `check_q05_contracts.mjs . --contract all` → `passedCount = 8`（`Q05-C1-Z1..Z5` + `Q05-C2-Z1` `2/2` + `Q05-C2-Z4` `2/2` + `Q05-C3-Z4` `passed`），`failedCount = 0`，`unknownCount = 7`，`runHealth.healthy = true`；M-01 已有单元零退化。
    - 双判定器 `--self-test-negative` → 退出码均为 `0`（8/8 + 8/8 探针全部通过）。
    - 清理临时克隆后 `psql` 确认 `127.0.0.1:55439` 上 `axiom_test_*` 孤儿库为 `0`。
  - 对抗审查核验：
    - 逐行审查 `src/activity/graph.mbt` 三阶段编译（全树节点注册 → 同层转移/SESE 并行配对与外部穿透检查 → 根入口无上下文 `ExclusiveSplit` 检查）与 `src/activity/state.mbt` 纯函数状态推进与 `validate_state`（含嵌套 `Group` 内部进度不误触发外层 `onChange` 对照 `/Users/camus/Work/interqat/interaqt/src/builtins/interaction/activity/ActivityCall.ts:104-113,477-521` 一致性、`Parallel` 嵌套/旁路/`ExclusiveJoin` 终态收敛及 `DefinitionDrift`/`CorruptedState` 区分），未发现漏检或语义偏差；风险 `R-02` 正式退休（`risks: 2/5 -> 3/5`）。

## 下一步要达成的结果

- **所属里程碑与步**：`M-02` — **Step 2.2**：补全事务准入拒绝与原子回滚全矩阵（`[Q05-C2-Z2]`）、三大经典多角色业务工作流在 SQLite 与真实 PostgreSQL 上端到端验证（`[Q05-C2-Z3]`）、以及真实 PostgreSQL 双连接多轮并发抢占 CAS & `SERIALIZABLE` 收敛测试（`[Q05-C2-Z5]`），达成契约 2 `5/5` 全绿、推进退休 `R-04` 并标 `M-02` 为 `待审`。
- **要成立的不变量**：
  1. **事务准入拒绝与原子回滚全矩阵（`REQ-05`、`D-04`、`D-05`）**：以下全部非法调用经 `Controller::dispatch` 与 `ActivityManager::dispatch` 双入口均在事务准入阶段（或状态解码/校验阶段）精确返回对应的结构化 `ActivityStateError`（经 `classify_runtime_error` 无歧义识别），且事务原子回滚使业务表、`_Activity_` 与 `_InteractionEvent_` 零残留写入、`_Activity_.stateVersion` 与 `state` 保持不变：
     - 非首节点缺失 `activityId` → `MissingActivityId`；
     - 未知/不存在 `activityId` → `ActivityNotFound`；
     - 跨活动定义 `activityId` 串号（将活动 A 实例 ID 传给活动 B 的步骤）→ `ActivityInstanceMismatch`；
     - 持久化状态定义漂移（节点名不存在、类型变更、序列归属变更、`Group`/`Parallel` 分支数或配对 `join_name` 漂移）→ `DefinitionDrift`；
     - 持久化状态损坏（非法 JSON、缺少必需字段、未知 kind、活跃 `Group`/`Parallel` 全 `None`、`Any`/`Race` 含 `None` 子分支或重复分支、非整数 `stateVersion`）→ `CorruptedState`；
     - 已完成活动、已剪枝 `Any` 分支、已落败 `Race` 分支、未激活后续步骤、或已完成的 `Every`/`Parallel` 分支重复调用 → `InteractionNotAvailable`；
     - 角色授权不匹配与基于 `activityInteraction` 历史事件的跨步 `userRef` 授权不匹配 → `AdmissionDenied`（`REQ-05`）。
  2. **三大经典多角色业务工作流双库端到端（`REQ-07`、`D-04`）**：在 SQLite 与真实隔离 PostgreSQL（`127.0.0.1:55439`，独立库前缀 `axiom_test_<wt_hash>_*`，测试结束后清理）及 `--target native` / `--target js` 双后端上全绿跑通以下三套端到端业务工作流：
     - **好友申请工作流**：`sendRequest` → `Any(approve / reject / cancel)`，包含基于 `find_activity_events_in_condition` 的跨步 `userRef` 授权守卫（仅受邀人可 `approve`/`reject`、仅发起人可 `cancel`，越权调用返回 `AdmissionDenied` 且零脏写）、业务 `Friendship` 实体/关系落库，以及通过 `@runtime.ComputationHandle` 插件协议（严禁依赖 `fluxionlab/axiom/computations`）驱动的派生好友计数与状态机收敛；
     - **多角色审批工作流**：顺序提交 → 金额条件 `ExclusiveSplit` 分流（小额直批 / 中额走 `Race` 抢答审批 / 大额走 `Every` 财务+法务双人会签）→ `ExclusiveJoin` 汇合归档，验证多角色权限守卫、状态推进与落库审计记录；
     - **订单履约工作流**：创建订单 → `ParallelSplit` 并行触发备货（含步骤写库）与支付/开票分支 → `ParallelJoin` 全部完成后推进发货与签收，验证并行任一分支未完成时发货被拒（`InteractionNotAvailable`），全部完成后释放并完整落库。
  3. **真实 PostgreSQL 双连接并发抢占 CAS & `SERIALIZABLE` 收敛（`REQ-06`、`D-04`、`R-04`）**：
     - 在真实隔离 PostgreSQL（`127.0.0.1:55439`）上，使用两个独立连接（两套独立 `PgDriver` / `Controller` 实例，指向同一测试库）在 `READ COMMITTED` 与 `SERIALIZABLE` 隔离级别下对同一活动实例的同一步骤及互斥 `Any` 兄弟步骤执行多轮（≥6 轮）真实并发抢占；
     - 每轮并发必须确认发生真实竞争（两事务并发执行），且严格仅 **1 个**事务提交成功、`_Activity_.stateVersion` 精确 `+1`；竞争失败方返回明确 `ActivityStateError`（`ConcurrentModification` 或重试后 `InteractionNotAvailable`），且失败方的业务表写入、`_InteractionEvent_` 与下游派生计算副作用全部完整回滚（业务表精确仅 1 条记录，`_InteractionEvent_` 仅含赢家事件，无孤儿事件、无脏状态）。
  4. **独占目录与全量门禁卫生（`REQ-09`）**：改动严格限于 `src/activity/**` 与 `docs/axiom-activity-workflows/**`；严禁向 `src/activity/moon.pkg` 添加 `computations` 依赖或 FFI；`moon fmt --check`、`moon info` 双目标零漂移、`moon check --deny-warn` 零警告、`check_q05_gates.mjs` `G1..G7` 全绿（PG 零孤儿库），且标 `M-02` 为 `待审` 前执行一次全量 `bash scripts/ci.sh` 全绿。
- **输入范围**：
  - `[Q05-C2-Z2]`：覆盖全部 7 类非法调用变体（含双入口 `Controller::dispatch` 与 `ActivityManager::dispatch`、SQLite 与真实 PG 验证零残留回滚）；
  - `[Q05-C2-Z3]`：覆盖好友申请（含 `@runtime.ComputationHandle` 派生计数+状态机）、多角色审批（`Exclusive` + `Race` + `Every`）与订单履约（`ParallelSplit`/`ParallelJoin`）三大工作流，均在 SQLite 与真实 PG 双库运行；
  - `[Q05-C2-Z5]`：真实 PostgreSQL 双独立连接多轮（≥6 轮）并发抢占同一步骤与互斥 `Any` 分支，覆盖 `READ COMMITTED` 与 `SERIALIZABLE` 两种隔离级别，在 `--target native`（`libpq`）与 `--target js`（`pg`）均通过；
  - 全部新增契约测试在 `--target native` 与 `--target js` 双后端执行且测试数一致。
- **判定标准与完成条件**：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 1` 退出码 `0`（`5/5 passed`）；
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 2` 退出码 `0`（`Q05-C2-Z1`..`Q05-C2-Z5` **5/5 `passed`**，`failedCount == 0`，`unknownCount == 0`，`runHealth.healthy == true`，`unknownTaggedTests == []`）；
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 测得 `passedCount >= 11`（`Q05-C1-Z1..Z5` + `Q05-C2-Z1..Z5` + `Q05-C3-Z4` 全部 `passed`，`failedCount == 0`，`runHealth.healthy == true`）；
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .` 退出码 `0`（`G1..G7` 7/7 `passed`，PG 零孤儿库）；
  - 全量 `bash scripts/ci.sh` 退出码 `0`（`wasm-gc`、`native`、`js` 全包全绿）；
  - 交验收前完成至少一次生产代码负向自查（例如临时放宽某项准入校验或跳过 `atomic_compare_and_set` 确认对应契约测试在双后端立即变红，还原后全绿）；
  - 将 `M-02` 标为 `待审`，在 `docs/axiom-activity-workflows/evidence/cycle-3/` 保存本步验收命令输出（含 `contracts_c1.json`、`contracts_c2.json`、`contracts_all.json`、`gates.json`、`ci.log`），留下检查点提交并推送 `origin axiom-activity-workflows`。
- **下一圈可二元判定的预期（Cycle 3）**：
  1. **预期 1（契约 1 & 2 全绿与进度推进）**：`check_q05_contracts.mjs . --contract 1`（5/5）与 `--contract 2`（5/5）均以退出码 `0` 通过，`--contract all` 测得 `passedCount == 11`、`failedCount == 0`、`runHealth.healthy == true`（进度量 `8 -> 11`）。
  2. **预期 2（风险 `R-04` 退休与 `M-02` 完成）**：真实 PostgreSQL 双连接并发 CAS & `SERIALIZABLE` 测试在 `native` 与 `js` 双后端稳定收敛（严格单赢家、零脏写、零孤儿库），三大经典业务工作流双库通过且零耦合 `computations`，无阻塞缺陷，可退休 `R-04` 并将 `M-02` 标为 `已完成`。
  3. **预期 3（全量门禁零退化）**：`check_q05_gates.mjs .`（`G1..G7` 7/7）与全量 `bash scripts/ci.sh` 在干净克隆上退出码 `0`，零 `.mbti` 漂移、零越界、零警告、PG 零孤儿库。
- **预计投入**：工作者 `M-02 Step 2.2` 约 `20–28 分钟`（含双库三大业务流与真实 PG 双连接并发调试及全量 `ci.sh`）；独立验收者 `Cycle 3` 约 `8–10 分钟`（`M-02` 标 `待审`，将在干净克隆执行完整 `M-02` 验收命令集与全量 `bash scripts/ci.sh`）。

## 门禁

- **当前应红（M-02 Step 2.2 完成后应转绿的检查项）**：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 2`（当前 `2/5 passed`、`3 unknown` → 完成后 `5/5 passed`、退出码 `0`）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 中的 `Q05-C2-Z2`、`Q05-C2-Z3`、`Q05-C2-Z5`（当前 `unknown` → 完成后全部 `passed`，总 `passedCount >= 11`）
- **不得退化的命令**：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 1`（退出码 `0`，`Q05-C1-Z1..Z5` 5/5 `passed`）
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .`（退出码 `0`，`G1..G7` 7/7 `passed`）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 中的 `Q05-C1-Z1..Z5`、`Q05-C2-Z1`、`Q05-C2-Z4`、`Q05-C3-Z4` 与 `runHealth.healthy == true`
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs . --self-test-negative`（退出码 `0`，8/8 负向探针通过）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --self-test-negative`（退出码 `0`，8/8 探针通过）
  - `bash scripts/ci.sh`（退出码 `0`，全包 `wasm-gc`、`native`、`js` 零失败零警告零 `.mbti` 漂移）

## 工作者提案

- **本步做了什么（M-02 Step 2.2，代码检查点 `0c96ce8a258fbacf49078fa0533056ca91f26219`）**：
  1. **状态解析加固（`src/activity/state.mbt`）**：收紧 `parse_seq_state_json`，当持久化 JSON 缺少必需字段 `"current"`（如 `{}`）时显式抛出 `ActivityStateError::CorruptedState`，避免将缺字段损坏状态静默视作已完成（`{ current: None }`）。
  2. **事务准入拒绝与原子回滚全矩阵（`src/activity/activity_admission_matrix_test.mbt`，`[Q05-C2-Z2]` SQLite + 真实隔离 PostgreSQL）**：在 `Controller::dispatch` 与 `ActivityManager::dispatch` 双入口逐一验证全部 7 类非法调用及原子回滚（`AdmAudit`、`_InteractionEvent_`、`_Activity_.state` 与 `stateVersion` 零残留）：
     - `MissingActivityId`（非首节点缺 `activityId` 及空字符串 `""`）；
     - `ActivityNotFound`（首/非首节点未知 `activityId`）与 `UnknownActivity`；
     - `ActivityInstanceMismatch`（`flowA` 实例 ID 串号至 `flowB` 首/非首步）；
     - `DefinitionDrift`（9 种持久化状态漂移：不存在节点、节点类型变更、序列归属变更、`Every`/`Race`/`Any` 分支数漂移、`Parallel` 配对 `join_name` 与分支数漂移，外加跨版本 `ActivityManager` 升级 `v1 -> v2` 定义漂移）；
     - `CorruptedState`（非法 JSON、缺少 `"current"`/`"kind"`/`"node"`/`"children"`/`"branches"`、未知 `kind`、活跃 `Group`/`Parallel` 全 `None`、`Any`/`Race` 含 `None` 子分支、`Any` 重复分支、`NULL` 状态列，以及 SQLite 非整数字符串/浮点 `stateVersion`）；
     - `InteractionNotAvailable`（已完成活动、已剪枝 `Any` 分支、已落败 `Race` 分支、未激活后续步骤、已完成 `Every`/`Parallel` 分支重复调用与未汇合 `ParallelJoin` 后继）；
     - `AdmissionDenied`（声明式 `payload.role` 谓词不匹配与基于 `find_activity_events_in_condition` 的跨步 `userRef` 授权不匹配）及 `NoMatchingGatewayBranch` 事务内动作回滚验证。
  3. **三大经典多角色业务工作流双库端到端（`src/activity/activity_workflows_test.mbt`，`[Q05-C2-Z3]` SQLite + 真实隔离 PostgreSQL）**：
     - **好友申请工作流**：`sendRequest` → `Any(approve / reject / cancel)`，含跨步 `userRef` 守卫（仅受邀人可 `approve`/`reject`，仅发起人可 `cancel`）、`WfFriendship` 实体与 `wfFriends` M:N 关系，以及经 `@runtime.ComputationHandle` 插件协议（零依赖 `fluxionlab/axiom/computations`）驱动的派生 `WfUser.friend_count` 与事件驱动 `WfFriendRequest.derived_stage` 状态机；
     - **多角色审批工作流**：`submitExpense` → 金额条件 `ExclusiveSplit`（小额直批 `autoApprove` / 中额 `Race(managerApprove, directorApprove)` / 大额默认分支 `Every(financeSignoff, legalSignoff)`）→ `ExclusiveJoin` → `archiveExpense`，含 6 角色权限守卫与审计落库；
     - **订单履约工作流**：`createOrder` → `ParallelSplit`（`pickItems → packOrder` || `capturePayment → issueInvoice`）→ `ParallelJoin` → `shipOrder` → `confirmDelivery`，验证未汇合前 `shipOrder` 被拒、角色与下单客户 `userRef` 守卫及全链路实体状态收敛。
  4. **真实 PostgreSQL 双连接多轮并发抢占 CAS & `SERIALIZABLE` 收敛（`src/activity/activity_pg_concurrency_test.mbt`，`[Q05-C2-Z5]`）**：
     - 使用两套完全独立的 `PostgresDriver` / `ActivityManager` / `Controller` 连接至同一隔离 PG 测试库，配合动作内双连接同步屏障确保每轮发生真实并发重叠（`barrier_arrived == 2`）；
     - `READ COMMITTED` 6 轮（3 轮同一步骤 `claim` 竞争 + 3 轮互斥 `Any(approve, reject)` 竞争）：严格 1 赢家、失败方全部经 `atomic_compare_and_set` 精确返回 `ConcurrentModification`；
     - `SERIALIZABLE` 6 轮（3 轮同一步骤 + 3 轮互斥 `Any` 竞争，`max_retries=5`）：触发真实 PG `40001` 重试并全部收敛至 `InteractionNotAvailable`；
     - 全部 12 轮在双连接核验 `_Activity_.stateVersion == 2`、完成态、`RaceClaim == 1`、`_InteractionEvent_ == 2`、零未绑定事件、派生 `RaceTracker.claim_count == 1`（基于 `@runtime.ComputationHandle` 验证失败方派生副作用完整回滚），且结束后双驱动 `active_tx_count == 0`、PG 零孤儿库。
  5. **生产代码负向自查（还原前变红、还原后全绿）**：
     - 探针 1：临时绕过 `src/activity/manager.mbt` 中 `if !cas_won` 分支 → `native` 与 `js` 双目标均立即捕获 3 处失败（`[Q05-C2-Z4]` SQLite/PG 与 `[Q05-C2-Z5]` `READ COMMITTED` 出现 `2 != 1` 双赢家），还原后 22/22 全绿；
     - 探针 2：临时撤回 `src/activity/state.mbt` 中缺失 `"current"` 字段校验 → `native` 与 `js` 双目标 `[Q05-C2-Z2]` SQLite/PG 均立即失败，还原后 22/22 全绿。
  6. **已标 `M-02` 为 `待审`**（位于 `docs/axiom-activity-workflows/axiom-activity-workflows.md` 第 6 节表格）。
- **实际投入**：活动墙钟约 13 分钟（低于预计 20–28 分钟），0 付费外部调用。
- **对照预期的完成情况**（自查记录，由独立验收者独立判定）：
  - 预期 1（契约 1 `5/5`、契约 2 `5/5`、`--contract all` `passedCount == 11`、`failedCount == 0`、`runHealth.healthy == true`）：本地实测 `--contract 1` 退出码 `0`（`5/5 passed`）、`--contract 2` 退出码 `0`（`5/5 passed`）、`--contract all` 测得 `passedCount = 11`、`failedCount = 0`、`unknownCount = 4`、`runHealth.healthy = true`、`native 22/22` / `js 22/22`（`evidence/cycle-3/{contracts_c1,contracts_c2,contracts_all}.json`）。
  - 预期 2（`R-04` 并发 CAS & `SERIALIZABLE` 与三大经典业务流零耦合 `computations`）：双库双后端全部通过，`src/activity/moon.pkg` 无 `computations` 依赖。
  - 预期 3（`check_q05_gates.mjs` `G1..G7` 7/7 与全量 `bash scripts/ci.sh` 退出码 `0`）：`gates.json` 实测 `7/7 passed`（PG 孤儿库 `0`），`bash scripts/ci.sh` 退出码 `0`（`wasm-gc 10/10`、`native 135/135`、`js 135/135`，见 `evidence/cycle-3/ci.log`）。
- **进度量的本步实测值及来源**：`q05-contract-cells-passing(up) = 11`（来源：`docs/axiom-activity-workflows/evidence/cycle-3/contracts_all.json`，待独立验收者在干净克隆上独立复算并 `progress append`）。
- **下一步提案及理由**：建议 Cycle 3 独立验收者在干净克隆上复验 `M-02` 全部验收命令（含全量 `bash scripts/ci.sh`），验收通过后退休风险 `R-04`、将 `M-02` 标为 `已完成`，并推进 `next-step` 至 `M-03 Step 3.1`（实现 `src/activity/activity_generative_fuzz_test.mbt`：40 种子 SQLite + 真实 PG + 150 种子扩展 + 4 类坏真值敏感性自检，达成 `[Q05-C3-Z1]`..`[Q05-C3-Z3]`）。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及得到的回答**：无（Task、设计与冻结接口清晰无歧义）。
