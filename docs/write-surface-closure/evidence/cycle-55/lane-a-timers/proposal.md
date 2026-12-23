# 迁移之后，按（计算 id，目标）认主的行只归原来那一对

A 路工作者，2026-12-23，第 55 圈。起点 `bd16e61e`。收尾与三组修复分开提交、分开判。

| 提交 | 组 | 内容 |
|---|---|---|
| `c2115663` | 收尾 | 上一步验收要的三格测试、两处台账更正 |
| `3ba8c4b4` | 一 | 红测试：留下的计时器 |
| `00f55279` | 一 | 修复 |
| `57c24a40` | 二 | 红测试：重算请求的计时器 |
| `f5ac7d6f` | 二 | 修复 |
| `261d8e58` | 二 | 简化：去掉修复里没有作用的一个字段；测试补一次写入 |
| `b9b7dccf` | 三 | 红测试：异步任务 |
| `e1e25579` | 三 | 修复 |

产品代码在 `src/migration`，第二组另动 `src/runtime/controller.mbt` 一处。`src/async_computations` 没有动。

## 一、留下的计时器（N-169 (2)）

台账：`docs/escaped-defects/2026-12-23-migration-hands-on-timers-of-an-earlier-target.md`，与 N-105 同一机制再次出现。

- **改动**：`src/migration/computation_succession.mbt`。「一版里有没有同一对（id，目标）」只有 `MigrationManifest::lacks` 一处定义。换了目标的清状态与等待的计时器，不再有的清等待的计时器，同一个事务。
- **一处差别**：不再有的 id，状态仍按 N-105 留到再次声明时清，计时器当场清。计时器会自己触发，状态不会。
- **上次普查为什么漏**：按状态的键族列，没有按框架的表列。
- **验证**：`red-first.txt`、`nearest.txt`、`green.txt`，变体 13 个（`variants-left.txt`）。

## 二、重算请求的计时器（N-172 (1)）

台账：`docs/escaped-defects/2026-12-23-migration-loses-the-timers-it-is-asked-for.md`。

- **改动**：迁移的三处上下文改由 `Controller::rebuild_context` 造，带控制器的钩子。存计时器的仍是引擎，与派发同一条路。
- **不多触发别的钩子方法**：这种上下文只在两处用到钩子，设计时器，与更新前问要不要整行；后者在这里从不发生，测试守着。`before_commit`、第一阶段、`on_async_scheduled`、`on_rollback` 都没有收到。提交次序没有改。
- **模拟不通知**：生成 diff 时核对删除范围的模拟会回滚，用原来不带钩子的上下文。
- **建表的条件**：建库与迁移本来就用同一个函数 `schema_needs_scheduled_trigger_table`，在它里面加「声明了任一计算」。所以经迁移引擎建库或迁移时，有计算的库都会多一张表。起初写的是「有 `RealTime` 或自定义计算」，漏了内置种类的回调，验收退回后改正，见末节。核对现有库的 `find_catalog_superset_violations` 另有一份较窄的条件，有意没有改：旧库没有这张表时仍能接上，引擎的 `on_setup` 会建。
- **改过期的 `RealTime`**：同一原因，一并好了。
- **接口的变化**：新增 `@runtime.Controller::rebuild_context`，收 `@kernel.Cap`。编号 HX-203 是自取的，请确认。
- **验证**：同上，变体 7 个（`variants-stored.txt`）。

## 三、异步任务（N-174 (4)）

台账：`docs/escaped-defects/2026-12-23-migration-gives-an-answer-to-another-computation.md`。

- **走到底的结果**：成立。选 `state-only` 之后，引擎以 `t` 的结果调用 `w` 的 `async_return`，写进目标并返回 `Applied`，没有别的检查挡住。
- **改动**：作废旧任务的条件多问一次 `lacks`。同一个计算选 `state-only`，任务照旧留着，结果照常应用。
- **后果**：还没有答案的行保持原值，等依赖下一次变化时由新的计算重新提问。
- **验证**：同上，变体 7 个（`variants-tasks.txt`）。

