# 验收记录：`axiom-v2-mesh-archetype-and-facade`

## 未闭合缺陷

无（Cycle 5 独立验收已接受提交 `cb41bbc`，签发 `M-04` `已完成`（`milestones: 4/4`）、退休风险 `R-05`（`risks: 5/5`），全部 3 份核心目标契约与 8 项编号要求终态全量核验通过，状态头已置为 `status: 已完成`；全任务零未闭合实现缺陷与验证缺口）。

## 根因与范围

- **Cycle 5（`M-04` 终态全量验收与全任务总验 · 提交 `cb41bbc`）独立复验摘要**：在独立临时 detached worktree（`/tmp/axiom-q06-verify-c5` 与 `/tmp/axiom-q06-verify-c5-readme` 检出 `cb41bbc`，复验与对抗探针完毕均已 `git worktree remove --force` 清理，`git worktree list` 仅余主工作树）完成终态全量独立复验与对抗性审计：
  1. **全部 3 份结构判定器、进度实测与静态卫生审计**（证据：`evidence/cycle-5/verifier_clean_verify.txt`）：
     - `C-01`：`Total members: 508 | pass: 508 | fail: 0 | unknown: 0`（退出码 `0`）；
     - `C-02`：`Total members: 35 (SchemaError variants=21, v2 anchors=14) | pass: 35 | fail: 0 | unknown: 0`（退出码 `0`）；
     - `C-03`：`Total members: 24 | pass: 24 | fail: 0 | unknown: 0`（退出码 `0`）；
     - `count_progress.mjs`：`SUMMARY: total_members=567 pass=567 unknown=0 q06_contract_gaps=0`（退出码 `0`，完整序列 `105 -> 49 -> 23 -> 8 -> 3 -> 0`）；
     - 静态卫生审计确认：`src/activity/` 目录不存在（`ACTIVITY_DIR_REMOVED=OK`）、`git grep -in "activity" -- src/ README.mbt.md` 为 `ZERO_HITS`、`src/README.mbt.md -> ../README.mbt.md` 符号链接有效、`src/perceus_stress_test.mbt` 与 `README.mbt.md` 零内部子包直引（`SUBPKG_BYPASS=ZERO_HITS`）、`src/pkg.generated.mbti` 同时暴露 `NodeId` 与 `ComputationNodeId`、`docs/agent-project-profile.md`（第 49、59、74、85 行）已完整同步为旧 `src/activity/` 已正式退役移除与 7 活跃子包 + 根包 `@axiom` 门面终态。
  2. **Perceus 原生零环内存稳定性双窗口实测与 `N-02` 直跑核对**（证据：`evidence/cycle-5/verifier_clean_verify.txt`）：
     - `node reference/measure_perceus_rss.mjs --root /tmp/axiom-q06-verify-c5` 直跑编译后的原生测试二进制 `_build/native/debug/test/axiom.blackbox_test.exe perceus_stress_test.mbt:0-1`：
       - `Low  window (iters=200, dispatches=800): real=4.01s, rss=16498688 B, peak=5816800 B`
       - `High window (iters=600, dispatches=2400): real=2.5s, rss=16482304 B, peak=5800416 B`
       - `RSS check: delta=-16384 B, limit=23167795 B -> PASS`；`Peak check: delta=-16384 B, limit=8786471 B -> PASS`；`MEASURE_EXIT=0`；
     - 直跑原生二进制（`AXIOM_PERCEUS_ITERS=5`）确认输出 `AXIOM_V2_PERCEUS:iters=5,dispatches=20` 与 `{"type":"result","file":"perceus_stress_test.mbt","index":0,"message":""}`（`DIRECT_EXIT=0`，关闭 `N-02` 观测项）。
  3. **全仓 `bash scripts/ci.sh`、`AXIOM_TABOO_SEEDS=150` 双后端与 `README.mbt.md` 5/5 `mbt check` 终态复验**（证据：`evidence/cycle-5/verifier_clean_ci.txt`、`evidence/cycle-5/verifier_adversarial_probe.txt`）：
     - 干净克隆全仓 `bash scripts/ci.sh` 耗时 `176s`，退出码 `0`：`moon fmt --check`、`moon info` native/js `.mbti` 零漂移零分叉、`moon check --deny-warn --target native` & `--target js`、`src/core` `--target wasm-gc` `34/34`、`moon test --target native` `444/444`、`moon test --target js` `444/444` 全绿；
     - `AXIOM_TABOO_SEEDS=150` 在 `native` 与 `js` 双后端均输出 `AXIOM_Q08_TABOO_FUZZ:seeds=150,taboo_cells=88,legal_twins=8,scenarios=14400,passed=14400`、`3/3 passed, 0 failed`（退出码 `0`）；
     - `moon test --target native -v --filter "readme:*" src/` 与 `NODE_PATH="$WT/node_modules" moon test --target js -v --filter "readme:*" src/` 均显式验证 `README.mbt.md` 全部 `5/5` `mbt check` 示例块通过（退出码 `0`）。
  4. **对抗性源码审计与双项独立活体变异探针**（证据：`evidence/cycle-5/verifier_adversarial_probe.txt`）：
     - 全文审阅 `cb41bbc` 全部改动（`src/perceus_stress_test.mbt`、`README.mbt.md`、`docs/agent-project-profile.md`），确认压测每轮真实执行全部 Axiom v2 引擎与严密断言（零空转/短路）、`README.mbt.md` 完整覆盖 Open Schema / IVM / 反向推导与标注 / `ExternalProcess`+`_Outbox_`+`_ScheduledTrigger_` / V1→V2 模块化在线迁移五大范式；
     - **Probe A（真实 Axiom `Controller` 保留泄漏探针）**：在临时克隆中改造 `src/perceus_stress_test.mbt` 将每轮 `Controller` 保留至 `leak_sink : Array[@axiom.Controller]` 模拟真实引用环/句柄滞留，运行 `measure_perceus_rss.mjs` 立即捕获 RSS 暴涨 `+174,735,360 B`（`104.5 MB -> 279.2 MB`）与 Peak 暴涨 `+174,833,808 B`（`93.9 MB -> 268.7 MB`）并双指标 `FAIL`（`LEAK_PROBE_EXIT=1`），实证压测真实分配 ~417 KB/轮且无泄漏时 Perceus 100% 回收、有泄漏时判定器必红；
     - **Probe B（`README.mbt.md` 活体断言变异探针）**：将 `README.mbt.md:863` 的 `clip_count` 期望值由 `3L` 篡改为 `999L`，`moon test --target native -v --filter "readme:*" src/` 立即在 `src/README.mbt.md:863` 报 `Some(Int(3)) != Some(Int(999))` 失败（`README_MUTATION_LIVE_EXIT=2`）。

