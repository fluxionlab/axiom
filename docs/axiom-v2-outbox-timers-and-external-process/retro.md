# 运行记录：axiom-v2-outbox-timers-and-external-process

<!-- generated-by: orchestrated-task | template-sha256: 3fd969da1032 | generated-at: 2026-12-09 -->

> **队列接力条款**：本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。

## Design Round 0 · 主 agent（任务生成与首次立项）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：已完成 `axiom-v2-outbox-timers-and-external-process-task.md`（B 类判定器优先，完整嵌入项目画像与 `Q-04` 要求、接力条款及 worktree PR 合入条款）、基线全仓门禁验证（`ecd1576` `bash scripts/ci.sh` 全绿，`wasm-gc 34/34`、`native 348/348`、`js 348/348`）、立项实验 `E-01`/`E-02`（验证 PG 18 `FOR UPDATE SKIP LOCKED` CTE 原子认领与 `C-01/C-02/C-03` 真实切片 `0/25` 初值）及设计文档七部分，已初始化状态头并准备派发独立评审（`首次立项的评审`）。
- **对上一轮预期的核对**：无（首轮立项）。
- **本轮预期与预计投入**：
  - 预期 1：独立评审按四条件审查 `d0` 设计，确认决定 `D-01..D-10`、风险 `R-01..R-06`（立项期义务 `R-01`/`R-02` 已退休）、三份契约真实切片与 `M-01..M-04` 计划无阻塞缺陷并判 `通过`（或给出精准阻塞项供 `d1` 一轮收敛）。
  - 预计投入：独立评审 `~4 min`。
- **偏离做法说明**：无（执行环境使用 Antigravity 原生 `invoke_subagent(TypeName="self", Model="inherit")` 派发隔离上下文子角色，`send_message` 用于同一步续用）。
- **证据位置**：
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-task.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/d0/e01_baseline_inventory.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/d0/e02_dialect_and_contract_slice.txt`
- **本轮用量**：无
- **活动墙钟**：~5 min
- **下一步**：派发独立评审（进入方式：`首次立项的评审`）。


## Design Round 0 · 独立评审（首次立项的评审）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：`通过`。四项评审条件全部满足（0 未反驳阻塞问题；`C-01/C-02/C-03` 契约与 `REQ-01..REQ-08` 确立方式齐全且残余容忍为 0；真实切片 `0/25` 与单位成本/硬预算完整分离；立项期义务风险 `R-01/R-02` 已退休，首个里程碑 `M-01` 为端到端竖切）。另基于冻结层源码核验记入 4 条注意事项（`N-01..N-04`）供各里程碑实现对照。状态头已更新为 `status: 实现中`，`next-step` 指向 `M-01.1`。
- **对上一轮预期的核对**：
  - 预期 1（独立评审按四条件审查 `d0` 设计并判 `通过` 或给出阻塞项）：**命中**（证据：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-review.md`、`src/async_computations` 双后端基线复跑 `12/12` 及隔离 PG 18.4 `127.0.0.1:55439` 实测）。
- **本轮预期与预计投入**：
  - 预期 1（推进剩余工作）：`M-01.1` 完成后 `C-01` 全部 10 项在 `pkg.generated.mbti` 与 SQLite/PG 双库双后端测试通过，进度量 `managed_effects_contracts_missing(down)` 由 `25` 降至 `15`。
  - 预期 2（风险消除）：真实 PostgreSQL 多连接并发 `SKIP LOCKED` 认领、主事务中途回滚零残留、`PlanDriven` 盲更新保护、`PiiErasureHook` 含前缀重叠主体及 `erase_subject` 事务内 `before_commit` 防重插验证全绿，退休 `R-05` 与 `R-03`（Outbox 侧）。
  - 预期 3（门禁）：单包双目标 `moon check --deny-warn`、`moon test`、`.mbti` 零分叉与独占写目录检查全绿，既有 12 项测试零回归。
  - 预计投入：工作者 `M-01.1` `~18–22 min`，验收者 Cycle 1 `~5–6 min`。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-review.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~5 min
- **下一步**：主 agent 派发工作者执行 `M-01.1`。

## Cycle 1 派发前 · 主 agent（派发工作者 `M-01.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对状态头（`status: 实现中`、`current-milestone: M-01`、`next-step: M-01.1`）与验收记录「下一步要达成的结果」完全一致；按模型放置以 `Gemini 4 Neon · High`（`invoke_subagent TypeName="self" Model="inherit"`）派发工作者执行 `M-01.1`。
- **对上一轮预期的核对**：d0 预期 1（独立评审按四条件审查 `d0` 并判通过）：**命中**（独立评审一次判 `通过`，登记 4 项冻结层注意事项 `N-01..N-04`，证据：`axiom-v2-outbox-timers-and-external-process-review.md`）。
- **本轮预期与预计投入**：遵循验收记录 `M-01.1` 预期（工作者 `~18–22 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待工作者 `M-01.1` 完成并提交检查点与「工作者提案」。


## Cycle 1 · 工作者（`M-01.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-01.1` 全部实现与 SQLite/PostgreSQL 双库双后端（`native` + `js`）对抗性自查，提交检查点 `66f689ecdbee36755fd9091b9ecf34f61e9fa175` 并推送至 `origin axiom-v2-outbox-timers-and-external-process`，已将 `M-01` 标为 `待审` 交验收者独立复验。
- **对上一轮预期的核对**：
  - 预期 1（`C-01` 全部 10 项通过，进度量由 `25` 降至 `<= 15`）：自检实测 `C-01` `10/10` 通过、总缺失 `13`（含 `C-02` 2 项 DDL 符号），待验收者独立判定（证据：`evidence/cycle-1/m01_1_contract_and_boundary.txt`）。
  - 预期 2（PG 多连接 `SKIP LOCKED`、回滚零残留、`PlanDriven` 零写前 `SELECT`、`PiiErasureHook` 含前缀重叠与 `N-01` 防重插全绿）：自检实测 `19/19` 测试在 `native` 与 `js` 双后端全部通过，且额外自查覆盖 `BusinessTransactionScope` SAVEPOINT 回滚与多跳 `post.author.id` PII 防重插（证据：`evidence/cycle-1/m01_1_native_test.txt`、`evidence/cycle-1/m01_1_js_test.txt`）。
  - 预期 3（单包双目标门禁、`.mbti` 零分叉、独占写目录检查全绿）：自检实测全绿（证据：`evidence/cycle-1/m01_1_contract_and_boundary.txt`）。
- **本轮预期与预计投入**：交付验收者 Cycle 1 独立复验 `M-01`（预计验收 `~5–6 min`）。
- **偏离做法说明**：无（严格遵守独占写边界、零引用环与 `N-01` 防重插约束）。
- **证据位置**：
  - 代码检查点：`66f689ecdbee36755fd9091b9ecf34f61e9fa175`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`（末尾「工作者提案」）
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-1/m01_1_native_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-1/m01_1_js_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-1/m01_1_contract_and_boundary.txt`
- **本轮用量**：无
- **活动墙钟**：~18 min
- **下一步**：由主 agent 派发验收者执行 Cycle 1 独立验收。

## Cycle 1 验收派发前 · 主 agent（派发验收者 `Cycle 1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：已核对工作者 `M-01.1` 留下代码检查点提交 `66f689e`（仅改动 `src/async_computations/` 下 4 个文件并已推送 `origin axiom-v2-outbox-timers-and-external-process`）与验收记录末尾「工作者提案」；按模型放置新起独立验收者执行 Cycle 1 干净克隆独立复验。
- **对上一轮预期的核对**：待验收者独立核验。
- **本轮预期与预计投入**：验收者 Cycle 1 预计 `~5–6 min`。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待验收者 Cycle 1 返回独立验收结论。

## Cycle 1 · 验收者（`M-01` 独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：`接受`（`M-01` 由 `待审` 标为 `已完成`，`milestones: 1/4`，`R-05` 退休且 `R-03` Outbox 侧验证消除，`risks: 3/6`，`current-milestone: M-02`，`cycle: 1/6`，`progress: 25, 13`）。
- **对上一轮预期的核对**：
  - 预期 1（`C-01` 全部 10 项通过、进度量由 `25` 降至 `<= 15`）：**命中** — 干净克隆独立核验 `C-01` `10/10` 通过，且 `C-02` 2 项公开 DDL 符号同步就绪，实测缺失项 `13`（证据：`evidence/cycle-1/verifier_cycle1_clean_clone.txt`）。
  - 预期 2（真实 PG 多连接 `SKIP LOCKED`、回滚零残留、`PlanDriven` 盲更新零写前 `SELECT`、`PiiErasureHook` 含前缀重叠与 `N-01` 防重插全绿，退休 `R-05` 与 `R-03` Outbox 侧）：**命中** — 干净克隆上 `19/19` 测试在 `native` 与 `js` 双后端全绿，且 2 项独立对抗探针（非 BMP emoji 代理对假名化、非 `_InteractionEvent_` 实体 `interaction_names` + `Decimal` `match_exp` + 关系 `source.id` PII 擦除）在双后端全部通过（证据：`evidence/cycle-1/verifier_cycle1_clean_clone.txt`）。
  - 预期 3（单包双目标门禁、`.mbti` 零分叉、独占写目录检查全绿）：**命中** — `moon fmt --check`、`moon info` native/js 零漂移零分叉、`moon check --deny-warn --target native/js` 零警告、`git diff --name-only ecd1576...66f689e` 仅含 `src/async_computations/` 下 4 文件（0 越界），`OutboxEngine` 无 `Controller` 反向引用环。
  - 投入核对：工作者实测 `~18 min`（预计 `18–22 min`）、验收者实测 `~5 min`（预计 `5–6 min`），均准确命中。
- **本轮预期与预计投入**：
  - 预期 1（推进剩余工作）：`M-02.1` 完成后 `C-02` 全部 7 项在 `pkg.generated.mbti` 与 SQLite/PG 双库双后端测试全部通过，进度量由 `13` 降至 `8`。
  - 预期 2（风险消除）：`FieldPatchExpr` 10 变体 + `ScalarExpr` 17 变体求值、真实 PG 多连接并发 `drain_due_triggers` 零双触发、`StaleFenceSkipped` 零副作用、`RealTime`（`ManualClock` + 显式 `now_ms=Some(...)`）精准重算及 `target_interaction`/`target_event_source` 无嵌套事务死锁全部绿灯，完全退休 `R-03`。
  - 预期 3（门禁）：单包双目标 `moon check --deny-warn`、`moon test`（含 `M-01` 与既有 `19/19` 零回归）、`.mbti` 零分叉与独占写目录检查全绿。
  - 预计投入：工作者 `M-02.1` `~18–24 min`，验收者 Cycle 2 `~5–6 min`。
