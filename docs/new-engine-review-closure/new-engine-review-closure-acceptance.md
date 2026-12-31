# 验收记录：`new-engine-review-closure`

## 未闭合缺陷

（`c=7` / `M-03-S2` 独立局部续验及全任务终验判 **`已完成`**——`DEF-M03-S2-01` 与 `DEF-M03-S2-02` 均已精确闭合，当前未闭合阻塞缺陷 = **`0`**；10 篇已锁定台账及 `src/` / `scripts/` 与 `623f7fb8` 保持 `0` 行差异，完整继承 `c=6` 干净隔离克隆上 `bash scripts/ci.sh` 与 `500+50` 双目标随机差分终验成果；进度量 `M03-未闭环台账条目数(down)` 自 `2` 降至 `0`；风险 `R-07` 已退休（`risks: 7/7`）；里程碑 `M-03` 推进为 **`已完成`**（`milestones: 3/3`）；`cycle: 7/6`；状态头置 **`已完成`**。）

### 本里程碑已闭合缺陷卡片（保留当前里程碑全部卡片）

#### `DEF-M03-S2-01`（**已闭合** · `59bfd281` · 原阻塞 `REQ-09` / C-1）
- **位置**：`docs/escaped-defects/2026-12-31-issue-78-fire-due-timer-root-retry-missing-backoff.md`
- **原现象与根因机制**：`c=6` 检出分文件 `if attempt < self.max_retries` 重试计数与源码不符且虚构 `:2490` 为“第二条对称重试分支”；机制 `证据归属或范围误差` · `docs/escaped-defects`（条目归属 `engine`）；逃逸类别 B（核查维度不足）；复发判断：否。
- **独立复验闭合证据（`59bfd281`，干净隔离克隆 `/tmp/axiom-verify-c7-clone`）**：
  - 独立复跑 `rg -c "if attempt < self\.max_retries" src/engine/*.mbt` 与 `rg -c "self\.sleep_retry_backoff" src/engine/*.mbt` 证实：`dispatch.mbt: 3/3`、`causal_external_process.mbt: 15/15`、`erasure.mbt: 3/3`、`outbox_timer.mbt: 4/4`（`6854a55f` 及 `HEAD` 退避行号 `:2381`、`:2656`、`:2675`、`:2712`；修复前 `2c9aafda` 其余 3 处重试分支行号 `:2380`、`:2673`、`:2710`），合计 `25/25` 与文档逐字吻合；
  - 独立核对 `git show 2c9aafda:src/engine/outbox_timer.mbt` 证实 `:2490` 准确记为事务闭包内提前返回守卫（`if need_root_retry { Ok(TimerFireOutcome::StaleFenceSkipped) }`）、`:2651` 为外层唯一 `need_root_retry` 重试分支；同机制既有条目 `cc695607` 处 `grep -l 'mechanism: concurrency-race'` 精确命中 6 篇并逐一匹配。

#### `DEF-M03-S2-02`（**已闭合** · `59bfd281` · 原阻塞 `REQ-09` / C-1）
- **位置**：`docs/escaped-defects/2026-12-31-issue-78-rc-shared-matchborn-mode-d-full-table-lock.md`
- **原现象与根因机制**：`c=6` 检出类别普查表第 4 行错标 `covered（m01_s2_scope_lookup_wbtest.mbt）`；机制 `证据归属或范围误差` · `docs/escaped-defects`（条目归属 `engine`）；逃逸类别 B（核查维度不足）；复发判断：否。
- **独立复验闭合证据（`59bfd281`，干净隔离克隆 `/tmp/axiom-verify-c7-clone`）**：
  - 核对文档 L52 已删除失实的 `covered（m01_s2_scope_lookup_wbtest.mbt）`，如实注明规划期 `src/plan/concurrency_plan.mbt:2432`（`if expr_has_dynamic_row_dep(id_expr)`）已将含动态行依赖的根 `MatchBorn` 静态排除出 `ReadCommitted + Shared`，`src/engine/set_pushdown.mbt:6916`（`if expr_has_row_or_db_dep(id_expr)`）为防御性 Fail-Closed 兜底；
  - 同步核对 `6854a55f:src/engine/set_pushdown.mbt` 的 `:7085`（`GroupAggregate`）、`:7106`（`Extremum`）、`:7137`（`Lookup`）均精确对应 `match scope_anchor_pks_opt`。

### 全任务 12 篇新增台账与全仓终验闭环汇总
- **12 篇 `docs/escaped-defects/2026-12-31-*.md` 全通过（B-1 机检 12/12 + C-1 逐篇源码全查 12/12，0 阻塞）**：
  - 5 篇基线台账（`cc695607`，锁定未改）：`not-onlyby-kleene-3vl-fail-open`、`countonly-row-bypass-and-08p01`、`mode-c-same-row-scalar-lookup-42703`、`mode-d-delete-missing-lookup-target`、`mode-c-ivm-lookup-anchor-overlock`；
  - 7 篇本轮深审台账（`623f7fb8` + `59bfd281`）：`external-receipt-rc-group-gate-write-skew`、`policy-expr-plan2a-3vl-fail-closed`、`projected-outcome-policy-read-set-omission`、`mode-d-fold-sort-key-and-refusal-key-order`、`rc-shared-matchborn-mode-d-full-table-lock`、`fire-due-timer-root-retry-missing-backoff`、`lookup-reverse-activity-fixedpoint-and-non-id-anchor`。
