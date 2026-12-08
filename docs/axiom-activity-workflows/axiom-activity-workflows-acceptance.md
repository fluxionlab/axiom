# Activity 多步交互工作流、Gateway 编排与工作流生成式模糊测试（Q-05）— 验收记录

> 每圈覆盖，保留四个常设段落与末尾「工作者提案」段。本版本由 **Cycle 4 独立验收者**（结论：**`接受`**，进度量推进至 `14/15`，`M-03` 保持 `开放`、`R-05` 保持 `开放`，`next-step` 推进至 `M-03 Step 3.2`）写入。

## 未闭合缺陷

无（Cycle 4 独立验收在 commit `b6c6caf` 干净克隆上完整复验 40 种子与 150 种子 `--contract all` `14/15`、`check_q05_gates.mjs` `G1..G7` `7/7`、双判定器负向自测、全量 `bash scripts/ci.sh` 以及独立生产代码坏真值注入对抗验证全绿，零阻塞缺陷）。

## 根因与范围

- **Cycle 4 独立复验摘要**：
  - 验证对象：commit `b6c6caf8edce624aed45298421c8cb3d3bdd2d11`（含代码检查点 `4fd76f08df2d7707f01fd2d3be111a0446a5411f`）的隔离干净克隆 `/tmp/axiom-q05-verify-c4`（`origin/main` = `d61f6a07e67f9b85fe999b572cbaa0ab913fc333`）。
  - 实测结果：
    - `check_q05_gates.mjs .` → 退出码 `0`（`G1..G7` **7/7 `passed`**，越界改动 `[]`，`src/activity/` 14 文件静态卫生 0 违规，`moon fmt` 零漂移，`moon info` native/js 零漂移，`moon check --deny-warn` native/js 零警告，`src/core` `wasm-gc` 10/10 通过，PG 隔离库孤儿数为 `0`）。
    - 双判定器 `--self-test-negative` → 退出码均为 `0`（8/8 + 8/8 探针全部通过）。
    - `check_q05_contracts.mjs . --contract all`（默认 40 种子）→ `passedCount = 14`（`Q05-C1-Z1..Z5`、`Q05-C2-Z1..Z5`、`Q05-C3-Z1..Z4` 全部 `passed`）、`failedCount = 0`、`unknownCount = 1`（仅 `Q05-C3-Z5` 未合入 `main`）、`runHealth.healthy = true`、`unknownTaggedTests = []`、`native 25/25 (9582 ms cold)` / `js 25/25 (3058 ms)`。
    - `check_q05_contracts.mjs . --contract all --fuzz-seeds 150` → `passedCount = 14`、`failedCount = 0`、`unknownCount = 1`（仅 `Q05-C3-Z5`）、`runHealth.healthy = true`、`unknownTaggedTests = []`、`fuzzSeeds = "150"`、`native 25/25 (4675 ms warm)` / `js 25/25 (4880 ms)`（`js` 耗时较 40 种子增长约 `1.6x`，证实 150 SQLite + 30 PG 扩展种子池实际执行）。
    - 全量 `bash scripts/ci.sh` → 退出码 `0`（`wasm-gc`: `10/10`、`native`: `138/138`、`js`: `138/138`，零格式/接口漂移/编译警告）。
    - 清理临时克隆后 `psql` 确认 `127.0.0.1:55439` 上 `axiom_test_*` 孤儿库为 `0`。
  - 对抗审查与独立生产代码坏真值注入核验：
    - 逐行审查 `src/activity/activity_generative_fuzz_test.mbt`（2369 行）：确认独立预言机（`oracle_enter_seq` / `oracle_initial_state` / `oracle_advance_seq` / `oracle_available` / `oracle_seq_to_json`）完全基于生成 AST 独立建模，零调用生产 `ActivityCall::initial_state` / `advance_state` / `available_interactions` / `ActivityStateData` 序列化；双实例 + 诱饵活动每步对账全部核心字段（错误族、`after_dispatch_context`、经 `@json.parse` 结构化比较的持久化 `_Activity_.state`、`stateVersion`、可用交互集合、完成态、`_InteractionEvent_` 与 `FuzzAuditLog` 落库计数及全局零未绑定事件）；环境变量经 `@driver.get_env` 读取，零 FFI 泄漏；内置 5 类坏真值敏感性自检（`SkipAnyPruning`、`PrematureParallelJoin`、`WrongExclusiveBranch`、`SkipStateVersionBump`、`IgnoreRoleRejection`）均被捕获。
    - 独立验收者在临时干净克隆中对 `src/activity/state.mbt` 注入全新生产缺陷（将 `GroupKind::Race` 结束条件 `child_was_end || updated_child.current is None` 篡改为 `all_seqs_completed(next_children)`）：运行 `moon test -v ./src/activity` 后，`[Q05-C3-Z1]`（SQLite）与 `[Q05-C3-Z2]`（PG）在 `native` 与 `js` 双目标均立即失败（退出码 `2`），并精确报告 `[activity-fuzz seed=1 step=13]` 与完整拓扑图；即使 PG 模糊测试中途失败，`with_isolated_pg_db` 仍自动清理测试库，`psql` 实测孤儿库为 `0`。
  - 风险与里程碑状态：耗时子项已达标，但 `R-05` 仍包含合入最新 `origin/main`（当前 `origin/main` 已推进至 `d61f6a07e67f9b85fe999b572cbaa0ab913fc333`）后的零冲突与零回归验证，故 `R-05` 与 `M-03` 保持 `开放`，待 Step 3.2 合入 `main` 后于 Cycle 5 在 `origin/main` 干净克隆终态核验并退休。