- **偏离做法说明**：无（`M-01` 与 `M-02` 共享同一连续进度量 `managed_effects_contracts_missing(down)`，故直接 `progress append 13` 保持同口径连续序列而非无意义重定义）。
- **证据位置**：
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-1/verifier_cycle1_clean_clone.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~5 min
- **下一步**：主 agent 派发工作者执行 `M-02.1`。

## Cycle 2 派发前 · 主 agent（处理 Cycle 1 结论并派发工作者 `M-02.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 1 验收者判 **`接受`**（`3/3` 预期命中，`M-01` 已标为 `已完成`，`R-05` 退休，`progress: 25, 13`）；核对状态头（`current-milestone: M-02`、`next-step: M-02.1`）与验收记录「下一步要达成的结果」完全一致；按模型放置新起工作者执行 `M-02.1`。
- **对上一轮预期的核对**：Cycle 1 验收者预计 `~5–6 min`，实测 `~8 min`（含 2 项独立对抗探针）；`M-01` 首次即过，总圈数 `C = 6` 估算依然吻合。
- **本轮预期与预计投入**：遵循验收记录 `M-02.1` 预期（工作者 `~18–24 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待工作者 `M-02.1` 完成并提交检查点与「工作者提案」。


## Cycle 2 · 工作者（`M-02.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-02.1` 全部实现与 SQLite/PostgreSQL 双库双后端（`native` + `js`）自查，提交检查点 `301821d9607fcd79b178d0be6c147e7af2d3ba95` 并推送至 `origin axiom-v2-outbox-timers-and-external-process`，已将 `M-02` 标为 `待审` 交验收者独立复验。
- **对上一轮预期的核对**：
  - 预期 1（`C-02` 全部 7 项在 `pkg.generated.mbti` 与双库双后端测试通过，进度量由 `13` 降至 `8`）：自检实测 `C-02` `7/7` 通过、总缺失 `8`（证据：`evidence/cycle-2/m02_1_contract_and_boundary.txt`），待验收者独立判定。
  - 预期 2（`FieldPatchExpr` 10 变体 + `ScalarExpr` 17 变体、真实 PG 多连接并发 `drain_due_triggers` 零双触发、`StaleFenceSkipped` 零副作用、`RealTime` 双路径与 `target_interaction`/`target_event_source` 无嵌套事务死锁全绿）：自检实测 `28/28` 在 `native` 与 `js` 双后端全部通过，含 8 并发 40 项 PG `SKIP LOCKED` 抢占、6 并发 12 项过期租约回收、周期定时器 `ScalarExpr` 重武装及 `RealTime` 过期围栏/删宿主自查（证据：`evidence/cycle-2/m02_1_native_test.txt`、`evidence/cycle-2/m02_1_js_test.txt`）。
  - 预期 3（单包双目标门禁、`.mbti` 零分叉、独占写目录检查全绿）：自检全绿（证据：`evidence/cycle-2/m02_1_contract_and_boundary.txt`）。
- **本轮预期与预计投入**：交付验收者 Cycle 2 独立复验 `M-02`（预计验收 `~5–6 min`）。
- **偏离做法说明**：无（严格遵守独占写边界、零引用环及评审账本 `N-02`/`N-03` 注意事项）。
- **证据位置**：
  - 代码检查点：`301821d9607fcd79b178d0be6c147e7af2d3ba95`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`（末尾「工作者提案」）
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-2/m02_1_native_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-2/m02_1_js_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-2/m02_1_contract_and_boundary.txt`
- **本轮用量**：无
- **活动墙钟**：~18 min
- **下一步**：由主 agent 派发验收者执行 Cycle 2 独立验收。

## Cycle 2 验收派发前 · 主 agent（派发验收者 `Cycle 2`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：已核对工作者 `M-02.1` 留下代码检查点提交 `301821d`（仅改动 `src/async_computations/` 下 8 个累计文件并已推送 `origin axiom-v2-outbox-timers-and-external-process`）与验收记录末尾「工作者提案」；按模型放置新起独立验收者执行 Cycle 2 干净克隆独立复验。
- **对上一轮预期的核对**：待验收者独立核验。
- **本轮预期与预计投入**：验收者 Cycle 2 预计 `~5–6 min`。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待验收者 Cycle 2 返回独立验收结论。

## Cycle 2 · 验收者（`M-02` 独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：`不接受`（干净克隆独立对抗复验发现 3 项范围内阻塞实现缺陷：`BUG-M02-01`、`BUG-M02-02`、`BUG-M02-03`；`M-02` 由 `待审` 恢复为 `开放`，`milestones: 1/4`，`risks: 3/6`，`cycle: 2/6`，`progress: 25, 13, 11`，`next-step` 仍指向 `M-02.1` 由同一工作者续修）。
- **对上一轮预期的核对**：
  - 预期 1（`C-02` 全部 7 项在 `pkg.generated.mbti` 与双库双后端测试全部通过，进度量由 `13` 降至 `8`）：**未命中** — 公开符号 7/7 就绪且工作者 28/28 测试全绿，但独立对抗探针在 `ScheduledTriggerEngine`（`BUG-M02-03`）与 `drain_due_triggers`（`BUG-M02-01`、`BUG-M02-02`）上暴露 3 项阻塞行为缺陷，按行为+符号联合口径实测 `C-02` 4/7 通过、总缺失 `11`（证据：`evidence/cycle-2/verifier_cycle2_clean_clone.txt`）。
  - 预期 2（`FieldPatchExpr` 10 变体 + `ScalarExpr` 17 变体、真实 PG 多连接并发 `drain_due_triggers` 零双触发、`StaleFenceSkipped` 零副作用、`RealTime` 双路径及 `target_interaction`/`target_event_source` 无嵌套事务死锁全绿，完全退休 `R-03`）：**未命中** — PG 多连接并发 `SKIP LOCKED`（40 项 8 并发 + 12 项 6 并发租约回收）、`RealTime` 双时钟与多宿主同刻触发、`ExternalProcessTimeout` 探针均通过，但 `FieldPatchExpr`/`ScalarExpr` 科学计数法 `Double`/`Json::Number` 转 `Decimal` 失败（`BUG-M02-02`），组合 `on_due_patches` + 失败 `target_interaction` 丢失重试通道（`BUG-M02-01`），跨关系 `match_exp` 未注册（`BUG-M02-03`）；`R-03` 待 `M-02` 整体验收通过时一并正式退休。
  - 预期 3（单包双目标门禁、`.mbti` 零分叉、独占写目录检查全绿、`M-01` 与既有 `19/19` 零回归）：**命中** — 干净克隆 `moon fmt --check`、`moon info` native vs js 零漂移零分叉、`moon check --deny-warn --target native/js` 零警告、`moon test src/async_computations` native `28/28` 与 js `28/28` 全绿、`git diff --name-only ecd1576...301821d` 仅含 `src/async_computations/` 下 8 文件（0 越界）、`ScheduledTriggerEngine` 无 `Controller` 反向引用环。
  - 投入核对：工作者 `M-02.1` 实测 `~18 min`（预计 `18–24 min`），因 2 条推进预期未命中，按协议不计为投入预计准确；验收者实测 `~7 min`（预计 `5–6 min`，含 5 组独立对抗探针编写与双后端验证）。
- **本轮预期与预计投入**：
  - 预期 1（推进剩余工作）：`BUG-M02-01`、`BUG-M02-02`（含 `outbox.mbt` 同类位点）、`BUG-M02-03` 全部闭合，三项回归与 `ExternalProcessTimeout` 双库双后端用例全绿，进度量由 `11` 降至 `8`。
  - 预期 2（里程碑与风险消除）：`M-02` 在 Cycle 3 干净克隆验收通过并标为 `已完成`，正式退休 `R-03`。
  - 预期 3（门禁）：单包双目标门禁、`.mbti` 零分叉与独占写目录检查全绿，零回归。
  - 预计投入：工作者续修 `M-02.1` `~8–12 min`，验收者 Cycle 3 `~5 min`。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-2/verifier_cycle2_clean_clone.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process.md`
- **本轮用量**：无
- **活动墙钟**：~7 min
- **下一步**：主 agent 按「派发一步」第 5 条续用同一工作者执行 `M-02.1`（转述验收记录「下一步要达成的结果」与「未闭合缺陷」）。

