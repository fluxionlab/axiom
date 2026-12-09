# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

当前里程碑 `M-03`（状态：`开放`；`next-step: M-03 Step 3.2`）共有 **`0` 项未闭合阻塞实现缺陷**。

- Cycle 13 唯一阻塞实现缺陷 `DEF-C13-01`（4 个新建模糊测试文件格式差异与 5 处 `[0092] fragile_catch_all` 编译警告，逃逸类别 A）已于 Cycle 14 检查点 `7a79e401dd2861b2dce945e1021500ef2afb258e` 彻底闭合，并在独立干净克隆与 `errdefer` 报错路径对抗探针上全部验证通过。

## 根因与范围

### Cycle 14 干净克隆复验结果（`7a79e401dd2861b2dce945e1021500ef2afb258e`，`M-03 Step 3.1`）

- **全工作区格式、接口与双后端零警告检查（`DEF-C13-01` 彻底闭合）**（[verifier_clean_clone.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-14/verifier_clean_clone.log)）：
  - `git show --stat 7a79e40` 确认本步仅修改 `src/migration/{fuzz_common,migration_generative_fuzz,migration_destructive_fuzz,migration_qualification}_test.mbt` 4 个测试文件，生产代码、`src/runtime/**` 及全部其它子包零变动；
  - `moon fmt --check`（无 `./src`，覆盖全部 9 个子包，ran 155 tasks）退出码 `0`，0 格式差异；
  - `moon info` 与 `moon info --target js`（ran 18 tasks）退出码均为 `0`，`git diff --exit-code -- 'src/*.mbti' 'src/**/*.mbti'` 退出码 `0`（零漂移、零跨后端分歧）；
  - `moon check --deny-warn --target native` 与 `moon check --deny-warn --target js`（无 `./src`，覆盖全部 9 个子包及 `*_test.mbt`，ran 19 tasks）退出码均为 `0`（`0` warnings、`0` errors）；
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core` 退出码 `0`（`10/10`）；`src/runtime` 在 `native` 与 `js` 均 `15/15` 零退化；
- **契约、扩展压测与静态/隔离门禁零退化**（[verifier_clean_clone.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-14/verifier_clean_clone.log)）：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`（`+25/-0`）、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract all --pkg src/migration`（默认 `40` 种子）退出码 `0`：**`12/12`** 全通（`M-01` `4/4`、`M-02` `5/5`、`M-03` `3/3`）、`unknownCount = 0`、`native 12/12 (30.28 s)`、`js 12/12 (15.10 s)`、`gatesExit = 0`；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`100` 种子扩展压测）退出码 `0`：**`3/3`**（全量 `12/12`）双后端双库零失败、`unknownCount = 0`、`native 12/12 (44.69 s)`、`js 12/12 (24.68 s)`、`gatesExit = 0`；
  - 复验后复跑 `check_q07_gates.mjs .` 确认 `orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`。
- **独立对抗性探针核验（`errdefer` 失败清理与异常传播，4/4 命中）**（[verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-14/verifier_adversarial_probes.log)）：
  - 在独立克隆 `/tmp/axiom-q07-verify-c14-probe` 上向 `migration_generative_fuzz_test.mbt` 与 `migration_destructive_fuzz_test.mbt` 的 `{ errdefer @async.protect_from_cancel(async fn() { drv_v2.close() }); ... }` 块内注入真实 PG（`pg_url is Some(_)`，`seed=1`）故障；
  - `PROBE-1-NATIVE` / `PROBE-1-JS`（`Q07-C3-F1`）与 `PROBE-2-NATIVE` / `PROBE-2-JS`（`Q07-C3-F2`）均以退出码 `2` 立即失败并精确打印 `[mig-gen-fuzz backend=postgres seed=1 step=probe-errdefer-gen]` / `[mig-destr-fuzz backend=postgres seed=1 step=probe-errdefer-destr mutation=transformShrink]`（未吞异常、未挂起 Node 事件循环），且探针结束后 `check_q07_gates.mjs .` 实测 `orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`（证明 `errdefer` 确实关闭了 PG 连接使外层 `DROP DATABASE` 干净成功）。临时克隆均已删除。
- **进度量与换量说明**：先以 `progress append 12` 记录 Cycle 14 实测 `q07-contract-cells-passing = 12`（`12/12` 已达终点），随后按设计 §6 与「进度量」规则执行 `progress redefine "m03-main-integration-gates-remaining(down)" 4`（保留旧序列于 `||` 之前），因 `M-03 Step 3.2` 的剩余工作为 `origin/main` 合并、全量 CI + 100 种子通过、PR 合入 `main` 与 `origin/main` 干净克隆终验 4 项门禁，原契约计数已达终点无法反映该剩余工作。

## 下一步要达成的结果

> 推进至 **`M-03 Step 3.2`**（`current-milestone: M-03`, `next-step: M-03 Step 3.2`；本步完成后将设计文档中 `M-03` 标为 **`待审`**，待 Cycle 15 独立验收者在 `origin/main` 干净克隆上执行最终全量复验并确认 `M-03` `已完成`、退休 `R-06` 与置 `status: 已完成`）。

### 要成立的不变量、输入范围与完成条件

1. **合并最新 `origin/main`（禁止 rebase）**：
   - 在隔离 worktree `/Users/camus/Work/fluxionlab/axiom-schema-migration` 上执行 `git fetch origin && git merge origin/main`（严禁 `rebase`）；若产生共享清单或台账冲突，按仓库规则合并并取并集，且不得破坏 `REQ-08` 写目录边界（仅改动 `src/migration/**`、`src/runtime/` 纯增量衔接及 `docs/axiom-schema-migration/**`）与 `src/runtime/pkg.generated.mbti` 零行删除不变量。
2. **合入前全量门禁与扩展压测全绿（零警告、零漂移、零孤儿库）**：
   - `moon fmt --check`（无 `./src` 全工作区）退出码 `0`；
   - `moon info` 与 `moon info --target js` 退出码 `0` 且 `src/**/*.mbti` 零变更与零分歧；
   - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`（`12/12`、`0` 越界、`runtimeMbtiRemoved = 0`、`0` PG 孤儿库）；
   - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract all --pkg src/migration`（`12/12`、`unknownCount = 0`）与 `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`3/3` / `12/12`、`100` 种子双后端双库零失败、`unknownCount = 0`）退出码均为 `0`；
   - 完整 `bash scripts/ci.sh` 退出码为 `0`（覆盖 `wasm-gc`、`native` 与 `js` 全仓测试、格式校验与 `.mbti` 零漂移校验）。