- **全仓代码与门禁终验成果（`src/` 与 `scripts/` 零改动继承 `c=6` 干净隔离克隆终验 + `c=7` 干净克隆静态复验）**：
  - `git diff 623f7fb8..59bfd281 -- src/ scripts/` 与 `git diff 727a7601..59bfd281 -- src/ scripts/` 均为 `0` 行；
  - 干净克隆 `python3 scripts/every-bound-is-needed.py` exit `0`（`frozen_v2=21/21 zero-diff+zero-untracked`, `shared_infra=3/3 locked`, `bounds_verified=5`, `sql_plan_op_bijection=active(OK)`）与 `moon fmt --check` exit `0`；
  - 继承 `c=6` 在相同 `src/`/`scripts/` 树上干净隔离克隆的完整 `bash scripts/ci.sh`（0..6 全阶段 exit `0`、`0 #skip`、`wasm-gc` `403/403`、`native` `2746/2746`、`js` `2711/2711`）及 `AXIOM_DIFF_SEEDS=500`（`14578` 步）+ `501..550`（`1455` 步）双目标全绿（4 维新增计数全 `> 0`）。

## 根因与范围

- **设计差异核对（`diff approved-d0`）**：`c=6..c=7` 期间设计正文零新增改动（仅状态头更新）；未越过固定约束 6 任何冻结项，未调序跳过或抹除上一圈 `acceptance.md` 的任何必达条件与门禁。
- **上一圈（`c=6`）预期逐条核对**：
  1. 预期 1（仅 2 篇缺陷台账有精确修订提交、`src/`/`scripts/` 与 10 篇已锁定台账 `0` diff、12 篇 B-1 校验 12/12 通过且 2 篇修订条目 C-1 复核零阻塞）：**命中**——证据：`git diff --name-only 623f7fb8..59bfd281` 精确 2 个文件，`evidence/cycle-7/verifier_c7_check.log`。
  2. 预期 2（`python3 scripts/every-bound-is-needed.py` 与工作树保留路径检查全绿，局部续验合法继承 `c=6` 干净克隆完整 `ci.sh` + `500+50` 终验结论）：**命中**——证据：干净隔离克隆 `/tmp/axiom-verify-c7-clone` 上 `every-bound-is-needed.py` exit `0`、`moon fmt --check` exit `0`、`git diff 623f7fb8..59bfd281 -- src/ scripts/` 为 `0` 行、工作树 5 处保留/未跟踪路径零污染，`evidence/cycle-7/verifier_c7_check.log`。
  3. 预期 3（进度量降至 `0`、`R-07` 退休、`M-03` 推进 `已完成`、`milestones: 3/3`、`risks: 7/7`，任务以 `已完成` 闭环）：**命中**——状态头与设计风险表已更新。
- **全任务最终核验（验收者第 10 步 `已完成` 核对）**：
  - 核心目标 1–3、`REQ-01..REQ-10`、契约 1–3、里程碑 `M-01`（`c=2`）、`M-02`（`c=4`）、`M-03`（`c=7`）全部 `已完成`，风险 `R-01..R-07` 全部 `已退休`；
  - 隔离克隆目录 `/tmp/axiom-verify-c7-clone` 已彻底清理（`CLEANUP_OK`）；主工作树保留文件（`M docs/agent-project-profile.md` 及 4 处既有未跟踪目录）零污染、零误提交；外部付费预算 `0/0`。

## 下一步要达成的结果

- **无**——全部里程碑（`M-01..M-03`）已由独立验收者判定为 **`已完成`**，全部风险（`R-01..R-07`）已退休，状态头已置 **`已完成`**。交主 agent 按「运行记录」补充任务终止总结并向用户报告交付结果。

## 门禁

- **本圈局部续验实跑门禁（干净隔离克隆 `/tmp/axiom-verify-c7-clone`，`59bfd281`，全部 exit `0`）**：
  - `git diff 623f7fb8..59bfd281 -- src/ scripts/` 与 `git diff 727a7601..59bfd281 -- src/ scripts/`：均为空（`0` 行）
  - 10 篇已锁定台账 `git diff 623f7fb8..59bfd281`：为空（`0` 行）
  - 12 篇 `docs/escaped-defects/2026-12-31-*.md` 封闭词表 + `git cat-file -e` + 13 项 `full` 卡片字段 + 零 `/tmp` 引用校验：`12/12` 通过
  - 2 篇修订台账逐行源码与 `rg` 计数核对：`25/25` 重试分支、`outbox_timer.mbt` `:2381/:2656/:2675/:2712` & `:2490`、`concurrency_plan.mbt:2432` & `set_pushdown.mbt:6916/:7085/:7106/:7137` 全部 100% 一致
  - `python3 scripts/every-bound-is-needed.py`：exit `0`（`frozen_v2=21/21 zero-diff+zero-untracked`, `sql_plan_op_bijection=active(OK)`）
  - `moon fmt --check`：exit `0`
- **已锁定继承的全仓终验门禁（`c=6` 干净隔离克隆 `623f7fb8`，`src/` 与 `scripts/` 与 `59bfd281` 字节级一致）**：
  - 完整 `bash scripts/ci.sh`（阶段 0..6）：exit `0`、`0 #skip`（`wasm-gc` `403/403`、`native` `2746/2746`、`js` `2711/2711`）
  - `AXIOM_DIFF_SEEDS=500` 与 `AXIOM_DIFF_SEED_START=501 AXIOM_DIFF_SEEDS=50`（`native` + `js`）：exit `0`（4 维新增计数全 `> 0`）
  - 主工作树保留文件（`M docs/agent-project-profile.md` 及 4 处未跟踪保留目录）：零污染、零误提交。

## 工作者提案

（任务已于 `c=7` 判定 **`已完成`**，无后续提案。）
