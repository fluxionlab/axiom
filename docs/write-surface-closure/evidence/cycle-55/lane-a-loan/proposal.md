# 第 55 圈 A 路：计算上下文的借期，与任务表的三处

起点 `3a845e7a`。派发的两组之外，后加两组（N-190、N-191）。人口行的内容只写在 `derive-changes.txt`。

## 1. 提交

| 组 | 红 | 修复 | 台账（`docs/escaped-defects/2026-12-23-…`） |
|---|---|---|---|
| 一，`ComputationContext` 的借期 | `c2cd5c94` | `0631731a` | `computation-context-outlives-its-callback` |
| 二，`async_return` 里设的计时器 | `46d624a0` | `fe10764b` | `timer-set-in-async-return-is-lost` |
| 三，清理没有准入的定义 | `59819f3a` | `0a3efcc5` | `cleanup-acts-on-a-definition-it-did-not-admit` |
| 四，任务表的名字 | `0c1529e9` | `e0e917a9` | `task-table-named-as-a-record` |

`af03a459` 给第一组补测试：主体擦除的传播，与它之后的钩子。红绿、变体与整包的输出在 `tests/`。

## 2. 做法

**第一组。** 回调拿到的是一份副本，期限与计数用 `Loan`；框架留着没有借出的那一份。

| 造上下文的地方（`e0e917a9`） | 借给谁，在哪里借 |
|---|---|
| `src/runtime/scheduler.mbt:1691`、`:1865`，每个计算另取一份 | 每个 handle 的五个方法：`PinnedHandle::lend`。内建计算再把它借给应用的回调：`lend_to`（`src/computations/trace_and_callbacks.mbt:755`）；异步定义的函数：`lend_to_definition`（`src/async_computations/handle.mbt:293`）；`on_async_scheduled`：`scheduler.mbt:1527`；`on_schedule_timer`：`protocol.mbt:593` |
| `src/runtime/controller.mbt:1762`、`:3140` | 第一阶段的钩子，每次调用借一次：`ask_phase1_hooks` |
| `src/async_computations/engine.mbt`，投递 | `async_return`：`lend_to_definition` |
| `src/migration/recompute_executor.mbt:4069`、`:4077`，`keyset_batch.mbt:1582`、`:1678` | 用的是同一种 `PinnedHandle` |
| `src/computations/scoped_sequence.mbt:2348`、`:2410` | 不交给应用 |

- 借到的再借出去时，里面一份随外面一份关闭，里面的操作也算外面的。内建计算把上下文转给应用的回调就是这样：应用留下的那一份在它自己的回调结束时就关，不等整个计算结束。
- 应用自己写的 handle 只有外面一层，期限是它的一次方法调用。
- 回调结束时还有操作在运行：派发失败并回滚。在业务事务里，不论 `Abort` 还是 `Continue`，事务都不能提交。
  - 有测试的路径：单独派发、业务事务、主体擦除、第一阶段的钩子、`async_return` 的投递。
  - 只读过码的：结算外部过程、到期的计时器、清理任务、保留期、迁移。它们收到这个错就向外抛，事务回滚；`src/async_computations` 与 `src/runtime` 里，回滚到保存点再继续的只有业务事务。
- 收到上下文的应用回调由接口文件列出，28 个，每一个都有去掉借期就变红的变体（`tests/receivers.py`）。
- 不碰数据库的方法与 `now_ms` 结束之后仍可用。

**第二组。** 投递异步结果改用 `Controller::rebuild_context`。它原来只给迁移用，名字没有改，说明写宽了。同步短路的一路本来就用派发的上下文，测试把两路放在一起断言。

**第三组。** 准入与遍历用同一份副本。两个时机里只有 `capabilities()` 一个在旧代码上失败；`on_tasks_deleted` 里登记的，旧代码也不会清理。另试了建表与宿主被删两个时机，旧代码上也成立。逐处的结论在台账的普查表。

**第四组。** 改准入，不改事件。两种改法的影响：

| | 改准入（已做） | 改事件 |
|---|---|---|
| 挡住什么 | 重名本身，所有按名字认事件的地方 | 只有改到的那几处；`before_commit` 等钩子照样按名字认 |
| 失去什么 | 起了重名的 schema 被拒绝 | 以任务表名为数据来源的计算收不到清理的事件，现有测试 `async_cleanup_test.mbt` 就有一个 |