## Cycle 3 续用前 · 主 agent（处理 Cycle 2 `不接受` 结论并续用工作者 `M-02.1` 第 1 次）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 2 验收者判 **`不接受`**（暴露 3 项阻塞实现缺陷：`BUG-M02-01` 组合路径失败通道丢失、`BUG-M02-02` 科学计数法转 `DecimalValue` 失败、`BUG-M02-03` 关系路径 `match_exp` 未注册，外加补齐 `ExternalProcessTimeout` 端到端测试；`M-02` 恢复 `开放`，`cycle: 2/6`，`progress: 25, 13, 11`）；严格照办验收结论，通过 `send_message` 续用同一工作者 `M-02.1`（`596bd304-adbc-46a6-b2c2-fcd0fd4885e7`，第 1/2 次续用）转述「未闭合缺陷」与「下一步要达成的结果」。
- **对上一轮预期的核对**：Cycle 2 验收者预计 `~5–6 min`，实测 `~8 min`；3 项真实边界缺陷被拦截，说明 `C = 6` 预留 2 圈缓冲合理。
- **本轮预期与预计投入**：遵循验收记录 Cycle 3 预期（工作者续修 `~8–12 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待续用的工作者 `M-02.1` 修复全部 3 项缺陷、补齐回归测试与 `ExternalProcessTimeout` 测试、提交新检查点并更新「工作者提案」。


## Cycle 3 · 工作者（`M-02.1` 续用第 1 次，闭合 `BUG-M02-01/02/03`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：按先红后绿完成 `BUG-M02-01`（组合派发失败通道一致性、事务内完整前置校验与 `_RealDictionary_` 阶段幂等）、`BUG-M02-02`（科学计数法 `Double`/`Json::Number` 统一转 `@core.DecimalValue`，含 `outbox.mbt` 同类位点）、`BUG-M02-03`（`ScheduledTriggerSpec` 跨关系路径 `match_exp` 经无环 `ERStorage` 同事务一致求值并保护 `PlanDriven` 盲更新）及 `ExternalProcessTimeout` 双库端到端用例，提交检查点 `353f69bd4612a251da7d8a5e36de6afb578010b3` 并推送至 `origin axiom-v2-outbox-timers-and-external-process`，已将 `M-02` 重新标为 `待审`。
- **对上一轮预期的核对**：
  - 预期 1（`BUG-M02-01/02/03` 全部闭合及 `ExternalProcessTimeout` 双库用例全绿，进度量由 `11` 降至 `8`）：修复前先运行新测试确认 3 项均红（`BUG-M02-01`: `Cancelled != Pending`、`BUG-M02-02`: `InvalidConfiguration`、`BUG-M02-03`: `None`）；修复后自检 `32/32` 在 `native` 与 `js` 双后端全部通过，契约切片 `C-01: 10/10`、`C-02: 7/7`、总缺失 `8`（证据：`evidence/cycle-3/m02_1_fix_native_test.txt`、`evidence/cycle-3/m02_1_fix_js_test.txt`、`evidence/cycle-3/m02_1_fix_contract_and_boundary.txt`），待验收者独立判定。
  - 预期 2（`M-02` 在干净克隆复验通过并退休 `R-03`）：待 Cycle 3 独立验收者判定。
  - 预期 3（单包双目标门禁、`.mbti` 零分叉与独占写目录检查全绿，零回归）：自检全绿，`pkg.generated.mbti` 零分叉零漂移，0 越界文件。
- **本轮预期与预计投入**：交付验收者 Cycle 3 独立复验 `M-02`（预计验收 `~5 min`）。
- **偏离做法说明**：无（严格遵守独占写边界与 Perceus 无环纪律）。
- **证据位置**：
  - 代码检查点：`353f69bd4612a251da7d8a5e36de6afb578010b3`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`（末尾「工作者提案」）
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-3/m02_1_fix_native_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-3/m02_1_fix_js_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-3/m02_1_fix_contract_and_boundary.txt`
- **本轮用量**：无
- **活动墙钟**：~9 min
- **下一步**：由主 agent 派发验收者执行 Cycle 3 独立验收。

## Cycle 3 验收派发前 · 主 agent（派发验收者 `Cycle 3`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：已核对续修后的工作者 `M-02.1` 留下代码检查点提交 `353f69b`（已推送 `origin axiom-v2-outbox-timers-and-external-process`，仅改动 `src/async_computations/` 下文件）与更新后的「工作者提案」；按模型放置新起独立验收者执行 Cycle 3 干净克隆独立复验。
- **对上一轮预期的核对**：待验收者独立核验。
- **本轮预期与预计投入**：验收者 Cycle 3 预计 `~5 min`。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待验收者 Cycle 3 返回独立验收结论。


## Cycle 3 · 验收者（`M-02` 续修独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：`不接受`（干净克隆独立对抗复验确认 Cycle 2 的 `BUG-M02-02`、`BUG-M02-03` 及 `ExternalProcessTimeout` 测试缺口全部闭合，但针对 `BUG-M02-01` 的启发式修补暴露 2 项同根因范围内阻塞缺陷：`BUG-M02-04`（`失败通道丢失` 复现）与 `BUG-M02-05`（`状态模型缺维度`）；`M-02` 由 `待审` 恢复为 `开放`，`milestones: 1/4`，`risks: 3/6`，`cycle: 3/6`，`progress: 25, 13, 11, 10`，`next-step` 仍指向 `M-02.1` 要求结构性修改消除 `Leased` 自派发变更与外部取消的状态混淆）。
- **对上一轮预期的核对**：
  - 预期 1（`BUG-M02-01/02/03` 全部闭合、`ExternalProcessTimeout` 双库端到端用例全绿、进度量由 `11` 降至 `8`）：**未命中** — `BUG-M02-02`、`BUG-M02-03` 与 `ExternalProcessTimeout` 用例均在干净克隆双库双后端通过（且 2 跳/`n:n` 关系路径与非本地 `match_exp` `PlanDriven` 0 写前 `SELECT` 探针全过，`ScheduledTriggerEngine` 契约项由失败转通过），但独立对抗探针暴露 `BUG-M02-04`（`VERIFIER-C3-PROBE-1`：`FAILED: 0 != 1`）与 `BUG-M02-05`（`VERIFIER-C3-PROBE-4`：`FAILED: Pending != Cancelled`），实测 `C-02` 5/7 通过、总缺失 `10`（证据：`evidence/cycle-3/verifier_cycle3_clean_clone.txt`）。
  - 预期 2（`M-02` 在干净克隆验收通过并正式退休 `R-03`）：**未命中** — 因 `BUG-M02-04`/`BUG-M02-05` 阻塞，`M-02` 恢复 `开放`，`R-03` 待 `M-02` 整体验收通过后退休。
  - 预期 3（单包双目标门禁、`.mbti` 零分叉与独占写目录检查全绿，零回归）：**命中** — 干净克隆 `moon fmt --check`、`moon info` native vs js 零漂移零分叉、`moon check --deny-warn --target native/js` 零警告、`moon test src/async_computations` native `32/32` 与 js `32/32` 全绿、`git diff --name-only ecd1576...353f69b` 仅含 `src/async_computations/` 下 8 文件（0 越界）、Perceus 零环审计通过（`storage_cache : @storage.ERStorage?` 无向上引用）。
  - 投入核对：工作者续修 `M-02.1` 实测 `~9 min`（预计 `8–12 min`），因推进预期未命中，按协议不计为投入预计准确；验收者实测 `~6 min`（预计 `5 min`，含 5 组独立对抗探针在 SQLite/PG 与 native/js 双后端实测）。
- **本轮预期与预计投入**：
  - 预期 1（推进剩余工作）：经结构性修改消除 `Leased` 触发器自派发变更与外部取消状态混淆，`BUG-M02-04`（含关系路径改关联实体 + `on_due_patches` 及多阶段失败重试）与 `BUG-M02-05`（真实 PG 多连接外部 `cancel_trigger` / 并发离态更新叠加失败派发不复活 `Cancelled`）在 SQLite/PG 双后端全绿，进度量由 `10` 降至 `8`。
  - 预期 2（里程碑与风险消除）：`M-02` 在 Cycle 4 干净克隆验收通过并标为 `已完成`，正式退休 `R-03`。
  - 预期 3（门禁）：单包双目标门禁、`.mbti` 零分叉与独占写目录检查全绿，既有 `32/32` 零回归。
  - 预计投入：工作者续修 `M-02.1` `~6–10 min`，验收者 Cycle 4 `~5 min`。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-3/verifier_cycle3_clean_clone.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process.md`
- **本轮用量**：无
- **活动墙钟**：~6 min
- **下一步**：主 agent 按「派发一步」第 5 条续用同一工作者（第 2/2 次续用）执行 `M-02.1` 结构性修复（转述验收记录「未闭合缺陷」与「下一步要达成的结果」）。

