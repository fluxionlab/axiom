# 照升级说明第 1 节走一遍

写在读工作者的提案与探针之前。说明的版本是 `94b9d261`，旧版本是 `main` = `e225a675`。全部在 SQLite 上，native；第 1 段的三个库在 js 上也走了一遍。

## 怎样走的

模块之外有一个应用，源码两个版本共用（`probes/app.mbt.txt`）。`main` 的那个造库并做一串操作，交验版本的那个照说明升级，再增、改、删几行，步进状态机，推时钟触发计时器，送达异步任务。另用交验版本从空库做同样的操作，逐行比较。说明里的改写函数、两句查询与示例由脚本原样抽出来编译，没有改一个字。

应用里有：八种聚合（列上与全局）、状态机（列上与全局）、`RealTime`（列上与全局）、两个来源的 `KeyedProjection`、由数据与由事件的 `Transform`、两列范围的序列、几列与单列的异步计算，以及一个在 `main` 上只用 `register_computation` 登记、schema 没有声明、自己存状态又自己设计时器的计算 `visits`。

三个库：`plain`（用 `MigrationEngine`）、`noengine`（不用）、`colon`（用，宿主行的 id 里有冒号）。

## 走得通的

- 次序没有矛盾。改写函数第一次交回定不下来的键，库没有改动；定完再跑交回空；再重跑一遍也是空，没有副作用。两句查询都没有结果。
- 改写到一半失败（新键已被占用），整体回滚，57 行旧状态与 5 个旧计时器都还在；去掉占用再跑就成功。
- 升级后与新造的库逐行相同，只有两处不同（`probes/walk-compare.txt`）：`visits`（下一段），以及 `noengine` 多出几行 `skipped` 任务，与 1.4 节末尾说的一致。
- 任务表：`[nb, area]` 改名并选 `Unchanged`，任务照常送达；`StateOnly` 任务也留着；`Changed` 删掉任务，处理器只调一次、不带行、什么都没写。不改名时，清单里记的那张旧表的任务被删掉。`[name, code]` 不改名，`setup` 返回 `Exact`，之后的派发都报没有这张表。
- `ByComputationGlobal` 的 `UPDATE` 可用。两种做法之后任务都还在；没有走到送达。
- 1.6 节：先把值改错，再换 `version`，选 `Changed`。聚合、全局聚合、`RealTime`、由数据的 `Transform`、单列异步都改对了；状态机上处理器交回 `None` 的行不动。没有用过迁移引擎的库，先 `create_migration_baseline` 再迁移，也成立。`KeyedProjection` 报 `UnrebuildableComputation`，库不变。
- 第 11 节：投影换 `version` 选 `Unchanged` 或 `StateOnly`，已有的行不变，此后按新写法算。表重建后手工加的列消失，差异里一字不提。

## 走不通或结果不对的

### A. 旧版本上没有声明、现在补上声明的计算（1.5 节表第二行）

说明叫我选 `StateOnly`，说这样「沿用已有的值与改写过的状态」。照做的结果（`probes/undeclared.txt`）：

| 目标与种类 | 照差异列出的批准，选 `StateOnly` | 自己把接管策略改成 `takeover-preserve-existing`，选 `StateOnly` |
|---|---|---|
| 一列，状态机 | 报错 | 成立 |
| 一列，自己存状态 | 报错 | **迁移成功，第 4 步改写好的状态被删掉**，此后从头计 |
| 一列或几列，异步 | 报错 | 成立，任务也留着 |
| 全局值，自己存状态 | **迁移成功，状态被删掉**：计数 2 之后得 1，应为 3 | 没有这一项 |
| 实体 | 报错 | 不能用于实体 |

- 报的错是 `Computation takeover requires an approved 'changed' computation decision`。差异里另有一项 `ComputationTakeover`，说明没有提。这句话把人引向 `Changed`；状态机照着选了之后，列被清空，状态也没了。
- 目标是实体的，选 `Changed` 报 `UnrebuildableComputation`。两条路都不通，这个库升不上去。
- 状态被删没有任何提示。
- 不用 `MigrationEngine` 的库没有这个问题。
- 试出来的一条通路：差异里只有这一类时，不迁移，用新 schema 调一次 `create_migration_baseline`。上面五种的值、状态、任务都留着，之后也对。它会先核对库里的表与列，但不改表。

### B. 差异里列出的行删除不能照批

由数据的 `Transform` 换 `version` 选 `Changed`（1.6 节第一行），差异里列出一项 `DestructiveScope`，是它现有的全部行。照列出的批准，迁移报 `DestructiveComputedOutput`，「approves deletions that will not execute」；不交这一项才成功（`probes/recompute.txt`）。说明没有提。

### C. 两个同名的序列

第 7 节说同名的两个 `ScopedSequence` 现在被拒绝，要改一个的名字。`main` 上它们共用一个计数器。改了名的那个，旧计数器不归它，从 1 重新起号（`probes/others.txt`：已发过 2 与 4，下一个得 1，再下一个就会与 2 重复）。1.2 节的表没有它的去处。把计数器那一行在新名字的键下复制一份，就接着往下发。

## 要猜的

1. 1.5 节第一行「`AsyncCompletionHandler` 不必给」：选 `Unchanged` 时给了，迁移报 `Async completion handler decision does not match a required review item`。应当说「不要给」。`StateOnly` 时的 `EventRebuildHandler` 一样。
2. 1.3 节「看哪一个宿主行真的存在」：交回的是编码过的新键，看不出宿主是哪一个。读源码才找到 `@storage.decode_internal_state_key` 与 `ComputationTimer::from_key`。宿主 id 都带冒号的 `colon` 库里，62 行有 22 行要这样定，不写程序定不了。
3. 同一句说「多于一个的，是 id 里的冒号造成的」，容易读成只指宿主行。计算的 id 也会：`clock` 与 `clock:all` 使四个键各有两个候选。
4. 1.6 节几列的异步「经交互改一次来源行」：写回原来的值不会排任务，值要真的变。
5. 1.6 节 `KeyedProjection` 只说重算不了，没有说错了的行怎么办。试过：经交互把一个来源行的值改成另一个，它对应的投影行就改对了，丢了的行也补上；写回原值没有用。
