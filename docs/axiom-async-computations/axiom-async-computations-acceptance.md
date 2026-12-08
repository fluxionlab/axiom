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

- **目标步**：`M-03 Step 3.2`（`M-03` 最终步：基于已完成的 `origin/main` 合并提交 `611beb0`，按 `[c6]` 运行期复评裁决修订并资格化 `check_q06_gates.mjs`、重跑全量 CI / 契约 / 150 种子压测、经 PR 合入 `main`，并标 `M-03` 为 `待审` 交由 Cycle 7 独立验收者在 `origin/main` 干净克隆上完成最终核验并退休 `R-06`）。
- **进度量换量口径（`m03-main-integration-gates-remaining(down)`，初值 `4 -> 0`）**：
  - `q06-contract-cells-passing(up)` 已达到终点 `12/12`，按「进度量」规则换量为剩余的 4 项 `M-03` 主干集成与终验二元门禁：
    1. 分支已执行 `git fetch origin && git merge origin/main`（禁用 rebase），按仓库规则无损解决冲突并推送 `origin axiom-async-computations`；
    2. 合并后在分支上完成 `check_q06_gates.mjs` 按 `[c6]` 复评口径的精确修订与 `4` 负向 + `1` 正向资格化对照（留证 `evidence/cycle-6/check_q06_gates_controls.log`），并通过全量 `bash scripts/ci.sh`、`check_q06_contracts.mjs . --contract all`（`12/12`, `gatesExit=0`）、`check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150`（`gatesExit=0`）与 `check_q06_gates.mjs .`（`0` 阻塞失败、`0` 写边界违例、`0` 孤儿 PG 库、`outOfScopeBaselineNotes` 透明呈现 `OOS-01`、`src/runtime/pkg.generated.mbti` 既有行零删除）；
    3. 已通过 `gh pr create --fill` 与 `gh pr merge --merge` 将分支合入 `main`（合入后 `git fetch origin` 下 `origin/main` 包含完整 `Q-06` 交付代码、测试与修订后的 `check_q06_gates.mjs`）；
    4. 独立验收者在 `origin/main` 的干净克隆上核验全量 `bash scripts/ci.sh`、`check_q06_contracts.mjs . --contract all --skip-boundary`、`check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150 --skip-boundary` 与 `check_q06_gates.mjs . --skip-boundary` 全部退出码 `0`（由 Cycle 7 验收者完成并退休 `R-06`）。