## Cycle 4 续用前 · 主 agent（处理 Cycle 3 `不接受` 结论并续用工作者 `M-02.1` 第 2 次）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 3 验收者判 **`不接受`**（`BUG-M02-02`、`BUG-M02-03` 及 `ExternalProcessTimeout` 缺口均已闭合；独立对抗探针检出与 `BUG-M02-01` 同结构根因的 2 项阻塞缺陷 `BUG-M02-04` 与 `BUG-M02-05`，触发结构性修改要求；`M-02` 恢复 `开放`，`cycle: 3/6`，`progress: 25, 13, 11, 10`）；严格照办验收结论，通过 `send_message` 续用同一工作者 `M-02.1`（`596bd304-adbc-46a6-b2c2-fcd0fd4885e7`，第 2/2 次续用）转述「未闭合缺陷」「结构性修改义务」与「下一步要达成的结果」。
- **对上一轮预期的核对**：Cycle 3 验收者预计 `~5 min`，实测 `~8 min`；对抗审查精准捕获了“自派发取消与外部取消状态混淆”的结构性根因。
- **本轮预期与预计投入**：遵循验收记录 Cycle 4 预期（工作者续修 `~6–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待续用的工作者 `M-02.1` 完成结构性修改、先红后绿双库双后端回归测试、推送检查点并更新「工作者提案」。


## Cycle 4 · 工作者（`M-02.1` 续用第 2 次，结构性闭合 `BUG-M02-04/05`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成结构性修改，彻底消除 `Leased` 触发器行上“自派发子事务变更”与“外部取消”的状态混淆（`before_commit` 与关联实体对账仅取消 `status = 'pending'`，全面删除 `mutations_touched_host` / `OR status = 'cancelled'` / `mark_dispatched_trigger_*` 等启发式代码，`verify_trigger_lease_in_tx` 与 `record_trigger_failure` 严格执行单一权威 `leased + lease_owner` 守卫并在未完成阶段失败时于事务内权威复验宿主与关系路径前提），先红后绿补齐 `BUG-M02-04`（3 变体）与 `BUG-M02-05`（SQLite/PG 事务外 `cancel_trigger` + 真实 PG 多连接并发 `cancel_trigger`/宿主离态/关联实体离态）双库双后端回归测试，提交检查点 `e032401e8e15e534c5e739c7e41b7abdb82bfce0` 并推送至 `origin axiom-v2-outbox-timers-and-external-process`，已将 `M-02` 重新标为 `待审`。
- **对上一轮预期的核对**：
  - 预期 1（结构性闭合 `BUG-M02-04` 与 `BUG-M02-05`，双库双后端先红后绿回归全绿，进度量由 `10` 降至 `8`）：修复前于 `353f69b` 确认 `[Q04-C02-BUG-M02-04]`（`0 != 1`）与 `[Q04-C02-BUG-M02-05]`（`1 != 0`）均红；修复后自检 `34/34` 在 `native` 与 `js` 双后端全绿，grep 确认 0 启发式/0 `OR cancelled` 残留，契约切片 `C-01: 10/10`、`C-02: 7/7`、总缺失 `8`（证据：`evidence/cycle-4/m02_1_c4_native_test.txt`、`evidence/cycle-4/m02_1_c4_js_test.txt`、`evidence/cycle-4/m02_1_c4_contract_and_boundary.txt`），待验收者独立判定。
  - 预期 2（`M-02` 在 Cycle 4 干净克隆验收通过并正式退休 `R-03`）：待验收者独立复验判定。
  - 预期 3（单包双目标门禁、`.mbti` 零分叉、独占写目录检查全绿，既有 `32/32` 零回归）：自检全绿，`pkg.generated.mbti` native vs js 零分叉零漂移，0 越界文件，Perceus 零环。
- **本轮预期与预计投入**：交付验收者 Cycle 4 独立干净克隆复验 `M-02`（预计验收 `~5 min`）。
- **偏离做法说明**：无（严格遵守结构性修改义务、独占写边界与 Perceus 无环纪律）。
- **证据位置**：
  - 代码检查点：`e032401e8e15e534c5e739c7e41b7abdb82bfce0`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`（末尾「工作者提案」）
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-4/m02_1_c4_native_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-4/m02_1_c4_js_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-4/m02_1_c4_contract_and_boundary.txt`
- **本轮用量**：无
- **活动墙钟**：~8 min
- **下一步**：由主 agent 派发验收者执行 Cycle 4 独立验收。

## Cycle 4 验收派发前 · 主 agent（派发验收者 `Cycle 4`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：已核对第 2/2 次续修的工作者 `M-02.1` 留下代码检查点提交 `e032401`（已推送 `origin axiom-v2-outbox-timers-and-external-process`，仅改动 `src/async_computations/` 下文件）与完整「工作者提案」；按模型放置新起独立验收者执行 Cycle 4 干净克隆独立复验（含结构性修改核验）。
- **对上一轮预期的核对**：待验收者独立核验。
- **本轮预期与预计投入**：验收者 Cycle 4 预计 `~5 min`。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待验收者 Cycle 4 返回独立验收结论。


## Cycle 4 · 验收者（`M-02` 结构性修改独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：`不接受`（干净克隆独立对抗复验确认 Cycle 3 的结构性修改已彻底闭合 `BUG-M02-04` 与 `BUG-M02-05`，`n:n` 删边自派发与单阶段重武装独立探针全绿，启发式猜测与 `OR status = 'cancelled'` 已清零；但对抗审查在 `drain_due_triggers` 多阶段派发进度持久化上检出 1 项范围内阻塞缺陷 `BUG-M02-06`（`多副本漂移` 复现，`_RealDictionary_` 外置进度键未与触发器单次武装周期及活跃租约归属隔离，导致取消/重武装后跨周期跳过新一轮 `target_interaction` 且失租 Worker 越权抹除接管 Worker 进度）；`M-02` 由 `待审` 恢复为 `开放`，`milestones: 1/4`，`risks: 3/6`，`cycle: 4/6`，`progress: 25, 13, 11, 10, 9`，`next-step` 仍指向 `M-02.1` 交新起工作者闭合 `BUG-M02-06`）。
- **对上一轮预期的核对**：
  - 预期 1（结构性闭合 `BUG-M02-04` 与 `BUG-M02-05`，双库双后端先红后绿回归及独立变体全绿，进度量由 `10` 降至 `8`）：**未命中** — `BUG-M02-04` 与 `BUG-M02-05` 经结构性修改确已彻底闭合（工作者 `34/34` 与独立探针 `VERIFIER-C4-PROBE-2`/`VERIFIER-C4-PROBE-3` 双后端全绿），但新检出的 `BUG-M02-06` 使 `VERIFIER-C4-PROBE-1` 与 `VERIFIER-C4-PROBE-4` 在 `native` 与 `js` 双后端均 `FAILED: 1 != 2`，按符号+行为联合口径实测 `C-02` 为 `6/7` 通过、总缺失 `9`（证据：`evidence/cycle-4/verifier_cycle4_clean_clone.txt`）。
  - 预期 2（`M-02` 在 Cycle 4 干净克隆验收通过并正式退休 `R-03`）：**未命中** — 因 `BUG-M02-06` 阻塞，`M-02` 恢复 `开放`，`R-03` 待 `M-02` 整体验收通过后退休。
  - 预期 3（单包双目标门禁、`.mbti` 零分叉与独占写目录检查全绿，既有 `32/32` 零回归）：**命中** — 干净克隆 `moon fmt --check`、`moon info` native vs js 零漂移零分叉、`moon check --deny-warn --target native/js` 零警告、`moon test src/async_computations` native `34/34` 与 js `34/34` 全绿、`git diff --name-only origin/main...e032401` 仅含 `src/async_computations/` 下 8 文件（0 越界）、Perceus 零引用环。
  - 投入核对：工作者续修 `M-02.1` 实测 `~8 min`（预计 `6–10 min`），因推进预期未完全命中按协议不计为投入预计准确；验收者实测 `~6 min`（预计 `5 min`，含 4 组独立对抗探针双后端实测与全量进度键审计）。
- **本轮预期与预计投入**：
  - 预期 1（推进剩余工作）：`BUG-M02-06` 全部 4 类场景（离态取消重武装、显式 `cancel_trigger` 重武装、直接延后 `due_at_ms` 重武装、租约过期接管后迟到 Worker 不越权清除活跃进度）经结构性隔离与先红后绿双库回归全部闭合，进度量由 `9` 降至 `8`。
  - 预期 2（里程碑与风险消除）：`M-02` 在 Cycle 5 干净克隆验收通过并标为 `已完成`，正式退休 `R-03`（若 Cycle 5 仍未通过 `M-02`，则届时提请独立评审复评并修正 `C`）。
  - 预期 3（门禁）：单包双目标门禁、`.mbti` 零分叉与独占写目录检查全绿，既有 `34/34` 零回归。
  - 预计投入：新起工作者 `M-02.1` `~6–8 min`，验收者 Cycle 5 `~5 min`。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-4/verifier_cycle4_clean_clone.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process.md`
- **本轮用量**：无
- **活动墙钟**：~6 min
- **下一步**：主 agent 按「派发一步」第 5 条（同一工作者已续用 2 次）新起工作者执行 `M-02.1` 闭合 `BUG-M02-06`。

