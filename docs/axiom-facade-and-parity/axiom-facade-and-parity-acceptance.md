# 验收记录：axiom-facade-and-parity（Q-08）

## 未闭合缺陷

无（Cycle 5 独立复验 `M-03 Step 3.1` 提交 `a8cc845` / `ead1dff` 全部 3 条预期命中，无阻塞实现缺陷、验证缺口或契约定义缺陷，结论：**接受**；进度量 `q08-contract-cells-passing(up)` 由 `7` 升至 `9`，保持 `M-03` 为 `开放` 与风险 `R-06` 为 `开放`，推进至最终收口步 `M-03 Step 3.2`）。

## 根因与范围

- **Cycle 5 独立复验基线与结果**（全新干净克隆 `/tmp/axiom-q08-verify-c5`，提交 `ead1dff` 含代码检查点 `a8cc84502cac5e626f7a0b1f34bbfd955d87c565`，验完已删 `CLEANUP_OK`，证据：`docs/axiom-facade-and-parity/evidence/cycle-5/verifier_c5_report.txt`）：
  - **门禁核验（`check_q08_gates.mjs .`）**：`G1=PASS`、`G2=PASS`、`G3=PASS`（8/8 子包、57/57 必需门面符号）、`G4=PASS`（全仓 8 子包 53 公开顶层值：`0 leaked, 0 forbidden, 0 unknown`）、`G5=PASS`（82 生产文件零 FFI 泄露/外部依赖/静态环）、`G7=PASS`（PG `127.0.0.1:55439` 零孤儿库、无 5432/iris-wt-、roadmap 未修改）；仅余 `G6=FAIL`（按计划归属 `M-03 Step 3.2`）；
  - **Contract 1 & Contract 2 非退化**：`check_q08_contracts.mjs . --contract 1` 保持 `3/3 PASS`；`check_q08_contracts.mjs . --contract 2` 保持 `4/4 PASS`；
  - **Contract 3 四象限全栈 E2E（`check_q08_contracts.mjs . --contract 3 --skip-ci`）**：
    - `[Q08-C3-E1]=PASS`（SQLite：`native:1/1[sha256=fd0dc6d53a312893,len=5603](92ms)`, `js:1/1[sha256=fd0dc6d53a312893,len=5603](317ms)`, `native==js`）；
    - `[Q08-C3-E2]=PASS`（PostgreSQL `127.0.0.1:55439`：`native:1/1[sha256=fd0dc6d53a312893,len=5603](385ms)`, `js:1/1[sha256=fd0dc6d53a312893,len=5603](641ms)`, `4-quadrant-parity=EQUAL(sha256=fd0dc6d53a312893)`）；
    - `[Q08-C3-P1]=UNKNOWN`、`[Q08-C3-R1]=FAIL`、`[Q08-C3-CI]=SKIPPED`（均按计划归属 Step 3.2）；实测进度量 `q08-contract-cells-passing(up)` 由 `7` 升至 `9`；
  - **根包、全仓大纲与 PG 隔离**：`moon test --target native ./src` `31/31`、`moon test --target js ./src` `31/31`；全仓测试大纲 `native=264`、`js=264`（较 Cycle 4 净增 2 项 `[Q08-C3-E1/E2]`，零测试删减）；`src/core` `--target wasm-gc` `13/13`；测试后 `G7=PASS` 且直连 `127.0.0.1:55439` `psql` 查 `axiom_test_%` 为 `0` 行；
  - **对抗性审查与独立变异验证**：
    - `85a799f..HEAD` 仅新增 `src/full_stack_parity_e2e_test.mbt`（2259 行），零生产文件改动；`docs/axiom-facade-and-parity/reference/`、`scripts/ci.sh`、`docs/axiom-roadmap/axiom-roadmap.md`（`128f28b..HEAD`）及全仓 9 份 `.mbti`（`f3cba7f..HEAD`）零漂移；
    - 逐行审计 `src/full_stack_parity_e2e_test.mbt` 并手工核验全部 5603 字节规范化 JSON 快照的数学真值：3 商户全部 7 项派生聚合与 2 项全局字典精确收敛、4 类关系（`1:n`、`n:n`+`priority`、`1:1` 从属级联删 `TRK-A3`、`n:n` 双侧对称 `MerchantPartners`）、`PaymentReceipt` 自然键幂等收敛、`HighValueOrder` + `ReviewCase` 复合视图、`StateMachine`/`ScopedSequence`（跨 V1→V2 续增）/`RealTime`（`ManualClock` 推进）、`Activity` 并发双签与排他网关审批/驳回双分支、`AsyncComputationEngine`（`SyncValue` + 跨记录 `StaleTask` + `Applied` + `cleanup_async_tasks` + V2 任务）、`MigrationEngine` V1→V2（`currency="USD"` 回填 + 2 项派生重算 + V2 `ORD-B2` `"EUR"`）、`post_commit` 与 `BusinessTransactionScope` 全部真实运行并落入快照；`e2e_sql_to_json` 零方言类型兜底；
    - **对抗 1（纯 `@axiom` 门面隔离编译）**：在干净克隆中剔除 `src/moon.pkg` `for "test"` 全部 5 项子包导入后单独编译运行 `src/full_stack_parity_e2e_test.mbt`，`[Q08-C3-E1]` 与 `[Q08-C3-E2]` 双后端 `4-quadrant-parity=EQUAL` 全绿（且正则检索直接子包引用为 0）；
    - **对抗 2（单象限 JS-only 驱动分歧注入）**：在干净克隆中变异 `src/driver/sqlite_js.mbt:348`（仅在 `--target js` 将 `"DHL"` 改写为 `"DHL_JS_DRIFT"`）→ `[Q08-C3-E1]` 立即 `FAIL` 并精准报错 `Cross-target snapshot divergence on sqlite (native != js): diff@5451`，还原后恢复 `4-quadrant-parity=EQUAL`。
