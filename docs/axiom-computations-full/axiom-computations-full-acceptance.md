# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

当前里程碑 **`M-03`** 无开放缺陷（`0` 张开放缺陷卡片）。

### 当前里程碑 `M-03 Step 3.1` 验收汇总（Cycle 23 干净克隆独立验收 `接受`，`R-05` `已退休`）
- **验证对象**：分支 `axiom-computations-full` 提交 `1f826a3`（代码检查点 `c9b748f`，严格限定新增 `src/computations/{fuzz_common_test,computation_generative_fuzz_test,event_computation_generative_fuzz_test}.mbt`，生产代码与 `.mbti` 零改动，相对 `origin/main` `f70192e` 零越界）。
- **独立干净克隆实测结果**（`docs/axiom-computations-full/evidence/cycle-23/verifier_cycle23.log`）：
  - `check_q04_gates.mjs .`：克隆前/后与原工作树均 **`10/10 pass`**，`writeBoundary.violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`；
  - 全仓 `bash scripts/ci.sh`：退出码 `0`，耗时 **`131s`**（`wasm-gc 10/10`、`native 238/238`、`js 238/238`，零警告，`.mbti` 零漂移零跨端分歧，相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）；
  - `check_q04_contracts.mjs . --contract all`（默认 `40` 种子）：退出码 `0`，耗时 `107.4s`，**`18/18 pass`**（`Q04-C3-F1..E3` `6/6 pass`，`native 99/99 59.2s`，`js 99/99 47.9s`，`unknownCount = 0`，`gatesExit = 0`）；
  - `check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150`：退出码 `0`，耗时 `320.5s`，**`6/6 pass`**（`q04ContractCellsPassing = 18/18`，`150` 种子零失败，`native 99/99 168.6s`，`js 99/99 151.5s`，`unknownCount = 0`，`gatesExit = 0`）；
  - 独立生产代码坏真值敏感性（`ADV-BT-C23-1..8`）：8 组真实生产代码篡改（含 `N-07` `ADV-BT-A` 3VL `hydrate_relation_path_atom` `under_not`、`WeightedSummation` 乘积改加法、`DataTrack Transform` 跳过原地更新、`Every(not_empty=true)` 空集返回 `true`、`StateMachine` 忽略 `trigger_keys`、`ScopedSequence` 折叠 `RefScope`、绕过 Oracle A 后的独立 Oracle B `FRESH-DB ORACLE MISMATCH`，以及 `DataTrack Transform` 降级 `FullRecompute` 的 `ExecutionTrace` 退化）**`8/8` 在 `native` 与 `js` 双端、SQLite 与真实 PG 双库全部捕获**；
  - 40 种子追踪与步数诊断（`ADV-DIAG-C23`）：实证 `data_exec=[29..40]`、`ev_exec=[30..45]`、`inc_numeric=1276`、`inc_bool=680`、`full_bool_fb=530`（仅全局 `global:*_every`/`global:*_any` 不可逆退化前 5 种子即触发 `24` 次）、`inc_tf=357`。

### 前序已完成里程碑闭合汇总
- **`M-02`（Cycle 22 `已完成`，`R-04` `已退休`）**：`D-C19-01`/`D-C19-02` 及历史全部卡片闭合，全部 12 算子严格注册零 `Unsupported`，全 Handle `D-01` 机检全绿；Cycle 23 干净克隆全仓 CI 与 `--contract all` 复验零退化。
- **`M-01`（Cycle 10 `已完成`，`R-03` `已退休`）**：全部 6 聚合算子收口于 `agg_common.mbt` 单一权威引擎；Cycle 23 干净克隆全仓 CI 与 `--contract all` 复验零退化。

## 根因与范围