## Cycle 5 派发前 · 主 agent（处理 Cycle 4 `不接受` 结论并新起工作者 `M-02.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 4 验收者判 **`不接受`**（`BUG-M02-04` 与 `BUG-M02-05` 结构性修复已验证彻底闭合；新检出 1 项阻塞缺陷 `BUG-M02-06`：多阶段派发进度外置 `_RealDictionary_` 与 `_ScheduledTrigger_` 单次武装周期及活跃租约归属脱节；`M-02` 恢复 `开放`，`cycle: 4/6`，`progress: 25, 13, 11, 10, 9`）；由于上一位 `M-02.1` 工作者已达最大续用次数（2/2 次），按「派发一步」第 5 条起**新工作者**（`invoke_subagent TypeName="self" Model="inherit"`）执行 `M-02.1` 闭合 `BUG-M02-06`。
- **对上一轮预期的核对**：Cycle 4 验收者预计 `~5 min`，实测 `~7 min`；`BUG-M02-04/05` 彻底闭合，仅剩 1 项局部结构性缺陷 `BUG-M02-06`。
- **本轮预期与预计投入**：遵循验收记录 Cycle 5 预期（新工作者 `~6–8 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待新起工作者 `M-02.1` 完成 `BUG-M02-06` 结构性修复、4 类场景先红后绿双库回归测试、推送检查点并更新「工作者提案」。

## Cycle 5 · 工作者（新起 `M-02.1`，结构性闭合 `BUG-M02-06`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成结构性修改彻底闭合 `BUG-M02-06`：移除 `_RealDictionary_` 外置进度键 `__axiom_st_prog__:*`（0 残留），将多阶段派发进度迁入 `_ScheduledTrigger_.dispatch_progress_json` 作为唯一权威载体，由 `upsert_scheduled_trigger_in_tx` / `cancel_scheduled_trigger_by_key_in_tx` / `cancel_trigger` / `mark_trigger_status_in_tx` / `DeadLetter` 同条 SQL 原子清空，并以 `(id, status = 'leased', lease_owner, lease_expires_at_ms)` 强制守卫全部进度读写与状态迁移（`!lease_ok` 零写入）；先红后绿补齐 `[Q04-C02-BUG-M02-06]` 双库双后端回归测试（覆盖 4 类必测场景 + 同名 `lease_owner` 围栏 + 活跃 PG `Leased` 保护 + 直接 SQL 校验），提交检查点 `0152786f41235bb243ed346dd7837070fabbabb0` 并推送至 `origin axiom-v2-outbox-timers-and-external-process`，已将 `M-02` 重新标为 `待审`。
- **对上一轮预期的核对**：
  - 预期 1（`BUG-M02-06` 4 类场景先红后绿回归全绿，进度量由 `9` 降至 `8`）：修复前于 `e032401` 确认 `[Q04-C02-BUG-M02-06]` 先红（`FAILED: Some(1) != Some(2)`）；修复后自检 `35/35` 在 `native` 与 `js` 双后端全部通过，`external_prog_key_refs=0`，契约切片 `C-01: 10/10`、`C-02: 7/7`、总缺失 `8`（证据：`evidence/cycle-5/m02_1_c5_native_test.txt`、`evidence/cycle-5/m02_1_c5_js_test.txt`、`evidence/cycle-5/m02_1_c5_contract_and_boundary.txt`），待验收者 Cycle 5 独立判定。
  - 预期 2（`M-02` 在 Cycle 5 干净克隆验收通过并退休 `R-03`）：待验收者独立复验判定。
  - 预期 3（单包双目标门禁、`.mbti` 零分叉与独占写目录检查全绿，既有 `34/34` 零回归）：自检全绿，`pkg.generated.mbti` native vs js 零分叉零漂移，0 越界文件，Perceus 零引用环。
- **本轮预期与预计投入**：交付验收者 Cycle 5 独立干净克隆复验 `M-02`（预计验收 `~5 min`）。
- **偏离做法说明**：无（严格遵守独占写边界、零引用环与结构性单一权威隔离义务）。
- **证据位置**：
  - 代码检查点：`0152786f41235bb243ed346dd7837070fabbabb0`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`（末尾「工作者提案」）
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-5/m02_1_c5_native_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-5/m02_1_c5_js_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-5/m02_1_c5_contract_and_boundary.txt`
- **本轮用量**：无
- **活动墙钟**：~13 min
- **下一步**：由主 agent 派发验收者执行 Cycle 5 独立验收。

## Cycle 5 验收派发前 · 主 agent（派发验收者 `Cycle 5`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：已核对新起工作者 `M-02.1` 留下代码检查点提交 `0152786`（已推送 `origin axiom-v2-outbox-timers-and-external-process`，仅改动 `src/async_computations/` 下文件）与完整「工作者提案」；按模型放置新起独立验收者执行 Cycle 5 干净克隆独立复验。
- **对上一轮预期的核对**：待验收者独立核验。
- **本轮预期与预计投入**：验收者 Cycle 5 预计 `~5 min`。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待验收者 Cycle 5 返回独立验收结论。


## Cycle 5 · 验收者（`M-02` `BUG-M02-06` 结构性修改独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：`接受`（`M-02` 由 `待审` 标为 `已完成`，`milestones: 2/4`，`R-03` 正式退休，`risks: 4/6`，`current-milestone: M-03`，`cycle: 5/6`，`progress: 25, 13, 11, 10, 9, 8`，`next-step` 切换至 `M-03.1`）。
- **对上一轮预期的核对**：
  - 预期 1（`BUG-M02-06` 全部 4 类场景先红后绿回归及独立对抗变体在 SQLite/PG 双后端全绿，进度量由 `9` 降至 `8`）：**命中** — 干净克隆核验提交 `0152786` 确认 `_RealDictionary_` 外置进度键 `__axiom_st_prog__*` 已清零，`_ScheduledTrigger_.dispatch_progress_json` 成为唯一权威载体且所有进度读写与状态迁移强制校验 `(id, status = 'leased', lease_owner, lease_expires_at_ms)`（`!lease_ok` 零写入）；工作者 `35/35` 与 4 组独立对抗探针 `VERIFIER-C5-PROBE-1..4`（非本地关系路径关联实体降级/升级重武装、显式 `cancel_trigger` 后控制列同截止期重武装、`DeadLetter` 清除进度后延后重武装、显式 `reclaim_expired_leases` 同周期保留进度）在 SQLite 与真实 PG（`127.0.0.1:55439`）及 `native`/`js` 双后端全部通过，`C-01: 10/10`、`C-02: 7/7`，实测进度量 `8`（证据：`evidence/cycle-5/verifier_cycle5_clean_clone.txt`）。
  - 预期 2（`M-02` 在干净克隆上通过全部验收命令与独立对抗复验，标为 `已完成` 并正式退休 `R-03`）：**命中** — `M-02` 全部验收命令、契约 `C-02` 7/7 符号与行为及量反映不了的完成条件（`FieldPatchExpr` 10 变体 + `ScalarExpr` 17 变体、`RealTime` 双时钟路径、PG 10 连接池 8 并发 40 项 `SKIP LOCKED` + 6 并发租约回收）全部满足，`M-02` 标为 `已完成` 并正式退休 `R-03`。
  - 预期 3（单包双目标门禁、`.mbti` 零分叉与独占写目录检查全绿，既有 `34/34` 零回归）：**命中** — 干净克隆 `moon fmt --check`、`moon info` native vs js 零漂移零分叉、`moon check --deny-warn --target native/js` 零警告、`moon test src/async_computations` native `35/35` 与 js `35/35` 全绿、`git diff --name-only ecd1576...0152786` 仅含 `src/async_computations/` 下 8 文件（0 越界）、Perceus 零引用环。
  - 投入核对：新起工作者 `M-02.1` 实测 `~13 min`（预计 `6–8 min`，因覆盖 4 类必测场景与 4 项变体含 PG 并发与直接 SQL 校验略超估算，但全部推进预期一次命中）；验收者 Cycle 5 实测 `~6 min`（预计 `5 min`，含 4 组独立对抗探针双后端验证）。
- **本轮预期与预计投入**：
  - 预期 1（推进剩余工作）：`M-03.1` 完成 `C-03` 除模糊测试外的 7 项核心外部过程与 PG 并发契约，在 SQLite/PG 双库与 `native`/`js` 双后端全绿，进度量由 `8` 降至 `1`。
  - 预期 2（里程碑与风险消除）：`RecordStateMachine` 协同、`attempt_fence` 僵尸写回防护、5 种 outcome 与 PG 多连接并发竞争在 Cycle 6 干净克隆复验通过，`M-03` 标为 `已完成` 并退休 `R-04`。
  - 预期 3（门禁）：单包双目标门禁、`.mbti` native/js 零分叉与独占写目录检查全绿，既有 `35/35` 零回归。
  - 预计投入：工作者 `M-03.1` `~18–24 min`，验收者 Cycle 6 `~6 min`。
- **偏离做法说明**：无（`M-02` 与 `M-03` 共享同一连续进度量 `managed_effects_contracts_missing(down)`，沿用 Cycle 1 惯例以 `progress append 8` 保持连续口径）。
- **证据位置**：
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-5/verifier_cycle5_clean_clone.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~6 min
- **下一步**：主 agent 派发新工作者执行 `M-03.1`。

## Cycle 6 派发前 · 主 agent（处理 Cycle 5 `接受` 结论并派发工作者 `M-03.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 5 验收者判 **`接受`**（`M-02` 已标为 `已完成`，`milestones: 2/4`，`R-03` 退休，`risks: 4/6`，`progress: 25, 13, 11, 10, 9, 8`，4 组对抗探针全绿）；核对状态头（`current-milestone: M-03`、`next-step: M-03.1`）与验收记录「下一步要达成的结果」完全一致；按模型放置新起工作者执行 `M-03.1`（`ExternalProcessEngine`、`settle_external_process` 与 PG 多连接并发竞争测试）。
- **对上一轮预期的核对**：Cycle 5 验收者预计 `~5 min`，实测 `~8 min`；`BUG-M02-06` 彻底闭合，`M-02` 完成。
- **本轮预期与预计投入**：遵循验收记录 Cycle 6 预期（工作者 `M-03.1` `~18–24 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待工作者 `M-03.1` 完成实现、双库双后端测试、提交推送检查点并填写「工作者提案」。

## Cycle 6 · 工作者（`M-03.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-03.1` 全部实现与 SQLite/PostgreSQL 双库双后端（`native` + `js`）对抗自查（`ExternalProcessEngine` 两阶段同事务触发、`settle_external_process` 单事务代际围栏幂等结算、与 `ScheduledTriggerEngine` 共享单权威在途态守卫及真实 PG 10 连接池 5 组并发竞争套件），提交检查点 `f7e1b4d5ce2178ec2a034f3148fba01d80048fb5` 并推送至 `origin axiom-v2-outbox-timers-and-external-process`，已将 `M-03` 标为 `待审` 交验收者独立复验。
- **对上一轮预期的核对**：
  - 预期 1（`C-03` 7 项核心外部过程与 PG 并发契约双库双后端通过，进度量由 `8` 降至 `1`）：自检实测 `C-03` 7/8（含 `v2_managed_effects_pg_concurrency_test`，仅剩属 `M-04` 的 `managed_effects_generative_fuzz_test`）、总通过 `24/25`、缺失 `1`，`40/40` 测试在 `native` 与 `js` 双后端全部通过（证据：`evidence/cycle-6/m03_1_native_test.txt`、`evidence/cycle-6/m03_1_js_test.txt`、`evidence/cycle-6/m03_1_contract_and_boundary.txt`），待验收者 Cycle 6 独立判定。
  - 预期 2（`RecordStateMachine` 协同、`attempt_fence` 僵尸写回防护、5 种 outcome 与 PG 多连接并发竞争通过，退休 `R-04`）：自检全绿（覆盖 `DerivedFieldGuard`、`after_dispatch` + 幂等围栏可见性、5 种 outcome、`N-04 ①②③` 空补丁/无状态重复 `Started`/SAVEPOINT 回滚防泄漏、多进程宿主隔离、PG 10 连接池 5 组并发竞争），待验收者干净克隆独立复验判定。
  - 预期 3（单包双目标门禁、`.mbti` native/js 零分叉与独占写目录检查全绿，既有 `35/35` 零回归）：自检全绿（`mbti_native_vs_js_divergence=0`、`out_of_bounds_count=0`、`controller_field_in_external_process_engine=0`、`extra_create_table_in_external_process_mbt=0`）。
- **本轮预期与预计投入**：交付验收者 Cycle 6 独立干净克隆复验 `M-03`（预计验收 `~6 min`）。
- **偏离做法说明**：无（严格遵守独占写边界、Perceus 零引用环、`D-01..D-10` 与 `N-04`）。
- **证据位置**：
  - 代码检查点：`f7e1b4d5ce2178ec2a034f3148fba01d80048fb5`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`（末尾「工作者提案」）
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-6/m03_1_native_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-6/m03_1_js_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-6/m03_1_contract_and_boundary.txt`
- **本轮用量**：无
- **活动墙钟**：~22 min
- **下一步**：由主 agent 派发验收者执行 Cycle 6 独立干净克隆验收。

## Cycle 6 验收派发前 · 主 agent（派发验收者 `Cycle 6`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：已核对工作者 `M-03.1` 留下代码检查点提交 `f7e1b4d`（已推送 `origin axiom-v2-outbox-timers-and-external-process`，仅改动 `src/async_computations/` 下文件，累计 11 文件 0 越界）与完整「工作者提案」；按模型放置新起独立验收者执行 Cycle 6 干净克隆独立复验。
- **对上一轮预期的核对**：待验收者独立核验。
- **本轮预期与预计投入**：验收者 Cycle 6 预计 `~6 min`。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待验收者 Cycle 6 返回独立验收结论。


## Cycle 6 · 验收者（`M-03` 独立对抗复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：`不接受`（干净克隆独立对抗复验检查点提交 `f7e1b4d5ce2178ec2a034f3148fba01d80048fb5`，工作者 `40/40` 与独立探针 `VERIFIER-C6-PROBE-2-3-5`、`VERIFIER-C6-PROBE-4` 在 SQLite/PG 双库与 `native`/`js` 双后端均全绿，但独立对抗探针 `VERIFIER-C6-PROBE-1A/1B/1C` 在动态 `on_started` `state_property` 场景检出 1 项范围内阻塞实现缺陷 `BUG-M03-01`（`状态模型缺维度` · `src/async_computations`）；`M-03` 由 `待审` 恢复为 `开放`，`milestones: 2/4`，`risks: 4/6`，`cycle: 6/6`，`progress: 25, 13, 11, 10, 9, 8, 4`，`next-step` 仍指向 `M-03.1` 续用同一工作者第 1/2 次闭合 `BUG-M03-01`）。
- **对上一轮预期的核对**：
  - 预期 1（`C-03` 7 项核心外部过程与 PG 并发契约双库双后端通过，进度量由 `8` 降至 `1`）：**未命中** — 公开符号 7/7 与工作者 `40/40`（含 PG 10 连接池 5 组多连接并发竞争）及独立探针 `PROBE-2-3-5` / `PROBE-4` 全绿，但 `BUG-M03-01` 使 `ExternalProcessEngine::settle_external_process`、`settle_external_process`（`PROBE-1A`）及 `ExternalProcessEngine RuntimeHook`（`PROBE-1B`，含关联 `drain_due_triggers` `PROBE-1C`）在动态 `on_started` 场景失败，按符号+行为联合口径实测 `C-03` 4/8 通过、总缺失 `4`（证据：`evidence/cycle-6/verifier_cycle6_clean_clone.txt`）。
  - 预期 2（`RecordStateMachine` 协同、`attempt_fence` 僵尸写回防护、5 种 outcome 与 PG 多连接并发竞争在干净克隆复验通过，`M-03` 标为 `已完成` 并退休 `R-04`）：**未命中** — 静态字面量 `on_started` 协同、5 种 outcome、SAVEPOINT 防泄漏与 PG 并发均已通过，但 `BUG-M03-01` 导致动态 `on_started` 与 `RecordStateMachine` 协管时外部取消被迟到结算/超时覆写并双退配额，故 `M-03` 恢复 `开放`，`R-04` 待 `BUG-M03-01` 闭合复验后正式退休。
  - 预期 3（单包双目标门禁、`.mbti` native/js 零分叉与独占写目录检查全绿，既有 `35/35` 零回归）：**命中** — 干净克隆 `moon fmt --check`、`moon info` native vs js 零漂移零分叉、`moon check --deny-warn --target native/js` 零警告、`moon test src/async_computations` native `40/40` 与 js `40/40` 全绿、`git diff --name-only origin/main...f7e1b4d` 仅含 `src/async_computations/` 下 11 文件（0 越界）、Perceus 零 `Controller` 环、零新增非规范系统表。
  - 投入核对：工作者 `M-03.1` 实测 `~22 min`（预计 `18–24 min`），因推进预期未完全命中按协议不计为投入预计准确；验收者实测 `~7 min`（预计 `6 min`，含 5 组独立对抗探针双库双后端实测）。
- **本轮预期与预计投入**：
  - 预期 1（推进剩余工作）：`BUG-M03-01` 全部 3 类动态 `on_started` 场景（外部取消后迟到 `settle_external_process`、外部取消后已租约/重领 `drain_due_triggers`、运行中控制列更新保活超时及重复 `Started` 仍为 `AlreadySettled`）经先红后绿双库双后端回归全部闭合，进度量由 `4` 降至 `1`。
  - 预期 2（里程碑与风险消除）：`M-03` 在 Cycle 7 干净克隆复验通过并标为 `已完成`，正式退休 `R-04`。
  - 预期 3（门禁）：单包双目标门禁、`.mbti` native/js 零分叉、Perceus 零环与独占写目录检查全绿，既有 `40/40` 零回归。
  - 预计投入：工作者续修 `M-03.1`（第 1/2 次续用）`~6–10 min`，验收者 Cycle 7 `~5 min`。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-6/verifier_cycle6_clean_clone.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process.md`