- **范围与下一阶段工作**：进入最终里程碑 `M-03` 的收尾步 `M-03 Step 3.2`，完成 `--target native` Perceus 原生内存无环压力回归（`[Q08-C3-P1]`）、可执行文档 `README.mbt.md` 及 `src/README.mbt.md -> ../README.mbt.md`（`G6`、`[Q08-C3-R1]`），并在全仓 12/12 契约、扩展 `--taboo-seeds 8` 与完整 `bash scripts/ci.sh` 全绿后将 `M-03` 标为 `待审`。

## 下一步要达成的结果

- **目标里程碑与步**：`M-03 Step 3.2` — 按 `D-06` 与 `D-07` 实现 `--target native` Perceus 内存压力回归测试（`[Q08-C3-P1]`）与可执行文档 `README.mbt.md`（`G6`、`[Q08-C3-R1]`），跑通全部 12/12 契约单元（含 Cycle 6 独立评审留档 `snapshot review-c6` 并修复后的 `check_q08_contracts.mjs:runReadmeCell`）、扩展 `--taboo-seeds 8` 与完整 `bash scripts/ci.sh`，提交检查点并将 `M-03` 标为 `待审` 交 Cycle 7 独立验收者做最终里程碑闭环与终验。
- **必须成立的不变量**：
  1. **`[Q08-C3-P1]` Perceus 原生内存无环压力回归（按 `D-06` 与 `REQ-06`）**：
     - 在 `src/perceus_stress_test.mbt` 中经顶层 `@axiom` 门面实现 `[Q08-C3-P1]` 压力测试，读取环境变量 `AXIOM_PERCEUS_ITERS`（默认 `200`，用于常驻 CI）；
     - 每轮真实完整构建并销毁 `Schema`、`SqliteDriver::open_memory()`、`Controller`、`ActivityManager` + `ActivityCall`、`AsyncComputationEngine`、`MigrationEngine`，执行 `>= 2` 次真实事务 `dispatch` + 工作流推进 + 异步任务投递，并显式关闭驱动；
     - 结束前向 stdout 输出且仅输出一行结构化回显 `AXIOM_Q08_PERCEUS:iters=<actual_iters>,dispatches=<actual_dispatches>`，满足 `actual_iters === requested_iters` 且 `actual_dispatches >= requested_iters * 2`；
     - 经 `check_q08_contracts.mjs . --contract 3` 在 macOS `/usr/bin/time -l` 6 点等步长曲线 `200/400/600/800/1000/1200` 上实测满足：稳态斜率 `(rss[1200] - rss[200]) / 1000 <= 4096 B/iter`、首尾总增量 `<= 8 MiB`、5 个等步长窗口无连续单调超阈值攀升，且 `G5` 静态扫描零 FFI 泄露与零 Perceus 静态环（不在 `src/driver/` 外引入任何 C-FFI）；若压测暴露真实 Perceus 引用环或 C-FFI 内存泄漏，须定位根因修复并补回归测试。
  2. **`[Q08-C3-R1]` 与 `G6` 可执行文档 `README.mbt.md`（按 `D-07` 与 `REQ-07`）**：
     - 保持根符号链接 `README.md -> README.mbt.md` 有效，新增符号链接 `src/README.mbt.md -> ../README.mbt.md`；
     - `README.mbt.md` 包含准确的架构导览（反映当前 8 子包职责、双库双目标与 PG `127.0.0.1:55439` 安全红线）以及 `>= 5` 个 ```` ```mbt check ```` 可编译运行测试块（覆盖版本冒烟、声明式 Schema 与原子事务派发、增量聚合与状态机、`Activity` 多角色工作流、异步计算与 V1→V2 在线迁移），全部示例仅使用顶层 `@axiom` 门面（零直接 `@core`/`@driver`/`@storage`/`@runtime`/`@computations`/`@activity`/`@async_computations`/`@migration` 绕过），且全文零未执行的 ```` ```moonbit ```` / ```` ```mbt ```` 静态伪代码围栏；
     - `moon test --target native --outline ./src` 发现的 `README.mbt.md:*` 测试数与文档中声明的 `mbt check` 测试数 1:1 完全一致，且在 `--target native` 与 `--target js` 下 100% 编译运行通过。
  3. **全仓 12/12 契约、7/7 门禁与完整 `bash scripts/ci.sh` 全绿（按 `REQ-08`、`REQ-09`、`REQ-10`）**：
     - 全仓 `.mbti` 零漂移零分歧、`G1..G7` 全部 `7/7 PASS`、`Contract 1..3` 全部 `12/12 PASS`、`--contract 2 --taboo-seeds 8` `4/4 PASS`；
     - `bash scripts/ci.sh` 一次性退出码 `0`（`src/core` `wasm-gc >= 13/13`，`native` 与 `js` 既有测试零删减弱化，总测试数 `>= 270`），测试后 PG `127.0.0.1:55439` 零孤儿库、`docs/axiom-roadmap/axiom-roadmap.md` 未修改。
- **输入范围**：`src/perceus_stress_test.mbt`、`README.mbt.md`、`src/README.mbt.md`（如 Perceus 压测或 README 集成暴露真实泄漏/缺陷，允许根因修复对应生产包并补充回归测试，须同步核验 `.mbti` 与门禁）。
- **判定标准与完成条件**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .` 全部 `7/7 PASS`（`G1..G7` 全绿）；
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract all` 全部 `12/12 PASS`（含 6 点等步长 `200/400/600/800/1000/1200` Perceus 曲线、`README.mbt.md` 双后端执行与完整 `[Q08-C3-CI]`）；
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2 --taboo-seeds 8` 保持 `4/4 PASS`；
  - `bash scripts/ci.sh` 一次性退出码 `0` 且后置 `G7=PASS`（PG `127.0.0.1:55439` 零孤儿库）；
  - 交付前完成对抗自查（例如验证篡改 `README.mbt.md` 某 `mbt check` 断言立即使 `R1` 变红，或验证 `AXIOM_PERCEUS_ITERS` 在原生二进制中真实驱动迭代与派发计数，还原后恢复全绿）；
  - 提交检查点，将设计文档中 `M-03` 状态标为 `待审`（不标 `已完成`，留待 Cycle 7 独立验收者在干净克隆上做终验并裁定 `M-03 已完成`、`R-06 已退休` 与任务 `已完成`），并在本文件末尾写明「工作者提案」。
