# Activity 多步交互工作流、Gateway 编排与工作流生成式模糊测试（Q-05）— 验收记录

> 每圈覆盖，保留四个常设段落与末尾「工作者提案」段。本版本由 **Cycle 3 独立验收者**（结论：**`接受`**，`R-04` 已标为 `已退休`，`M-02` 已标为 `已完成`，`current-milestone` 推进至 `M-03`，`next-step` 推进至 `M-03 Step 3.1`）写入。

## 未闭合缺陷

无（Cycle 3 独立验收在 commit `192da06` 干净克隆上完整复验契约 1 `5/5`、契约 2 `5/5`、`--contract all` `11/15`、`check_q05_gates.mjs` `G1..G7` `7/7`、双判定器负向自测与全量 `bash scripts/ci.sh` 全绿，零阻塞缺陷）。

## 根因与范围

- **Cycle 3 独立复验摘要**：
  - 验证对象：commit `192da0674b3f5961228650dfa92e238b3437f5a9`（含代码检查点 `0c96ce8a258fbacf49078fa0533056ca91f26219`）的隔离干净克隆（`origin/main` = `2a88bf4dbef9e4ee85428bcb06c5ef9296cfc939`）。
  - 实测结果：
    - `check_q05_gates.mjs .` → 退出码 `0`（`G1..G7` **7/7 `passed`**，越界改动 `[]`，`src/activity/` 13 文件静态卫生 0 违规，`moon fmt` 零漂移，`moon info` native/js 零漂移，`moon check --deny-warn` native/js 零警告，`src/core` `wasm-gc` 通过，PG 隔离库孤儿数为 `0`）。
    - `check_q05_contracts.mjs . --contract 1` → 退出码 `0`（`Q05-C1-Z1..Z5` **5/5 `passed`**，`failedCount = 0`，`unknownCount = 0`，`runHealth.healthy = true`，`native 22/22` / `js 22/22` 一致，`unknownTaggedTests = []`）。
    - `check_q05_contracts.mjs . --contract 2` → 退出码 `0`（`Q05-C2-Z1` `2/2`、`Q05-C2-Z2` `2/2`、`Q05-C2-Z3` `2/2`、`Q05-C2-Z4` `2/2`、`Q05-C2-Z5` `2/2` **5/5 `passed`**，`failedCount = 0`，`unknownCount = 0`，`runHealth.healthy = true`，`native 22/22` / `js 22/22` 一致，`unknownTaggedTests = []`）。
    - `check_q05_contracts.mjs . --contract all` → `passedCount = 11`（`Q05-C1-Z1..Z5` + `Q05-C2-Z1..Z5` + `Q05-C3-Z4`），`failedCount = 0`，`unknownCount = 4`（仅余 M-03 的 `Q05-C3-Z1..Z3`, `Q05-C3-Z5`），`runHealth.healthy = true`。
    - 双判定器 `--self-test-negative` → 退出码均为 `0`（8/8 + 8/8 探针全部通过）。
    - 全量 `bash scripts/ci.sh` → 退出码 `0`（`wasm-gc`: `10/10`、`native`: `135/135`、`js`: `135/135`，零格式/接口漂移/编译警告）。
    - 清理临时克隆后 `psql` 确认 `127.0.0.1:55439` 上 `axiom_test_*` 孤儿库为 `0`。
  - 对抗审查核验：
    - 逐行审查 `src/activity/state.mbt`（`parse_seq_state_json` 补齐缺失 `"current"` 字段拒收）、`src/activity/manager.mbt`（事务内准入与动作二次可用性检查、MVCC 事务内未绑定 `_InteractionEvent_` 唯一性、CAS 行锁与 `state` 原子更新顺序）、`src/activity/errors.mbt`、`src/activity/moon.pkg`（零 `computations` 依赖、零 FFI）及全部 3 份新增测试套件：
      - `activity_admission_matrix_test.mbt` 在 `Controller::dispatch` 与 `ActivityManager::dispatch` 双入口、SQLite 与真实 PG 双库验证 7 类非法调用 + `NoMatchingGatewayBranch` + 跨版本升级漂移的精确错误分类与零残留回滚；
      - `activity_workflows_test.mbt` 完整覆盖好友申请（含 `userRef` + `@runtime.ComputationHandle` 派生计数与状态机）、多角色审批（`ExclusiveSplit`/`Race`/`Every`/`ExclusiveJoin`）与订单履约（`ParallelSplit`/`ParallelJoin`）三大工作流，双库双后端全通且零耦合 `computations`；
      - `activity_pg_concurrency_test.mbt` 使用两套独立 `PostgresDriver`/`ActivityManager`/`Controller` 连接至同一隔离 PG 库，经动作内同步屏障证实真实并发重叠（`barrier_arrived == 2`），12 轮并发（`READ COMMITTED` 6 轮全中 `ConcurrentModification`、`SERIALIZABLE` 6 轮全经 `40001` 重试收敛至 `InteractionNotAvailable`）均严格单赢家且完整回滚失败方业务表/事件表/派生 `RaceTracker.claim_count` 副作用，双驱动 `active_tx_count == 0`。
    - 风险 `R-04` 正式退休（`risks: 3/5 -> 4/5`），里程碑 `M-02` 正式标为 `已完成`（`milestones: 1/3 -> 2/3`）。

