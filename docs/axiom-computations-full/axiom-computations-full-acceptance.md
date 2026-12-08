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

（待 `M-03 Step 3.2` 工作者完成后填写。）