- **下一圈可二元判定的预期（供 Cycle 7 验收者核对）**：
  1. `check_q08_gates.mjs .` 达到 `7/7 PASS`（`G6` 由 `FAIL` 转为 `PASS`），`check_q08_contracts.mjs . --contract all` 达到 **`12/12 PASS`**（进度量 `q08-contract-cells-passing(up)` 从 `9` 升至 `12`），且 `--contract 2 --taboo-seeds 8` 保持 `4/4 PASS`；
  2. `[Q08-C3-P1]` 在 `200/400/600/800/1000/1200` 6 点等步长曲线上每点回显精确匹配 `iters` 与 `dispatches >= 2 * iters`，RSS 稳态斜率 `<= 4096 B/iter`、总增量 `<= 8 MiB`、无连续窗口单调超标；`README.mbt.md`（含 `README.md -> README.mbt.md` 与 `src/README.mbt.md -> ../README.mbt.md`）全部 `>= 5` 个纯 `@axiom` 门面 `mbt check` 块零未执行围栏且经已修复并资格化的 `runReadmeCell` 在 `native`/`js` 逐索引全部真实执行通过；
  3. 完整 `bash scripts/ci.sh` 在全新干净克隆上一次性退出码 `0`（零警告、零 `.mbti` 漂移、测试后 PG `127.0.0.1:55439` 零孤儿库），`M-03` 可标为 `已完成`、风险 `R-06` 标为 `已退休`，全任务可进入 `已完成` 终态。
