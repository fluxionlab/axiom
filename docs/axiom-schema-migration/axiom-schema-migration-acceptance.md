# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

当前里程碑 `M-03`（状态：`开放`；`next-step: M-03 Step 3.1`）共有 **`1` 项未闭合阻塞实现缺陷**：

### `DEF-C13-01`（阻塞 · 模块：`src/migration` · 机制：`其它`）
- **现象**：代码检查点 `e742739cf40e4c6355827f2f3f86898950e43315` 新建的 4 个模糊测试文件在执行与 `scripts/ci.sh` 一致的全工作区检查时双双失败：
  1. `moon fmt --check`（无 `./src`）退出码 `255`，4 个新建文件全部存在格式化差异：`src/migration/fuzz_common_test.mbt`、`src/migration/migration_generative_fuzz_test.mbt`、`src/migration/migration_destructive_fuzz_test.mbt`、`src/migration/migration_qualification_test.mbt`；
  2. `moon check --deny-warn --target native` 与 `moon check --deny-warn --target js`（无 `./src`，以及 `./src/migration`）均退出码 `1`，报 `5` 处 `[0092] Error Warning (fragile_catch_all)`（异步 `try { ... } catch { err => { drv.close(); raise err } }` 模式）：
     - `src/migration/migration_destructive_fuzz_test.mbt:1051:5`
     - `src/migration/migration_destructive_fuzz_test.mbt:1096:5`
     - `src/migration/migration_destructive_fuzz_test.mbt:1171:5`
     - `src/migration/migration_destructive_fuzz_test.mbt:1260:3`
     - `src/migration/migration_generative_fuzz_test.mbt:958:3`
- **阻塞判断**：**阻塞**（依据概念 8：直接违反 `REQ-09`、Task「价值判断」`moon check --deny-warn` 零警告容忍以及 `M-03 Step 3.1` 预期 2，且位于本步新建的测试文件中，将导致 `bash scripts/ci.sh` 步骤 `[1/6]` 与 `[3/6]` 直接失败）。
- **当前失败证据**：[verifier_clean_clone.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-13/verifier_clean_clone.log)（`MOON_FMT_CHECK_EXIT=255`、`MOON_FMT_CHECK_MIGRATION_EXIT=255`、`MOON_CHECK_NATIVE_EXIT=1`、`MOON_CHECK_JS_EXIT=1`、`Failed with 0 warnings, 5 errors.`）。

## 根因与范围

### Cycle 13 干净克隆复验结果（`e742739cf40e4c6355827f2f3f86898950e43315`，`M-03 Step 3.1`）

