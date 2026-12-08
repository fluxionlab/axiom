# 验收记录：axiom-async-computations

## 未闭合缺陷

无（Cycle 5 在提交 `b314307` / 代码提交 `ec748ac` 的干净克隆上独立完成 `M-03 Step 3.1` 全套契约 `12/12`、`AXIOM_ASYNC_FUZZ_SEEDS=150` 扩展种子压测、`bash scripts/ci.sh`、独立真实生产代码坏真值探针与对抗性审查，全部预期命中，未发现阻塞性实现缺陷或验证缺口；结论：**接受**，`q06-contract-cells-passing` 实测到达终点 `12/12` 后按「进度量」换量为 `m03-main-integration-gates-remaining(down) = 4`，`M-03` 按计划保持 `开放`，下一步进入 `M-03 Step 3.2`）。

## 根因与范围

无（本圈无实现缺陷或验证缺口）。

- **Cycle 5 预期逐条核对（干净克隆 `/tmp/axiom-q06-verify-c5-37102` 与独立探针克隆 `/tmp/axiom-q06-verify-c5-probes4-40631` 独立实测，核验后均已清理）**：
  1. **推进预期**（`check_q06_contracts.mjs . --contract all` 退出码 `0`，`12/12` 单元在 `native`/`js` 双后端等量通过，`q06ContractCellsPassing == 12`, `unknownCount == 0`；且 `check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150` 退出码 `0`，150 种子 SQLite + 真实 PG 双后端零失败）：**命中** — 干净克隆实测 `CONTRACTS_ALL_EXIT=0`（`q06ContractCellsPassing = 12/12`，`perContract = {"1": 5/5, "2": 4/4, "3": 3/3}`，全部 12 单元 `nativeOk=1, jsOk=1`，`unknownCount = 0`，`gatesExit = 0`，`native 126/126` 耗时 `27.74s`、`js 126/126` 耗时 `19.08s`）；`CONTRACTS_C3_150_EXIT=0`（`fuzzSeeds = 150`，`Q06-C3-Z1/Z2/Z3` 全部 `3/3` 通过，`native 12/12` `11.37s`、`js 12/12` `11.42s`，`unknownCount = 0`，`gatesExit = 0`）。
  2. **坏真值敏感性与目录隔离预期**（`Q06-C3-Z2` 5 类坏真值双后端均输出精确 `seed` 与 `step` 并被捕获，`check_q06_gates.mjs .` 退出码 `0`、`0` 写边界违例、`0` 孤儿 PG 库、`src/runtime/pkg.generated.mbti` 既有行零删除）：**命中** — `Q06-C3-Z2` 在 SQLite 与真实 PG × `native`/`js` 双后端等量通过并验证全部 5 类坏真值均打印 `[async-fuzz ... seed=... step=...]` 及目标不变量特征子串；核验工作者 3 项真实生产代码坏真值探针（`evidence/cycle-5/self_check_bad_truth.log`），并由本验收者在干净克隆 `/tmp/axiom-q06-verify-c5-probes4-40631` 独立执行剩余 2 项真实生产代码坏真值探针——**Probe A**（将 `src/async_computations/engine.mbt` 中 `invalidate_unapplied_in_tx` 改为按 `freshness_key` 而非 `host_record_id` 作废）在 `native`/`js` 均精准变红 `exit=2`（`seed=7 step=15`，捕获过删孤儿行 `property task count DB=2 vs oracle=3`）、**Probe B**（绕过 `handle_async_return` 中 `host_record_id = None` 孤儿守卫）在 `native`/`js` 均精准变红 `exit=2`（`seed=2 step=39 customKeys=true`，`returned skipped(task-not-success) vs oracle skipped(orphaned-record)`），至此全部 5 类坏真值均已同时完成套件内资格化与真实生产代码突变验证；`RUNTIME_MBTI_REMOVED_LINES = 0`（`git diff d61f6a0..HEAD -- src/runtime/pkg.generated.mbti` 仅新增 17 行，0 行删除）；`check_q06_gates.mjs` 在干净克隆前后、探针后及原工作树均退出码 `0`（`9/9` 通过，`violations = []`，`orphanDbsForWorktree = []`，跑后 `totalAxiomTestDbs = 0`）。
  3. **门禁预期**（`bash scripts/ci.sh` 退出码 `0`，`wasm-gc 10/10`、`native >= 126`、`js >= 126`，零退化）：**命中** — 干净克隆实测 `CI_EXIT=0`（`moon fmt --check` 通过、`moon info` 零漂移、`moon check --deny-warn` `native`/`js` 双过、`wasm-gc 10/10`、`native 126/126`、`js 126/126`）。
  4. **投入与估算核对**（工作者 `20–25 min`，验收者 `8–12 min`）：**命中**（工作者约 `14 min` 且全部主要预期命中；验收者约 `6 min`；累计 5 圈已达成 `12/12` 契约单元，剩余仅 `M-03 Step 3.2` 合并与终验，在预计 `C = 7` 圈内充裕收敛）。
  5. **偏离核对**：工作者无偏离。