## 下一步要达成的结果

- **所属里程碑与步**：`M-03` — **Step 3.1**：实现确定性工作流生成式模糊测试套件 `src/activity/activity_generative_fuzz_test.mbt`（覆盖 `[Q05-C3-Z1]` SQLite 40 种子、`[Q05-C3-Z2]` 真实 PostgreSQL 覆盖、`[Q05-C3-Z3]` `AXIOM_ACTIVITY_FUZZ_SEEDS >= 150` 扩展种子支持与 4 类坏真值敏感性自检），达成 `14/15` 合同单元全绿与全量 `bash scripts/ci.sh` 通过（`M-03` 保持 `开放`，待 Step 3.2 合入 `main` 时标 `待审`）。
- **要成立的不变量**：
  1. **确定性拓扑生成与独立指称状态机预言机（`REQ-08`、`D-06`）**：
     - 使用确定性伪随机发生器（如 `mulberry32(seed)`），断言失败时在错误消息中打印精确 `seed` 与步骤编号以便一键复现；
     - 随机生成深度 `0..2` 的合法工作流拓扑，覆盖顺序链、嵌套 `ActivityGroup`（`Any` / `Every` / `Race`）、条件网关（`ExclusiveSplit` / `ExclusiveJoin`，含条件谓词与默认分支）、并行网关（`ParallelSplit` / `ParallelJoin`）以及用户角色约束；
     - 独立指称状态机预言机仅基于生成的拓扑 AST 独立建模工作流状态转移与业务记录计数（严禁直接调用生产 `ActivityCall::advance_state` 或 `ActivityCall::available_interactions` 充当预言机）；
     - 在每个种子的多并行实例（至少双实例）上交错驱动 `30..60` 步合法与非法混合 `Controller::dispatch`（合法步骤 + 乱序/未激活步骤、已完成/已剪枝/已落败分支重放、非首节点缺 `activityId`、跨实例 `activityId` 串号、错误角色），每一步与独立预言机逐字段对账：可用交互集合、错误族（`ActivityStateError` 变体）、规范化持久化状态树（经 `@json.parse` 结构化等价）、`stateVersion` 单调递增与失败不变性、活动完成态、跨实例隔离、以及业务实体表与 `_InteractionEvent_` 落库计数。
  2. **双数据库、双后端与种子规模可控（`REQ-08`、`R-05`）**：
     - `[Q05-C3-Z1]`：常驻 CI 默认运行 `40` 个固定种子（`seed = 1..40`，每种子 `30..60` 步）在 SQLite 上实现 `native` 与 `js` 双后端零失败，单套件耗时可控（目标常驻 CI `< 15s`）；
     - `[Q05-C3-Z2]`：在真实隔离 PostgreSQL（`127.0.0.1:55439`，独立库前缀 `axiom_test_<wt_hash>_*`，复用隔离库并支持清理零孤儿残留）上运行生成式预言机对账，在 `native` 与 `js` 双后端零失败；
     - `[Q05-C3-Z3]`：支持通过环境变量 `AXIOM_ACTIVITY_FUZZ_SEEDS`（不向 `src/activity/` 引入任何 C/JS `extern` FFI，遵守 `G2`）动态控制种子数，在 `AXIOM_ACTIVITY_FUZZ_SEEDS=150` 下于 `native` 与 `js` 双后端零失败；同时内置覆盖 4 类典型破坏形态（例如跳过 `Any` 剪枝、跳过 `ParallelJoin` 全分支等待、`ExclusiveSplit` 错选分支或忽略 `stateVersion`/越权拒绝）的坏真值敏感性自检，证明预言机在任一坏真值下立即捕获差异。
  3. **生产代码真实坏真值注入自查（`REQ-08`）**：
     - 交验收前须在生产代码（`src/activity/state.mbt` 或 `src/activity/manager.mbt`）临时注入真实缺陷（例如破坏 `Any` 剪枝或 `ParallelJoin` 汇合条件），运行 `activity_generative_fuzz` 确认立即在 `native`/`js` 变红并输出精确 `seed` 与步号，还原后全绿，并将实测结果记入工作者提案。
  4. **独占目录与全量门禁卫生（`REQ-09`）**：
     - 改动严格限于 `src/activity/**` 与 `docs/axiom-activity-workflows/**`；严禁向 `src/activity/moon.pkg` 引入 `computations` 依赖或 FFI；`moon fmt --check`、`moon info` 双目标零漂移、`moon check --deny-warn` 零警告、`check_q05_gates.mjs` `G1..G7` 全绿（PG 零孤儿库）且全量 `bash scripts/ci.sh` 通过。