拒绝的名字：实体、关系（含视图、合并的与它们的输入）、字典、`_ClockTick_`。前两类里除 `Pet`（以表名存，原来就拒绝）外，测试里的每一种在旧代码上都算错计数。字典名只使依赖它的计算多被叫一次；`_ClockTick_` 在旧代码上没有查出后果，仍一并拒绝。名字分大小写地比，因为事件是这样认的。

迁移只对新 schema 声明的任务表比这一条。上一份清单里的不比，否则已经有这种表的库再也迁不走。

## 3. 改动过的声明（`3a845e7a` 到 `e0e917a9`）

公开：

- 新增 `ComputationContext::lend`、`task_table_event_name_collision`，都收 `@kernel.Cap`。
- `Scheduler::propagate_with_async_hooks`（收 `@kernel.Cap`）多一个可选参数 `left_running?`。
- `ComputationContext` 的 29 个异步方法：签名不变，多了一种抛错。
- `AsyncComputationEngine::cleanup_async_tasks`、`attach`、`handle_async_return`，`Controller::rebuild_context`：签名不变。
- 开放 trait 的方法签名都没有动。

私有：

- `src/runtime/loan.mbt`：`Loan` 多了 `what`、`name`、`within`、`left_running`；`close` 与 `require_nothing_running` 合为 `lasts_for`。
- `src/runtime/protocol.mbt`：`ComputationContext` 的私有字段 `loan`、`left_running`；`enter`、`leave`；`with_full_old_record_entities`、`for_runtime_hook`、`with_owner_scope`；`PinnedHandle::lend` 与它的五个方法。
- `src/runtime/scheduler.mbt`：`tell_async_scheduled`（新）；`src/runtime/controller.mbt`：`ask_phase1_hooks`（新）、`run_phase1_hooks_and_propagate_once`、执行动作的一段；`src/runtime/compliance.mbt`：`erase_subject_in_tx`。后几处只为把 `left_running` 传下去。
- `src/computations/trace_and_callbacks.mbt`：`lend_to`（新），取回调的 14 个 `get_*`。
- `src/async_computations`：`lend_to_definition`、`other_event_names`（新）；`DeclaredTables`、`controller_tables`、`collision_refusal`、`admit_all`。
- `src/migration/ddl_executor.mbt`：`require_distinct_async_task_tables`。

## 4. 检查

- `src/runtime` 158、`src/computations` 184、`src/async_computations` 94、`src/migration` 144，native 与 js，在 `e0e917a9` 上全过（`tests/runs.txt`）。第四组收紧了名字，所以另跑了根包：479，两个目标都过。
- 第四组改动之前跑过一次整包，`src/migration` 有两个失败，都是连不上 PostgreSQL（超时）；上面的计数取自之后重跑的一次。
- 两个目标上 `moon check --deny-warn` 通过。没有跑 `ci.sh`。
- 与任务分支 `2d0a788f` 试合过一次（在临时克隆里，没有留下）：`moon check --deny-warn` 两个目标通过，新增测试文件各登记一行，HX-205、HX-206 没有被占用；没有跑测试。冲突只在 `population.md`，起因是起点之前 B 路返工 M-06 的提交，本次没有改那个文件。

## 5. 请主 agent 登记或定

1. **升级说明**：
   - 留下的 `ComputationContext` 过期限就报错；回调结束时还有操作在运行，派发失败，业务事务不能提交；
   - 在 `async_return` 里设的计时器现在会触发，从前的投递丢掉的不会补上；
   - 任务表的名字不能是记录、字典的名字。已经这样写的，换名字并迁移；以前算错的派生值要换版本重算（这一句是读码，没有试）。
2. **钩子收到的事务连接 `tx`** 不在借期之内，结束之后仍能执行语句，属 OOS-03。
3. **没有做的**：任务表名与记录名重名，没有在 `Schema::compile` 时拒绝，与物理表名相撞的一样，都在挂接时才报。要不要提前，属另一件事。
4. 四条台账都没有开 issue；同机制重复出现，去向按原先的安排写进 PR 描述。
