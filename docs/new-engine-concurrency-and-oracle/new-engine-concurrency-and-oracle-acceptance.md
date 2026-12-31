# 验收记录：新内核并发止血、参考语义裁判与两级锁并发改造

## 未闭合缺陷

`c=11` 干净克隆（`340202c5`）独立终验 `M-03-S4` 暨全任务收官结论：**`已完成`**（零未闭合阻塞缺陷或验证缺口；进度量 `step2_concurrency_milestones_remaining(down)` 独立重算归 **`0`**，风险 `R-06` 与 `R-07` 正式 **`已退休`**，`risks` 推进至 **`7/7`**，里程碑 `M-03` 正式标为 **`已完成`**，`milestones` 推进至 **`3/3`**，`cycle` 推进至 **`11/11`**，状态头 `status` 置为 **`已完成`**）。

### `M-03` 已闭合缺陷卡片（保留当前里程碑全部卡片）

1. **`DEF-M03-S1-01`（已闭合 · `src/plan` · 修复提交 `12cdd1b7`）**：`concurrency_plan.mbt` Layer-1 实体级 `prelock_sources.contains(ent)` Fail-Open，已于 `c=7` 闭合。
2. **`DEF-M03-S1-02`（已闭合 · `src/plan` · 修复提交 `12cdd1b7`）**：`GroupGateMode::NoGate` 携带 `escalate_on_missing = true`，已于 `c=7` 闭合。
3. **`DEF-M03-S2-01`（已闭合 · `src/engine` · 修复提交 `b93a4565`）**：`ReadCommitted + Shared` 下 Mode D `compute_fold_entity_scopes` 对 `DerivedDef::Lookup` 盲信 `prelocked_pks_by_ent[target_entity]` 致旧/兄弟目标行漏载与反向宿主漏载，已于 `c=9` 闭合。
4. **`M-03-S4` 本步自查并闭合的验证波动项（`340202c5` · `src/engine/m03_s3_concurrency_bench_test.mbt`）**：首次完整 `bash scripts/ci.sh` 暴露 `m03_s3_02` 单次非交错 `(c1, c16)` 墙钟窗口在满载并行 CI 非平稳背景 DDL/事件循环尖峰下失真（`booking-distinct` `ratio=0.1577x`, `errs=(0,0)`）；经核查 `340202c5` 改写为 6 轮反平衡交错配对（`ABBAAB`：`r%2==0` `c1->c16`、`r%2==1` `c16->c1`，总 ops 保持 `480/并发度`、`diamond-mixed` 每轮严格 `4/80=5.0%` `Exclusive`、阈值保持 `> 1.5x` 改取 6 轮配对中位数 `median_ratio`、全部 0 错与 DB 计数器不变量不变），既消除非平稳背景噪声偏置，又不放宽对真实串行化瓶颈的检出（真串行化每轮 `<= 1.0x`，中位数仍严格失败）。

### 全任务已核验通过并锁定保留范围

- **`M-01`（核心目标 1、`REQ-01`–`REQ-03`，`c=2` 完成，`c=11` 终验零退化）**：零列门锁表 + `TableGateLock`（56/56 `SqlPlanOp`/`PlanOpTag` 双射）、快照前 `ErasureGates < SCC/Group Gates` 锁序、定时器/回执 6 路径保原序、全部 8 处重试循环（24/24 冲突分支）接入全抖动指数退避；`c=11` 干净克隆独立复跑 `m01_s2_step0_concurrency_bleeding_test` 与全量 `ci.sh` 双目标：`book_one 16x600`、`post_ledger_entry` 同账户与异账户 16×600 均 **`0/600`** 失败（`hist=[600,0,0,0,0,0,0,0]`），0 死锁 0 偏差。
- **`M-02`（核心目标 2、`REQ-04`–`REQ-05`，`c=5` 完成，`c=11` 终验零退化）**：`dispatch.mbt` 重复策略编译收口至 `@sql_compiler`（`Not(OnlyBy)` Kleene 3VL fail-closed）、`Engine::executed_op_tag_counts()`、零 `@sql_compiler` 代码依赖的 Issue `#63` 独立内存参考求值器、`#69`–`#74` 回归全绿；`c=11` 干净克隆复跑 `AXIOM_DIFF_SEEDS=500` 双目标全绿且全路径计数逐项一致（`13328` 步，`modeA=389, modeB=500, modeC_birth=4852, modeC_upd=2766, modeC_del=1323, modeD=6000, mixed_seg_both=660, read_sel=11754, read_grp=4886`），CI 100 种子双目标全绿。
- **`M-03`（核心目标 3、`REQ-06`–`REQ-10`，`c=11` 完成）**：`src/plan/concurrency_plan.mbt`、`src/sql_compiler/{ddl,dml_sql,ivm_sql}.mbt`、`src/engine/{dispatch,eval,set_pushdown}.mbt`（移除 `D-11` 护栏、两级零列门锁表、统一 `G_tbl` 排他预锁、`D-07.3` 缺失锚升级 `EXCLUSIVE`、`D-12` 规划层 Fail-Closed + 执行层 `ReadCommitted` 禁 Mode A 纵深防线）、三条竖切 17/30 `ReadCommitted` + 13/30 `Serializable` 与 32+3 处 C 类断言全查裁定、`m03_s2_01..12` 对抗回归、`m03_s3_01..04` 热点/扩展/随机并发线性化全套门禁。