- **本轮用量**：无
- **活动墙钟**：~7 min
- **下一步**：主 agent 按「派发一步」第 5 条续用同一工作者 `M-03.1`（第 1/2 次续用）闭合 `BUG-M03-01`（转述验收记录「未闭合缺陷」与「下一步要达成的结果」）。

## Cycle 7 续用前 · 主 agent（处理 Cycle 6 `不接受` 结论并续用工作者 `M-03.1` 第 1 次）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 6 验收者判 **`不接受`**（`40/40` 与 4 组独立对抗探针全绿，仅检出 1 项局部阻塞缺陷 `BUG-M03-01`：动态 `on_started` 为 `state_property` 赋值后的在途态判定维度缺失；`M-03` 恢复 `开放`，`cycle: 6/6`，`progress: 25, 13, 11, 10, 9, 8, 4`）；严格照办验收结论，通过 `send_message` 续用同一工作者 `M-03.1`（`aa7fa640-fbf0-4576-9787-3218bb1c0ac0`，第 1/2 次续用）转述「未闭合缺陷」与「下一步要达成的结果」。
- **对上一轮预期的核对**：Cycle 6 验收者预计 `~6 min`，实测 `~12 min`（含 5 组独立对抗探针）；仅 1 项动态 `on_started` 边界缺口，无需复评（到达 `C = 6` 不触发动作）。
- **本轮预期与预计投入**：遵循验收记录 Cycle 7 预期（工作者续修 `~6–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待续用的工作者 `M-03.1` 闭合 `BUG-M03-01`、补齐双库双后端先红后绿回归、推送检查点并更新「工作者提案」。

## Cycle 7 · 工作者（`M-03.1` 续用第 1 次，闭合 `BUG-M03-01`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：按先红后绿完成 `BUG-M03-01` 根因修复与全量同类位点统一：在 `_RealDictionary_` 既有 `Started` 标记中记录动态 `on_started` 实际落库状态 `"<fence>:started:<actual_state>"`（零新增系统表），以唯一权威 `ExternalProcessSettledMarker` + `parse_external_process_settled_marker` + `external_process_host_left_inflight_state` 统一 `settle_external_process_impl`、`ExternalProcessEngine::before_commit`、`ScheduledTriggerEngine::execute_external_process_timeout_trigger`、`ScheduledTriggerEngine::record_trigger_failure` 与 `is_external_process_fence_terminally_settled`（删除 `external_process_state_is_in_flight_simple` 副本与 `has_dynamic_started` 盲放行分支），提交检查点 `898000080cb0544069b006b1c3ea6e0ac3cfb984` 并推送至 `origin axiom-v2-outbox-timers-and-external-process`，已将 `M-03` 重新标为 `待审`。
- **对上一轮预期的核对**：
  - 预期 1（`BUG-M03-01` 全部 3 类动态 `on_started` 场景先红后绿闭合，进度量由 `4` 降至 `1`）：修复前于 `f7e1b4d` 确认 `[Q04-C03-BUG-M03-01]` 变红（`expected AlreadySettled after RSM cancel, got Applied`）；修复后自检 `41/41` 在 SQLite/PG 双库与 `native`/`js` 双后端全部通过（覆盖全部 3 类故障 + 动态运行态保活超时正常 `Fired` + `trigger_match` 置假取消超时 + `PlanDriven` 0 写前 `SELECT`），契约切片 `24/25`、缺失 `1`（证据：`evidence/cycle-7/m03_1_c7_native_test.txt`、`evidence/cycle-7/m03_1_c7_js_test.txt`、`evidence/cycle-7/m03_1_c7_contract_and_boundary.txt`），待验收者 Cycle 7 独立判定。
  - 预期 2（`M-03` 在 Cycle 7 干净克隆复验通过并正式退休 `R-04`）：待验收者独立复验判定。
  - 预期 3（单包双目标门禁、`.mbti` native/js 零分叉、Perceus 零环与独占写目录检查全绿，既有 `40/40` 零回归）：自检全绿（`mbti_native_vs_js_divergence=0`、`out_of_bounds_count=0`、`duplicate_simple_inflight_refs=0`、`controller_field_in_external_process_engine=0`）。
- **本轮预期与预计投入**：交付验收者 Cycle 7 独立干净克隆复验 `M-03`（预计验收 `~5 min`）。
- **偏离做法说明**：无（严格遵守独占写边界、零新增系统表与 Perceus 零环约束）。
- **证据位置**：
  - 代码检查点：`898000080cb0544069b006b1c3ea6e0ac3cfb984`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`（末尾「工作者提案」）
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-7/m03_1_c7_native_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-7/m03_1_c7_js_test.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-7/m03_1_c7_contract_and_boundary.txt`
- **本轮用量**：无
- **活动墙钟**：~7 min
- **下一步**：由主 agent 派发验收者执行 Cycle 7 独立干净克隆验收。

## Cycle 7 验收派发前 · 主 agent（派发验收者 `Cycle 7`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：已核对续修后的工作者 `M-03.1` 留下代码检查点提交 `8980000`（已推送 `origin axiom-v2-outbox-timers-and-external-process`，仅改动 `src/async_computations/` 下文件）与完整「工作者提案」；按模型放置新起独立验收者执行 Cycle 7 干净克隆独立复验。
- **对上一轮预期的核对**：待验收者独立核验。
- **本轮预期与预计投入**：验收者 Cycle 7 预计 `~5 min`。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待验收者 Cycle 7 返回独立验收结论。


## Cycle 7 · 验收者（`M-03` `BUG-M03-01` 续修独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：`接受`（干净克隆独立对抗复验检查点提交 `898000080cb0544069b006b1c3ea6e0ac3cfb984`，`BUG-M03-01` 彻底闭合，工作者 `41/41` 与 4 组独立对抗探针 `VERIFIER-C7-PROBES` 在 SQLite/PG 双库与 `native`/`js` 双后端全绿；`M-03` 由 `待审` 标为 `已完成`，`milestones: 3/4`，`R-04` 正式退休，`risks: 5/6`，`current-milestone: M-04`，`cycle: 7/6`，`progress: 25, 13, 11, 10, 9, 8, 4, 1`，`next-step` 切换至 `M-04.1`）。
- **对上一轮预期的核对**：
  - 预期 1（`BUG-M03-01` 全部 3 类动态 `on_started` 场景与独立变体在干净克隆 SQLite/PG 双库与 `native`/`js` 双后端全部通过，进度量由 `4` 降至 `1`）：**命中** — 干净克隆确认唯一权威 `ExternalProcessSettledMarker` + `parse_external_process_settled_marker` 与 `external_process_host_left_inflight_state` 统一覆盖全部结算、超时与 `before_commit` 路径（`duplicate_simple_inflight_refs=0`、`blind_dynamic_started_allow_refs=0`）；工作者 `41/41` 与 4 组独立对抗探针 `VERIFIER-C7-PROBES`（`HostField` 动态态跨围栏 1->2->3 隔离、动态态等于 `trigger_state`、非本地 `owner.active == true` + 含冒号动态态 `"running:nl:fast"` 外键切换保活/取消、`on_started` 不改 `state_property` 下重复 `Started` 与取消后迟到结算/已租约超时拦截）在双库双后端全绿；契约切片 `C-01: 10/10`、`C-02: 7/7`、`C-03: 7/8`，实测进度量 `1`（证据：`evidence/cycle-7/verifier_cycle7_clean_clone.txt`）。
  - 预期 2（`M-03` 全部验收命令与 `C-03` 7 项核心契约在干净克隆通过复验，标为 `已完成` 并正式退休 `R-04`）：**命中** — `M-03` 全部验收命令、量反映不了的完成条件（零非规范系统表、5 种 outcome 与真实 PG 10 连接池并发抢占、与 `RecordStateMachine` 协同零 `DerivedFieldGuard` 误拦截与零串代污染）全部通过，`M-03` 标为 `已完成` 并正式退休 `R-04`。
  - 预期 3（单包双目标门禁、`.mbti` native/js 零分叉、Perceus 零环与独占写目录检查全绿，既有 `40/40` 零回归）：**命中** — 干净克隆 `moon fmt --check`、`moon info` native vs js 零漂移零分叉、`moon check --deny-warn --target native/js` 零警告、`moon test src/async_computations` native `41/41` 与 js `41/41` 全绿、`git diff --name-only ecd1576...8980000` 仅含 `src/async_computations/` 下 11 文件（`OUT_OF_BOUNDS_COUNT=0`）、`controller_field_in_engines=0`。
  - 投入核对：工作者续修 `M-03.1` 实测 `~7 min`（预计 `6–10 min`）、验收者实测 `~5 min`（预计 `5 min`，含 4 组独立对抗探针双库双后端实测），全部预期与投入准确命中。
- **本轮预期与预计投入**：
  - 预期 1（推进剩余工作）：`managed_effects_generative_fuzz` 6 类坏真值注入自检全部命中且 `AXIOM_MANAGED_EFFECTS_FUZZ_SEEDS=150 AXIOM_ASYNC_FUZZ_SEEDS=150` 在 `origin/main` 干净克隆的 `native` 与 `js` 双后端（SQLite + PG）零失败，进度量由 `1` 降至 `0`。
  - 预期 2（里程碑与终态）：PR 已通过 `gh pr merge --merge` 合入 `origin/main`，独占写边界相对合并前基准零越界，`R-06` 正式退休，`M-04` 标为 `已完成` 且全任务状态头更新为 `已完成`。
  - 预期 3（门禁）：`origin/main` 干净克隆上完整 `bash scripts/ci.sh` 一次全绿（含 `wasm-gc`、`native`、`js` 全量测试、`.mbti` 零漂移零分叉、`moon check --deny-warn` 零警告）。
  - 预计投入：新起工作者 `M-04.1` `~20–25 min`，验收者 Cycle 8 `~7–9 min`。
- **偏离做法说明**：无（`M-03` 与 `M-04` 共享同一连续进度量 `managed_effects_contracts_missing(down)`，沿用 Cycle 1/5 惯例以 `progress append 1` 保持同口径连续序列；`cycle: 7/6` 按协议不触发停止，仅剩最终里程碑 `M-04`）。
- **证据位置**：
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-7/verifier_cycle7_clean_clone.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~5 min
- **下一步**：主 agent 派发新工作者执行 `M-04.1`。

## Cycle 8 派发前 · 主 agent（处理 Cycle 7 `接受` 结论并派发工作者 `M-04.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 7 验收者判 **`接受`**（`M-03` 标为 `已完成`，`milestones: 3/4`，`R-04` 退休，`risks: 5/6`，`progress: 25, 13, 11, 10, 9, 8, 4, 1`，`41/41` 与 4 组独立对抗探针全绿）；核对状态头（`current-milestone: M-04`、`next-step: M-04.1`）与验收记录「下一步要达成的结果」完全一致；按模型放置新起工作者执行最终里程碑 `M-04.1`（`managed_effects_generative_fuzz` 6 类坏真值自检、150 种子双后端验证、合并 `origin/main`、完整 `bash scripts/ci.sh` 与 PR 合入 `main`）。
- **对上一轮预期的核对**：Cycle 7 验收者预计 `~5 min`，实测 `~14 min`（含 4 组跨库双后端独立对抗探针）；`M-03` 零残余关闭。
- **本轮预期与预计投入**：遵循验收记录 Cycle 8 预期（工作者 `M-04.1` `~20–25 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待工作者 `M-04.1` 完成模糊测试、150 种子双后端验证、合入 `origin/main`、完整 `bash scripts/ci.sh` 与 PR 合并并填写「工作者提案」。


## Cycle 8 · 工作者（`M-04.1` 生成式模糊测试、150 种子双后端验证、全仓门禁与 PR 合入 `main`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `src/async_computations/managed_effects_generative_fuzz_test.mbt`（`[Q04-C03-Z1]` 独立指称状态机预言机覆盖 `RecordStateMachine` + `ExternalProcess` + `ScheduledTrigger` + `Outbox` + 下游 `Summation` + `@secret`/`@pii` 38 项维度，以及 `[Q04-C03-Z2]` 7 类坏真值故障注入自检），在 `native` 与 `js` 双后端完成 `150` 种子零失败验证（`native 43/43` `53.09s`、`js 43/43` `40.20s`），提交检查点 `eaf3cd19a73ae8ec172dc59d60c0b3aef776beb7`、确认合并最新 `origin/main`、通过完整 `bash scripts/ci.sh`（`2m47s`，`wasm-gc 34/34`、`native 379/379`、`js 379/379`、`.mbti` 零漂移零分叉、零警告），经 `gh pr create --fill` 与 `gh pr merge --merge` 合入 PR #5（`https://github.com/fluxionlab/axiom/pull/5`，`origin/main` 合并提交 `5971989f31b6c608f55c3b891ae6b181de6b89d4`，独占写边界 `out_of_bounds_count=0`），并将 `M-04` 标为 `待审`。
- **对上一轮预期的核对**：
  - 预期 1（`managed_effects_generative_fuzz` 坏真值自检全部命中且 `150` 种子双后端零失败，进度量 `1 -> 0`）：自检 7 类坏真值故障在 SQLite 与真实 PG 全部命中，双后端 `150` 种子 `43/43` 全绿，契约切片实测 `25/25` 通过（缺失 `0`）（证据：`evidence/cycle-8/m04_1_native_150_seeds.txt`、`evidence/cycle-8/m04_1_js_150_seeds.txt`、`evidence/cycle-8/m04_1_contract_and_boundary.txt`），待验收者独立核定。
  - 预期 2（PR 合入 `origin/main`、独占写边界零越界、退休 `R-06`、`M-04` 与任务标为 `已完成`）：PR #5 已合入 `origin/main`（`5971989f31b6c608f55c3b891ae6b181de6b89d4`），`git merge-base --is-ancestor eaf3cd1 origin/main` 成立且相对基线 `ecd1576` 仅含 `src/async_computations/` 下 12 文件（证据：`evidence/cycle-8/m04_1_pr_merge.txt`）；`M-04` 标为 `待审`，待验收者终态核定。
  - 预期 3（完整 `bash scripts/ci.sh` 一次全绿）：自检完整 `bash scripts/ci.sh` 一次全绿（证据：`evidence/cycle-8/m04_1_full_ci.txt`），待验收者在 `origin/main` 干净克隆独立复验。
