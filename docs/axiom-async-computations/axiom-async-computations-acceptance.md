# 验收记录：axiom-async-computations

## 未闭合缺陷

无（Cycle 4 在提交 `e6ce6ce` / 代码提交 `c13c1a1` 的干净克隆上独立完成 `M-02` 全套待审复验与对抗审查，全部预期命中，未发现阻塞性实现缺陷或验证缺口；结论：**接受**，`M-02` 标为 `已完成`，`milestones` 推进至 `2/3`，`R-05` 标为 `已退休`，`risks` 推进至 `5/6`，进度量推进至 `9`，`current-milestone` 切换至 `M-03`，下一步进入 `M-03 Step 3.1`）。

## 根因与范围

无（本圈无实现缺陷或验证缺口）。

- **Cycle 4 预期逐条核对（干净克隆 `/tmp/axiom-q06-verify-c4-18160` 与独立探针克隆 `/tmp/axiom-q06-verify-c4-probes-21138` 独立实测，核验后均已清理）**：
  1. **推进预期**（`check_q06_contracts.mjs . --contract 2` 退出码 `0`，`Q06-C2-P1, Q06-C2-P2, Q06-C2-R1, Q06-C2-R2` 全部 `4/4` 在 `native`/`js` 双后端及 SQLite + 真实 PG 等量通过，`q06ContractCellsPassing >= 9` 且 `unknownCount == 0`）：**命中** — 干净克隆实测 `check_q06_contracts.mjs . --contract 2` 退出码 `0`，`q06ContractCellsPassing = 9/12`，`perContract["2"].passed = 4/4`（`Q06-C2-P1/P2/R1/R2` 均 `nativeOk=1, jsOk=1`），`unknownCount = 0`，`gatesExit = 0`。
  2. **坏真值敏感性与兼容隔离预期**（至少 2 项真实生产代码坏真值探针双后端必红留证，`check_q06_contracts.mjs . --contract 1` 保持 `5/5` 零退化，`check_q06_gates.mjs .` 退出码 `0`、`0` 写边界违例、`0` 孤儿 PG 库）：**命中** — 干净克隆实测 `check_q06_contracts.mjs . --contract 1` 退出码 `0`（`5/5` 零退化，`unknownCount = 0`, `gatesExit = 0`）；`RUNTIME_MBTI_REMOVED_LINES = 0`（`git diff d61f6a0..HEAD -- src/runtime/pkg.generated.mbti` 既有行零删除）；`check_q06_gates.mjs . --base-ref d61f6a0` 运行前后与探针后三次均退出码 `0`（`9/9` 通过，`writeBoundary.violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`）；核验工作者 3 项留证（`evidence/cycle-4/self_check_bad_truth.log`），并由本验收者在干净克隆内独立运行 2 项新增真实坏真值探针（Probe A：将 `engine.mbt` 中 `IN ('pending', 'success')` 缩窄为 `IN ('pending')`，`native`/`js` 均精准变红 `exit=2` 命中 `[Q06-C2-R1]` L1018 等 4 项；Probe B：移除 `cleanup_single_task_table_in_tx` 中的 `controller.propagate_mutations_in_tx`，`native`/`js` 均精准变红 `exit=2` 命中 `[Q06-C2-R2]` L1550 `[ReadCommitted] != [ReadCommitted, Serializable]`），探针后 `totalAxiomTestDbs = 0`。
  3. **门禁预期**（`bash scripts/ci.sh` 退出码 `0`，`wasm-gc 10/10`、`native >= 123`、`js >= 123`，且 `M-02` 具备标为 `已完成` 与退休 `R-05` 的全部条件）：**命中** — 干净克隆实测 `bash scripts/ci.sh` 退出码 `0`（`moon fmt --check` 通过、`moon info` 零漂移、`moon check --deny-warn` `native`/`js` 双过、`wasm-gc 10/10`、`native 123/123`、`js 123/123`）。
  4. **投入与估算核对**（工作者 `18–22 min`，验收者 `7–10 min`；`M-02` 预计 2 圈）：**命中**（工作者约 `17 min` 且全部主要预期命中；验收者约 `5 min`；`M-02` 按计划 2 圈完成，累计 4 圈完成 `M-01`/`M-02`，`C = 7` 估算保持稳定）。
  5. **偏离核对**：工作者无偏离。