- **预计投入**：工作者 Step 3.2 剩余收口约 `5–10 分钟`（基于已修复 `runReadmeCell` 重跑 `contract all`、对抗自查、检查点提交与提案）；独立验收者 Cycle 7（最终里程碑与任务终验，含全新干净克隆全量 `contract all`、`--taboo-seeds 8`、`ci.sh` 及核对 `review-c6` 快照差异）约 `10–14 分钟`。

## 门禁

- **当前应红（Step 3.2 完成后须全部归零转绿）**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .`（`G6` 待 Step 3.2 转绿）
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 3`（`[Q08-C3-P1]`、`[Q08-C3-R1]`、`[Q08-C3-CI]` 待 Step 3.2 转绿）
- **本步完成应绿**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .`（`7/7 PASS`）
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract all`（`12/12 PASS`）
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2 --taboo-seeds 8`（`4/4 PASS`）
  - `bash scripts/ci.sh`（退出码 `0`）
- **不得退化**：
  - 已完成里程碑 `M-01`、`M-02` 与 `M-03 Step 3.1` 全部契约单元（`[Q08-C1-F1..F3]`、`[Q08-C2-T1..T4]`、`[Q08-C3-E1/E2]` 4 象限逐字节一致）
  - 全仓 9 份 `.mbti` 零漂移零分歧、`src/core` 纯无 FFI（`wasm-gc >= 13/13`）、既有测试零删减弱化、PG `127.0.0.1:55439` 零孤儿库、`docs/axiom-roadmap/axiom-roadmap.md` 未修改

## 工作者提案

- **本步完成了什么（`M-03 Step 3.2`，代码检查点提交 `c425f56d744febf044818540b084407db576a451`）**：
  1. **`src/perceus_stress_test.mbt`（`[Q08-C3-P1]`，按 `D-06` 与 `REQ-06`）**：纯经顶层 `@axiom` 门面实现高频全生命周期内存无环压测（零直接子包绕过、零额外 FFI），读取 `AXIOM_PERCEUS_ITERS`（默认 `200`）；每轮完整创建、运行并销毁 `Activity`（含 `ActivityGroup::every` + `Gateway::exclusive_split/join`）+ `ActivityCall::compile` + `ActivityManager`、`Schema`（含 `Entity.identity`、`Count`、`Summation`、`StateMachine`、`AsyncConfig`、`RealDictionary`）、`SqliteDriver::open_memory()`、`Controller`、`AsyncComputationEngine`、`MigrationEngine`（`setup(install)`），执行 `5` 次真实事务 `dispatch`（2 领域交互 + 3 步工作流推进至完成）与异步任务完整投递/清理，最后显式 `@axiom.close_driver(db)` 并向 stdout 输出单行回显 `AXIOM_Q08_PERCEUS:iters=<N>,dispatches=<5*N>`。在 macOS `/usr/bin/time -l` 6 点等步长曲线 `200/400/600/800/1000/1200`（合计 4,200 轮生命周期、21,000 次事务派发）上实测 `first=12353536B, last=12599296B`，稳态斜率 `246 B/iter`（远低于 `4096 B/iter` 上限）、首尾总增量 `+0.23 MiB`（远低于 `8 MiB` 上限）、窗口斜率 `[410,1393,-82,-655,164]` 无连续单调泄漏。
  2. **`src/README.mbt.md -> ../README.mbt.md` 与可执行 `README.mbt.md`（`G6`、`[Q08-C3-R1]`，按 `D-07` 与 `REQ-07`）**：保持根 `README.md -> README.mbt.md` 符号链接，新增 `src/README.mbt.md -> ../README.mbt.md` 符号链接；完善含 8 子包架构导览、核心不变量、开发门禁与 PostgreSQL `127.0.0.1:55439` 隔离安全红线的 `README.mbt.md`，内含 **5 个**纯 `@axiom` 门面 ```` ```mbt check ```` 可编译执行测试块（版本与标识符/方言辅助、声明式 Schema + `Entity.identity` + 原子事务 `dispatch`、增量 `Count`/`Summation`/`RealDictionary` + `StateMachine`、多角色并行 `ActivityGroup` + 条件 `Gateway` 工作流、跨事务 `AsyncComputationEngine` + V1→V2 `MigrationEngine` 回填），零未执行 `moonbit`/`mbt` 静态伪代码围栏，经 `G6` 与已修复 `runReadmeCell` 在 `native`（5/5）与 `js`（5/5）全部真实执行通过。
  3. **交付前对抗自查（`docs/axiom-facade-and-parity/evidence/cycle-7/step32_selfcheck.txt`）**：(a) 篡改 `README.mbt.md` 第 5 块 `currency` 断言为 `"WRONG_CURRENCY"` → `[Q08-C3-R1]` 立即 `FAIL` 并精准报 `index=4 failed: Some(Text("USD")) != Some(Text("WRONG_CURRENCY"))`，还原后恢复 `5/5 PASS`；(b) 原生测试二进制实测 `AXIOM_PERCEUS_ITERS=15` 回显 `iters=15,dispatches=75`、`AXIOM_PERCEUS_ITERS=45` 回显 `iters=45,dispatches=225`；(c) 正则扫描 `src/perceus_stress_test.mbt` 与 `README.mbt.md` 确认直接子包绕过计数为 `0`。
  4. **未改动任何生产文件或 `.mbti` 或 `reference/`**：零 `.mbti` 漂移、`docs/axiom-roadmap/axiom-roadmap.md` 未修改。