- **要成立的不变量与输入范围**：
  1. **合并策略与隔离约束（`REQ-08` / `REQ-10` / `[c6]` 复评裁决 `OOS-01`）**：
     - 严格执行 `git fetch origin && git merge origin/main`（**严禁** `rebase`）；严禁修改 `src/activity/**` 等禁止目录及主仓库根队列文档 `docs/axiom-roadmap/axiom-roadmap.md`；若在合并 PR 前 `origin/main` 有新提交，再次执行 `git fetch origin && git merge origin/main` 后重跑全部门禁；
     - 按 `[c6]` 独立评审裁决精确修订 `docs/axiom-async-computations/reference/check_q06_gates.mjs`：
       - `findPerceusMutableCycles` 区分 `directMutable`（含 `mut` 字段或 `Ref[...]`）与 `containerOnly`（无 `mut`/无 `Ref`，仅 `Array`/`FixedArray`/`Map`/`HashMap`/`HashSet`/`Set`）；
       - `directMutable` 环及全部通用门禁（DAG、FFI、`5432`、全局可变状态、deprecated derive、`src/core` 不可变、`EMPTY_PACKAGE`、`MISSING_MBTI`、写目录边界、PG 零孤儿库）在 `src/**` **全部发现包**上维持硬阻断（`failed`）；
       - `containerOnly` 环在 `Q-06` 可写包（`src/async_computations`、`src/runtime`）与基础包（`src`、`src/core`、`src/driver`、`src/storage`）维持硬阻断（`failed`）；
       - 仅对 `REQ-08` 禁止修改且未被本任务改动的并行兄弟包（`src/activity`、`src/computations`、`src/migration`）中的 `containerOnly` 递归值树，透明输出至顶层 JSON 字段 `outOfScopeBaselineNotes`（`code: "OUT_OF_SCOPE_CONTAINER_TREE_CYCLE"`，附 `member`、`detail`、`owner`、`nonBlockingBasis`），绝不隐藏、不计入 `failed`；
     - 在隔离 `/tmp` 副本上对修订后的 `check_q06_gates.mjs` 执行 `4` 负向 + `1` 正向资格化对照并留证 `docs/axiom-async-computations/evidence/cycle-6/check_q06_gates_controls.log`：(a) `src/async_computations` 注入 `Array[...]` 环 → `exit=1` (`PERCEUS_MUTABLE_CYCLE`)；(b) `src/runtime` 注入 `Array[...]` 环 → `exit=1` (`PERCEUS_MUTABLE_CYCLE`)；(c) `src/activity` 注入 `mut`/`Ref[...]` 环 → `exit=1` (`PERCEUS_MUTABLE_CYCLE`)；(d) 修改 `src/activity` 任意文件 → `exit=1` (`WRITE_BOUNDARY_VIOLATION`)；(e) 当前合并树正向运行 → `exit=0`、`failedCount=0`、`unknownCount=0`、`outOfScopeBaselineNotes.length == 2`；
     - 合并后 `check_q06_gates.mjs .` 必须退出码 `0`（`failedCount == 0`, `unknownCount == 0`, `writeBoundary.violations == []`, `orphanDbsForWorktree == []`），且 `src/runtime/pkg.generated.mbti` 相对合并后 `origin/main` 零破坏既有签名。
  2. **合并后全量回归与扩展压测（`REQ-07` / `REQ-09`）**：
     - 在合并最新 `origin/main` 且包含修订后 `check_q06_gates.mjs` 的提交上通过 `bash scripts/ci.sh`（覆盖主干全量既有包 + `src/async_computations` 在 `wasm-gc` / `native` / `js` 双库全绿）、`check_q06_contracts.mjs . --contract all`（不带 `--skip-gates`，`12/12`, `unknownCount = 0`, `gatesExit = 0`）以及 `check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150`（不带 `--skip-gates`，150 种子 SQLite + 真实 PG 双后端零失败，`gatesExit = 0`）。
  3. **PR 合入 `main` 与标 `M-03` 为 `待审`（`REQ-10`）**：
     - 推送最新检查点至 `origin axiom-async-computations`，在设计文档中将 `M-03` 状态标为 `待审`，留证至 `docs/axiom-async-computations/evidence/cycle-6/` 并填写「工作者提案」，在合并提交通过全部门禁后经 `gh pr create --fill` 与 `gh pr merge --merge` 合入 `main`（确保 `origin/main` 上已包含全部可验收的产品代码、测试、修订后的判定器 `check_q06_gates.mjs` 与 `M-03` 交付提交，且明确记录已合入 `origin/main` 的 merge commit SHA 与 PR 编号供独立验收者核验）。
- **判定标准与完成条件**：
  - `git fetch origin` 后确认 PR 已通过 `gh pr merge --merge` 合入 `origin/main`（`git log --merges -n 5 origin/main` 可见合并提交，代码与修订后的 `check_q06_gates.mjs` 提交为 `origin/main` 祖先）；
  - `docs/axiom-async-computations/evidence/cycle-6/check_q06_gates_controls.log` 证实 `4` 负向 + `1` 正向对照全部命中；
  - 合并前分支在 `check_q06_gates.mjs .`、`check_q06_contracts.mjs . --contract all`、`--fuzz-seeds 150`（均不带 `--skip-gates`）与 `bash scripts/ci.sh` 上全部退出码 `0` 并留证至 `docs/axiom-async-computations/evidence/cycle-6/`；
  - `M-03` 标为 `待审`（不标 `已完成`，不标 `R-06` 为 `已退休`，由 Cycle 7 独立验收者在 `origin/main` 干净克隆核验后更新）；
  - 推送检查点至 `origin axiom-async-computations` 并填写「工作者提案」。
- **下一圈（Cycle 7）可二元判定预期**：
  1. **主干合入与门禁资格化预期**：`origin/main` 已包含经 `gh pr merge --merge` 合入的完整 `Q-06` 代码、测试与修订后的 `check_q06_gates.mjs`（非 rebase 线性覆盖）；`check_q06_gates_controls.log` 4 负向 + 1 正向对照成立且经验收者独立核验；在 `origin/main` 干净克隆上 `check_q06_gates.mjs . --skip-boundary` 退出码 `0`（`failedCount == 0`, `unknownCount == 0`, `outOfScopeBaselineNotes.length == 2` 透明呈现 `OOS-01`, `0` 孤儿 PG 库）；
  2. **契约与扩展模糊压测预期**：在 `origin/main` 干净克隆上 `check_q06_contracts.mjs . --contract all --skip-boundary`（不带 `--skip-gates`）退出码 `0`（`12/12` 单元在 `native`/`js` 双后端等量通过，`unknownCount == 0`, `gatesExit == 0`），且 `check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150 --skip-boundary`（不带 `--skip-gates`）退出码 `0`（150 种子 SQLite + 真实 PG 双后端零失败，`gatesExit == 0`）；
  3. **最终门禁与收口预期**：在 `origin/main` 干净克隆上 `bash scripts/ci.sh` 退出码 `0`（`moon fmt --check`、`moon info` 零漂移、`moon check --deny-warn`、`wasm-gc`、`native`、`js` 全绿），`m03-main-integration-gates-remaining` 归零（`0`），满足将 `M-03` 标为 `已完成`、退休 `R-06` 并将任务状态置为 `已完成` 的全部条件。