- **输入范围**：
  - `[Q05-C3-Z1]`：确定性 `seed = 1..40`（默认）SQLite 双实例合法/非法混合生成式模糊测试（`native` + `js`）；
  - `[Q05-C3-Z2]`：真实隔离 PostgreSQL 生成式模糊测试（`native` + `js`，零孤儿库）；
  - `[Q05-C3-Z3]`：`AXIOM_ACTIVITY_FUZZ_SEEDS=150` 扩展种子验证 + 4 类坏真值敏感性自检测试（`native` + `js`）；
  - 全部已有 `[Q05-C1-Z1..Z5]` 与 `[Q05-C2-Z1..Z5]` 零退化。
- **判定标准与完成条件**：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 测得 `passedCount == 14`、`failedCount == 0`、`unknownCount == 1`（仅 `Q05-C3-Z5` 未合入 `main`）、`runHealth.healthy == true`、`unknownTaggedTests == []`；
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all --fuzz-seeds 150` 测得 `passedCount == 14`、`failedCount == 0`、`unknownCount == 1`、`runHealth.healthy == true`（且输出日志/证据能证明扩展种子池 `>= 150` 实际执行）；
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .` 退出码 `0`（`G1..G7` 7/7 `passed`，PG 零孤儿库）；
  - `bash scripts/ci.sh` 退出码 `0`（`wasm-gc`、`native`、`js` 全包全绿，常驻 40 种子 CI 耗时合理）；
  - 完成生产代码真实坏真值注入自查（变红输出精确 `seed` 与步号，还原后全绿）；
  - `M-03` 保持 `开放`（待 Step 3.2 合入 `main` 后标 `待审`），在 `docs/axiom-activity-workflows/evidence/cycle-4/` 保存本步验收命令输出（含 `contracts_all_40.json`、`contracts_all_150.json`、`gates.json`、`ci.log`），留下检查点提交并推送 `origin axiom-activity-workflows`。
- **下一圈可二元判定的预期（Cycle 4）**：
  1. **预期 1（契约 3 测试单元全绿与进度推进）**：`check_q05_contracts.mjs . --contract all`（默认 40 种子）与 `--contract all --fuzz-seeds 150` 均测得 `passedCount == 14`（`Q05-C3-Z1..Z4` 全部 `passed`）、`failedCount == 0`、`unknownCount == 1`（仅 `Q05-C3-Z5`）、`runHealth.healthy == true`（进度量 `11 -> 14`）。
  2. **预期 2（独立预言机坏真值敏感性与耗时可控）**：独立预言机未复用生产状态推进逻辑，4 类坏真值自检与生产代码坏真值注入均能立即检出差异；常驻 40 种子套件在 `native`/`js` 下耗时可控（单目标 `< 15s`），真实 PG 模糊测试零孤儿库残留。
  3. **预期 3（门禁与已有里程碑零退化）**：`check_q05_gates.mjs .`（`G1..G7` 7/7）与全量 `bash scripts/ci.sh` 在干净克隆上退出码 `0`，零 FFI 泄漏、零 `.mbti` 漂移、零越界、零警告。
- **预计投入**：工作者 `M-03 Step 3.1` 约 `18–25 分钟`（含随机拓扑生成器、独立指称预言机、PG 复用调优与 150 种子验证）；独立验收者 `Cycle 4` 约 `6–9 分钟`（在干净克隆上复跑 40 种子 + 150 种子 + 门禁 + 对抗审查预言机独立性）。

## 门禁