## 下一步要达成的结果

- **所属里程碑与步**：`M-03` — **Step 3.2**：将最新 `origin/main` 合入 `axiom-activity-workflows`（`git merge origin/main`，禁止 rebase），验证零冲突、独占写边界与全量门禁及 `150` 种子扩展模糊测试全绿，经 `gh pr create --fill` 与 `gh pr merge --merge` 合入 `main` 并标 `M-03` 为 `待审`，交 Cycle 5 独立验收者在 `origin/main` 干净克隆上终态核验 `15/15` 并退休 `R-05`。
- **要成立的不变量**：
  1. **合并 `origin/main` 与零冲突/零越界（`REQ-09`、`REQ-10`、`R-05`）**：
     - 执行 `git fetch origin && git merge origin/main`（严禁 rebase；如存在并行任务引入的新增文件或主干演进，按仓库规则无损保留，本分支相对 `origin/main` 的净改动严格限于 `src/activity/**` 与 `docs/axiom-activity-workflows/**`）；
     - 合并后 `check_q05_gates.mjs .` 退出码 `0`（`G1..G7` `7/7 passed`，`src/activity/**` 静态卫生 0 违规、`moon fmt` 零漂移、`moon info` native/js 零漂移、`moon check --deny-warn` 零警告、`src/core` `wasm-gc` 通过、PG 孤儿库 `0`）。
  2. **合并后全量回归与 150 种子压力全绿（`REQ-08`、`REQ-10`、`R-05`）**：
     - 在合并最新 `origin/main` 后的分支上运行全量 `bash scripts/ci.sh`（退出码 `0`，覆盖主干当前全部子包与 `src/activity`、`wasm-gc`/`native`/`js` 全绿）；
     - 运行 `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all --fuzz-seeds 150` 确认合并后 `14/15` 合同单元全绿（`failedCount == 0`、`runHealth.healthy == true`，仅余 `Q05-C3-Z5` 待 PR 合入）；
     - 实测常驻 40 种子 CI 耗时与 PG 零孤儿库残留均保持合规。
  3. **PR 合入 `main` 与 `待审` 交接闭环（`REQ-10`、任务特定说明第 2 条）**：
     - 在设计文档将 `M-03` 标为 `待审`（不标 `已完成`，不自行退休 `R-05`），将本步验证输出保存至 `docs/axiom-activity-workflows/evidence/cycle-5/`（含 `gates.json`、`contracts_all_150.json`、`ci.log`）并提交推送至 `origin axiom-activity-workflows`；
     - 经 `gh pr create --fill` 创建 PR 并经 `gh pr merge --merge` 合入 `main`（保留合并历史，确保 `origin/main` 包含全部 `src/activity/**` 代码及最新合入前检查点）；
     - `git fetch origin` 核实 `origin/main` 已包含 `src/activity/moon.pkg` 且与分支 `src/activity/**` 完全一致（`git diff origin/main..HEAD -- src/` 为空）；
     - 在本文件末尾填写「工作者提案」（记录 PR URL、合并提交 SHA、合并后实测计数与耗时）并追加 `retro.md`，提交推送至 `origin axiom-activity-workflows`（仅 `docs/axiom-activity-workflows/` 领先 `origin/main`，供终态记录合入），交 Cycle 5 独立验收者在 `origin/main` 的干净克隆上执行最终全量核验（`15/15`、`Q05-C3-Z5` 转绿、退休 `R-05`、`M-03` 标 `已完成`）。
