# 验收记录：axiom-facade-and-parity（Q-08）

## 未闭合缺陷

无（Cycle 1 独立复验 `M-01 Step 1.1` 提交 `9702cf7` / `c743c76` 全部预期命中、无阻塞实现缺陷与契约定义缺陷，结论：**接受**，推进至 `M-01 Step 1.2`）。

## 根因与范围

- **Cycle 1 独立复验基线与结果**（干净克隆 `/tmp/axiom-q08-verify-c1`，验完已删，证据：`docs/axiom-facade-and-parity/evidence/cycle-1/verifier_c1_report.txt`）：
  - `G1=PASS`、`G2=PASS`、`G3=PASS`（8/8 子包、57/57 必需门面符号）、`G5=PASS`（82 生产文件零 FFI 泄露/外部依赖/静态环）、`G7=PASS`（测试前后 PG `127.0.0.1:55439` 零孤儿库、roadmap 未修改）；
  - `G4=FAIL`（`leaked=74`、`forbidden=6`、`unknown=0`，**全部位于 `migration`**；非 `migration` 7 个子包 `leaked=0`、`forbidden=0`）；
  - Contract 1：`[Q08-C1-F1]=PASS`（`native:1/1`、`js:1/1`）、`[Q08-C1-F3]=PASS`，实测进度量 `q08-contract-cells-passing(up)` 由 `1` 升至 `2`；
  - 受影响 6 包（`src`、`core`、`driver`、`runtime`、`activity`、`async_computations`）双后端 `102/102` 全绿；全仓测试大纲计数 `255`（`native` 与 `js` 一致，基线 `252` + 新增 3，逐行 diff 核实白盒测试迁移零断言删减弱化）；
  - 对抗性审查：剔除 `src/moon.pkg` 所有子包 `for "test"` 导入后独立编译运行 `src/facade_test.mbt` 在 `native`（1/1）与 `js`（1/1）均通过，证实零隐藏子包旁路；全仓 8 子包 `.mbti` 对照核验 100% 合法公共符号已导出且未泄露任何待 Step 1.2 收窄的 `migration` 内部符号。
- **范围与未闭合工作**：`M-01` 仍保持 `开放`；剩余工作为 `M-01 Step 1.2`（清零 `src/migration/` 74 项内部 `.mbti` 泄露并闭环 Contract 1 与全量 `bash scripts/ci.sh`）。

## 下一步要达成的结果

- **目标里程碑与步**：`M-01 Step 1.2` — 收紧 `src/migration/` 剩余 74 个内部辅助 `.mbti` 符号（含 6 个显式禁止泄露项），配套内部单测无损迁入 `src/migration/*_wbtest.mbt`，全量通过 Contract 1（3/3）与 `bash scripts/ci.sh`，并将 `M-01` 标为 `待审`（准备退休风险 `R-04`）。
- **必须成立的不变量**：
  1. `src/migration/pkg.generated.mbti` 仅保留 `D-02` / `G4` 确认的合法公开契约（全部 74 项内部辅助泄露与 6 项 `forbiddenPresent` 彻底清零），全仓 8 个子包在 `G4` 审计中达到 `leaked = 0`、`forbidden = 0`、`unknown = 0`；
  2. 原 `src/migration/*_test.mbt` 中因可见性收窄需要直接调用内部辅助函数的测试全部无损迁入 `src/migration/*_wbtest.mbt`（零断言删减弱化，全仓测试总数不低于当前 `255` 且既有测试行为零退化）；
  3. 顶层 `@axiom` 门面（`src/facade.mbt` / `src/pkg.generated.mbti`）保持 `G3=PASS` 与 `[Q08-C1-F1]=PASS`，不因 `src/migration/` 收紧而出现跨目标 `.mbti` 漂移、分歧或编译警告；
  4. `G1`、`G2`、`G3`、`G4`、`G5`、`G7` 全部 `PASS`，Contract 1 全部 3/3 单元（`[Q08-C1-F1]`、`[Q08-C1-F2]`、`[Q08-C1-F3]`）`PASS`，全量 `bash scripts/ci.sh` 一次性退出码 `0` 且测试后 PG `127.0.0.1:55439` 零孤儿库；
  5. 全部验收命令与自查通过后，在设计文档中将 `M-01` 标为 `待审`（不标 `已完成`），在 `main` 分支留下检查点提交并在本文件末尾写明「工作者提案」。