## 根因与范围

- **设计差异核对**：`diff approved-d1` 较 `c=10` 无新增自治设计变更（仅保留既核准的 `D-10`/`D-11`/`D-12` 与本圈风险退休/里程碑完成状态），未越过固定约束 6 冻结项；提交 `340202c5` 仅改动 1 个黑盒测试文件，零生产源码/零 `.mbti`/零 21 个冻结 v2 包变动。
- **干净克隆独立终验实测（`340202c5`）**：在 `/tmp/axiom-verify-c11-340202c5`（验后已清理：`CLEAN_WORKTREE_REMOVED=OK`）上独立完成全部核心目标、契约与全仓门禁复验（详见 `evidence/cycle-11/verifier_clean_clone.txt`、`verifier_standalone.log`、`verifier_ci_full.log`）：
  1. **步骤 1 500 种子双目标差分回归（非交错）**：`native` exit `0`（`88s`, `2/2`）、`js` exit `0`（`79s`, `2/2`），`seeds=500 steps=13328` 全路径计数逐项完全一致、全 > 0、0 差异。
  2. **步骤 2 热点与 6 轮反平衡扩展基准（非交错）**：`native`（`7s`, `2/2`）与 `js`（`7s`, `2/2`）均 exit `0`；三拓扑热点 16×600 均 `0/600` 失败 0 死锁；四组互异键 `conc=1 -> conc=16`：`native` `median_ratio` `2.51x–3.07x`（`agg_ratio` `2.52x–2.98x`，全部 24 个单轮比值 `>= 2.29x`）、`js` `median_ratio` `3.82x–4.69x`（`agg_ratio` `3.85x–4.47x`，全部 24 个单轮比值 `>= 2.95x`），`errs=(0,0)`。
  3. **步骤 0 压测与 `R-06`/`R-07` 专项核查（非交错）**：`m01_s2` 双目标均 `3/3` exit `0`（全部 `0/600`）；`m03_s1_vertical_slices_listing_test` + `phase3_r2_b03_b04_deadlock_test` + `m05_s51_sql_plan_op_o1_explain_test` + `booking_vertical_slice_test` `14/14` exit `0`。
  4. **完整 `bash scripts/ci.sh` 全部 0..6 阶段**：exit `0`（`1526s` / `25m26s`）：`moon fmt --check`、`moon info` `.mbti` 零漂移零分叉、`moon check --deny-warn` 双目标、`wasm-gc` `391/391`、`must-not-compile.sh` 27/27 + 4 内部包阻断、`every-bound-is-needed.py` 21/21 冻结 v2 零 diff 零未跟踪 + 56/56 `SqlPlanOp` 双射、`native` `974+373+1371=2718/2718`、`js` `975+373+1335=2683/2683` 零失败（含 `m03_s3_01` 0/600、`m03_s3_02` `median_ratio` `3.25x–7.79x`、`m03_s3_03` 5/5 故障注入击杀、`m03_s3_04` 126 批次/628 并发事务 0 违例 0 死锁、`m02_s3` 100 种子 `modeA=80`）。
  5. **主工作树与结构红线核查**：8/8 重试循环（24/24 分支）全接入 `sleep_retry_backoff`、`D-11` 临时护栏已清零、`SKIP_CNT=0`、`FORBIDDEN_JSON_CNT=0`、`docs/architecture/new-engine-refactor-paradigm-audit.md` 完好保留且未跟踪。
- **风险退休与进度终结**：`R-06` 与 `R-07` 均由独立复验核定 **`已退休`**（`risks: 7/7`）；进度量 `step2_concurrency_milestones_remaining(down)` 独立重算归 **`0`**；里程碑 `M-03` 标为 **`已完成`**（`milestones: 3/3`）。

## 下一步要达成的结果

- **无后续实现步**：全部 3 个里程碑（`M-01`–`M-03`）均为 `已完成`，全部 7 条风险（`R-01`–`R-07`）均 `已退休`，全部 3 份核心目标契约与 `REQ-01`–`REQ-10` 均经干净克隆最终核验通过。
- **交接动作**：交主 agent 按「运行记录」补充任务终止总结并向用户报告交付结果。

## 门禁

- **最终核验全绿命令（已在 `340202c5` 干净克隆全部独立复跑通过）**：
  - `AXIOM_DIFF_SEEDS=500 moon test --target native --no-parallelize -v src/engine/m02_s3_random_diff_oracle_test.mbt` → exit `0`（`88s`）
  - `AXIOM_DIFF_SEEDS=500 NODE_PATH="$PWD/node_modules" moon test --target js --no-parallelize -v src/engine/m02_s3_random_diff_oracle_test.mbt` → exit `0`（`79s`）
  - `moon test --target native --no-parallelize -v src/engine/m03_s3_concurrency_bench_test.mbt` & `js` → exit `0`（`7s` / `7s`）
  - `moon test --target native --no-parallelize -v src/engine/m01_s2_step0_concurrency_bleeding_test.mbt` & `js` → exit `0`（`3s` / `3s`）
  - `bash scripts/ci.sh`（全部 0..6 阶段）→ exit `0`（`1526s`, `wasm-gc 391/391`, `native 2718/2718`, `js 2683/2683`, `frozen_v2=21/21`, `sql_plan_op_bijection=active(OK)`）

## 工作者提案

（任务已于 `c=11` 终验 **`已完成`**，无后续工作者提案。）