- **输入范围**：
  - 最新 `origin/main` 与当前 `axiom-activity-workflows` 的合并结果；
  - `check_q05_gates.mjs .`（`G1..G7`）、`check_q05_contracts.mjs . --contract all --fuzz-seeds 150`、全量 `bash scripts/ci.sh`；
  - GitHub PR 合入后的 `origin/main` 引用。
- **判定标准与完成条件**：
  - 分支已无 rebase 合并最新 `origin/main` 且无未解决冲突；
  - 合并后 `check_q05_gates.mjs .` 退出码 `0`（`7/7 passed`，`G1` 越界 `[]`，PG 孤儿库 `0`）；
  - 合并后 `check_q05_contracts.mjs . --contract all --fuzz-seeds 150` 测得 `passedCount == 14`、`failedCount == 0`、`unknownCount == 1`、`runHealth.healthy == true`；
  - 合并后 `bash scripts/ci.sh` 退出码 `0`（全部子包 `wasm-gc`/`native`/`js` 全绿）；
  - PR 已通过 `gh pr merge --merge` 合入 `origin/main`，`git fetch origin && git diff origin/main..HEAD -- src/` 为空且 `origin/main:src/activity/moon.pkg` 存在；
  - `M-03` 已标 `待审`，`evidence/cycle-5/`、检查点提交与「工作者提案」齐备并已推送至 `origin axiom-activity-workflows`。
- **下一圈可二元判定的预期（Cycle 5 / 终态核验）**：
  1. **预期 1（`origin/main` 干净克隆全量 15/15 契约通过）**：Cycle 5 独立验收者在 `origin/main` 的干净克隆上执行 `check_q05_contracts.mjs . --contract all` 与 `--contract all --fuzz-seeds 150` 均以退出码 `0` 通过（`passedCount == 15`、`failedCount == 0`、`unknownCount == 0`、`runHealth.healthy == true`，含 `Q05-C3-Z5` `passed`，进度量 `14 -> 15`）。
  2. **预期 2（`origin/main` 干净克隆全量门禁与 CI 全绿）**：`check_q05_gates.mjs .`（`G1..G7` 7/7 `passed`）、双判定器 `--self-test-negative`（8/8 + 8/8）与全量 `bash scripts/ci.sh` 在 `origin/main` 干净克隆上退出码 `0`，清理后 `psql` 确认 `127.0.0.1:55439` 上 `axiom_test_*` 孤儿库为 `0`。
  3. **预期 3（全部里程碑完成与风险退休）**：`R-05` 退休（`risks: 5/5`），`M-03` 标为 `已完成`（`milestones: 3/3`），核心目标 1–3 与 `REQ-01..REQ-10` 全部核验通过，状态头置为 `status: 已完成`。