- **对抗性代码审查结论**：逐行核验 `src/async_computations/{types.mbt,engine.mbt,async_cleanup_test.mbt,pkg.generated.mbti}` 并对照 `/Users/camus/Work/interqat/interaqt/src/runtime/Controller.ts`（L692–741）与 `tests/runtime/asyncTaskRetention.spec.ts`（L130–367），确认：
  - 活跃协议态（`Pending`/`Success`）与空列表在开启任何事务前 fail-fast 抛出 `AsyncError::InvalidCleanupStatus`，不触发任何数据库写入或钩子；
  - 防陈旧复活分区保护覆盖 `Pending` 与 `Success` 两类未投递协议态，在 PostgreSQL 上以升序 `ORDER BY id ASC FOR UPDATE` 锁定未投递行与非活跃分区的候选终态行（并支持 >250 活跃分区自动切换 `NOT EXISTS` 子查询与 500 行分批 `DELETE ... RETURNING`），与 `handle_async_return` 单分区升序锁并发无死锁且避免陈旧复活；
  - 删除事件按 `id ASC` 经 `on_tasks_deleted` 与 `controller.propagate_mutations_in_tx(..., run_before_commit=true)` 传播，完整覆盖下游计算与钩子的 `RequireSerializableRetry` 自动升级与 `40001` 重试；
  - 每张任务表独立可重试事务隔离，失败表仅回滚自身且不中断其余表，全部结束后统一通过 `AsyncError::MaintenanceFailed` 返回已提交 `report` 与结构化 `failures`；
  - `AsyncCleanupHookContext` 与相关结构零引用环，符合 Perceus 无环约束，未改动 `src/runtime/` 及任何越界目录。

## 下一步要达成的结果

- **目标步**：`M-03 Step 3.1`（`M-03` 第一步；完成本步后保持 `M-03` 为 `开放`，留待 `M-03 Step 3.2` 合入最新 `origin/main` 并经 PR 合入 `main` 后标 `M-03` 为 `待审`）。
- **要成立的不变量与输入范围**：
  1. **`async_computation_generative_fuzz` 确定性生成式模糊测试与独立预言机对账（`REQ-07` / `Q06-C3-Z1`）**：
     - 在 `src/async_computations/` 中使用确定性 `mulberry32(seed)` 伪随机数发生器驱动随机交错操作流，覆盖 `Property` 级与 `Global` 级异步计算，操作集完整涵盖：`createHost`、`updateHost`（动态在 `Sync` / `Resolved` / `Async` / `Skip` 四模式间切换，含同值写入与按种子启用/关闭跨记录共享自定义 `freshnessKey`）、`deleteHost`、`workerComplete`（外部 worker 写入 `result` 与 `status='success'`）、`daemonReturn`（按随机/乱序对 `pending`/`success`/陈旧/孤儿任务调用 `handle_async_return`）、`daemonReturnRaw`（对已 `applied`/`skipped` 终态行重复投递）、`staleBlindWrite`（对已物理作废删除的任务 ID 执行外部盲写验证命中 0 行且不复活）以及 `cleanup_async_tasks`；
     - 独立实现纯内存状态模型预言机（不复用引擎内部表操作逻辑），每步操作后逐位对账：所有存活宿主可见衍生值、全局字典值、Property/Global 任务表全部存活行（按 `id ASC` 逐位比对 `id`、`status`、`freshness_key`、`host_record_id` 含孤儿桶）以及 `handle_async_return` 返回码；任何偏差必须立即失败并在断言消息中打印精确 `seed` 与 `step`；
     - 常驻 CI 默认运行 `40` 个固定种子（每种子 `30..60` 步），并通过环境变量 `AXIOM_ASYNC_FUZZ_SEEDS` 支持扩展至 `>= 150` 种子；在 SQLite（内存逐种子隔离）与真实 PostgreSQL（`127.0.0.1:55439`，单隔离库内逐种子 `DROP SCHEMA public CASCADE; CREATE SCHEMA public;` 重置）× `--target native` / `--target js` 双后端均零失败，跑后 `0` 孤儿 PG 测试库。
  2. **5 类坏真值敏感性资格化（`REQ-07` / `Q06-C3-Z2`）**：
     - 通过可控故障注入验证生成式模糊测试与预言机对全部 5 类典型坏真值均具有即时捕获能力：(1) 跳过同步/Resolved 物理作废；(2) 按默认分区键而非数据上下文作废（在自定义 `freshnessKey` 下漏作废）；(3) 跳过最新性检查允许陈旧任务 apply；(4) 跳过孤儿守卫允许孤儿任务 apply；(5) `cleanup_async_tasks` 缺少含未投递行的分区跳过保护（导致陈旧复活）；
     - 全部 5 类坏真值在 `--target native` 与 `--target js` 上均必须立即触发预言机/断言精准失败并打印明确的 `seed` 与 `step`（而非静默放过或无原因崩溃）。
  3. **并行目录卫生与运行时向后兼容契约（`REQ-08` / `Q06-C3-Z3`）**：
     - 落地 `[Q06-C3-Z3]` 契约测试，端到端验证既有 `RuntimeHook` / `ComputationHandle` / `Scheduler` / `Controller` 同步与异步混合共存契约零破坏、`AsyncComputationEngine` 独立注册隔离与多实例无全局可变状态干扰；
     - 严格遵守并行 `worktree` 写目录边界（仅修改 `src/async_computations/**`、`src/runtime/` 增量钩子与 `docs/axiom-async-computations/**`，不触碰任何越界目录或根包）。