- **契约与模糊测试行为核验（全部通过）**（[verifier_clean_clone.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-13/verifier_clean_clone.log)）：
  - `git diff --stat 666cefc..e742739 -- src/` 仅新增 `src/migration/{fuzz_common,migration_generative_fuzz,migration_destructive_fuzz,migration_qualification}_test.mbt` 4 个测试文件，生产代码与 `src/runtime/**` 及全部其它子包零改动；
  - `moon info` + `moon info --target js` 退出码 `0`（零 `.mbti` 分歧）；`src/runtime` `15/15`（`native` 与 `js` 零退化）；
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 失败、`0` 未知、`writeBoundary.violations = []`、`runtimeMbtiCompat.removedCount = 0`（`+25/-0`）、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract all --pkg src/migration`（默认 `40` 种子）退出码 `0`：**`12/12`** 全通（`M-01` `4/4`、`M-02` `5/5`、`M-03` `3/3`：`Q07-C3-F1`, `Q07-C3-F2`, `Q07-C3-Q1`）、`unknownCount = 0`、`native 12/12 (30.65 s)`、`js 12/12 (14.92 s)`、`gatesExit = 0`（实测 `q07ContractCellsPassing = 12`，已入账 `progress`）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`100` 种子扩展压测）退出码 `0`：**`3/3`**（全量 `12/12`）在 SQLite + 真实 PostgreSQL（`127.0.0.1:55439`）× `native`/`js` 零失败、`unknownCount = 0`、`native 44.38 s`、`js 25.20 s`、`gatesExit = 0`；
  - 核验 11 类破坏性/变更变异菜单（含 `HardDeletionStateOnly(omit/empty)`、`CountChange(changed/unchanged)`，共 13 个变体/子变体，seeds `1..26` 确定性双覆盖奇/偶种子）与 8 类内置预言机坏真值资格化覆盖完整。
- **独立对抗性探针核验（12/12 命中）**（[verifier_adversarial_probes.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-13/verifier_adversarial_probes.log)，于 `/tmp/axiom-q07-verify-c13` 执行完毕已清理临时克隆与 `.db` 并复跑 `check_q07_gates.mjs .` 确认 `orphanDbsForWorktree = []`, `totalAxiomTestDbs = 0`）：
  1. `PROBE-A1..A6`（`AXIOM_MIGRATION_FUZZ_SEEDS` 真生效核验）：在 `run_generative_fuzz_seed` 与 `run_destructive_fuzz_seed` 的 `seed == 55` 处注入哨兵失败；未设环境变量（默认 `40` 种子）时 `native`/`js` 均退出码 `0` 通过，设置 `AXIOM_MIGRATION_FUZZ_SEEDS=60` 时 `F1` 与 `F2` 在 `native`/`js` 全部以退出码 `2` 于 `seed=55 step=probe-a-seed-55` 精准失败；
  2. `PROBE-B1..B2`（未列名生产坏真值 #1：禁用 `src/migration/migrate.mbt` 的 `reconcile_post_recompute_constraints_in_tx`）：`[Q07-C3-F1]` 在 `native`/`js` 均以退出码 `2` 于 `seed=1 step=oracle-attach` 精准失败；
  3. `PROBE-C1..C2`（未列名生产坏真值 #2：禁用 `src/migration/recompute_executor.mbt` 的 `!item.rebuild_output` 守卫）：`[Q07-C3-F2]` 在 `native`/`js` 均以退出码 `2` 于 `seed=9 step=migrate mutation=hardDeletionStateOnly(omit)` 精准失败；
  4. `PROBE-D1..D2`（未列名生产坏真值 #3：跳过 `src/migration/recompute_executor.mbt` `_isDeleted_` 的 `storage.delete_in_tx`）：`[Q07-C3-F2]` 在 `native`/`js` 均以退出码 `2` 于 `seed=5 step=oracle-1-fidelity mutation=hardDeletion` 精准失败。

### 缺陷卡片 `DEF-C13-01` 根因、逃逸与范围分析
- **根因机制与模块**：机制为 `其它`（理由：MoonBit 1.0 对异步 `try ... catch { err => { cleanup; raise err } }` 启用 `[0092] fragile_catch_all` 警告建议改用 `errdefer`，且新建 4 个测试文件未按全工作区格式化），模块为 `src/migration`。
- **能否在任务基线上复现**：否（引入于 Cycle 13 提交 `e742739`）。
- **逃逸证明**：在修复前代码（`e742739`）上对照运行工作者自查命令（[format_info_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-13/format_info_check.log)）与 `scripts/ci.sh` 真实门禁命令：
  - 工作者沿用上一圈「门禁」段中的 `moon fmt --check ./src` 与 `moon check --deny-warn --target native ./src`；在 MoonBit 1.0 CLI 中，传入 `./src` 仅检查根包 `src/`（输出 `Finished. moon: no work to do` / `ran 1 task`），**完全跳过了子包 `src/migration/`**，因此看不到失败；
  - 执行 `scripts/ci.sh` 同口径的全工作区命令 `moon fmt --check`、`moon check --deny-warn --target native`、`moon check --deny-warn --target js`（不带 `./src`，或显式传入 `./src/migration`），立即复现 4 个文件的格式差异（退出码 `255`）与 5 处 `[0092]` 编译错误（退出码 `1`）。
- **逃逸类别**：**A（验证体系缺陷）**——本任务步骤门禁中 `moon fmt --check ./src` 与 `moon check --deny-warn --target <t> ./src` 写法与仓库权威门禁 `scripts/ci.sh`（无 `./src` 全工作区检查）不一致，导致子包测试文件的格式与告警检查在步骤门禁中被静默漏检。
- **同类普查**：全工作区执行 `moon fmt --check` 与 `moon check --deny-warn --target native` / `js` 覆盖全部 9 个子包（`src`, `src/core`, `src/driver`, `src/storage`, `src/runtime`, `src/computations`, `src/activity`, `src/async_computations`, `src/migration`），确认全仓仅上述 4 个新建测试文件存在格式差异、仅上述 5 处存在 `[0092]` 警告，其余 8 个子包与 `src/migration/` 既有文件 `0` 格式差异、`0` 警告。
- **复现判断**：当前里程碑 `M-03` 首张缺陷卡片，无同「机制·模块」复现。
- **补救**：
  1. **验证体系修复（本验收记录立即生效）**：将下方「门禁」段全部 `moon fmt --check` / `moon info` / `moon check --deny-warn` 命令修正为与 `scripts/ci.sh` 完全一致的全工作区形式（去除误导性的 `./src` 参数）；
  2. **实现修复（续用工作者闭环 `DEF-C13-01`）**：消除 `src/migration/migration_destructive_fuzz_test.mbt`（4 处）与 `src/migration/migration_generative_fuzz_test.mbt`（1 处）的 `[0092]` 警告并格式化全部 4 个新建测试文件，确保全工作区零格式差异、双后端零警告，且模糊测试与 100 种子压测零退化。
- **阻塞判断与依据**：**阻塞**（概念 8：违反 `REQ-09`、Task 零警告容忍及 `M-03 Step 3.1` 预期 2，且位于本步新建的 `src/migration/*_test.mbt`）。本圈结论为 **`不接受`**，`next-step` 维持 `M-03 Step 3.1`（续用同一工作者快速闭环 `DEF-C13-01` 后即进入 Cycle 14 复验并推进 `Step 3.2`）。

## 下一步要达成的结果

> 续跑 **`M-03 Step 3.1`**（`current-milestone: M-03`, `next-step: M-03 Step 3.1`；本步完成后保持 `M-03` 为 `开放`，待 `Step 3.2` 合入 `origin/main` 与 PR 后标 `待审`）：闭合阻塞缺陷 `DEF-C13-01`，使全工作区 `moon fmt --check` 与 `moon check --deny-warn --target native/js` 零警告零差异通过，同时保持全部 `12/12` 契约单元（含 `40` 与 `100` 种子双库双后端模糊测试与 `8` 类坏真值资格化）及 `check_q07_gates.mjs` 零退化。

### 要成立的不变量、输入范围与完成条件

1. **全工作区零格式差异**：执行 `moon fmt --check`（无 `./src`，覆盖全部 9 个子包）退出码为 `0`，无任何 diff 输出。
2. **全工作区双后端零编译警告**：执行 `moon check --deny-warn --target native` 与 `moon check --deny-warn --target js`（无 `./src`，覆盖全部 9 个子包及其 `*_test.mbt`）均退出码为 `0`，`0` warnings、`0` errors，且原有失败清理语义（出错时关闭对应 driver）保持完整无泄露。
3. **契约、扩展压测与写边界零退化**：
   - `moon info` 与 `moon info --target js` 退出码为 `0` 且 `src/**/*.mbti` 零变更、零分歧；
   - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码为 `0`（`12/12`、`0` 越界、`src/runtime` 零新增改动、`runtimeMbtiRemoved = 0`、`0` PG 孤儿库）；
   - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract all --pkg src/migration`（`12/12`，`unknownCount = 0`）与 `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`3/3`，`100` 种子双后端双库零失败，`unknownCount = 0`）均退出码为 `0`；
   - 仅修改 `src/migration/*_test.mbt` 与 `docs/axiom-schema-migration/**`，连同 `evidence/cycle-14/` 留证推送检查点。

### 下一圈（Cycle 14）可二元判定预期与预计投入

1. **预期 1（`DEF-C13-01` 彻底闭合）**：在最新代码检查点的干净克隆上，全工作区 `moon fmt --check`、`moon check --deny-warn --target native`、`moon check --deny-warn --target js` 与 `moon info` / `moon info --target js` 全部退出码 `0`（`0` 格式差异、`0` 警告、`0` `.mbti` 分歧）；
2. **预期 2（`Contract all`、`100` 种子扩展压测与门禁零退化）**：`check_q07_gates.mjs .`（`12/12`、`0` 越界、`0` PG 孤儿库）、`check_q07_contracts.mjs . --contract all --pkg src/migration`（`12/12`、`unknownCount = 0`）与 `check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`3/3`、`unknownCount = 0`）全部退出码 `0`；
3. **预期 3（验收通过并推进 `M-03 Step 3.2`）**：Cycle 14 独立验收者在干净克隆复验通过后判 `接受`，按设计 §6 将进度量换量为 `m03-main-integration-gates-remaining(down)`（初值 `4`）并将 `next-step` 推进至 `M-03 Step 3.2`（合并 `origin/main`、全量 `bash scripts/ci.sh` 与 PR 合入 `main`）；
- **预计投入**：续用工作者活动墙钟 `4–8 分钟`，独立验收者活动墙钟 `5–8 分钟`。

## 门禁

- **当前应红（修复 `DEF-C13-01` 后应全绿）**：
  - `moon fmt --check`
  - `moon check --deny-warn --target native`
  - `moon check --deny-warn --target js`
- **完成本步（`M-03 Step 3.1`）应绿**：
  - `moon fmt --check`
  - `moon info` + `moon info --target js`（零 `.mbti` 变更与分歧）
  - `moon check --deny-warn --target native`
  - `moon check --deny-warn --target js`
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract all --pkg src/migration`（`12/12` 双后端双库全绿，`unknownCount = 0`）
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`3/3` 双后端双库 `100` 种子全绿，`unknownCount = 0`）
- **不得退化**：
  - 已完成里程碑 `M-01`（`4/4`：`Q07-C1-M1`, `Q07-C1-A1`, `Q07-C1-D1`, `Q07-C1-D2`）与 `M-02`（`5/5`：`Q07-C2-E1`..`Q07-C2-E4`, `Q07-C2-K1`），`src/runtime` `15/15`、`src/runtime/pkg.generated.mbti` 零行删除、`0` PG 孤儿库。

## 工作者提案

- **本步完成内容（`M-03 Step 3.1` / Cycle 14 续用修复 `DEF-C13-01`，代码检查点：`7a79e401dd2861b2dce945e1021500ef2afb258e`；`M-03` 保持 `开放` 待 `Step 3.2` 合入 `main` 后标 `待审`）**：
  1. **消除全部 5 处 `[0092] fragile_catch_all`（同时规避 `[0098] cancellable_defer`）**：在 `src/migration/migration_generative_fuzz_test.mbt`（1 处）与 `src/migration/migration_destructive_fuzz_test.mbt`（4 处）将 `try { ... } catch { err => { drv.close(); raise err } }` 全部改写为 `{ errdefer @async.protect_from_cancel(async fn() { drv.close() }); ... }`，在保留出错时 100% 关闭 driver、零 PG 连接/库泄露语义的同时实现异步取消安全与零告警；
  2. **全工作区格式化（无 `./src`）**：对全仓库执行 `moon fmt`，消除 4 个新建模糊测试文件（`fuzz_common_test.mbt`、`migration_generative_fuzz_test.mbt`、`migration_destructive_fuzz_test.mbt`、`migration_qualification_test.mbt`）全部格式差异；生产代码、`src/runtime/**` 与全部 `.mbti` 零改动。
- **实际投入**：约 `3 分钟`（位于预计 `4–8 分钟` 之内）。
- **对照预期的完成情况**（全部留证于 `docs/axiom-schema-migration/evidence/cycle-14/`）：
  - 全工作区 `moon fmt --check`（无 `./src`）、`moon info` + `moon info --target js`（零 `.mbti` 变更与分歧）、`moon check --deny-warn --target native`（无 `./src`、`0` 警告 `0` 错误）、`moon check --deny-warn --target js`（无 `./src`、`0` 警告 `0` 错误）与 `src/runtime` `15/15` 双后端测试全部退出码 `0`（[full_workspace_fmt_info_check.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-14/full_workspace_fmt_info_check.log)）；
  - `check_q07_gates.mjs .` 退出码 `0`：`12/12` 通过、`0` 越界、`src/runtime` 零新增改动、`runtimeMbtiRemoved = 0`、`orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`（[check_q07_gates.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-14/check_q07_gates.log)、[post_verify_gates.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-14/post_verify_gates.log)）；
  - `check_q07_contracts.mjs . --contract all --pkg src/migration`（默认 `40` 种子）退出码 `0`：**`12/12`** 全通、`unknownCount = 0`、`native 12/12 (31.9 s)`、`js 12/12 (14.9 s)`、`gatesExit = 0`（[check_q07_contracts_all_40.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-14/check_q07_contracts_all_40.log)）；
  - `check_q07_contracts.mjs . --contract 3 --pkg src/migration --fuzz-seeds 100`（`100` 种子扩展压测）退出码 `0`：**`3/3`**（全量 `12/12`）双库双后端 `100` 种子零失败、`unknownCount = 0`、`native 12/12 (44.4 s)`、`js 12/12 (24.7 s)`、`gatesExit = 0`（[check_q07_contracts_c3_100.log](file:///Users/camus/Work/fluxionlab/axiom-schema-migration/docs/axiom-schema-migration/evidence/cycle-14/check_q07_contracts_c3_100.log)）。
- **进度量本步值及来源**：`q07-contract-cells-passing = 12`（维持 `12/12`，来源 `check_q07_contracts_all_40.log` 与 `check_q07_contracts_c3_100.log`）。
- **下一步提案及理由**：待 Cycle 14 独立验收者在干净克隆复验 `DEF-C13-01` 闭合与全量契约/100 种子压测零退化后，按设计 §6 将进度量换量为 `m03-main-integration-gates-remaining(down)`（初值 `4`）并推进至 **`M-03 Step 3.2`**（合并最新 `origin/main`、运行全量 `bash scripts/ci.sh` 与 `--fuzz-seeds 100`、`gh pr create --fill` + `gh pr merge --merge` 合入 `main`，并标 `M-03` 为 `待审`）。
- **复评或换量提案**：无需复评；进入 `M-03 Step 3.2` 时按设计 §6 换量为 `m03-main-integration-gates-remaining(down)`（`4 -> 0`）。
- **向主 agent 提过的问题及回答**：无。