- **当前应红（M-03 Step 3.1 完成后应转绿的检查项）**：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 中的 `Q05-C3-Z1`、`Q05-C3-Z2`、`Q05-C3-Z3`（当前 `unknown` → 完成后全部 `passed`，总 `passedCount == 14`，仅余 `Q05-C3-Z5` 为 `unknown`）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all --fuzz-seeds 150`（完成后 `passedCount == 14`、`failedCount == 0`、`unknownCount == 1`、`runHealth.healthy == true`）
- **不得退化的命令**：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 1`（退出码 `0`，`Q05-C1-Z1..Z5` 5/5 `passed`）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 2`（退出码 `0`，`Q05-C2-Z1..Z5` 5/5 `passed`）
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .`（退出码 `0`，`G1..G7` 7/7 `passed`）
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs . --self-test-negative`（退出码 `0`，8/8 负向探针通过）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --self-test-negative`（退出码 `0`，8/8 探针通过）
  - `bash scripts/ci.sh`（退出码 `0`，全包 `wasm-gc`、`native`、`js` 零失败零警告零 `.mbti` 漂移）

## 工作者提案

- **本步做了什么（`M-03 Step 3.1`）**：
  - 新增确定性工作流生成式模糊测试套件 [`src/activity/activity_generative_fuzz_test.mbt`](file:///Users/camus/Work/fluxionlab/axiom-activity-workflows/src/activity/activity_generative_fuzz_test.mbt)（代码检查点 commit `4fd76f08df2d7707f01fd2d3be111a0446a5411f`，不修改任何生产代码、`moon.pkg` 或 `.mbti`）：
    1. **确定性 PRNG 与随机拓扑生成器**：基于 `mulberry32(seed)`（`FuzzActRng`）生成深度 `0..2` 的合法工作流 AST（`FuzzActSeq` / `FuzzActSeg`），覆盖顺序链、多级嵌套 `ActivityGroup`（`Any` / `Every` / `Race`，含 group-as-root）、条件网关（`ExclusiveSplit` / `ExclusiveJoin`，含 `BoolExp` 谓词、`NamedGuard` 命名守卫、任意声明位置的 `DefaultBranch` 及无默认分支以覆盖 `NoMatchingGatewayBranch`）、并行网关（`ParallelSplit` / `ParallelJoin`，含 parallel-as-root 与混合嵌套）及角色守卫条件（`admin` / `reviewer` / `operator`）。
    2. **完全独立指称状态机预言机**：基于生成 AST 独立建模 `OracleSeqState` / `OracleNodeState`、`oracle_initial_state`、`oracle_advance_seq`、`oracle_available` 与 `oracle_seq_to_json`（零调用生产 `ActivityCall::initial_state` / `advance_state` / `available_interactions` / `ActivityStateData` 序列化）；在双并行实例 + 1 个诱饵活动上交错驱动 `30..60` 步合法与非法混合调用（50/50 交替使用 `Controller::dispatch` 与 `ActivityManager::dispatch`，覆盖乱序/未激活、已完成步显式重放、已剪枝/已落败分支、非首节点缺 `activityId`、未知 `activityId`、跨活动 `activityId` 串号、错误/缺失角色及无匹配条件分支），每步后对双实例及全局表逐字段对账：错误族分类（`ActivityStateError` 变体）、`after_dispatch_context`（`activityId`/`nextState`/`stateVersion`/`completed`）、经独立 `@json.parse` 解析的持久化 `_Activity_.state`、单调 `stateVersion`、可用交互集合、完成态、跨实例隔离、`_InteractionEvent_` 计数、业务事实 `FuzzAuditLog` 落库计数及全局零未绑定事件；断言失败时输出精确 `[activity-fuzz seed=<seed> step=<step>]` 与拓扑描述。
    3. **双数据库、扩展种子规模与 5 类坏真值敏感性自检**：
       - `[Q05-C3-Z1]`：SQLite 内存库确定性运行 `seed = 1..seed_count`（通过 `@driver.get_env("AXIOM_ACTIVITY_FUZZ_SEEDS")` 读取，零 FFI，默认 `40`，`--fuzz-seeds 150` 时运行全部 `150` 种子），并断言全部拓扑形态与 6 类错误族覆盖计数均 `> 0`；
       - `[Q05-C3-Z2]`：复用单个隔离 PostgreSQL 库（`@driver.with_isolated_pg_db("act_fuzz_pg", ...)` + 种子间 `DROP SCHEMA public CASCADE; CREATE SCHEMA public;`）在真实 PG（`127.0.0.1:55439`）上运行 `15` 种子（扩展模式 `30` 种子），确保零孤儿库残留；
       - `[Q05-C3-Z3]`：验证 `AXIOM_ACTIVITY_FUZZ_SEEDS` 解析边界及 5 类预言机坏真值注入敏感性（`SkipAnyPruning`、`PrematureParallelJoin`、`WrongExclusiveBranch`、`SkipStateVersionBump`、`IgnoreRoleRejection` 全部被立即捕获）。
  - **交验收前生产代码真实坏真值注入自查**：
    - **探针 1**（临时破坏 `src/activity/state.mbt` `Any` 组多步分支兄弟剪枝 `children=[updated_child] -> children=next_children`）：`native` 与 `js` 双目标均立即变红（退出码 `2`），`[Q05-C3-Z1]` 与 `[Q05-C3-Z2]` 均在首种子即捕获 `[activity-fuzz seed=1 step=10] after_dispatch nextState mismatch for fz_s1_i2`，`[Q05-C3-Z3]` 在 `seed=104 step=1` 捕获；还原后双目标恢复全绿。
    - **探针 2**（临时破坏 `src/activity/state.mbt` `ParallelJoin` 全分支汇合条件 `all_seqs_completed -> any(current is None)`）：`native` 与 `js` 双目标均立即变红（退出码 `2`），`[Q05-C3-Z1]` 与 `[Q05-C3-Z2]` 均捕获 `[activity-fuzz seed=1 step=12] after_dispatch nextState mismatch for fz_s1_i3`，`[Q05-C3-Z3]` 在 `seed=101 step=5` 捕获；还原后双目标恢复全绿。
- **实际投入**：约 `14 分钟`（低于预计 `18–25 分钟`，全部完成条件均已实测通过）。
- **对照预期的完成情况**（自查记录，最终由 Cycle 4 独立验收者判定）：
  - 预期 1（契约 3 测试单元全绿与进度推进 `11 -> 14`）：
    - `check_q05_contracts.mjs . --contract all`（默认 40 种子，暖机实测）：`passedCount = 14`（`Q05-C1-Z1..Z5`、`Q05-C2-Z1..Z5`、`Q05-C3-Z1..Z4` 全绿）、`failedCount = 0`、`unknownCount = 1`（仅 `Q05-C3-Z5` 未合入 `main`）、`runHealth.healthy = true`、`unknownTaggedTests = []`、`native 25/25 (2154 ms)` / `js 25/25 (2183 ms)`（证据：`evidence/cycle-4/contracts_all_40.json`）。
    - `check_q05_contracts.mjs . --contract all --fuzz-seeds 150`：`passedCount = 14`、`failedCount = 0`、`unknownCount = 1`、`runHealth.healthy = true`、`fuzzSeeds = "150"`、`native 25/25 (4779 ms)` / `js 25/25 (4822 ms)`（双目标耗时较 40 种子增长约 `2.2x`，证实 150 SQLite + 30 PG 扩展种子实际执行；证据：`evidence/cycle-4/contracts_all_150.json`）。
  - 预期 2（独立预言机坏真值敏感性与耗时可控）：独立预言机零复用生产推进逻辑；5 类内置坏真值与 2 类生产代码真实注入探针均在 `native`/`js` 立即检出；常驻 40 种子套件 `native 2.15s` / `js 2.18s`（远低于 `< 15s` 目标），真实 PG 模糊测试后孤儿库为 `0`。
  - 预期 3（门禁与已有里程碑零退化）：`check_q05_gates.mjs .` 退出码 `0`（`G1..G7` `7/7 passed`，`src/activity/` 14 文件 0 违规，`.mbti` 零漂移，零越界，PG 孤儿库 `0`；证据：`evidence/cycle-4/gates.json`）；全量 `bash scripts/ci.sh` 退出码 `0`（`wasm-gc 10/10`、`native 138/138`、`js 138/138`；证据：`evidence/cycle-4/ci.log`）。
- **进度量的本步值及来源**：`14`（`q05-contract-cells-passing(up)`，来源：`docs/axiom-activity-workflows/evidence/cycle-4/contracts_all_40.json` 与 `contracts_all_150.json`）；`M-03` 保持 `开放`（待 Step 3.2 合入 `main` 后标 `待审`）。
- **下一步提案及理由**：推进至 **`M-03 Step 3.2`**（将最新 `origin/main` 以 `git merge origin/main` 合入分支、验证独占目录与 `.mbti` 零冲突、复跑 `bash scripts/ci.sh` 与 `--fuzz-seeds 150`、经 `gh pr create --fill` 与 `gh pr merge --merge` 合入 `main` 并标 `M-03` 为 `待审`，退休 `R-05` 并交独立验收者在 `origin/main` 干净克隆上终态核验 `15/15`）。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及得到的回答**：无。