- **对抗性代码审查结论**：逐行核验 `src/async_computations/{async_fuzz_test.mbt,async_hygiene_compat_test.mbt}`：
  - `AsyncFuzzRng` 采用标准无符号 32 位 `mulberry32`，在 `native` 与 `js` 上产出完全一致的确定性序列；`async_fuzz_seed_count()` 默认 `40` 并正确解析 `AXIOM_ASYNC_FUZZ_SEEDS` 正整数。
  - `AsyncLifecycleOracle` 纯内存独立实现，不复用引擎表读写 SQL；每步操作后逐位对账宿主记录数与衍生 `output`、全局字典值、Property/Global 任务表全部存活行（`id` 严格递增且跨删除单调不复用、`status`、`freshness_key`、`host_record_id` 含孤儿桶）、`handle_async_return` 返回码、`staleBlindWrite` 零命中/零复活/`MissingTask` 与 `cleanup_async_tasks` 每表删除计数；`assert_full_fuzz_coverage` 在 SQLite 与真实 PG 上强制校验全部 16 个覆盖维度非零。
  - `async_hygiene_compat_test.mbt`（`[Q06-C3-Z3]`）在 SQLite 与真实 PG 双库完整验证纯同步 legacy `Controller`/`Scheduler::initialize_all`/`Scheduler::propagate`/`RuntimeHook`/`RecordMutationSideEffect`/`run_in_business_transaction` 零破坏、同步与异步共存、共享相同计算 ID 与任务表名的双独立实例零全局状态串扰，以及全部注册/查询守卫错误类型；PG 断言 `active_tx_count() == 0` 且 `in_flight_count() == 0`。

## 下一步要达成的结果

- **目标步**：`M-03 Step 3.2`（`M-03` 最终步：合并最新 `origin/main`、通过全量 CI 与 150 种子压测、经 PR 合入 `main`，并标 `M-03` 为 `待审` 交由 Cycle 6 独立验收者在 `origin/main` 干净克隆上完成最终核验并退休 `R-06`）。
- **进度量换量口径（`m03-main-integration-gates-remaining(down)`，初值 `4 -> 0`）**：
  - `q06-contract-cells-passing(up)` 已达到终点 `12/12`，按「进度量」规则换量为剩余的 4 项 `M-03` 主干集成与终验二元门禁：
    1. 分支已执行 `git fetch origin && git merge origin/main`（禁用 rebase），按仓库规则无损解决冲突并推送 `origin axiom-async-computations`；
    2. 合并后在分支上通过全量 `bash scripts/ci.sh`、`check_q06_contracts.mjs . --contract all`（`12/12`）、`check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150` 与 `check_q06_gates.mjs .`（`0` 写边界违例、`0` 孤儿 PG 库、`src/runtime/pkg.generated.mbti` 既有行零删除）；
    3. 已通过 `gh pr create --fill` 与 `gh pr merge --merge` 将分支合入 `main`（合入后 `git fetch origin` 下 `origin/main` 包含完整 `Q-06` 交付代码与文档）；
    4. 独立验收者在 `origin/main` 的干净克隆上核验全量 `bash scripts/ci.sh`、`check_q06_contracts.mjs . --contract all --skip-boundary`、`check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150 --skip-boundary` 与 `check_q06_gates.mjs . --skip-boundary` 全部退出码 `0`（由 Cycle 6 验收者完成并退休 `R-06`）。