- **判定标准与完成条件**：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all` 退出码 `0`（`12/12` 单元在 `native` 与 `js` 双后端等量通过，`q06ContractCellsPassing == 12`, `unknownCount == 0`, `gatesExit == 0`）；
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150` 退出码 `0`（`Q06-C3-Z1, Q06-C3-Z2, Q06-C3-Z3` 全部 `3/3` 在 `AXIOM_ASYNC_FUZZ_SEEDS=150` 下于 `native` 与 `js` 双后端零失败，`unknownCount == 0`, `gatesExit == 0`）；
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs .` 退出码 `0`（`0` 写边界违例、`0` 孤儿 PG 库、`src/runtime/pkg.generated.mbti` 既有签名零删改）；
  - `bash scripts/ci.sh` 退出码 `0`（`moon fmt --check` / `moon info` + `moon info --target js` 零漂移零分歧 / `moon check --deny-warn` / `wasm-gc` / `native` / `js` 全绿，零退化）；
  - 推送检查点提交至 `origin axiom-async-computations`（保持 `M-03` 状态为 `开放`，不标 `待审`），留证至 `docs/axiom-async-computations/evidence/cycle-5/` 并填写「工作者提案」。
- **下一圈（Cycle 5）可二元判定预期**：
  1. **推进预期**：`check_q06_contracts.mjs . --contract all` 退出码 `0`（`12/12` 单元在 `native`/`js` 双后端等量通过，`q06ContractCellsPassing == 12`, `unknownCount == 0`），且 `check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150` 退出码 `0`（150 种子 SQLite + 真实 PG 双后端零失败）；
  2. **坏真值敏感性与目录隔离预期**：`Q06-C3-Z2` 5 类坏真值在双后端均输出精确 `seed` 与 `step` 并被捕获，`check_q06_gates.mjs .` 退出码 `0`（`0` 写边界违例、`0` 孤儿 PG 库、`src/runtime/pkg.generated.mbti` 既有行零删除）；
  3. **门禁预期**：`bash scripts/ci.sh` 退出码 `0`（`wasm-gc 10/10`、`native >= 126`、`js >= 126`，零退化）。
- **预计投入**：工作者活动墙钟 `20–25 min`；独立验收者 `8–12 min`。

## 门禁

- **本步完成应绿**（`M-03 Step 3.1`）：
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs .`（`failedCount == 0`, `unknownCount == 0`, `writeBoundary.violations == []`, `orphanDbsForWorktree == []`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all`（退出码 `0`，`12/12` 通过，`unknownCount == 0`, `gatesExit == 0`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150`（退出码 `0`，`3/3` 通过，`0` 失败）
- **不得退化**：
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1`（`5/5` 通过）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 2`（`4/4` 通过）
  - `bash scripts/ci.sh`（退出码 `0`，`wasm-gc 10/10`、`native >= 123`、`js >= 123` 零失败）