3. **经 PR 合入 `origin/main` 并标 `M-03` 为 `待审`**：
   - 推送分支至 `origin axiom-schema-migration`，创建 PR（`gh pr create --fill`）并通过普通合并提交（`gh pr merge --merge`，禁止 rebase / squash 强推）合入 `origin/main`，确认 `git fetch origin` 后 `origin/main` 包含本任务全部代码交付提交；
   - 在设计文档中将 `M-03` 状态更新为 **`待审`**（不标 `已完成`），留存完整日志与 PR/merge commit 证据于 `docs/axiom-schema-migration/evidence/cycle-15/`，填写「工作者提案」并推送记录检查点（注意：仅记录提交落后/领先 `main` 即可，勿向 `main` 直接推送未验收代码）。

### 下一圈（Cycle 15）可二元判定预期与预计投入

1. **预期 1（PR 普通合并落地 `origin/main`）**：`origin/main` 上存在经 `gh pr merge --merge` 合入的 PR 与合并提交，且包含全部 `src/migration/**` 与 `src/runtime/` 交付代码（写边界零越界、`src/runtime/pkg.generated.mbti` 零行删除）；
2. **预期 2（`origin/main` 干净克隆全量门禁与 100 种子压测全绿）**：Cycle 15 独立验收者在 `origin/main` 的全新干净克隆（执行 `bash scripts/ensure-deps.sh` 后）运行 `node docs/axiom-schema-migration/reference/check_q07_gates.mjs . --skip-boundary`、`node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract all --skip-boundary`、`node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100 --skip-boundary` 与完整 `bash scripts/ci.sh`，全部退出码 `0`、`failedCount = 0`、`unknownCount = 0`，且清理后零残留临时目录与 `axiom_test_*` PG 库；
3. **预期 3（`M-03` 完成、退休 `R-06` 与任务终态 `已完成`）**：全部 3 份核心目标契约（`12/12`）、6 项风险（`R-01..R-06`）与 3 个里程碑（`M-01..M-03`）满足完成定义，进度量 `m03-main-integration-gates-remaining` 归零（`4 -> 0`），状态头更新为 `status: 已完成`；
- **预计投入**：工作者活动墙钟 `10–15 分钟`（含完整 `bash scripts/ci.sh` 与 PR 合入），独立验收者活动墙钟 `10–15 分钟`（含 `origin/main` 干净克隆冷编译与完整 `bash scripts/ci.sh` + `100` 种子压测）。