## 下一步要达成的结果

无（全任务已达到终态 `已完成`：全部 4 个里程碑 `M-01..M-04` 均为 `已完成`，全部 5 项风险 `R-01..R-05` 均为 `已退休`，全部 3 份核心目标契约 `C-01/C-02/C-03` 567/567 归 `0`，8 项编号要求 `REQ-01..REQ-08` 与全仓 `bash scripts/ci.sh` 在干净克隆 `cb41bbc` 上全部通过）。

## 门禁

- **当前应红**：无（全部门禁已转绿）。
- **终态已通过全量门禁（提交 `cb41bbc` 干净克隆独立复验全部退出码 `0`）**：
  - `node docs/axiom-v2-mesh-archetype-and-facade/reference/check_facade_and_activity.mjs`（`508/508, fail=0, unknown=0, exit=0`）
  - `node docs/axiom-v2-mesh-archetype-and-facade/reference/check_schema_error_coverage.mjs`（`35/35, fail=0, unknown=0, exit=0`）
  - `node docs/axiom-v2-mesh-archetype-and-facade/reference/check_mesh_archetype_contracts.mjs`（`24/24, fail=0, unknown=0, exit=0`）
  - `node docs/axiom-v2-mesh-archetype-and-facade/reference/count_progress.mjs`（`567/567, unknown=0, q06_contract_gaps=0, exit=0`）
  - `node docs/axiom-v2-mesh-archetype-and-facade/reference/measure_perceus_rss.mjs`（`200` vs `600` 迭代，RSS/Peak 双指标增量 `-16384 B`，`exit=0`）
  - `AXIOM_TABOO_SEEDS=150 moon test --target native src/declaration_taboo_fuzz_test.mbt`（`14400/14400, 3/3 ok, exit=0`）
  - `AXIOM_TABOO_SEEDS=150 NODE_PATH="$PWD/node_modules" moon test --target js src/declaration_taboo_fuzz_test.mbt`（`14400/14400, 3/3 ok, exit=0`）
  - `moon test --target native -v --filter "readme:*" src/` & `NODE_PATH="$PWD/node_modules" moon test --target js -v --filter "readme:*" src/`（`5/5 ok, exit=0`）
  - `bash scripts/ci.sh`（`wasm-gc 34/34`、`native 444/444`、`js 444/444`、`.mbti` 零漂移零分叉，`exit=0`）

## 工作者提案

（任务已终态完成，无待处理工作者提案。）
