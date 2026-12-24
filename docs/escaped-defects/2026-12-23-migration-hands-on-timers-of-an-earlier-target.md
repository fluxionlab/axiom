# 迁移之后，另一个计算按同一个 id 收到前一版计算留下的计时器

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration
lanes: facade-e2e, pg
status: closed
fix-commit: 00f55279e2a5a9550474141789243bc02d2e50e3
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论：评审账本 N-169 (2)，与 N-105 同因，判据见设计 D-19「内部状态键的命名空间」。按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

**同一机制再次出现**：`2026-12-22-migration-hands-on-state-of-an-earlier-target.md`（N-105）修的是内部状态，本条是计时器。漏掉的原因：那次的普查表以 `@storage.InternalStateFamily` 为行，只问「哪一族状态要清」，没有问「还有哪些框架表的行按计算 id 认主」。计时器在 `_ScheduledTrigger_` 里，不在那个枚举里，所以没有进表。本条的普查改以框架表为行。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-a-timers/`，下面简写为 `E/`。

## Escaped defect

- 症状：前一版的计算甲有未到期的计时器；后一版甲改了 id 或被删去，计算乙得到甲原来的 id。到期时引擎把甲的计时器交给乙，乙按甲的名字、行与载荷运行。乙在另一个记录上而行 id 恰好相同时也会收到。
- 证据（测试输出）：`E/red-first.txt`。
- 层：migration。
- 根因：计时器的键只有计算 id、名字与行，没有目标；它属于（id，目标）这一对，与内部状态相同。迁移能让同一个 id 换目标，而迁移只清状态。
- 修法：状态、计时器、异步任务的清理只有一处判定，`MigrationManifest::lacks`（`src/migration/computation_succession.mbt`）：一版里有没有同一对（id，目标）。状态与计时器在同一个事务的同一步按它清理。后一版新有的一对与前一版没有了的一对，它们的 id 下等待的计时器都删去，包括已被租用的。触发过的历史留着。
- 最近的现有测试（路径）：`src/computation_timer_test.mbt` 的 `a timer for a row that is not there…`（一版之内按 id 与记录核对收件人）；`src/migration/computation_replaced_wbtest.mbt` 的 `a computation that moves to another target leaves behind…`（换目标，只看状态）。
- 逃逸证明：两个测试在 `bd16e61e` 上都是 `ESCAPE-PROOF: green`，native 与 js（`E/nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：换目标的测试只列举内部状态的键族；计时器的测试只在一版之内。
- 要补的覆盖：`src/computation_timer_migration_test.mbt`，SQLite 与 PostgreSQL、native 与 js、整体与分批。
  - 甲改名、删去、中间隔一版；乙在同记录的另一列、另一记录（行 id 相同）、全局值；计算之间互换。到期后逐个看谁收到了什么。
  - 同一对重算：计时器与到期时刻不变。形近的不动：同名的声明触发器、触发过的、旧格式的键；新 id 下遗留的要清。
  - 中途失败：计时器与状态同在或同无，续跑之后结果相同。
- 类别普查（修复后；B）：见下节。
- red-first 证明：`bash scripts/escape-proof.sh src bd16e61e '<测试名>'`，三个测试都是 `red [test-failure]`，native 与 js（`E/red-first.txt`）；修复后通过（`E/green.txt`）。
- 后果：两个 `RealTime` 互换目标而选 `state-only` 或 `unchanged`，或 `RealTime` 换了 id 而选 `state-only`，到期不再更新，要等宿主行下次写入才重新请求。这两种选择就是不重算，没有重算就没有人请求新的计时器；互换的情形原来能更新，靠的是另一列的主人留下的计时器。要接着计时，选 `changed`。该任务的 N-186 (3) 定为不算退步，写进升级说明。
- 变体：13 个，每个都有测试变红（`E/variants.sh left`，`E/variants-left.txt`）。
- 持久化的旧数据：以前的迁移已经让乙接手的计时器认不出来，会照样交给乙。留在没有人用的 id 下的，等那个 id 再次声明时清。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的工作者普查查出）。
- 依赖缺陷（仅 C2）：不适用。

## 类别普查：框架表里的行认谁为主，迁移怎样处理

| 表与行 | 认主的依据 | 迁移 | 结论 |
|---|---|---|---|
| `_RealDictionary_` 内部状态 | 计算 id | 换目标时清 | covered：N-105；与本条同一处判定 |
| `_RealDictionary_` 序列计数器 | 序列名 | 不清 | 不适用：N-105 已定，序列换地方接着数 |
| `_ScheduledTrigger_` 计算的计时器 | 计算 id、名字、行 | 换目标或不再有时清 | covered：本条 |
| `_ScheduledTrigger_` 旧格式键的计时器 | 计算 id 与行 | 不动 | 不适用：引擎遇到它就拒绝运行，不会交给谁 |
| `_ScheduledTrigger_` 声明的触发器 | 触发器名、行 | 不动 | 不是计算。触发时按现行声明重查宿主行、围栏、到期列与条件。宿主换成另一个记录而行 id 相同的一格没有试 |
| `_ScheduledTrigger_` 外部过程的超时，与结算标记 | 过程名、行、尝试号 | 不动 | 不是计算。换宿主而行 id 相同时，新的结算被当成已结算：成立，登记为该任务的 OOS-50 |
| 异步任务表 | 目标，不看 id | 目标消失、改为同步、换表时清 | 成立：同一目标换了 id 时漏清，另一条台账 `2026-12-23-migration-gives-an-answer-to-another-computation.md` |
| `_Outbox_` | 出箱名或过程名 | 不动 | 不适用：记的是已经发生、待送出的事，不交给计算 |
| `_DispatchIdempotency_` | 交互名与幂等键 | 不动 | 不适用 |
| `_InteractionEvent_` | 事件自己 | 不动 | 不适用：不按计算 id 交给谁 |
| 四张迁移表 | 版本，或一次运行 | 迁移自己写 | 不适用：同上 |
| 迁移重算时请求的计时器 | 请求它的计算 | 没有人存 | 成立，另一条台账 `2026-12-23-migration-loses-the-timers-it-is-asked-for.md` |

这张表是手写的。新加一张框架表，或给 `_ScheduledTrigger_` 加一种行，要在这里决定；没有测试会提醒。

另有一处等价的写法不在清理里：`replaced_computations`（`src/migration/computation_succession.mbt`）先按目标找前一版的计算，再比 id，用来定哪些行由新计算接手。它在本条之前就有，结果与 `lacks` 相同。`lacks` 的注释说自己是唯一的定义，说得宽了一点；代码已锁定，没有改。