## 门禁

- **当前应红 / 待完成（完成 `M-03 Step 3.2` 前剩余 4 项门禁）**：
  - 合并最新 `origin/main`（`git merge origin/main`）
  - 合入前全量 `bash scripts/ci.sh` + `--fuzz-seeds 100` 全绿
  - `gh pr create --fill` + `gh pr merge --merge` 合入 `origin/main`
  - `origin/main` 干净克隆终验（Cycle 15 独立验收者执行）
- **完成本步（`M-03 Step 3.2`，标 `M-03` `待审`）应绿**：
  - `moon fmt --check`
  - `moon info` + `moon info --target js`（零 `.mbti` 变更与分歧）
  - `moon check --deny-warn --target native`
  - `moon check --deny-warn --target js`
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract all --pkg src/migration`（`12/12`，`unknownCount = 0`）
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`3/3` / `12/12`，`unknownCount = 0`）
  - `bash scripts/ci.sh`
  - `gh pr view` 确认 `state = MERGED` 且采用 merge commit 合入 `origin/main`
- **不得退化**：
  - 已完成里程碑 `M-01`（`4/4`）与 `M-02`（`5/5`）、`M-03` 模糊套件与资格化（`3/3`）、全仓既有测试（`wasm-gc`、`native`、`js`）、`src/runtime/pkg.generated.mbti` 零行删除、`0` PG 孤儿库。

## 工作者提案

- **本步做了什么（`Cycle 15 / M-03 Step 3.2`）**：
  1. **合并最新 `origin/main`（无 rebase）**：在隔离 worktree `/Users/camus/Work/fluxionlab/axiom-schema-migration` 上执行 `git fetch origin && git merge origin/main`（`origin/main` 为基线 `78ffe42b1e7beeb16d3a26153004f1d3ba41bfe0`，`merge-base` 一致，`Already up to date.`，零冲突、未触碰任何范围外路径；日志见 `docs/axiom-schema-migration/evidence/cycle-15/merge_origin_main.log`）。
  2. **合入前全量静态门禁、契约矩阵、`100` 种子扩展压测与完整 `bash scripts/ci.sh` 全绿**：
     - 全工作区 `moon fmt --check`、`moon info` + `moon info --target js`（`src/**/*.mbti` 零变更与零跨后端分歧）、`moon check --deny-warn --target native` 与 `--target js` 全部退出码 `0`（日志见 `evidence/cycle-15/pre_merge_static_gates.log`）；
     - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`（`+25/-0`）、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`；
     - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract all --pkg src/migration`（默认 `40` 种子）退出码 `0`：**`12/12`** 全通（`M-01` `4/4`、`M-02` `5/5`、`M-03` `3/3`）、`unknownCount = 0`、`native 12/12 (24.79 s)`、`js 12/12 (13.63 s)`、`gatesExit = 0`（日志见 `evidence/cycle-15/check_q07_contracts_all.log`）；
     - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100` 退出码 `0`：**`3/3`**（全量 `12/12`）双后端双库零失败、`unknownCount = 0`、`native 12/12 (44.32 s)`、`js 12/12 (24.52 s)`、`gatesExit = 0`（日志见 `evidence/cycle-15/check_q07_contracts_c3_100seeds.log`）；
     - 完整 `bash scripts/ci.sh` 退出码 `0`：`wasm-gc 10/10`、`native 252/252`、`js 252/252` 全绿（日志见 `evidence/cycle-15/full_ci.log`）；
     - 复跑 `check_q07_gates.mjs .` 确认 `orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`（日志见 `evidence/cycle-15/post_ci_gates.log`）。
  3. **经 PR #4 普通合并提交合入 `origin/main` 并标 `M-03` 为 `待审`**：
     - 确认 `origin axiom-schema-migration` 与 `HEAD`（`b0079bb6ea3bd0ddffcca53dad25dbad402fe9e4`，包含全部 `src/migration/**` 与 `src/runtime/**` 交付提交）同步后，执行 `gh pr create --base main --head axiom-schema-migration --fill` 创建 **PR #4**（`https://github.com/fluxionlab/axiom/pull/4`），并以 `gh pr merge https://github.com/fluxionlab/axiom/pull/4 --merge`（普通合并提交，非 rebase/squash，未删远端分支）合入 `origin/main`；
     - `gh pr view` 与 `git fetch origin` 核实：`state = MERGED`、`mergeCommit = 49a7b1cdb537ea71a924bf731c6f06921e157133`（双父提交 `78ffe42b` + `b0079bb6`）、`origin/main` 与本分支 `src/` 差异为 `0`、相对基线 `78ffe42b` 的 `86` 个改动文件全部位于允许写路径内（`0` 越界）、`src/runtime/pkg.generated.mbti` 既有行零删除（`RUNTIME_MBTI_REMOVED=0`）（日志见 `evidence/cycle-15/pr_merge.log`）；
     - 已将设计文档 `docs/axiom-schema-migration/axiom-schema-migration.md` 中 `M-03` 状态更新为 **`待审`**（未标 `已完成`，不改动状态头指标），仅将本步文档与证据日志提交并推送至 `origin axiom-schema-migration`（未直接向 `main` 推送未验收提交）。
- **实际投入**：活动墙钟约 `7 分钟`（低于预计 `10–15 分钟`；`0` 付费外部调用、`0` 越界改动、`0` 宿主机 `5432` 触碰）。
- **对照预期的完成情况**（工作者不判定自身完成，留待 Cycle 15 独立验收者核验）：
  - 完成条件 1（合并最新 `origin/main`，禁止 rebase）：已完成（`Already up to date.`，`78ffe42b`）。
  - 完成条件 2（合入前全量静态/契约/`100` 种子/`bash scripts/ci.sh` 全绿、零孤儿库）：已完成并留存全部原始日志。
  - 完成条件 3（经 `gh pr create --fill` + `gh pr merge --merge` 合入 `origin/main` 并标 `M-03` `待审`）：已完成（PR #4，`mergeCommit 49a7b1cdb537ea71a924bf731c6f06921e157133`，`M-03` 已标 `待审`）。
  - 交付后自查：已核实 `origin/main`（`49a7b1c`）合并提交双父完整、零越界文件、`src/runtime/pkg.generated.mbti` 零行删除、且本分支 `check_q07_gates.mjs .` 退出码 `0`（`0` 违规、`0` PG 孤儿库）。
- **进度量的本步值及来源**：
  - 当前进度量 `m03-main-integration-gates-remaining(down)`：合入前 3 项门禁（合并最新 `origin/main`、全量 `bash scripts/ci.sh` + `--fuzz-seeds 100` 全绿、PR #4 普通合并合入 `origin/main`）已完成并留证（剩余 `1` 项为 Cycle 15 独立验收者在 `origin/main` 干净克隆上的终验，由独立验收者复验后实测归零 `4 -> 0`）。
- **下一步提案及理由**：
  - 提请主 agent 派发 **Cycle 15 独立验收者**在 `origin/main`（`49a7b1cdb537ea71a924bf731c6f06921e157133`）的全新干净克隆上（先执行 `bash scripts/ensure-deps.sh`）执行最终全量复验：`check_q07_gates.mjs . --skip-boundary`、`check_q07_contracts.mjs . --contract all --skip-boundary`、`check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100 --skip-boundary` 与 `bash scripts/ci.sh`，核验通过后确认 `M-03` `已完成`、退休 `R-06`、`m03-main-integration-gates-remaining` 归零并置 `status: 已完成`。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及得到的回答**：无。
- **交付与证据位置**：
  - 合入 `origin/main` 的 PR 与合并提交：PR #4（`https://github.com/fluxionlab/axiom/pull/4`），合并提交 `49a7b1cdb537ea71a924bf731c6f06921e157133`（PR head `b0079bb6ea3bd0ddffcca53dad25dbad402fe9e4`，最终代码提交 `7a79e401dd2861b2dce945e1021500ef2afb258e`）
  - 证据日志目录：`docs/axiom-schema-migration/evidence/cycle-15/`（`merge_origin_main.log`、`pre_merge_static_gates.log`、`check_q07_contracts_all.log`、`check_q07_contracts_c3_100seeds.log`、`full_ci.log`、`post_ci_gates.log`、`pr_merge.log`）
  - 本步文档与证据检查点提交：随本轮 `git commit && git push origin axiom-schema-migration` 落盘（见 `retro.md` 记录的最终检查点 SHA）。
