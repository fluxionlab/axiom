# 迁移里重算的计算请求的计时器没有人存，RealTime 从此不再触发

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration, runtime
lanes: facade-e2e, pg
status: closed
fix-commit: f5ac7d6f87098aa819cda38aa3790a49185d16c7
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论：评审账本 N-172 (1)。跟踪去向是该任务的设计与评审账本（P-13），不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-a-timers/`，下面简写为 `E/`。

## Escaped defect

- 症状：迁移报成功，重算的值也对，但以后不再更新。
  1. 新加的 `RealTime`、换了 id 或目标的 `RealTime`：没有计时器，值停在迁移那一刻。
  2. 只换版本而重算的 `RealTime`，迁移前改过到期时刻：计时器还在，到期也触发，但围栏不符，值不变。重算清掉了代次，又从 1 数起，留下的计时器带的是旧代次。
  3. 应用自己在 `compute_full` 里设的计时器同样丢掉。
- 证据（测试输出）：`E/red-first.txt`；`E/probes/realtime-after-migration.mbt.txt`。
- 层：migration。
- 根因：派发造的 `ComputationContext` 带着控制器的钩子，迁移的三处自己造，没有带。`schedule_timer` 逐个通知钩子，没有钩子就什么也不做，也不报错。
- 修法：`Controller::rebuild_context` 造好带钩子的上下文，迁移的三处都用它。存计时器的仍是引擎的 `on_schedule_timer`，与派发同一条路、同一个事务。它收 `@kernel.Cap`；`Controller.hooks` 仍是私有。
  - 核对删除范围的模拟会回滚，不通知任何人：那时表可能还没有建。
  - `_ScheduledTrigger_` 表：建库与迁移用同一个条件（`schema_needs_scheduled_trigger_table`），加上「声明了任一计算」，所以有计算的库都会有这张表。原来这时只有引擎的 `on_setup` 会建，而迁移在它之前。最初的提交按种类列举，只认 `RealTime` 与自定义计算，漏了内置种类：它们的回调收到同样的上下文，也能设计时器，引擎第一次用到这个库时迁移报表不存在而失败。由验收查出，`4c66c0bb` 改正（N-186）。
  - 别的钩子方法不通知。这种上下文总是读整行，所以 `requires_full_old_record` 也不会被问。最初的提交为此另放了一个字段，随后查明没有作用，已去掉（`261d8e58`）。
- 没有引擎能存时与派发相同：没有钩子就没有人收到，不报错。引擎拒绝时迁移失败并回滚。
- 最近的现有测试（路径）：`src/computations/v2_sequence_range_and_realtime_timer_test.mbt` 的 `RealTimeHandle schedule_timer lifecycle…`（派发里设、改、回滚，两库）。
- 逃逸证明：它在 `00f55279` 上是 `ESCAPE-PROOF: green`，native 与 js（`E/nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：计时器的测试都由派发触发计算，迁移的测试只看重算出的值，没有一个等到迁移之后的到期时刻。
- 要补的覆盖：`src/timers_set_in_migration_test.mbt`，SQLite 与 PostgreSQL、native 与 js、整体与分批。
  - `RealTime`：换版本（改过期）、换 id、换列、新加、加在关系上、加在全局值上；看等待的计时器与围栏，再看到期后的值。
  - 自定义计算的命名计时器与载荷；钩子只收到计时器，每个一次；有删除模拟时也一样；钩子拒绝时迁移失败，续跑成功；没有钩子时照旧。
  - 内置种类：`Transform` 的回调在列上与实体上设计时器，数据库里原来没有计时器表；迁移成功，等待的计时器与派发的相同。
  - 四个中断点：计时器与它那一行的值同在或同无；续跑不重复。
- 类别普查（修复后；B）：`src` 里给计算造 `ComputationContext` 的地方。

  | 位置 | 钩子 | 结论 |
  |---|---|---|
  | `src/migration/recompute_executor.mbt` 整体重算 | 正式执行时有 | covered |
  | 同上，模拟 | 没有 | 有意：全部回滚 |
  | `src/migration/keyset_batch.mbt` 全局值、逐行两处 | 有 | covered |
  | `src/async_computations/engine.mbt` 应用异步结果 | 没有 | 成立，不在本条修：`async_return` 经 `comp_ctx` 设的计时器同样丢掉，不报错（`E/probes/timer-set-in-async-return.mbt.txt`，两库、native 与 js）；写进提案，待主 agent 登记 |
  | `src/runtime/scheduler.mbt` 派发 | 有 | covered |
  | `src/computations/scoped_sequence.mbt` 两处 | 没有 | 不适用：序列不设计时器 |

- red-first 证明：`bash scripts/escape-proof.sh src 00f55279 '<测试名>'`，三个测试都是 `red [test-failure]`，native 与 js（`E/red-first.txt`）；修复后通过（`E/green.txt`）。内置种类的一个：`bash scripts/escape-proof.sh src d87df8c4 'a callback of a built-in computation*'`，同样是红，修复后通过（`E/rework.txt`）。
- 变体：7 个，每个都有测试变红（`E/variants-stored.txt`，取自 `261d8e58`）。其中建表条件的两个随条件改写，结果在 `E/rework.txt`；现在的脚本是 `E/variants.sh stored`。
- 持久化的旧数据：以前的迁移已经丢掉的计时器不会补上。宿主行下一次更新时会重新请求；没有更新的行与全局值，要换一次版本重算。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的工作者普查查出）。
- 依赖缺陷（仅 C2）：不适用。
