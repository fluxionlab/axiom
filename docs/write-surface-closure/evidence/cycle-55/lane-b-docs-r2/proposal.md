# 第 55 圈 B 路 · 升级说明的返工（N-279）

对照的旧版是 `main` = `e225a675`；新版是本分支，`src/` 等于 M4 = `3292a25a` 加接口注释。`src/`、测试、人口文件、设计文档与 `AGENTS.md` 没有改。

## 1. 改了什么

| 派发的条目 | 改在哪里 |
|---|---|
| 卡片 1、卡片 2 | `upgrade-notes.md` 第 1 节整节重写：1.1 是唯一一处写次序的地方，1.2 列每种旧数据的去处，1.3 至 1.6 是各步的做法，1.7 写试过与没有试过什么 |
| 照改三处 | 第 4 节「次数用完」、第 5.2 节末条、第 6 节「只能读与建表」 |
| 提交号 | 第 3 行改成「含本次改动的版本」 |
| OOS-31 (1)、OOS-62 | 第 11 节各一条，写后果与避免的办法 |
| schema 不可变的说法 | `README.mbt.md` 两处、`docs/agent-project-profile.md` 两处 |

卡片里旧键与新键的对照，逐行与 `src/storage/internal_state_key.mbt` 的 `older_internal_state_key` 和 `main` 各计算拼键的地方核过，相符。任务表两种次序的说法也成立；另查出是否要改名与是否要迁移是两件独立的事，见第 3 节。

## 2. 怎样试的

`bash run.sh <空目录>` 从头重跑全部：用 `main` 的模块外应用造 SQLite 库，照说明升级，再与新版本从头造、做同样操作的库逐表比较。改写旧键的函数由 `snippets.py` 从说明里取出，不是另抄的一份；说明里的调用例子也编译过。探针在 `probes/`。

| 输出 | 试了什么 | 结果 |
|---|---|---|
| `main-state.txt` | 旧版造的库里的状态、计时器 | 12 种旧前缀都有，另有应用自己取名的状态与计时器、自报 id 的 handle |
| `walk-native.txt`、`walk-js.txt` | 照 1.1 的次序走全程：改写、改名、迁移（`pp` 选 `Unchanged`，一个写坏的平均值换 `version` 重算），之后增、改、删来源，推进状态机，触发计时器，送达两个旧任务。第二个测试是不用 `MigrationEngine` 的库 | 行、派生值、任务、计时器都与新造的库相同。第一个测试里被重算的那个平均值，迁移清掉它的状态，要等下次事件才重建，所以状态少几行，值相同。第二个测试全部相同。js 与 native 的输出逐字相同 |
| `main-async.txt`、`async-decisions.txt` | 六种声明，改名与不改名，`Unchanged`、`StateOnly`、`Changed`，经 `MigrationEngine::setup` 与 `ManagedRuntime::setup` 启动 | 见第 3 节 |
| `declared-with-the-upgrade.txt` | 旧版上没有声明的 handle，升级时补上声明 | `StateOnly` 与 `Changed` 都能走通，之后的值相同；`Unchanged` 报 `InvalidApprovedDiff` |
| `computed-again.txt`、`computed-again-choices.txt` | 把派生值写坏，换 `version`，迁移 | 由数据得出的与 `Transform` 都改正；状态机由处理器交回的值改正，之后接着走；`KeyedProjection` 选 `Changed` 报 `UnrebuildableComputation`，选 `Unchanged`、`StateOnly` 可以走通 |
| `computed-again-baseline.txt` | 没有用过 `MigrationEngine` 的库，先 `create_migration_baseline` 再换 `version` | 改正 |

## 3. 几列的异步计算，留下的任务能不能送达

| 声明的列 | 改名 | `setup` | `Unchanged` / `StateOnly` | `Changed` |
|---|---|---|---|---|
| `[name, nb]` | 不用 | `ManifestMismatch` | 送达 | 任务被删，值不来 |
| `[nb, name]` | 改了 | 同上 | 送达 | 同上 |
| `[nb, name]` | 没改 | 同上 | 任务在旧表里被删（试的是 `Unchanged`） | 同上 |
| `[zz, a, bbb]` | 改了 | 同上 | 送达 | 同上 |
| `[zz, a, bbb]` | 没改 | 同上 | 任务留在旧表，送不到（试的是 `Unchanged`） | 同上 |
| `[name, code]` | 改了 | `Exact` | 不用选，送达 | |
| `[name, code]` | 没改 | `Exact` | 没有新表，每次排任务的派发都失败 | |
| `[nb, name]`，写明 `task_record_name` | 不用 | `Exact` | 不用选，送达 | |
| `[nb, name]`，`ByComputationGlobal` | 改了，新鲜度键也改写 | `ManifestMismatch` | 最新的一个送达，较早的照这种策略作废 | 任务被删 |

`ManagedRuntime::setup` 会给还没有值的行重新排任务，旧任务作废，新任务代替；旧版本每次启动也这样（`main-async.txt` 末尾）。只改表名、不改写新鲜度键时，新旧两种键各算各的「最新」，旧任务会在新任务之后仍被接受，并且不带宿主行交给 `async_return`（`renamed-only-plain`）。

## 4. 查出的问题（都不改 `src/`，请主 agent 定）

1. **目标是几列的异步计算，迁移选 `Changed` 什么都没有重算，却删掉没有应用的任务。** `src/migration/recompute_executor.mbt` 里，这种目标只调一次 `async_completion` 处理器，不带行，交回的值丢弃；迁移报成功。而差异推荐的正是 `Changed`。说明里写了不要照选。
2. **`MigrationEngine::setup` 返回 `Exact` 时不核对任务表在不在。** `[name, code]` 没有改名时，启动成功，之后每次派发报「没有这张表」。
3. **迁移清单按「先比长短再比字母」记列名**，与现在建表的次序不同，所以 schema 不变也报 `ManifestMismatch`。已在卡片 2 里，这里只确认三列的也一样。

## 5. 没有验证的

- PostgreSQL 上一步也没有走：本机的容器引擎停着。说明里写明了。
- 宿主是关系的计算；id 里有冒号的宿主行只试了改写函数给出两个候选，没有走全程。
- 单列的异步计算换 `version` 重算，由读码得出。
- 旧版上没有声明、又由事件驱动的计算，补上声明时选 `StateOnly`：试过的只是一个平均值。
- `KeyedProjection` 与实体目标的 `Custom`，给了 `event_rebuild` 处理器也做不成，取自 OOS-31 (1) 与先前验收的探针，本次没有重试。OOS-62 的条件取自先前的探针 zn1、zn2 与读码。
- 删掉 `KeyedProjection` 状态的后果取自上一次验收的探针。
