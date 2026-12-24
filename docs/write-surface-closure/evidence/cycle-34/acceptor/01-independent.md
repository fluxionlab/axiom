# 第 34 圈验收者：独立裁定（M-03 第 (4) 步 B 批）

写于读提案、步提交说明与工作者证据之前，单独提交。

## 0. 读入步骤所用的提交号（设计契约 1 C 类「验收者的读入步骤」）

1. 取提交号，只用输出提交号的命令：
   - `P=$(git log --format=%h -n1 -- docs/write-surface-closure/evidence/cycle-34/proposal.md)` → `36bbcc8`；
   - `Q=$(git log --format=%h -n1 $P -- docs/write-surface-closure/write-surface-closure-acceptance.md)` → `ae5eefa`；
   - `git log --format=%h $Q..$P^ -- docs/write-surface-closure/population.md` → `9043118`。
   - 另用 `git diff --name-only <c>^ <c>` 逐提交列文件（不显示标题与正文）：`9043118`、`b315bd0`、`e431114` 是步提交（只改 `evidence/cycle-34/`、`evidence/cycle-6/derive/`、`population.md`、`population-additions.md`），第一个步提交的父提交是 `2997531`；`36bbcc8` 只改 `retro.md` 与 `evidence/cycle-34/proposal.md`；`2b8ecc9` 只改 `retro.md`（派发记录）。
2. 判据：工作树里的验收记录与 `P^`（`e431114`）上的逐字相同（`git diff --quiet 36bbcc8^ HEAD -- <验收记录>`）。运行记录从 `e431114` 读，读到第 2711 行「派发 · 主 agent · M-03 第 (4) 步 B 批」为止。工作树里的 `retro.md` 与 `proposal.md` 未打开。
3. 事实：无归类视图 `regen.sh e431114 <目录>` 生成，只打开 `view.md`；已锁定行与附录 H 读 `2997531` 的 `population.md`；源码读 `e431114` 的 `src/`，它与 `49bba66` 相同（`git diff --quiet 49bba66 e431114 -- src README.mbt.md`），也与 `2997531`、`HEAD` 相同。
4. 本文件提交之后才读提案、步提交与工作者的证据。

**偏离（如实记下）。** 取提交号之前，我用读文件工具读了工作树里的验收记录全文（为了读判据）。验收记录末尾仍是第 32 圈的工作者提案段（上一圈遗留，按 P-21 本圈起不再保留），不是本圈的提案；本圈的 `proposal.md` 未打开。所以本圈结构条件的目的——独立裁定前不读到本圈工作者的材料——没有受影响。

## 1. 十二行重裁（N-43）

在 `2997531` 的 `src/`（= `49bba66`）上。所有位置取自该提交。