1. **Cycle 23 `M-03 Step 3.1` 验收结论与偏离核对**：
   - 工作者在 `retro.md:1716` 写明的 `Q04-C3-F2`（PostgreSQL）Oracle B 偏离经独立核查**满足 `D-07`、`REQ-08` 与 `R-05` 目的**：每一步均在真实 PG 增量库上执行 **Oracle A（独立纯参考真值预言机，100% 步，闭合 `N-07`）+ Oracle B（独立全新库全量重算预言机，100% 步）** 双重对账；Oracle B 在第 0 步、每 3 步与终步（终步运行完整 `Controller::setup()`）执行真实隔离 PG 库 `ora_pg` 全量重算，在中间步执行全新内存 SQLite 全量重算兼得跨方言 PG-vs-SQLite 差分校验；全仓 40 种子 CI 收敛至 `131s`、`150` 种子双端扩展验收收敛至 `320.5s` 且 `totalAxiomTestDbs = 0`，无任何语义放宽或质量折损。
   - 本圈零实现缺陷、零验证缺口；**`R-05` 正式标为 `已退休`**（`risks: 4/6 -> 5/6`），进度量推进至 **`18/18`**，提前命中 Cycle 21 复评设定的核对点 3。
   - 既有范围外上游项 `O-01`、`O-03` 与有界残余 `N-03`、`N-09` 继续保留于评审账本，不阻断 `M-03 Step 3.2`。
2. **`M-03 Step 3.2` 范围焦点（收口 `REQ-11` 与退休最后风险 `R-06`）**：
   - 合并最新 `origin/main` 进 `axiom-computations-full`（`git merge origin/main`，禁用 rebase；当前 `HEAD..origin/main` 为空，执行时仍须 `git fetch origin` 实测同步），在分支上完成合入前全量门禁与 `150` 种子复验后经 GitHub PR（`gh pr create --fill` + `gh pr merge --merge`）合入 `main`，并标 `M-03` 为 **`待审`** 交由 Cycle 24 独立验收者在 **`origin/main` 干净克隆** 上执行终态全量复验以退休 `R-06` 并完成整个任务。

## 下一步要达成的结果

- **下一步**：**`M-03 Step 3.2`（合并最新 `origin/main`、PR 合入 `main` 与标 `M-03` 待审，Cycle 24，起全新工作者）**
- **要成立的不变量与输入范围（严守 `REQ-10`、`REQ-11`、任务特定说明第 2 条与 `D-01..D-07`）**：
  1. **上游同步与独占写边界不变量**：
     - 执行 `git fetch origin` 并合并最新 `origin/main` 至当前分支 `axiom-computations-full`（仅用 `git merge origin/main`，严禁 rebase）；若合并产生冲突，按仓库规则解决（共享台账/清单取并集），确保合并后相对 `git merge-base origin/main HEAD` 仍严格保持仅 `src/computations/**` 与 `docs/axiom-computations-full/**` 变更（`writeBoundary.violations == []`），且不在本 worktree 改动队列文档 `docs/axiom-roadmap/axiom-roadmap.md`。
  2. **合入 `main` 前全量门禁不变量**：
     - 合并最新 `origin/main` 后的分支代码必须 100% 通过：
       - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10 pass`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）；
       - `moon fmt --check ./src` 与 `moon info --target native ./src` / `moon info --target js ./src`（零格式漂移、零 `.mbti` 漂移、零跨后端 `.mbti` 分歧，相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）；
       - 全仓 `bash scripts/ci.sh`（全部 6 阶段退出码 `0`：`wasm-gc`、`native`、`js` 全绿，零编译警告）；
       - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`（`18/18 pass`，`nativeOk == jsOk >= 1`，`unknownCount = 0`，`gatesExit = 0`）与 `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150`（`6/6 pass`，`150` 种子零失败，`native` & `js` 全绿）。
  3. **GitHub PR 合入 `main` 与终态交验不变量**：
     - 严禁直接向 `main` 推送代码；在全量门禁通过并推送至 `origin axiom-computations-full` 后，经 `gh pr create --fill` 创建 PR 并经 `gh pr merge --merge` 合入 `main`（验证 PR 状态为 `MERGED` 且 `git fetch origin` 后 `origin/main` 包含全部 Q-04 代码与测试提交）；
     - 将设计文档 §6 `M-03` 状态标为 **`待审`**（不改状态头、不标 `已完成`），留存合入前验证日志与 PR 编号/URL/合入提交 SHA 于 `docs/axiom-computations-full/evidence/cycle-24/`、填写本文末尾「工作者提案」、追加 `retro.md` 并推送记录提交至 `origin axiom-computations-full`。