- **预计投入**：工作者继续完成 `M-03 Step 3.2` 活动墙钟 `10–15 min`；独立验收者（Cycle 7 `origin/main` 干净克隆最终核验）`8–12 min`。

## 门禁

- **本步合并前在分支上应绿**（`M-03 Step 3.2`）：
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs .`（`failedCount == 0`, `unknownCount == 0`, `writeBoundary.violations == []`, `orphanDbsForWorktree == []`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all`（退出码 `0`，`12/12` 通过，`unknownCount == 0`, `gatesExit == 0`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150`（退出码 `0`，`3/3` 通过，`0` 失败）
  - `bash scripts/ci.sh`（退出码 `0`，零失败）
- **合入 `main` 后在 `origin/main` 干净克隆上最终应绿**（Cycle 7 验收）：
  - `node docs/axiom-async-computations/reference/check_q06_gates.mjs . --skip-boundary`（退出码 `0`，`failedCount == 0`、`unknownCount == 0`、`outOfScopeBaselineNotes.length == 2` 透明输出 `OOS-01`、`0` 孤儿 PG 库）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract all --skip-boundary`（退出码 `0`，`12/12` 通过，`unknownCount == 0`, `gatesExit == 0`）
  - `node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150 --skip-boundary`（退出码 `0`，150 种子零失败，`gatesExit == 0`）
  - `bash scripts/ci.sh`（退出码 `0`，全量包 `wasm-gc` / `native` / `js` 全绿）

## 工作者提案

- **本步做了什么（`M-03 Step 3.2`）**：
  1. 提交 Cycle 5 验收与 Cycle 6 派发状态文档（`e696c9b`），严格执行 `git fetch origin && git merge --no-edit origin/main`（禁用 rebase，生成标准双父合并提交 `611beb0`，无冲突引入 `origin/main` `9841612` 及 `Q-05` `src/activity/**`）；核验 `src/runtime/pkg.generated.mbti` 相对 `origin/main` 既有行删除数为 `0`（仅新增 `+17` 行），写边界严格限定在允许目录内（零修改 `src/activity/**` 等禁止路径）。
  2. 合并后发现原 `check_q06_gates.mjs` 对 `origin/main` 范围外包 `src/activity` 的 2 处无 `mut`/无 `Ref` 递归容器树报 `PERCEUS_MUTABLE_CYCLE`，按「对话边界」向主 agent 提问并等待运行期复评（`[c6]`）具约束力裁决，绝未擅自修改 `src/activity/**` 或未经授权改动冻结判定器。
  3. 严格按 `[c6]` 独立评审裁决修订 `docs/axiom-async-computations/reference/check_q06_gates.mjs`：在 `findPerceusMutableCycles` 区分 `directMutable`（`mut` 字段或 `Ref[...]`，全量 `src/**` 硬阻断）与 `containerOnly`（`Array`/`FixedArray`/`Map`/`HashMap`/`HashSet`/`Set`，`Q-06` 包与基础包及任何被改动的兄弟包硬阻断，仅未改动的并行兄弟包 `src/activity`/`src/computations`/`src/migration` 透明记录至顶层 `outOfScopeBaselineNotes` 附 `code: "OUT_OF_SCOPE_CONTAINER_TREE_CYCLE"`、`member`、`detail`、`owner`、`nonBlockingBasis`）。
  4. 在隔离 `/tmp` 克隆完成 `4` 负向（细分为 `6` 项：`src/async_computations` 注入 `Array` 环、`src/runtime` 注入 `Array` 环、`src/activity` 分别注入 `mut` 环与 `Ref[...]` 环且用 `--skip-boundary` 隔离校验、修改 `src/activity/types.mbt` 触发写边界与环检查）+ `1` 正向（默认与 `--skip-boundary` 双口径 `exit=0`, `failedCount=0`, `unknownCount=0`, `outOfScopeBaselineNotes.length == 2`）资格化对照并留证 `docs/axiom-async-computations/evidence/cycle-6/check_q06_gates_controls.log`（`allPassed: true`, `6/6`）。
  5. 不带 `--skip-gates` 完整执行并通过全部门禁与回归测试，确认 `origin/main` 无新提交后在设计文档中将 `M-03` 标为 `待审`（未标 `已完成`，未提前退休 `R-06`），提交检查点 `74217b9` 并推送至 `origin axiom-async-computations`。
  6. 执行 `gh pr create --fill --base main --head axiom-async-computations` 创建 PR #2（`https://github.com/fluxionlab/axiom/pull/2`），经 `gh pr merge --merge` 合入 `main`：
     - **已合入 `origin/main` 合并提交 SHA**：`f1fa9c2bbd7dd90790fe5607810c44466ace3121`（`f1fa9c2 Merge pull request #2 from fluxionlab/axiom-async-computations`）
     - **合入分支顶端检查点 SHA**：`74217b9dbdff3ba78b1ea703bc12ad9d5b12abfe`（已核实 `git merge-base --is-ancestor 74217b9 origin/main` 成立）
     - **合并 `origin/main` 双父提交 SHA**：`611beb0`