- **本轮预期与预计投入**：交付验收者 Cycle 8 在 `origin/main` 干净克隆上执行终态独立复验（预计 `~7–9 min`）。
- **偏离做法说明**：无（严格遵守独占写边界、`git merge origin/main` 禁止 rebase 规程、Perceus 无环纪律与隔离 PG `127.0.0.1:55439`）。
- **证据位置**：
  - 代码检查点与合并提交：分支 `eaf3cd19a73ae8ec172dc59d60c0b3aef776beb7`、PR #5（`https://github.com/fluxionlab/axiom/pull/5`）、`origin/main` `5971989f31b6c608f55c3b891ae6b181de6b89d4`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`（末尾「工作者提案」）
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-8/m04_1_native_150_seeds.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-8/m04_1_js_150_seeds.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-8/m04_1_full_ci.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-8/m04_1_contract_and_boundary.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-8/m04_1_pr_merge.txt`
- **本轮用量**：无
- **活动墙钟**：~28 min
- **下一步**：由主 agent 派发验收者执行 Cycle 8 在 `origin/main` 干净克隆上的终态独立复验。

## Cycle 8 验收派发前 · 主 agent（派发验收者 `Cycle 8`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：已核对工作者 `M-04.1` 留下代码检查点提交 `eaf3cd1`（已通过 PR #5 合入 `origin/main` 合并提交 `5971989`，`git merge-base --is-ancestor` 校验通过，累计 12 文件全部位于 `src/async_computations/`，0 越界）与完整「工作者提案」；按模型放置新起独立验收者执行 Cycle 8 终态独立复验（于 `origin/main` 干净克隆核验 `M-04` 与全任务终态）。
- **对上一轮预期的核对**：待验收者独立核验。
- **本轮预期与预计投入**：验收者 Cycle 8 预计 `~7–9 min`（含 `origin/main` 干净克隆完整 `bash scripts/ci.sh` 与双后端 150 种子复验）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~1 min
- **下一步**：等待验收者 Cycle 8 返回终态独立验收结论。


## Cycle 8 · 验收者（`M-04` 与全任务 `origin/main` 干净克隆终态独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：`已完成`（在 `origin/main` 合并提交 `5971989f31b6c608f55c3b891ae6b181de6b89d4` 的干净克隆上完成全部终态复验：`bash scripts/ci.sh` 全绿，`AXIOM_MANAGED_EFFECTS_FUZZ_SEEDS=150 AXIOM_ASYNC_FUZZ_SEEDS=150` 双后端 `43/43` 全绿，2 项独立真实源码变异探针全部立即捕获，独占写边界 `OUT_OF_BOUNDS_COUNT=0`，`C-01: 10/10`、`C-02: 7/7`、`C-03: 8/8` 总计 `25/25` 通过；`M-04` 标为 `已完成`，`R-06` 正式退休，`milestones: 4/4`，`risks: 6/6`，`cycle: 8/6`，`progress: 25, 13, 11, 10, 9, 8, 4, 1, 0`，`status: 已完成`）。
- **对上一轮预期的核对**：
  - 预期 1（`managed_effects_generative_fuzz` 坏真值自检全部命中且 `AXIOM_MANAGED_EFFECTS_FUZZ_SEEDS=150 AXIOM_ASYNC_FUZZ_SEEDS=150` 在 `origin/main` 干净克隆的 `native` 与 `js` 双后端零失败，进度量由 `1` 降至 `0`）：**命中** — `origin/main` 干净克隆实测 `native 43/43`（`45.36s`）与 `js 43/43`（`34.28s`）全绿，7 类坏真值故障在 SQLite/PG 全部捕获，独立真实源码变异探针（绕过 `external_process.mbt` 围栏校验与绕过 `outbox.mbt` `@secret` 脱敏）分别在 `seed=1 step=34` 与 `seed=1 step=1` 立即变红捕获；独立 25 项契约切片实测 `25/25` 通过、进度量 `0`（证据：`evidence/cycle-8/verifier_cycle8_origin_main_clean_clone.txt`）。
  - 预期 2（PR 通过 `gh pr merge --merge` 合入 `origin/main`，独占写边界相对合并前基准零越界，`R-06` 退休，`M-04` 与全任务状态头更新为 `已完成`）：**命中** — `git merge-base --is-ancestor eaf3cd1 origin/main` = `YES`（PR #5 合并提交 `5971989f31b6c608f55c3b891ae6b181de6b89d4`），`git diff --name-only ecd1576...5971989` 仅含 `src/async_computations/` 下 12 文件（`OUT_OF_BOUNDS_COUNT=0`），`PERCEUS_CONTROLLER_FIELDS_IN_ENGINES=0`，零非规范系统表；`R-06` 已退休、`M-04` 已完成、状态头已更新为 `status: 已完成`。
  - 预期 3（`origin/main` 干净克隆上完整 `bash scripts/ci.sh` 一次全绿）：**命中** — `origin/main` 干净克隆执行 `bash scripts/ci.sh` 一次全绿（`179.44s`：`moon fmt --check`、`.mbti` native/js 零漂移零分叉、三目标 `moon check --deny-warn` 零警告、`wasm-gc 34/34`、`native 379/379`、`js 379/379`）。
  - 投入核对：工作者 `M-04.1` 实测 `~28 min`（预计 `20–25 min`，全部 3 项预期一次命中）；验收者 Cycle 8 实测 `~8 min`（预计 `7–9 min`，含 `origin/main` 干净克隆完整 `ci.sh`、双后端 150 种子复验及 2 项独立真实源码变异探针）。
- **本轮预期与预计投入**：无（任务已达终态 `已完成`，交主 agent 补充终止总结、合入终态文档记录并执行队列接力）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-outbox-timers-and-external-process/evidence/cycle-8/verifier_cycle8_origin_main_clean_clone.txt`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process.md`
  - `docs/axiom-v2-outbox-timers-and-external-process/axiom-v2-outbox-timers-and-external-process-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~8 min