- **预计投入**：工作者 `M-03 Step 3.2` 约 `8–12 分钟`（合并 `origin/main`、复跑全量 CI 与 150 种子、建 PR 并合入 `main`）；独立验收者 `Cycle 5` 约 `6–9 分钟`（在 `origin/main` 干净克隆上执行终态全量核验）。

## 门禁

- **当前应红（M-03 Step 3.2 合入 `main` 后在 `origin/main` 干净克隆上应转绿的检查项）**：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 中的 `Q05-C3-Z5`（当前 `unknown` → 合入 `origin/main` 后转 `passed`，总 `passedCount == 15`、`unknownCount == 0`、退出码 `0`）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all --fuzz-seeds 150`（合入 `origin/main` 后退出码 `0`，`passedCount == 15`、`failedCount == 0`、`unknownCount == 0`、`runHealth.healthy == true`）
- **不得退化的命令**：
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 1`（退出码 `0`，`Q05-C1-Z1..Z5` 5/5 `passed`）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 2`（退出码 `0`，`Q05-C2-Z1..Z5` 5/5 `passed`）
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .`（退出码 `0`，`G1..G7` 7/7 `passed`）
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs . --self-test-negative`（退出码 `0`，8/8 负向探针通过）
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --self-test-negative`（退出码 `0`，8/8 探针通过）
  - `bash scripts/ci.sh`（退出码 `0`，全包 `wasm-gc`、`native`、`js` 零失败零警告零 `.mbti` 漂移）

## 工作者提案

- **本步做了什么（`M-03 Step 3.2`）**：
  1. 执行 `git fetch origin && git merge --no-edit origin/main`（无 rebase，合并提交 `624b37d`，合入主干提交 `d61f6a07e67f9b85fe999b572cbaa0ab913fc333`），零冲突、零越界（`git diff origin/main -- docs/axiom-roadmap/axiom-roadmap.md` 为空）。
  2. 在合并最新 `origin/main` 后的分支上完成全套验收命令与门禁复跑：
     - `check_q05_gates.mjs .` → 退出码 `0`（`G1..G7` **7/7 `passed`**，`G1` 越界 `[]`、`G2` 14 文件 0 违规、`G3` `moon fmt` 零漂移、`G4` `moon info` native/js 零漂移、`G5` `moon check --deny-warn` 零警告、`G6` `src/core` `wasm-gc` 10/10、`G7` PG 孤儿库 `0`）；
     - 双判定器 `--self-test-negative` → 退出码 `0`（8/8 + 8/8）；
     - `check_q05_contracts.mjs . --contract 1`（5/5）与 `--contract 2`（5/5）→ 均退出码 `0`；
     - `check_q05_contracts.mjs . --contract all`（默认 40 种子，合入 PR 前）→ `passedCount = 14`、`failedCount = 0`、`unknownCount = 1`（仅 `Q05-C3-Z5`）、`runHealth.healthy = true`、`native 25/25 (2329 ms)` / `js 25/25 (2351 ms)`；
     - `check_q05_contracts.mjs . --contract all --fuzz-seeds 150`（合入 PR 前）→ `passedCount = 14`、`failedCount = 0`、`unknownCount = 1`（仅 `Q05-C3-Z5`）、`runHealth.healthy = true`、`native 25/25 (4920 ms)` / `js 25/25 (4886 ms)`；
     - 全量 `bash scripts/ci.sh` → 退出码 `0`（`wasm-gc`: `10/10`、`native`: `138/138`、`js`: `138/138`，零警告零漂移），`psql` 确认 `127.0.0.1:55439` 上 `axiom_test_*` 孤儿库为 `0`。
  3. 将 `docs/axiom-activity-workflows/axiom-activity-workflows.md` 中 `M-03` 状态标为 `待审`（不标 `已完成`，不自行退休 `R-05`），落盘 `docs/axiom-activity-workflows/evidence/cycle-5/` 证据，提交检查点 `8a53c9f8ed9c76c2217d490d0a3938d1ce6c766c` 并推送至 `origin axiom-activity-workflows`。
  4. 执行 `gh pr create --base main --head axiom-activity-workflows --fill` 创建 PR **https://github.com/fluxionlab/axiom/pull/1**，随后执行 `gh pr merge 1 --merge` 保留合并历史合入 `main`（合并提交 SHA：**`a99999dd43bfe9df2000584ec983ee98b50ff268`**）。
  5. 执行 `git fetch origin` 核实：`origin/main:src/activity/moon.pkg` 存在、`git diff origin/main..HEAD -- src/` 为空、`git merge-base --is-ancestor HEAD origin/main` 为真；在合入后即时复跑 `check_q05_contracts.mjs . --contract all` 实测退出码 `0`（**`15/15 passed`**、`failedCount = 0`、`unknownCount = 0`、`Q05-C3-Z5 = passed`、`runHealth.healthy = true`、`native 25/25 (2299 ms)` / `js 25/25 (2419 ms)`，输出见 `evidence/cycle-5/contracts_all_post_pr.json`）。
  6. 填写本「工作者提案」与 `retro.md` 后提交文档记录并推送 `origin axiom-activity-workflows`（此时仅 `docs/axiom-activity-workflows/` 领先 `origin/main`，`src/` 与 `origin/main` 完全一致）。