| 行 | 符号 | 独立裁定 | 依据要点 |
|---|---|---|---|
| HX-002 | `AsyncCleanupHookContext.tx` | 范围外并已登记（OOS-03） | 字段填的是 `cleanup_async_tasks` 为每张任务表开的框架可重试事务（`src/async_computations/engine.mbt:1269` 起 `run_in_retryable_framework_transaction`，`:1122`–`:1130` 构造上下文，`:1131` 交给调用方回调 `on_tasks_deleted`）。持有事务连接可执行原始 SQL，属 P-4 (c) 回调参数里的事务连接，OOS-03。「只交出事务连接或 driver 的行」不带前提。 |
| HX-042 | `with_isolated_pg_db` | 范围外并已登记（OOS-05） | `src/driver/pg_common.mbt:461` 起：从环境取测试库基址，建 `axiom_test_` 前缀的新库，`PostgresDriver::open` 开新 driver 交给回调，结束删库。交出的 driver 由本函数替调用方新开，没有内核对象持有。 |
| HX-044 | `PostgresDriver::open` | 范围外并已登记（OOS-05） | 按调用方的 URL 新开连接池（`src/driver/pg_native.mbt:524`、`pg_js.mbt:652`）。 |
| HX-045 | `SqliteDriver::open` | 范围外并已登记（OOS-05） | 按调用方的路径开库（`src/driver/sqlite_native.mbt:162`、`sqlite_js.mbt:307`）。 |
| HX-046 | `SqliteDriver::open_memory` | 范围外并已登记（OOS-05） | 新开内存库（`sqlite_native.mbt:156`、`sqlite_js.mbt:301`）。 |
| HX-047 | `DatabaseDriver::begin_transaction` | 范围外并已登记（OOS-05） | 开放 trait 方法（`src/driver/traits.mbt:30`），持有 driver 的一方在其上开事务；持有者本可直接 `execute`（`:29`）。内核持有的 driver 的交出位置在 `49bba66` 上都已加闸（`Controller::driver`、`read_replica_driver` 带 `@kernel.Cap`）或属 OOS-03（钩子参数）。 |
| HX-048 | `DatabaseDriver::commit` | 范围外并已登记（OOS-05） | 开放 trait 方法参数交出事务连接，收到的是 driver 实现方本身（`traits.mbt:31`），参数不给它更多能力。 |
| HX-049 | `DatabaseDriver::rollback` | 范围外并已登记（OOS-05） | 同 HX-048（`traits.mbt:32`）。 |
| HX-050 | `FaultInjectingDriver::inner` | 范围外并已登记（OOS-05） | `src/migration/fault_injector.mbt:473`–`:477` 返回私有字段 `inner`（`:381`），只在 `wrap` 里由调用方给的 driver 赋值；非测试代码不调用 `wrap`（`git grep -n 'FaultInjectingDriver::wrap(' 49bba66 -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` 只有定义行 `:394`）。 |
| HX-051 | `FaultInjectingDriver::wrap` | 范围外并已登记（OOS-05） | `:394`–`:421` 用调用方的 driver 构造包装，交出的能力即调用方自己的 driver 的能力。 |
| HX-124 | `Controller::set_read_replica_driver` | 范围外并已登记（OOS-13） | 改绑点 `src/runtime/controller.mbt:1150`；字段 `read_replica_driver`（`:1064`）在构造与本方法之外只在 `:3891` 被读，交给只读派发 `execute_readonly_get_dispatch`（`:3906`），`ReadExecutor` 的 `Driver` 分支只调 `ERStorage` 读方法（`src/runtime/read_query.mbt:23`–`:293`）。访问器 `read_replica_driver()` 已加闸（`:1155`–`:1159`）。D-17 (ii)。 |
| SN-007 | `ERStorage::setup` | 由声明驱动的框架写 | `src/storage/er_storage.mbt:527`–`:618`：按 `table_map` 建表、延迟外键、索引与约束、连接表；框架表 `_RealDictionary_`、`_DispatchIdempotency_`；PG 上建序列并按已有最大 id `setval`；SQLite 只读最大 id。所写对象（表、索引、约束、序列）由 schema 的表映射静态确定，调用方只给 driver 与一个是否忽略不支持索引方法的开关；不写任何记录行。函数体与 `0a81e35` 逐字相同。 |

十二行都在 driver 包与 `0a81e35` 之间的唯一变化（`src/driver/moon.pkg` 与 `.mbti` 主导入 `internal/kernel`）之后仍成立：`internal/kernel` 的公开面只有 `Cap` 与 `Cap::mint()`，driver 包仍看不到 `storage`、`runtime` 的值。`49bba66` 上不带 `@kernel.Cap` 而交出 driver 或事务连接的 `.mbti` 行（`driver` 包之外）只有 `AsyncCleanupHookContext.tx`（HX-002）与 `FaultInjectingDriver::inner`（HX-050），其余是入参。

## 2. HX-057 `Controller::register_post_commit`

按契约 1 C 类「交出对象剩下的写分属两类以上」，T = `PostCommitContext`。剩下的写：TR-142 交互之内的写，TR-143、TR-144 由声明驱动的框架写——两类。