## 工作者提案

- **本步做了什么**（代码检查点提交 `ec748ac`，未改动任何越界目录或 `src/runtime/` 既有签名；按计划保持 `M-03` 为 `开放`）：
  1. **确定性生成式模糊测试与独立状态模型预言机（`Q06-C3-Z1` / `src/async_computations/async_fuzz_test.mbt`）**：
     - 以确定性 `mulberry32` 伪随机数发生器（`AsyncFuzzRng`）驱动随机交错操作流，覆盖 `Property` 级（`FuzzHost.output`）与 `Global` 级（`fuzz_global_out`）异步计算；
     - 完整覆盖 `createHost`、`updateHost`（`Sync` / `Resolved` / `Async` / `Skip` 四模式动态切换、约 15% 显式同值更新验证无真实变更不误触发、按种子 50% 启用跨记录共享自定义 `freshnessKey`）、`deleteHost`、`workerComplete`、`daemonReturn`（含 `Pending`/`Success`/陈旧/孤儿）、`daemonReturnRaw`（终态 `Applied`/`Skipped` 重复投递 `AlreadyHandled`）、`staleBlindWrite`（对已物理作废/清理行盲写验证 0 行命中、0 复活与 `MissingTask`）及 `cleanup_async_tasks`（含 `[Applied, Skipped]` / `[Applied]` / `[Skipped]` 过滤与防陈旧复活分区保护）；
     - 独立实现纯内存状态模型预言机 `AsyncLifecycleOracle`，每步操作后逐位对账所有宿主可见值、全局字典值、Property/Global 两张任务表全部存活行（按 `id ASC` 校验严格单调不复用 `id`、`status`、`freshness_key`、`host_record_id` 含孤儿桶）及 `handle_async_return` / `cleanup_async_tasks` 返回结果，偏差立即失败并打印 `[async-fuzz db=... seed=... step=... customKeys=...]` 与最近操作尾日志；同时通过 `AsyncFuzzCoverage` 强制断言全部 16 项覆盖维度（含两类 `customKeys` 种子、同值更新、全部返回码及清理保护跳过）均非零触发；
     - 常驻 CI 默认 40 种子（每种子 40 步），经 `AXIOM_ASYNC_FUZZ_SEEDS=150` 扩展至 150 种子在 SQLite（逐种子独立内存库）与真实 PostgreSQL（`127.0.0.1:55439`，单隔离库 `q06_c3_z1_fuzz` 内逐种子 `DROP SCHEMA IF EXISTS public CASCADE; CREATE SCHEMA public` 重置）× `--target native` / `--target js` 全部零失败且零孤儿 PG 库。
  2. **5 类坏真值敏感性资格化（`Q06-C3-Z2` / `src/async_computations/async_fuzz_test.mbt`）**：
     - 构造全部 5 类可控故障注入（`SkipInvalidation`、`WrongInvalidationScope`（强制 `customKeys=true`）、`StaleApplyAllowed`、`OrphanApplyAllowed`、`CleanupMissingPartitionGuard`），在 SQLite 与真实 PostgreSQL × `native` / `js` 双后端全部精准触发预期不变量失败，并验证错误信息均包含 `[async-fuzz`、`seed=`、`step=` 及对应不变量特征子串；
     - 另在交给验收前完成 3 项**真实生产代码**坏真值自查（临时注入 `src/async_computations/engine.mbt`：禁用 `on_sync_output_produced` 作废、绕过 `handle_async_return` `is_latest` 校验、移除 `cleanup_single_task_table_in_tx` `live_keys` 分区保护），`[Q06-C3-Z1]` 在 `native` 与 `js` 双后端全部于 1–4 号种子当场变红（`exit=2` 且含 `seed=`/`step=`），还原后全绿（留证 `evidence/cycle-5/self_check_bad_truth.log`）。
  3. **并行目录卫生与运行时向后兼容契约（`Q06-C3-Z3` / `src/async_computations/async_hygiene_compat_test.mbt`）**：
     - 在 SQLite 与真实 PostgreSQL × `native` / `js` 端到端验证：(a) 无 `AsyncComputationEngine` 挂载时的纯同步 `Controller`、`Scheduler::initialize_all`/`propagate` 直接调用、`RuntimeHook`、`RecordMutationSideEffect` 与 `run_in_business_transaction` 零破坏；(b) 同 `Controller` 上既有 `RuntimeHook` + 同步 `Global`/`Property` `ComputationHandle` + `AsyncComputationEngine` 共存（同步 Global `setup` 照常初始化而异步 Global `setup` 跳过、异步调度双通知、投递原子触发下游同步计算与 `before_commit`/`after_commit`、无关同步更新不干扰待投递异步任务）；(c) 同计算 ID 双独立 `(Controller, AsyncComputationEngine)` 实例交错运行零全局可变状态串扰及空 ID/重复 ID/冲突表名/未知 ID 注册守卫。
