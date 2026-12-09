# 验收记录：axiom-v2-relational-ivm-and-reducers

> 当前阶段：Cycle 8（`M-04.2` / 里程碑 `M-04` 与全任务终态核验）独立验收结论为 **`已完成`**（进度量 `v2_ivm_contracts_missing(down)` 由 `1` 降至 **`0`**、风险 **`R-07` 已标为 `已退休`** `risks: 7/7`、里程碑 **`M-04` 已标为 `已完成`** `milestones: 4/4`、`cycle: 8/9`、`status: 已完成`）。

## 未闭合缺陷

无（Cycle 8 在 `origin/main` `19811033a190eebe141ae83cfbba2f0fb0e7413c` 的临时干净 detached worktree 上完成全任务终态独立复验：独占写目录白名单 `29/29` 文件零越界、PR #6 `MERGED`、合并历史严格 `git merge` 无 rebase、`RealTimeHandle::schedule_timer` 与已合入 `Q-04` `ScheduledTriggerEngine` 源码级集成 100% 契合、完整全仓 `bash scripts/ci.sh` 三目标零警告零 `.mbti` 漂移/分叉且全量子包测试全绿、`AXIOM_FUZZ_SEEDS=150` 双后端全绿且实测打印 `seeds=150` 与 5 大真实 PG `READ COMMITTED` 双连接并发竞争测试全绿；未发现任何阻塞实现缺陷或验证缺口）。

## 根因与范围

- **Cycle 8 预期核对（对照 Cycle 7 验收记录写下的 3 条预期）**：
  - 预期 1（本分支已执行 `git merge origin/main` 非 rebase 并解决集成问题（如有），独占写目录边界 `0` 越界，完整 `bash scripts/ci.sh` 与 `AXIOM_FUZZ_SEEDS=150` `native` + `js` 100% 通过，提供 `R-07` 退休实证）：**命中**（独立核查 `git log --graph` 确认 `69cc3f0`、`da413dc` 均为真实 `git merge` 无 rebase，`git diff --name-only HEAD origin/main` 为 `0` 文件；`git diff --name-only 18d6d02..origin/main` 共 `29/29` 文件 100% 落于 `src/computations/**`，`EXCLUSIVE_DIR_CHECK_OK (29 files, 0 violations)`；源码级对照审查 `src/computations/real_time.mbt` 与新合入 `Q-04` `src/async_computations/scheduled_trigger.mbt` 确认 `on_schedule_timer` / `execute_realtime_trigger` 在 `trigger_key`、`record_name`/`record_id`（含 `"__global__"`）、单调 `generation_fence`、`due_at_ms`、`cancel=true/false`、`payload_json=None` 兜底及 `Fired`-before-rearm 语义上 100% 契合）。
  - 预期 2（PR 已通过 `gh pr create --fill` 与 `gh pr merge --merge` 合入 `main` 且 GitHub PR 状态为 `MERGED`，`M-04` 标为 `待审`）：**命中**（`gh pr view 6` 实测 `state: "MERGED"`、`mergedAt: "2026-12-09T19:09:36Z"`、`mergeCommit.oid: "19811033a190eebe141ae83cfbba2f0fb0e7413c"`、`baseRefName: "main"`、`headRefName: "axiom-v2-relational-ivm-and-reducers"`，全部 `29` 个改动文件严格位于 `src/computations/**`；设计文档中 `M-04` 已由工作者标为 `待审`）。
  - 预期 3（Cycle 8 验收者在 `origin/main` 临时干净克隆上复跑完整 `bash scripts/ci.sh` 与 `AXIOM_FUZZ_SEEDS=150` `native` + `js` 100% 通过，`R-07` 退休 `risks: 7/7`，进度量 `v2_ivm_contracts_missing(down)` 归 `0`，`M-04` 标记为 `已完成` `milestones: 4/4` 且任务达到 `status: 已完成`）：**命中**（在 `origin/main` `19811033a190eebe141ae83cfbba2f0fb0e7413c` 临时干净 detached worktree `/tmp/axiom-q03-c8-origin-main-53268` 上独立复跑：`bash scripts/ci.sh` 退出码 `0` 耗时 `165s` — `moon fmt --check` 通过、`.mbti` 零漂移零分叉、三目标 `moon check --deny-warn` 零警告、`wasm-gc 34/34`、`native 438/438`、`js 438/438`；`AXIOM_FUZZ_SEEDS=150` `native 160/160 (210s)` 与 `js 160/160 (157s)` 均退出码 `0`，双后端均实测打印 4 组 `seeds=150` 及全部 5 组 `[v2_pg_concurrency]` 全通过日志，其中 `js` 侧 `[1/5 Lookup]` 实测吸收 `absorbed_retries=2` 次真实 PG 死锁重试收敛一致、`[4/5 RecordStateMachine]` 双后端实测 `race_hits=9`；跑完后临时 worktree `git status --short` 为空并已经 `git worktree remove --force` 彻底清理；证据：`docs/axiom-v2-relational-ivm-and-reducers/evidence/cycle-8/acceptor_c8_gates.txt`）。
  - 投入与估算核对：`M-04.2` 工作者 `~12 min`（预计 `15–25 min`）；验收者 Cycle 8 `~11 min`（预计 `12–15 min`，含干净克隆全仓 `ci.sh` `165s` + 扩展 150 种子双后端 `367s` 共 `8m52s`）。全任务在 **`8/9`** 圈零拒收、零再入、零阻塞遗留收口，准确落在 `C = 9` 估算范围内。