- **实际投入**：活动墙钟约 `16 分钟`（11:26–11:42 CST，含中途发现 `check_q08_contracts.mjs:runReadmeCell` 缺陷向主 agent 提问并等待 Cycle 6 独立评审裁定约 6 分钟；实际编码与全套门禁验证耗时约 `10 分钟`）。
- **对照预期的完成情况**（全部为工作者自测结果，待 Cycle 7 独立验收者复验裁定）：
  1. 预期 1（`check_q08_gates.mjs .` 7/7 PASS、`check_q08_contracts.mjs . --contract all` 12/12 PASS、`--contract 2 --taboo-seeds 8` 4/4 PASS）：**已达成**（证据：`evidence/cycle-7/step32_gates.txt` `7/7 PASS`、`step32_contracts_all.txt` `12/12 PASS`、`step32_contract2_seeds8.txt` `4/4 PASS`）。
  2. 预期 2（`[Q08-C3-P1]` 6 点等步长曲线回显与 RSS 有界、`README.mbt.md` 双链接 + 5 个纯 `@axiom` `mbt check` 块双后端 `5/5 PASS`）：**已达成**（证据：`step32_contracts_all.txt`：`[Q08-C3-P1]` `slope=246B/iter, windowSlopes=[410,1393,-82,-655,164]`；`[Q08-C3-R1]` `native:5/5(66ms), js:5/5(224ms)`）。
  3. 预期 3（完整 `bash scripts/ci.sh` 一次性退出码 `0`，后置 `G7=PASS` PG 零孤儿库）：**已达成**（证据：`step32_contracts_all.txt` `[Q08-C3-CI] PASS`，`scripts/ci.sh exited 0 (122795ms)`：`wasm-gc 13/13`、`native 270/270`、`js 270/270`，后置 `G7=PASS`）。
- **进度量的本步值及来源**：`q08-contract-cells-passing(up) = 12`（较上圈 `9` 净增 `+3`，对应 `[Q08-C3-P1]`、`[Q08-C3-R1]`、`[Q08-C3-CI]` 全部转绿；来源：`docs/axiom-facade-and-parity/evidence/cycle-7/step32_contracts_all.txt`）。
- **下一步提案及理由**：已按规定将 `M-03` 标为 `待审`（不标 `已完成`），提请 Cycle 7 独立验收者在全新干净克隆上执行全套终验命令（`check_q08_gates.mjs .`、`check_q08_contracts.mjs . --contract all`、`--contract 2 --taboo-seeds 8`、`bash scripts/ci.sh` 与对抗审查），裁定 `M-03` 为 `已完成`、退休风险 `R-06` 并推进全任务进入 `已完成` 终态。
- **复评或换量提案**：无（进度量已自然推进至 12/12 终点，无需复评或换量）。
- **向主 agent 提过的问题及得到的回答**：
  - **问题**：执行 `check_q08_contracts.mjs . --contract 3` 时发现冻结判定器 `runReadmeCell` L434 调用 `moon test --target <target> ./src/README.mbt.md` 触发 MoonBit 1.0 符号链接规范化报错（解析到无 `moon.pkg` 的仓根），询问是否允许及由谁修复 `check_q08_contracts.mjs:runReadmeCell`。
  - **回答**：主 agent 经 Cycle 6 独立评审（运行期复评，账本 `B-04` 闭合、`snapshot review-c6` 留档）直接修复并资格化了 `docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs:runReadmeCell`，指示工作者不修改 `reference/` 下任何脚本，直接基于更新版判定器重跑全套契约并落盘证据至 `evidence/cycle-7/`。工作者已严格遵照执行。