- **实际投入**：活动墙钟约 `10 min`（不含等待主 agent / 运行期复评的 ~8 min 挂起时间；在预计 `10–15 min` 内）。
- **对照预期的完成情况**（全部留证于 `docs/axiom-async-computations/evidence/cycle-6/`）：
  - `check_q06_gates_controls.log`：`allPassed = true`（`6/6` 负向 + 正向对照全命中）；
  - `check_q06_gates.log`：退出码 `0`（`passedCount = 10`, `failedCount = 0`, `unknownCount = 0`, `outOfScopeBaselineNotesCount = 2` 透明输出 `OOS-01`, `writeBoundary.violations = []`, `orphanDbsForWorktree = []`, `totalAxiomTestDbs = 0`）；
  - `check_q06_contracts_all.log`（不带 `--skip-gates`）：退出码 `0`（`12/12` 通过，`native 151/151`, `js 151/151`, `unknownCount = 0`, `gatesExit = 0`）；
  - `check_q06_contracts_c3_150seeds.log`（不带 `--skip-gates`）：退出码 `0`（`fuzzSeeds = 150`, `3/3` 通过，`native 12/12`, `js 12/12`, `unknownCount = 0`, `gatesExit = 0`）；
  - `ci.log`（`bash scripts/ci.sh`）：退出码 `0`（`moon fmt --check` 通过、`moon info` 零漂移、`moon check --deny-warn` `native`/`js` 双过、`wasm-gc 10/10`、`native 151/151`、`js 151/151`）；
  - `runtime_mbti_diff.log`：`src/runtime/pkg.generated.mbti` 相对 `origin/main` 既有行删除数 `0`；
  - PR #2 已通过 `gh pr merge --merge` 合入 `origin/main`（`f1fa9c2`），`M-03` 已标为 `待审`。
- **进度量的本步值及来源**：
  - `m03-main-integration-gates-remaining(down)`：由 `4` 推进至 `1`（4 项主干集成门禁中，前 3 项——合并 `origin/main` 并推送、修订与资格化 `check_q06_gates.mjs` 并通过全量 CI/`12/12` 契约/`150` 种子压测、经 PR #2 `gh pr merge --merge` 合入 `main`——已由本步实测完成；剩余第 4 项交由 Cycle 7 独立验收者在 `origin/main` `f1fa9c2` 干净克隆上复验并归 `0`）。
- **下一步提案及理由**：
  - 提案交由 **Cycle 7 独立验收者** 在 `origin/main`（`f1fa9c2`）的干净克隆上执行最终全量核验（`check_q06_gates.mjs . --skip-boundary`、`check_q06_contracts.mjs . --contract all --skip-boundary`、`check_q06_contracts.mjs . --contract 3 --pkg src/async_computations --fuzz-seeds 150 --skip-boundary`、`bash scripts/ci.sh` 与门禁控件核验），全部通过后将 `m03-main-integration-gates-remaining` 归 `0`、将 `M-03` 标为 `已完成`、退休 `R-06` 并将任务状态置为 `已完成`。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及得到的回答**：
  - **问题**：合并 `origin/main`（`611beb0`）引入范围外并行包 `src/activity` 后，冻结判定器 `check_q06_gates.mjs` 对 `src/activity/{state,types}.mbt` 的 2 处无 `mut`/无 `Ref` 递归容器树报 `PERCEUS_MUTABLE_CYCLE`，询问如何处置。
  - **回答**：主 agent 按「对话边界」提请独立评审（Cycle 6 运行期复评）并转达具约束力裁决：严禁修改 `src/activity/**`（记为范围外基线 `OOS-01`），按 `directMutable` vs `containerOnly` 精确修订 `check_q06_gates.mjs`（透明输出 `outOfScopeBaselineNotes`），先在 `/tmp` 完成 `4` 负向 + `1` 正向资格化对照，再不带 `--skip-gates` 重跑全量门禁、契约、150 种子压测与 CI 后合入 PR。本步已严格按裁决逐项落实。