- **实际投入**：约 `5 分钟`（低于预计 `8–12 分钟`），`0` 付费外部调用。
- **对照预期的完成情况**（最终由 Cycle 5 独立验收者在 `origin/main` 干净克隆上判定）：
  - 不变量 1（合并 `origin/main`、零冲突、零越界与 `check_q05_gates.mjs` `7/7`）：已满足（`evidence/cycle-5/gates.json`）。
  - 不变量 2（合并后 `bash scripts/ci.sh` 与 `--fuzz-seeds 150` 全绿、40 种子单目标 `~2.3s` `< 15s`、PG 零孤儿库）：已满足（`evidence/cycle-5/{ci.log,contracts_all_40.json,contracts_all_150.json}`）。
  - 不变量 3（PR #1 经 `--merge` 合入 `main`、`origin/main:src/activity/moon.pkg` 存在、`git diff origin/main..HEAD -- src/` 为空、`M-03` 标 `待审`、证据与提案推送完毕）：已满足（PR `https://github.com/fluxionlab/axiom/pull/1`、合入提交 `a99999dd43bfe9df2000584ec983ee98b50ff268`、合入前检查点 `8a53c9f8ed9c76c2217d490d0a3938d1ce6c766c`）。
- **进度量的本步值及来源**：`q05-contract-cells-passing(up) = 15`（来源：合入 PR #1 后实测 `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all` 退出码 `0`，`passedCount = 15`、`failedCount = 0`、`unknownCount = 0`、`runHealth.healthy = true`，保存于 `docs/axiom-activity-workflows/evidence/cycle-5/contracts_all_post_pr.json`；最终值由 Cycle 5 独立验收者在 `origin/main` 干净克隆上复跑确认并写入状态头）。
- **下一步提案及理由**：由 **Cycle 5 独立验收者**在 `origin/main`（`a99999dd43bfe9df2000584ec983ee98b50ff268`）的隔离干净克隆上执行终态全量核验（`bash scripts/ensure-deps.sh`、`check_q05_gates.mjs .`、双判定器 `--self-test-negative`、`check_q05_contracts.mjs . --contract all` 与 `--fuzz-seeds 150`、全量 `bash scripts/ci.sh` 与 PG 零孤儿库复查），核验通过后将进度量推进至 `15`、退休 `R-05`（`risks: 5/5`）、将 `M-03` 标为 `已完成`（`milestones: 3/3`）并将状态头置为 `status: 已完成`。
- **复评或换量提案**：无（进度量 `q05-contract-cells-passing(up)` 已按计划收敛至终点 `15/15`，无方案证伪或停滞迹象）。
- **向主 agent 提过的问题及得到的回答**：无（本步无未明问题）。