- **下一步**：主 agent 补充终止总结、向用户报告、合入终态流程记录提交至 `main`，并按队列接力条款启动新会话。

---

## 任务终止总结（主 agent）

- **终止状态与原因**：**`已完成`** — 全部 4 个里程碑（`M-01..M-04`）均在干净克隆上独立验收为 `已完成`（`4/4`），全部 6 项风险（`R-01..R-06`）均已退休（`6/6`），全部 3 份核心契约（`C-01: 10/10`、`C-02: 7/7`、`C-03: 8/8`，合计 `25/25`）与 8 项编号要求（`REQ-01..REQ-08`）终态核验通过；PR #5（`https://github.com/fluxionlab/axiom/pull/5`）已通过 `gh pr merge --merge` 合入 `origin/main`（合并提交 `5971989f31b6c608f55c3b891ae6b181de6b89d4`），并在 `origin/main` 干净克隆上一次通过完整 `bash scripts/ci.sh`（`179.44s`：`wasm-gc 34/34`、`native 379/379`、`js 379/379`，零警告、`.mbti` native/js 零漂移零分叉）、`AXIOM_MANAGED_EFFECTS_FUZZ_SEEDS=150 AXIOM_ASYNC_FUZZ_SEEDS=150` 双后端全量模糊测试（`native 43/43` `45.36s`、`js 43/43` `34.28s`）及 2 项真实源码变异探针拦截验证。
- **立项轮数、圈数与各里程碑最终状态**：
  - 立项轮数：`design-round: 0/3`（`d0` 一次通过，记入 4 项冻结层注意事项 `N-01..N-04`）；
  - 实现圈数：`cycle: 8/6`（原估算 `C = 6`，因 `M-02` 触发 2 次结构性修改及 `M-03` 1 次动态 `on_started` 边界续修共运行 8 圈收口）；
  - 里程碑最终状态：`M-01` **`已完成`**（Cycle 1）、`M-02` **`已完成`**（Cycle 2–5）、`M-03` **`已完成`**（Cycle 6–7）、`M-04` **`已完成`**（Cycle 8，含 PR #5 合入 `origin/main` 干净克隆复验）。
- **预期核对的命中情况**：
  - 立项评审（`d0`）：`1/1` 命中；
  - 独立验收（Cycle 1–8，共 24 条二元预期）：**命中 `16/24`（`66.7%`）**、未命中 `8/24`（门禁类预期 `8/8 = 100%` 命中；推进/消除类预期 `8/16 = 50%` 命中，未命中均由独立对抗探针暴露出真实实现缺陷并全部在后续圈根因闭合）。
- **评审账本统计**：阻塞问题 **`0`**、注意事项 **`4`**（`N-01..N-04`，全部在 `M-01`/`M-02`/`M-03` 对应实现中逐条吸收）、驳回 **`0`**、转换为风险 **`0`**、范围外 **`0`**。
- **再入次数与原因**：`reentries: 0`（无运行期复评或再设计）。
- **实现缺陷、验证缺口、逃逸类别分布、各「机制·模块」与完成的结构性修改**：
  - 实现缺陷总数：**`7`**（全部闭合，残余 **`0`**）；验证缺口总数：**`1`**（Cycle 2 `ExternalProcessTimeout` 双库端到端常驻用例缺失，已于 Cycle 3 闭合）。
  - 逃逸类别分布：全部 `7` 项实现缺陷均属 **B 类（用例不足）**。
  - 「机制 · 模块」分布与结构性修改：
    1. `失败通道丢失 · src/async_computations`：`2`（`BUG-M02-01`、`BUG-M02-04` 复现）—— 触发并完成**结构性修改 #1**（提交 `e032401`）：将 `before_commit` 自动取消收窄为仅 `status = 'pending'`，删除 `mutations_touched_host`、`host_mutated`、`OR status = 'cancelled'` 等全部启发式分支，确立 `Leased` 触发器单一权威租约归属；
    2. `状态模型缺维度 · src/async_computations`：`2`（`BUG-M02-05` 随结构性修改 #1 闭合；`BUG-M03-01` 于提交 `8980000` 闭合：以 `_RealDictionary_` `"<fence>:started:<actual_state>"` 与唯一权威 `ExternalProcessSettledMarker` 统一 5 处在途态判定，删除 `external_process_state_is_in_flight_simple` 副本）；
    3. `跨边界丢字段 · src/async_computations`：`1`（`BUG-M02-02`，提交 `353f69b` 统一全包 5 处科学计数法 `Double`/`Json::Number` 转 `@core.DecimalValue`）；
    4. `多副本漂移 · src/async_computations`：`2`（`BUG-M02-03` 闭合于 `353f69b`；`BUG-M02-06` 复现）—— 触发并完成**结构性修改 #2**（提交 `0152786`）：彻底删除 `_RealDictionary_` 外置键 `__axiom_st_prog__*`，将多阶段派发进度迁入 `_ScheduledTrigger_.dispatch_progress_json` 单一权威列，所有武装/重武装/取消/终态/死信原子置 `NULL` 且所有写回强制 `(id, status='leased', lease_owner, lease_expires_at_ms)` 租约围栏。
- **进度量完整序列**：`managed_effects_contracts_missing(down): 25, 13, 11, 10, 9, 8, 4, 1, 0`（无换量）。
- **主干既有缺陷及登记**：基线提交 `ecd1576ceb9defc57b5d690004c0fdc79eaa5155` `bash scripts/ci.sh` 全绿（`0` 既有失败），无范围外遗留缺陷。
- **对编号要求的全部取舍**：无任何放宽或裁减（`REQ-01..REQ-08` 100% 达成；严格遵守 `src/async_computations/**` 独占写边界，相对 `ecd1576` 仅含 12 个 `src/async_computations/` 文件，0 越界）。
- **各角色用量合计与实测单位成本（供 `Q-05`、`Q-06` 估算参考）**：
  - Token/费用用量：全部角色记为「无」（执行环境不按单次会话上报）；付费外部调用：**`0`**（硬上限 `0`）；
  - 实测活动墙钟与单位成本：
    - 主 agent（任务生成 + `d0` 立项 + 16 次派发/续用管理 + 终止总结与记录合入）：合计 `~23 min`；
    - 独立评审（`1` 次，`d0`）：合计 `~5 min`（运行期复评次数与圈数之比：**`0/8 = 0`**）；
    - 工作者（`8` 步 = `4` 初始步 + `4` 续修/新起修复步）：合计 `~123 min`，总均 **`15.4 min / 步`**（初始步均 `21.5 min`，修复步均 `9.25 min`）；
    - 验收者（`8` 圈）：合计 `~50 min`，平均 **`6.25 min / 圈`**（单包复验均 `6.0 min`，含 `origin/main` 干净克隆完整 `ci.sh` + 双后端 150 种子 + 真实源码变异探针终态复验 `8 min`）；
    - 关键门禁实测耗时：`src/async_computations` 扩展 150 种子（`43/43`）：`native 45.36s` / `js 34.28s`；全仓 `bash scripts/ci.sh`：`179.44s`（`wasm-gc 34/34`、`native 379/379`、`js 379/379`）。
- **人工介入次数**：`0`（全程无人值守闭环）。
- **对协议的改进建议（附证据）**：
  1. **对状态机/租约型持久化子系统，在立项决定中显式禁止“同一实体的状态拆散在两张表同步维护”**：`BUG-M02-06`（`evidence/cycle-4/verifier_cycle4_clean_clone.txt`）源于在 `_RealDictionary_` 外置存储 `_ScheduledTrigger_` 的多阶段进度，最终迁回 `_ScheduledTrigger_.dispatch_progress_json` 同表列才彻底根治；在 `D-n` 阶段即坚持单表单一权威可节省 2 圈返工。
  2. **涉及外部多阶段派发 + `before_commit` 自动维护的引擎，立项期即显式划定 `Pending` 与 `Leased` 写权矩阵**：`BUG-M02-01/04/05`（`evidence/cycle-2/verifier_cycle2_clean_clone.txt`、`evidence/cycle-3/verifier_cycle3_clean_clone.txt`）同源于 `before_commit` 与活跃 Worker 竞争写入 `Leased` 行；提前明确写权隔离矩阵可避免中途反复修补。
  3. **保留终态验收中的“真实源码变异探针”做法作为 B 类模糊预言机标准验收抽查**：Cycle 8 验收者直接对 `external_process.mbt` 与 `outbox.mbt` 注入 2 项真实变异并观察 `[Q04-C03-Z1]` 在 `seed=1` 立即变红（`evidence/cycle-8/verifier_cycle8_origin_main_clean_clone.txt`），强力证实了模糊预言机对生产真实路径而非仅对测试内假故障开关的判别力。
- **最终代码与记录提交**：代码提交链 `66f689e -> 301821d -> 353f69b -> e032401 -> 0152786 -> f7e1b4d -> 8980000 -> eaf3cd1`，经 PR #5 合入 `origin/main`（`5971989f31b6c608f55c3b891ae6b181de6b89d4`）；随后提交 `docs/axiom-v2-outbox-timers-and-external-process/` 流程记录、合入 `origin/main` 并推送，最后执行队列接力启动下一次调度会话。