- **要成立的不变量与输入范围**：
  1. **合并策略与隔离约束（`REQ-08` / `REQ-10`）**：
     - 严格执行 `git fetch origin && git merge origin/main`（**严禁** `rebase`）；若 `origin/main` 已合入 `Q-04`/`Q-05` 等并行任务导致共享清单或文档冲突，按仓库规则无损解决（共享台账与清单取并集），不丢弃主干已有测试、包或功能；不改动主仓库根目录的队列文档 `docs/axiom-roadmap/axiom-roadmap.md`；
     - 合并后 `check_q06_gates.mjs .`（相对于新 `merge-base(origin/main, HEAD)`）必须零写边界违例（仅含 `src/async_computations/**`、`src/runtime/**` 与 `docs/axiom-async-computations/**`）、零 DAG/Perceus/FFI 违例、零孤儿 PG 库，且 `src/runtime/pkg.generated.mbti` 相对合并后 `origin/main` 零破坏既有签名。
  2. **合并后全量回归与扩展压测（`REQ-07` / `REQ-09`）**：
     - 在合并最新 `origin/main` 后的提交上通过 `bash scripts/ci.sh`（覆盖主干全量既有包 + `src/async_computations` 在 `wasm-gc` / `native` / `js` 双库全绿）、`check_q06_contracts.mjs . --contract all`（`12/12`, `unknownCount = 0`, `gatesExit = 0`）以及 `check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150`（150 种子 SQLite + 真实 PG 双后端零失败）。
  3. **PR 合入 `main` 与标 `M-03` 为 `待审`（`REQ-10`）**：
     - 推送最新检查点至 `origin axiom-async-computations`，在设计文档中将 `M-03` 状态标为 `待审`，留证至 `docs/axiom-async-computations/evidence/cycle-6/` 并填写「工作者提案」，在合并提交通过全部门禁后经 `gh pr create --fill` 与 `gh pr merge --merge` 合入 `main`（注意：PR 合入前应把 `M-03` 的代码、证据与检查点提交推送完备；若 PR 合并后再提交 `retro.md`/提案记录，确保主分支 `origin/main` 上已包含全部可验收的产品代码、测试、判定器与 `M-03` `待审` 前的代码提交，且明确记录已合入 `origin/main` 的 merge commit SHA 与 PR 编号供独立验收者核验）。
- **判定标准与完成条件**：
  - `git fetch origin` 后确认 PR 已通过 `gh pr merge --merge` 合入 `origin/main`（`git log --merges -n 5 origin/main` 可见合并提交，代码提交为 `origin/main` 祖先）；
  - 合并前分支在 `check_q06_gates.mjs .`、`check_q06_contracts.mjs . --contract all`、`--fuzz-seeds 150` 与 `bash scripts/ci.sh` 上全部退出码 `0` 并留证至 `docs/axiom-async-computations/evidence/cycle-6/`；
  - `M-03` 标为 `待审`（不标 `已完成`，不标 `R-06` 为 `已退休`，由 Cycle 6 独立验收者在 `origin/main` 干净克隆核验后更新）；
  - 推送检查点至 `origin axiom-async-computations` 并填写「工作者提案」。
- **下一圈（Cycle 6）可二元判定预期**：
  1. **主干合入预期**：`origin/main` 已包含通过 `gh pr merge --merge` 合入的完整 `Q-06` 代码与测试（非 rebase 线性覆盖），在 `origin/main` 干净克隆上 `check_q06_gates.mjs . --skip-boundary` 退出码 `0`（`0` 架构/Perceus/DAG/FFI 违例、`0` 孤儿 PG 库）；
  2. **契约与扩展模糊压测预期**：在 `origin/main` 干净克隆上 `check_q06_contracts.mjs . --contract all --skip-boundary` 退出码 `0`（`12/12` 单元在 `native`/`js` 双后端等量通过，`unknownCount == 0`, `gatesExit == 0`），且 `check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150 --skip-boundary` 退出码 `0`（150 种子 SQLite + 真实 PG 双后端零失败）；
  3. **最终门禁与收口预期**：在 `origin/main` 干净克隆上 `bash scripts/ci.sh` 退出码 `0`（`moon fmt --check`、`moon info` 零漂移、`moon check --deny-warn`、`wasm-gc`、`native`、`js` 全绿），`m03-main-integration-gates-remaining` 归零（`0`），满足将 `M-03` 标为 `已完成`、退休 `R-06` 并将任务状态置为 `已完成` 的全部条件。
- **预计投入**：工作者活动墙钟 `12–18 min`；独立验收者（`origin/main` 干净克隆最终核验）`8–12 min`。

## 门禁

- **本步合并前在分支上应绿**（`M-03 Step 3.2`）：
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs .`（`failedCount == 0`, `unknownCount == 0`, `writeBoundary.violations == []`, `orphanDbsForWorktree == []`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all`（退出码 `0`，`12/12` 通过，`unknownCount == 0`, `gatesExit == 0`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150`（退出码 `0`，`3/3` 通过，`0` 失败）
  - `bash scripts/ci.sh`（退出码 `0`，零失败）
- **合入 `main` 后在 `origin/main` 干净克隆上最终应绿**（Cycle 6 验收）：
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs . --skip-boundary`（退出码 `0`，`0` 违例、`0` 孤儿 PG 库）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all --skip-boundary`（退出码 `0`，`12/12` 通过，`unknownCount == 0`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150 --skip-boundary`（退出码 `0`，150 种子零失败）
  - `bash scripts/ci.sh`（退出码 `0`，全量包 `wasm-gc` / `native` / `js` 全绿）

## 工作者提案

（待 Cycle 6 `M-03 Step 3.2` 工作者完成后覆盖填写。）