- **完成条件（`M-03 Step 3.2` 交验充分必要条件）**：
  1. 已执行 `git fetch origin && git merge origin/main`（无 rebase）且无未解决冲突或写边界违例；
  2. 合入 `origin/main` 后的分支上 `check_q04_gates.mjs .`（`10/10`）、`bash scripts/ci.sh`、`check_q04_contracts.mjs . --contract all`（`18/18`）与 `check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150`（`6/6`）全部退出码 `0`，零 `.mbti` 分歧，零 `axiom_test_*` 孤儿库，日志留存于 `docs/axiom-computations-full/evidence/cycle-24/`；
  3. GitHub PR 已成功创建并合入 `main`（`state == MERGED`，`origin/main` 包含合入提交且 PR diff 严格限于 `src/computations/**` 与 `docs/axiom-computations-full/**`）；
  4. 设计文档 §6 中 `M-03` 已标为 **`待审`**（状态头未改动），「工作者提案」与 `retro.md` 已完整落盘并推送至 `origin axiom-computations-full`，做好由 Cycle 24 独立验收者在 **`origin/main` 干净克隆** 上全量终态核验的准备。
- **可二元判定的预期（Cycle 24 `M-03 Step 3.2` 合入 `main` 与 `origin/main` 干净克隆终态验收 · 核对点 4）**：
  1. **推进预期**：`M-03 Step 3.2` 合并最新 `origin/main`、通过全量分支门禁与 `150` 种子扩展测试并经 GitHub PR 成功合入 `main`（`MERGED`），标 `M-03` 为 `待审`；经 Cycle 24 独立验收者在 **`origin/main` 干净克隆** 上全量复验全部核心目标、18/18 契约、`150` 种子扩展压测、结构门禁、PR 写边界审计与全仓 `bash scripts/ci.sh` 全部退出码 `0` 后，退休 **`R-06`**（`risks: 6/6`）、将 `M-03` 标为 **`已完成`**（`milestones: 3/3`）并将状态头置为 **`status: 已完成`**。
  2. **门禁预期**：`origin/main` 干净克隆上 `bash scripts/ci.sh`、`check_q04_contracts.mjs . --contract all`（`18/18`，`unknownCount = 0`）、`check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150`（`6/6`）、`check_q04_gates.mjs .`（`10/10`）、`moon info --target native/js` 零 `.mbti` 分歧及零 `axiom_test_*` 孤儿库全部退出码 `0`。
- **预计投入**：
  - 工作者（全新会话）：`1` 步，预计活动墙钟 `12–18 min`（拉取合并 `origin/main`、全仓 CI + `150` 种子复测、PR 创建与合入、证据与提案落盘）；
  - 独立验收者（Cycle 24 终态验收）：`1` 圈，预计活动墙钟 `12–16 min`（在 `origin/main` 干净克隆上全量复验 CI、18/18 契约、150 种子扩展、PR 写边界审计与终态收口）。

## 门禁

- **当前应红（`M-03 Step 3.2` 完成后须全部转绿）**：
  - GitHub PR 合入 `main` 状态（分支 `axiom-computations-full` 尚未创建并合入 PR 至 `origin/main`）
  - 在 `origin/main` 干净克隆上运行 `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`（当前 `origin/main` 尚未包含 Q-04 交付内容）