- **实际投入**：约 14 分钟活动墙钟（低于预计 20–25 分钟）。
- **对照预期的完成情况**：
  1. **推进预期**：自测 `check_q06_contracts.mjs . --contract all` 退出码 `0`（`12/12` 等量通过，`q06ContractCellsPassing = 12/12`，`unknownCount = 0`，`gatesExit = 0`，`native 126/126` 耗时 `20.51s`，`js 126/126` 耗时 `15.66s`）；`check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150` 退出码 `0`（`3/3` 通过，`native 12/12` `12.68s`，`js 12/12` `10.23s`，SQLite + 真实 PG 150 种子零失败）。
  2. **坏真值敏感性与目录隔离预期**：`Q06-C3-Z2` 5 类坏真值双库双后端全部捕获（含 `seed=`/`step=`），外加 3 项真实生产代码坏真值探针双后端必红（`evidence/cycle-5/self_check_bad_truth.log`）；`check_q06_gates.mjs .` 退出码 `0`（`9/9` 通过，`violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`）；`src/runtime/pkg.generated.mbti` 相对基线 `d61f6a0` 既有行删除数 `0`（`evidence/cycle-5/runtime_mbti_diff.log`）。
  3. **门禁预期**：`bash scripts/ci.sh` 退出码 `0`（`moon fmt --check` 通过、`moon info` 零漂移、`moon check --deny-warn` 双后端通过、`wasm-gc 10/10`、`native 126/126`、`js 126/126`）。
- **进度量的本步值及来源**：`q06-contract-cells-passing = 12`（较上圈 `9` 推进 `+3`，来源：`docs/axiom-async-computations/evidence/cycle-5/check_q06_contracts_all.log` 与 `check_q06_contracts_c3_150seeds.log`；最终数字以 Cycle 5 独立验收者复测为准）。
- **下一步提案及理由**：提案 Cycle 5 验收通过后进入 **`M-03 Step 3.2`**（执行 `git fetch origin && git merge origin/main` 合入主干最新改动、重跑全量 `bash scripts/ci.sh` 与 `AXIOM_ASYNC_FUZZ_SEEDS=150`、推送 `origin axiom-async-computations`、经 `gh pr create --fill` 与 `gh pr merge --merge` 合入 `main`，并标 `M-03` 为 `待审` 交由独立验收者在 `origin/main` 干净克隆上完成最终核验与退休 `R-06`）。
- **复评或换量提案**：无（进度量 `q06-contract-cells-passing` 按计划从 `9 -> 12` 全部达成，预计总圈数 `C = 7` 仍有充足余量，无需复评或换量）。
- **向主 agent 提过的问题及得到的回答**：无。
- **本步证据位置**：
  - 代码检查点提交：`ec748ac`
  - `docs/axiom-async-computations/evidence/cycle-5/check_q06_contracts_c3_150seeds.log`
  - `docs/axiom-async-computations/evidence/cycle-5/check_q06_contracts_all.log`
  - `docs/axiom-async-computations/evidence/cycle-5/check_q06_gates.log`
  - `docs/axiom-async-computations/evidence/cycle-5/ci.log`
  - `docs/axiom-async-computations/evidence/cycle-5/self_check_bad_truth.log`
  - `docs/axiom-async-computations/evidence/cycle-5/runtime_mbti_diff.log`