- **输入范围**：`src/migration/`（源码、`.mbti` 及配套 `*_test.mbt` / `*_wbtest.mbt`），以及必要时同步核对 `src/pkg.generated.mbti`；严禁修改 `docs/axiom-roadmap/axiom-roadmap.md` 或外部只读仓库，严禁在 `src/driver/` 外引入 FFI 或触碰 `127.0.0.1:5432`。
- **判定标准与完成条件**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .` 中 `G1=PASS`、`G2=PASS`、`G3=PASS`、`G4=PASS`（`leaked=0, forbidden=0, unknown=0`）、`G5=PASS`、`G7=PASS`；
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 1` 退出码 `0`（3/3 `PASS`：`[Q08-C1-F1]`、`[Q08-C1-F2]`、`[Q08-C1-F3]`）；
  - `bash scripts/ci.sh` 一次性退出码 `0`（含 `native`、`js` 全量测试与 `src/core` `wasm-gc` 检查测试），且运行后 `G7` 报告零孤儿 PG 库；
  - `M-01` 状态更新为 `待审`（满足 `M-01` 全部进度量与非进度量完成条件：门面 `NodeId` 消歧注释清晰、迁入 `*_wbtest.mbt` 断言数零删减）。
- **下一圈可二元判定的预期（供 Cycle 2 验收者核对）**：
  1. `G4` 由 `FAIL`（`migration` 74 泄露、6 禁项）转为 `PASS`（全仓 8 子包 `leaked=0, forbidden=0, unknown=0`），`[Q08-C1-F2]` 转为 `PASS`，Contract 1 达到 `3/3 PASS`（进度量 `q08-contract-cells-passing(up)` 从 `2` 升至 `3`）；
  2. 全量 `bash scripts/ci.sh` 在干净克隆上一次性退出码 `0`（`native`/`js` 测试总数 `>= 255` 且逐行 diff 核实白盒迁移零断言删减、`src/core` `wasm-gc` 全绿、运行后 `G7=PASS` 零孤儿 PG 库）；
  3. `M-01` 经独立复验满足全部完成条件可标为 `已完成`（`milestones: 0/3 -> 1/3`）并退休风险 `R-04`（`risks: 3/6 -> 4/6`）。
- **预计投入**：工作者 Step 1.2 约 `14–22 分钟`（74 个 `migration` 内部符号收紧、白盒测试迁移与全量 `ci.sh`）；独立验收者 Cycle 2（含干净克隆全量 `bash scripts/ci.sh` 里程碑闭环复验）约 `8–12 分钟`。

## 门禁

- **当前应红（Step 1.2 完成后仍待后续里程碑归零）**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .`（仅余 `G6` 待 M-03 Step 3.2）
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2`（待 M-02）
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 3`（待 M-03）
- **本步完成应绿**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 1`（3/3 `PASS`：`Q08-C1-F1`、`Q08-C1-F2`、`Q08-C1-F3`）
  - `bash scripts/ci.sh`（退出码 `0`）
  - `G1`、`G2`、`G3`、`G4`、`G5`、`G7` 全部 `PASS`
- **不得退化**：
  - `[Q08-C1-F1]` 纯 `@axiom` 门面双后端测试、`[Q08-C1-F3]` 多目标零警告与静态无环门禁
  - 非 `migration` 7 子包 `G4` 零泄露状态
  - 既有测试（`>= 255`）零删减弱化、`docs/axiom-roadmap/axiom-roadmap.md` 未修改

## 工作者提案