- **条件 1（交出位置）。** `grep -n PostCommitContext src/pkg.generated.mbti src/*/pkg.generated.mbti src/internal/*/pkg.generated.mbti`：交出位置只有 `src/runtime/pkg.generated.mbti:423` 的回调参数；根门面 `src/pkg.generated.mbti:845` 是类型重导出；`:626`–`:646` 是类型本身、它的方法与 `impl RecordReader`。没有返回值、公开字段或开放 trait 方法参数位置。成立。
- **条件 2（方法与字段）。** 12 个公开方法：`dispatch`、`dispatch_event_source`、`erase_subject` 是 TR-142–TR-144；其余 9 个（`aggregate`、`count`、`find_one`、`find_page`、`find_records`、`find_relations`、`get_global_value`、`hydrate_lookups`、`now_ms`）方法体只调 `ERStorage` 的读方法与 `ReadExecutor::Driver(...).hydrate_lookups`（`src/runtime/post_commit.mbt:246`–`:369`），不到达汇点集（`find_page` 的 `SET LOCAL` 是 D-18 的非写，不在汇点集）；派生调用边里 `PostCommitContext` 只以这三个方法出现。公开字段 `interaction_name`、`event_id`、`interaction_ctx`、`mutations`、`after_dispatch_context` 的类型都不在派生的 50 个句柄类型里。读同一对象的内核代码：
  - `interaction_name`、`event_id` 是不可变的字符串。
  - `interaction_ctx`：`Controller::dispatch` 传入 `redacted_ctx`，没有密钥时就是调用方的对象（`src/runtime/compliance.mbt:351`–`:353`）。回调之后内核不再读它；内核自己的两处派发（`src/async_computations/scheduled_trigger.mbt:3502`、`:3585`）在派发之后也不再用所建的上下文。情形一：内核不据以写入。
  - `mutations`：与 `DispatchResult.mutations` 是同一个数组（`src/runtime/controller.mbt:4063`–`:4098`；业务事务 `business_transaction.mbt:1860`–`:1872`）。回调之后内核读它的位置：`run_record_mutation_side_effects`（交给的 `SideEffectContext` 只有读方法，`src/runtime/pkg.generated.mbti:728`–`:741`），`RuntimeHook::after_commit`（非测试实现只有三个引擎，方法体都是空的：`outbox.mbt:2359`、`scheduled_trigger.mbt:1403`、`external_process.mbt:1550`），以及到期排空的 Path B（`scheduled_trigger.mbt:3505`–`:3560`：`inspect_target_interaction_host_reschedule` 求改期时刻，`confirm_trigger_rescheduled_pending` 只是 `SELECT`，确认之后返回 `Rescheduled` 并跳过其后的阶段）。Path B 只在排空这一已成行入口静态确定的几种写之间选一种。情形二，属 OOS-20 的同一条路径（OOS-20 已写「res.mutations 同样被 Path B 读取」）。
  - `after_dispatch_context`：与 `DispatchResult.after_dispatch_context` 是同一个对象；排空 Path A 读保留键并改期正在处理的 `_ScheduledTrigger_` 行（`scheduled_trigger.mbt:3511`–`:3532`、`controller.mbt:440`–`:456`）。写集由声明静态确定，回调只给时间并选「改期」。情形二，OOS-20（复评 c32 探针 05）。
  - 条件 2 成立，两条情形二的路径已登记为 OOS-20，是否属缺陷未定。
- **条件 3。** TR-142、TR-143、TR-144 在 `2997531` 的附录 H 为「不再裁定」；依据写明唯一构造点 `src/runtime/post_commit.mbt:687` 与私有字段 `driver`、`storage`、`controller`（TR-142、TR-143 直写，TR-144 引「接收者同 TR-143」）。成立。
- **结论：非人口成员，处置「不适用」。** `PostCommitContext` 按 D-05 同形从句柄基础集排除；M-07 第 (2) 步的排除名单加入它。裁定步取三行中最晚的，三行都已锁定。

## 3. 判断数（我的计法）

十二行：HX-044、HX-045、HX-046 可作孪生（只差打开的位置）；HX-048、HX-049 孪生；HX-050、HX-051 各自；其余各 1。下界约 9–10 个，加 HX-057 的 1–2 个，不超过 20。以工作者第 6 节的划分为准，提交后核对。