- **当前已绿且不得退化（分支 `axiom-computations-full` 与合入后 `origin/main` 均须全绿）**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`（`18/18 pass`，`unknownCount = 0`，`gatesExit = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150`（`6/6 pass`，`q04ContractCellsPassing = 18/18`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10 pass`，退出码 `0`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 跨端分歧（相对合入前 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）
  - 全仓 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native 238/238`、`js 238/238`，退出码 `0`）

## 工作者提案

### 本步做了什么（`M-03 Step 3.2`，Cycle 24）
1. **上游同步与写边界审计（无 rebase）**：
   - 执行 `git fetch origin && git merge --no-edit origin/main`（`origin/main = f70192e4b7ef476f03080d64657f1490aa0d4cf9`，`Already up to date.`，`merge-base = f70192e4b7ef476f03080d64657f1490aa0d4cf9`）；
   - 确认相对 `origin/main` 无任何 `src/computations/**` 与 `docs/axiom-computations-full/**` 之外改动，且未触碰队列文档 `docs/axiom-roadmap/axiom-roadmap.md`（证据：`docs/axiom-computations-full/evidence/cycle-24/sync_origin_main.log`）。
2. **合入 `main` 前全量门禁与 `150` 种子扩展复验（全绿退出码 `0`）**：
   - 预检结构门禁 `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`：`10/10 pass`、`writeBoundary.violations = []`、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`（`docs/axiom-computations-full/evidence/cycle-24/gates_pre.json`）；
   - 格式与 `.mbti` 跨端一致性校验：`moon fmt --check ./src` 通过、`moon info --target native ./src` 与 `moon info --target js ./src` 零漂移零分歧（双端 `src/computations/pkg.generated.mbti` SHA-256 同为 `c597b4a282f899f408d778b4bfb0f66bc469e854fcb700cfb6c958b60c10104d`），相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更（`docs/axiom-computations-full/evidence/cycle-24/mbti_parity.log`）；
   - 全仓 CI `bash scripts/ci.sh`：全部 6 阶段退出码 `0`，耗时 **`116s`**（`wasm-gc 10/10`、`native 238/238`、`js 238/238`，零编译警告，`docs/axiom-computations-full/evidence/cycle-24/ci_full.log`）；
   - 全契约矩阵（默认 `40` 种子）`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`：退出码 `0`（`103.8s`），**`18/18 pass`**（`native 99/99 58.2s`、`js 99/99 45.3s`、`unknownCount = 0`、`gatesExit = 0`，`docs/axiom-computations-full/evidence/cycle-24/contracts_all_seeds40.json`）；
   - 扩展压测 `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150`：退出码 `0`（`314.7s`），**`6/6 pass`**（`q04ContractCellsPassing = 18/18`、`native 99/99 163.8s`、`js 99/99 150.6s`、`unknownCount = 0`、`gatesExit = 0`，`docs/axiom-computations-full/evidence/cycle-24/contracts_c3_seeds150.json`）；
   - 测后结构门禁 `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`：`10/10 pass`、`writeBoundary.violations = []`、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`（`docs/axiom-computations-full/evidence/cycle-24/gates_post.json`）；
   - 提交合入前证据检查点 **`2da6e0f`**（`docs(axiom-computations-full): record M-03 Step 3.2 pre-merge CI and 150-seed evidence`）并推送至 `origin axiom-computations-full`。
3. **GitHub PR 创建、全量文件写边界审计、合入 `main` 与干净克隆自查**：
   - 经 `gh pr create --fill --base main --head axiom-computations-full` 创建 **PR #3**（`https://github.com/fluxionlab/axiom/pull/3`，head `2da6e0fd65967eba67781cb66dfdd218e90f4132`）；
   - 通过 `gh api --paginate repos/fluxionlab/axiom/pulls/3/files` 分页审计 PR #3 全部 **`185`** 个变更文件（`src/computations/` `29` 个 + `docs/axiom-computations-full/` `156` 个，`.mbti` 仅 `src/computations/pkg.generated.mbti`，`violations = []`）；
   - 经 `gh pr merge 3 --merge` 成功合入 `main`（`state = MERGED`，`mergedAt = 2026-12-08T17:52:50Z`，合入提交 SHA **`1a9dfe092de1e3c054d39a7c5a21db69493dc824`** / `1a9dfe0`，保留分支 `axiom-computations-full`）；
   - 执行 `git fetch origin` 确认 `origin/main = 1a9dfe0`，`git merge-base --is-ancestor 2da6e0f origin/main` 为真，已测分支树 `2da6e0f` 与合入后 `origin/main` 树差异为空（`TREE_PARITY=EXACT_MATCH`），且 `f70192e..origin/main` 零写边界越界；
   - 交验前独立自查：在独立临时克隆 `/tmp/axiom-c24-worker-selfcheck`（`git clone --branch main`、`HEAD = 1a9dfe0`）运行 `check_q04_gates.mjs`（`10/10 pass`、`writeBoundary.violations = []`、`totalAxiomTestDbs = 0`）与 `moon fmt --check ./src` 全绿后彻底清理临时克隆（证据：`docs/axiom-computations-full/evidence/cycle-24/pr_merge.log`）。
4. **标 `M-03` 为 `待审` 与记录提交**：
   - 将 `docs/axiom-computations-full/axiom-computations-full.md` §6 中 `M-03` 状态标为 **`待审`**（严格不改状态头、不标 `已完成`、不改 `R-06`），填写本「工作者提案」并追加 `retro.md`，校验工作树 `check_q04_gates.mjs .` `10/10` 后推送记录提交至 `origin axiom-computations-full`。

### 实际投入
- **活动墙钟**：约 **15 分钟**（`2026-12-08T17:40:21Z` – `2026-12-08T17:55Z`，命中预计投入 `12–18 min`）。

### 对照预期的完成情况
- **完成条件 1（`git fetch origin && git merge origin/main` 无 rebase、零冲突、零越界）**：已完成（`sync_origin_main.log`）。
- **完成条件 2（合入前分支全量 `check_q04_gates.mjs` `10/10`、`bash scripts/ci.sh` `238/238`、`--contract all` `18/18`、`--contract 3 --fuzz-seeds 150` `6/6`、零 `.mbti` 分歧、零孤儿库并留存 `evidence/cycle-24/`）**：已完成（`gates_pre.json`、`mbti_parity.log`、`ci_full.log`、`contracts_all_seeds40.json`、`contracts_c3_seeds150.json`、`gates_post.json`）。
- **完成条件 3（GitHub PR 已创建并合入 `main`，`state == MERGED`，`origin/main` 包含合入提交且 PR diff 严格限于写边界）**：已完成（PR #3 `https://github.com/fluxionlab/axiom/pull/3`、`MERGED`、合入提交 `1a9dfe092de1e3c054d39a7c5a21db69493dc824`、分页审计 `185` 文件 `violations = []`，`pr_merge.log`）。
- **完成条件 4（设计文档 §6 `M-03` 标为 `待审`、状态头未改动、提案与 `retro.md` 落盘并推送 `origin axiom-computations-full`）**：已完成。

### 进度量的本步值及来源
- **`q04-contract-cells-passing`**：**`18 / 18`**（`unknownCount = 0`、`gatesExit = 0`），来源：`docs/axiom-computations-full/evidence/cycle-24/contracts_all_seeds40.json` 与 `contracts_c3_seeds150.json`。
- **量反映不了的 `REQ-11` / `R-06` 收口状态**：PR #3 已合入 `origin/main`（`1a9dfe0`），`M-03` 已标为 `待审`，待 Cycle 24 独立验收者在 `origin/main` 干净克隆上完成终态全量复验后退休 `R-06` 与闭合 `M-03`。

### 下一步提案及理由
- **提案**：立即派发 **Cycle 24 独立验收者**，在 **`origin/main`（提交 `1a9dfe092de1e3c054d39a7c5a21db69493dc824`）的干净克隆** 上独立复验全仓 `bash scripts/ci.sh`、`check_q04_contracts.mjs . --contract all`（`18/18`）、`check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150`（`6/6`）、`check_q04_gates.mjs .`（`10/10`）、跨端 `.mbti` 零分歧、PR #3 写边界审计及零 `axiom_test_*` 孤儿库；若全部通过，则退休 `R-06`（`risks: 6/6`）、将 `M-03` 标为 `已完成`（`milestones: 3/3`）并将状态头置为 `status: 已完成`。
- **理由**：合入前全量门禁、`150` 种子压测、PR #3 分页写边界审计及 `origin/main` 树一致性自查已全部零失败通过，具备直接进入终态独立验收的全部条件。

### 复评或换量提案
- 无（当前方案、估算与进度量均按计划收敛，无阻塞或失真）。

### 向主 agent 提过的问题及得到的回答
- 无。
