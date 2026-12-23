# 同一目标换了计算 id，迁移之后旧计算的异步任务的结果写成新计算的

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration
lanes: facade-e2e, pg
status: closed
fix-commit: e1e25579d848393d91b4e33a3473005d2dfdee8b
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论：评审账本 N-174 (4)，与 N-105 及 `2026-12-23-migration-hands-on-timers-of-an-earlier-target.md` 同因，由后者的普查查出。跟踪去向是该任务的设计与评审账本（P-13），不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-a-timers/`，下面简写为 `E/`。

## Escaped defect

- 症状：列 `Host.a` 的异步计算由 `t` 换成 `w`，操作者对 `w` 选 `state-only`。迁移成功，`t` 未应用的任务留着。之后 `handle_async_return` 把它们当作 `w` 的：以 `t` 的结果调用 `w` 的 `async_return`，写进 `Host.a`，返回 `Applied`。两个计算互换目标时，各拿到对方的结果。全局值相同。
- 证据（测试输出、数据库里的值）：`E/red-first.txt`，例如 `w has "asked by t, given to w"`。
- 层：migration。
- 根因：任务表按目标命名，任务行不记计算 id，所以引擎分不出是谁问的，应用时没有检查会挡住。迁移只在目标消失、改为同步、换表时作废旧任务，没有问计算换了没有。选 `changed` 时重算会清，所以只有 `state-only` 露出来。
- 修法：`invalidate_retired_async_task_tables_in_tx` 多问一次 `MigrationManifest::lacks`，与状态、计时器同一处判定。只删待办与已答未应用的，应用过与跳过的留作历史。
- 最近的现有测试（路径）：`src/migration/execution_contract_wbtest.mbt` 的 `online default backfill, …async task invalidation…`（目标消失、换表与重算时作废）。
- 逃逸证明：它在 `f5ac7d6f` 上是 `ESCAPE-PROOF: green`，native 与 js（`E/nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：作废的测试没有「目标与表不变，id 变，且不重算」。
- 要补的覆盖：`src/async_tasks_after_migration_test.mbt`，SQLite 与 PostgreSQL、native 与 js、整体与分批；每格都让引擎把留下的任务应用完，再看值。
  - 换 id：单列、全局值、两个计算互换；待办的与已答的各一个。
  - 对照：同一个计算换版本而选 `state-only`（单列、全局值），与什么都没变：任务留着，结果照常应用。
- 类别普查（修复后；B）：见 `2026-12-23-migration-hands-on-timers-of-an-earlier-target.md` 的表。
- red-first 证明：`bash scripts/escape-proof.sh src f5ac7d6f 'after a migration an answer goes*'` → `red [test-failure]`，native 与 js（`E/red-first.txt`）；修复后通过（`E/green.txt`）。
- 变体：7 个，每个都使测试变红（`E/variants.sh tasks`，`E/variants-tasks.txt`）。
- 后果：清掉之后，还没有答案的行保持迁移前的值，等依赖下一次变化时由 `w` 重新提问。要立刻重算，选 `changed`。
- 持久化的旧数据：以前的迁移留下的任务行不记 id，认不出来。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的工作者普查查出）。
- 依赖缺陷（仅 C2）：不适用。