- **全任务终态覆盖与对抗性核查**：
  - **核心目标 1 / 契约 `C-01`（`REQ-01..REQ-04`、`REQ-06`）**：已全部闭合。18 种内置算子全面接入绑定感知工厂；`Keyed GroupBy` 六大算子（含精确 `Decimal`、跨组迁移 $O(1)$、`atomic_delta_in_tx(PlanDriven)` SQL 差值下推与 PG 宿主 `FOR UPDATE`）、半格极值 `Min/Max/LatestBy`（$O(1)$ 优向、非极值删除 0 查库、极值删除 1 次 `LIMIT 1`）、双边增量导数 `Lookup`（正向 `FOR SHARE`+`FOR UPDATE` 置空/默认值、反向历史非当前目标 0 宿主写入）与多源重数安全 `KeyedProjection`（`upsert_by_key_in_tx` 主键 `id` 稳定与锁行重数校验 0 误删）均通过独立全量关系求值预言机（150 种子 SQLite + PG、`native` + `js`）、白盒 `CompSqlSpyDriver` 计数断言与 6 类坏真值注入自检。
  - **核心目标 2 / 契约 `C-02`（`REQ-05`、`REQ-06`）**：已全部闭合。`RecordStateMachineHandle`（17 变体 `ScalarExpr` + 10 变体 `FieldPatchExpr` + `compare_and_set_record_in_tx` 单事件无半更新中间态 + `ConcurrencyConflict(StateCasMismatch | VersionConflict | FenceLost)` 精准分类 + 兼容单列 `StateMachine`）、`ScopedSequence::reserve_sequence_range*`（与单条创建共用规范化作用域键与 `initialize_from` 播种、并发零重叠）与 `RealTimeHandle` `ctx.schedule_timer`（有限时间调度 / `None` 取消 + 单调 `generation_fence`，与 `Q-04` `ScheduledTriggerEngine` 实证兼容）均通过 150 种子生成式模糊测试、3 类坏真值注入自检及真实 PG `READ COMMITTED` 五大双连接并发竞争压测（`native` + `js`）。
  - **核心目标 3 / 契约 `C-03`（`REQ-07`）**：已全部闭合。全任务非文档代码变更 `29/29` 文件 100% 落于 `src/computations/**`（越界 `0`），PR #6 已以 `--merge` 方式合入 `origin/main`（`1981103`），且在 `origin/main` 干净克隆上 `bash scripts/ci.sh`（`wasm-gc 34/34`、`native 438/438`、`js 438/438`）与 `AXIOM_FUZZ_SEEDS=150`（`native 160/160`、`js 160/160`）100% 绿灯通过。
  - **里程碑与风险终态**：`M-01..M-04` 全部 `已完成`（`4/4`）；`R-01..R-07` 全部 `已退休`（`7/7`）；进度量 `v2_ivm_contracts_missing(down)` 完整单调收敛至 `0`（`14, 11, 10, 9, 7, 6, 4, 1, 0`）；付费外部调用 `0/0`。

## 下一步要达成的结果

无（全部 4 个里程碑 `M-01..M-04` 已标记为 `已完成`，全部 7 项风险 `R-01..R-07` 已标为 `已退休`，全部 3 份验收契约 `C-01..C-03` 与全仓最终核验均在 `origin/main` 干净克隆上 100% 通过，状态头已更新为 `status: 已完成`）。交由主 agent 按「运行记录」补充终止总结、依任务说明 #2 将终态流程记录提交合入 `main`、向用户报告并执行任务说明 #1 的队列接力条款。

## 门禁

- **当前应红**：无（全部门禁均已转绿）。
- **终态已绿（Cycle 8 在 `origin/main` `1981103` 干净克隆独立实测）**：
  - `git diff --name-only 18d6d02..origin/main | rg -v '^src/computations/'` → 空输出（`EXCLUSIVE_DIR_CHECK_OK: 29 files, 0 violations`）
  - `gh pr view 6` → `state: MERGED`, `mergeCommit: 19811033a190eebe141ae83cfbba2f0fb0e7413c`
  - `bash scripts/ci.sh` → 退出码 `0`（`165s`：`moon fmt --check` 通过、`.mbti` 零漂移零分叉、三目标 `--deny-warn` 零警告、`wasm-gc 34/34`、`native 438/438`、`js 438/438`）
  - `AXIOM_FUZZ_SEEDS=150 moon test -v src/computations --target native` → 退出码 `0`（`210s`：`160/160`，实测打印 4 组 `seeds=150` + 5 组 `[v2_pg_concurrency]` 全通过）
  - `AXIOM_FUZZ_SEEDS=150 NODE_PATH="$PWD/node_modules" moon test -v src/computations --target js` → 退出码 `0`（`157s`：`160/160`，实测打印 4 组 `seeds=150` + 5 组 `[v2_pg_concurrency]` 全通过）
- **不得退化**：全仓全部 8 个子包（`core`/`driver`/`storage`/`runtime`/`computations`/`async_computations`/`migration`/根包）全部既有与新增测试（`wasm-gc 34/34`、`native 438/438`、`js 438/438`）、双目标 `.mbti` 零分叉与零警告。

## 工作者提案

（任务已达终态 `已完成`，不再有后续工作者步骤。）