## 同类普查

逐表的结论在第一条台账末尾。三组之外的都没有修：

1. 外部过程的结算标记不含宿主记录：成立，已是 OOS-50。
2. **新的，请登记**：异步计算在 `async_return` 里经 `comp_ctx` 设的计时器同样没有人存，也不报错（`src/async_computations/engine.mbt:1257` 造上下文时不带钩子）。试过，两库、native 与 js：同一个计算在 `compute` 里设的存下了，在 `async_return` 里设的没有（`probes/timer-set-in-async-return.mbt.txt`）。与迁移无关。
3. 声明的触发器换到另一个宿主记录而行 id 相同：只读了码，没有试。触发时按现行声明重查宿主行、围栏、到期列与条件，载荷可能是旧的。

## 要主 agent 定或登记的

1. **建表的条件仍有两份**，与「合成一份」的要求不同，请定。建库与迁移是同一个函数；第二份在 `find_catalog_superset_violations`（`src/migration/setup_acceptance.mbt`），只核对现有的库够不够用，比前者窄。合成一份的后果：有计算而还没有这张表的旧库，接上与建基线都会被拒绝，要先迁移一次。所以没有合。
2. **没有照先前同意的做法**：在 `ComputationContext` 里另放一个只供计时器用的字段，去掉了（`261d8e58`），因为变体表明它没有作用。守着「不多触发别的钩子方法」的是记下每次调用的钩子测试，与变体 `the hooks are asked what they need of a row`。
3. **没有引擎时不报错**：要求写「与派发相同，不得静默丢掉」。派发在没有钩子时就是不报错地不存，我按「与派发相同」做，测试的 `tsm_none` 一格守着它。若要改为报错，派发也要一起改，那一格随之翻过来。
4. HX-203 的编号。它在 HX-200 之后一行。
5. 上面普查的第 2 条。
6. 以前的迁移已经丢掉的计时器不会补上：宿主行下次更新时才重新请求。要不要写进升级说明，由主 agent 定。

## 合并与基础检查

- `merge.txt`：与 lane-b、lane-d 各自都能自动合并。三路一起合并时，`population-additions.md` 在 lane-b 与 lane-d 之间有一处冲突，与本路无关；`src/` 没有冲突。
- 三路的试合并上跑了计时器、异步任务与引擎核对 schema 的测试，native 与 js，见 `merge.txt`。迁移之后引擎核对的是新一版的 schema。
- 整包测试与 `--deny-warn` 见 `green.txt`。没有跑 `ci.sh`。

## 返工（N-186，起点 `d87df8c4`）

| 提交 | 内容 |
|---|---|
| `0992a0ff` | 红测试：内置 `Transform` 的回调设计时器，数据库里还没有计时器表 |
| `d9d6bb4f` | 补一格：同一份 schema 里一个异步计算换 id，另一个不变，两种先后各一 |
| `4c66c0bb` | 修复：建表的条件改为「声明了任一计算」 |

- **红绿**：红测试在 `d87df8c4` 上报 `no such table: _ScheduledTrigger_`，native 与 js；修复后，列与实体两种目标、两库、整体与分批都存下，与派发的相同。
- **O8**：验收者的变体现在使 `src/async_tasks_after_migration_test.mbt` 变红，native 与 js。红在「先的一个换 id」那一格，不变的 `u` 的任务被一起清掉。
- **既有测试**：没有一个因条件变宽而失败，所以没有改。`src/migration` 里断言没有这张表的一处（`v2_modular_migration_contract_wbtest.mbt:1299`）用的 schema 没有计算。
- **整包**：`src/migration` native 144 / 144，js 144 / 144。
- **台账**：第二条改准建表条件，补内置种类一格；第一条补后果一行、普查表两行，写清「一处判定」只指清理。
- **接口**：没有变化。
- 输出都在 `rework.txt`。`KeyedProjection` 与状态机的回调没有单独试；条件不再看种类。