- **本步做了什么**（代码检查点提交：`fb1aaaf63d8550b8d3df9a074cf6234cf2d95e49`）：
  1. **收紧 `src/migration/` 全部 74 项内部辅助 `.mbti` 符号（含 6 项 `FORBIDDEN_LEAKED_SYMBOLS`）**：逐一将 `catalog.mbt`(11)、`ddl_executor.mbt`(10)、`destructive_audit.mbt`(7)、`diff.mbt`(6)、`diff_validation.mbt`(1)、`fault_injector.mbt`(2)、`manifest.mbt`(5)、`recompute_executor.mbt`(5)、`run_state.mbt`(13)、`setup_acceptance.mbt`(6)、`sha256.mbt`(3)、`state_machine_migration.mbt`(5) 中共 74 个无外部生产依赖的顶层 `pub fn`/`pub async fn`/`pub let` 收窄为包内私有；删除 3 个收窄后经 `--deny-warn` 确认全仓零调用者的死包装函数（`apply_pre_recompute_ddl`、`simulate_cascade_deletion_scope`、`ensure_migration_control_tables_in_tx`），并将仅由 `kill_resume_contract` 调用的 `load_migration_op_log` 原样迁入 `src/migration/kill_resume_contract_wbtest.mbt`；`src/migration/pkg.generated.mbti` 仅保留 `D-02`/`G4` 确认的 13 项公开顶层值（净减 148 行）。
  2. **无损迁移全部 10 份依赖内部辅助的迁移测试至 `*_wbtest.mbt` 并补齐黑盒公共 API 契约测试**：在 `src/migration/moon.pkg` 增加 `for "wbtest"` 导入块，通过 `git mv` 将 10 份 `src/migration/*_test.mbt` 无损迁入 `*_wbtest.mbt` 并去除包内 `@migration.` 前缀（机检核对全部 12 项既有测试与 727/727 处 `assert_*` 断言零删减弱化）；同时新增 `src/migration/public_api_test.mbt` 专门从黑盒视角覆盖 `src/migration` 收紧后的 13 项公开函数与 `MigrationEngine` V1→V2 完整生命周期（全仓测试数由 `255` 增至 `256`）。
  3. **全套门禁与负向自查**：运行 `moon info && moon fmt`，在临时隔离副本 `/tmp/axiom-step12-selfcheck` 验证黑盒测试访问已私有化的 `canonical_sqlite_column_type`/`fault_injected_sqlstate`/`validate_approved_diff_pure` 立即编译报错（验证后已删除）；随后运行全套 `check_q08_gates.mjs`、`check_q08_contracts.mjs . --contract 1`、完整 `bash scripts/ci.sh` 与测试后 `G7` 孤儿库检查并落盘证据，将 `M-01` 标为 `待审`。
- **实际投入**：墙钟约 `13.5 分钟`（10:07–10:20 CST，低于预计 `14–22 分钟`）；付费外部调用 `0`。
- **对照预期的完成情况**：
  1. `G4` 转 `PASS`（全仓 8 子包 53 项公开顶层值 `leaked=0, forbidden=0, unknown=0`），Contract 1 达到 `3/3 PASS`（`[Q08-C1-F1]`、`[Q08-C1-F2]`、`[Q08-C1-F3]` 全绿）：**工作者自测已达成**（证据：`docs/axiom-facade-and-parity/evidence/cycle-2/step12_gates.txt`/`.json`、`step12_contract1.txt`/`.json`）。
  2. 完整 `bash scripts/ci.sh` 一次性退出码 `0`（`wasm-gc` 10/10、`native` 256/256、`js` 256/256、零 `.mbti` 漂移/分歧、零警告），且测试后 `G7=PASS`（PG `127.0.0.1:55439` 零孤儿库、roadmap 未改动）：**工作者自测已达成**（证据：`docs/axiom-facade-and-parity/evidence/cycle-2/step12_ci.txt`、`step12_post_ci_g7.txt`）。
  3. `M-01` 非进度量完成条件（`src/facade.mbt` `NodeId` 消歧注释清晰、迁入 `*_wbtest.mbt` 断言 727/727 零删减）全部满足，已将 `M-01` 标为 `待审`：**已达成**，待 Cycle 2 独立验收者在干净克隆上独立复验裁定。
- **进度量的本步值及来源**：`q08-contract-cells-passing(up) = 3`（来源：`docs/axiom-facade-and-parity/evidence/cycle-2/step12_contract1.json`，Contract 1 `3/3 PASS`；待独立验收者复验并经 runner 记账）。
- **下一步提案及理由**：Cycle 2 独立验收者在最新提交的干净克隆上复验 `M-01` 全部验收命令（`check_q08_contracts.mjs . --contract 1` 与完整 `bash scripts/ci.sh`）；若验收通过，将 `M-01` 标为 `已完成`（`milestones: 0/3 -> 1/3`）、退休风险 `R-04`（`risks: 3/6 -> 4/6`），并推进至 `M-02 Step 2.1`（在 `src/core/schema.mbt` 补齐 `D-03` 声明期校验缺口与 `[Q08-C2-T1]` 三目标单测矩阵）。
- **复评或换量提案**：无（`M-01` 2 个功能步内完成闭环，进度量 `q08-contract-cells-passing(up)` 按计划推进 `1 -> 2 -> 3`，无需复评或换量）。
- **向主 agent 提过的问题及得到的回答**：无（本步所有决定与约束在设计文档 `D-02` 及验收记录中均已明确）。
