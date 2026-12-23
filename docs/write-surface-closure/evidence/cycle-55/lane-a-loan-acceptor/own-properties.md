# 我的性质与要试的格（写在读提案与台账之前）

第 55 圈 A 路验收者（四组代码修复），`claude-opus-5-6`，新起，2026-12-23。

**写之前读过的**：任务文件、账本点名的各行、M-06 返工与 A4 第一部分的两份验收、起点 `3a845e7a` 的 `src/runtime`、`src/async_computations`、`src/computations` 与它们的接口文件。没有读 `lane-a-loan/`、四条台账和修复后的代码。
**写之前已经看到的**：`git diff --stat` 的文件名；`git diff` 输出的头 2 KB（`trace_and_callbacks.mbt` 里多了一个 `lend_to`，取回调的函数返回包了一层的回调）；N-198 的摘要（含「字典或 `_ClockTick_`」一句）。第四组的名字我另从分发处列，但「字典」与 `_ClockTick_` 两项不能算完全独立。

## 第一组：`ComputationContext` 的借期

### 要成立的

- **P1.1** 上下文只在收到它的那一次回调运行期间能用。之后，凡是读写库或留下要做的事的方法都报错，不发语句。
- **P1.2** 回调结束（返回、报错、被取消）时还有操作在运行，这个事务就不能提交；在业务事务里，外层也不能提交，`Continue` 之下同样。
- **P1.3** 「不能提交」不能被应用吞掉。应用的代码有机会接住这个错误的地方，接住之后仍不能提交。
- **P1.4** 嵌套时各管各的：里层结束不关外层；里层留下的在外层还开着时也不能用；里层没有结束的操作不因外层正常返回而漏掉。
- **P1.5** 正常的用法不变：回调里并发读写、同一次派发里多次调用、重试、框架自己在回调之后应用输出、把回调交给内建计算的 handle。
- **P1.6** 每一个拿到 `ComputationContext` 的回调都在规则之内。

### 接口文件里收到它的（起点的 `.mbti`）

| 来处 | 回调 |
|---|---|
| `src/runtime`，`ComputationHandle`（应用可实现） | `resolve_target_ids`、`compute_full`、`compute_incremental`、`compute_batch_incremental`、`apply_event`，5 个 |
| `src/runtime`，`RuntimeHook`（应用可实现） | `after_propagation_before_finalize`、`on_async_scheduled`、`on_schedule_timer`，3 个 |
| `src/computations`，`ComputationCallbacks::register_*` | `dictionary_compute`、`dictionary_incremental`、`keyed_projection`、`realtime_next`、`realtime_value`、`record_state_patch`、`state_mutation`、`state_target`、`transform_data`、`transform_event`、`transform_event_property`、`transform_event_target`、`transform_property`，13 个 |
| `src/computations`，`CustomComputationHandlers` | `compute_full`、`compute_incremental`、`apply_event`、`resolve_target_ids`，4 个 |
| `src/async_computations`，`AsyncComputationDef` | `resolve_target_ids`、`compute`、`async_return`（在 `AsyncReturnContext.comp_ctx` 里），3 个 |

合计 28 个。另有一个收它的公开方法 `ScopedSequenceHandle::reserve_sequence_range_in_tx`，不是回调。

### 要试的格

- **持有者 × 时机**：上面各类各取代表；留下之后在这些时刻用——同一次派发里的下一个回调、`before_commit`、派发提交之后、业务事务里派发返回之后、下一次派发。
- **路**：派发、`setup`、业务事务、`recompute_time_dependent`、事件源、结算外部过程、到期计时器、清理任务、保留期、擦除、迁移（重算与异步造的上下文）。每条路两格：留下之后写；结束时还有操作在运行。
- **结束的方式**：返回、报错、超时取消。
- **接住错误的地方**（P1.3，我认为最可能漏的）：
  - 计算回调里 `schedule_timer` 会同步调用应用的 `on_schedule_timer`；钩子留下运行中的操作，回调用 `catch` 接住 `schedule_timer` 的错误再正常返回。
  - 应用自己的 handle 包着框架的 handle，里面的回调留下运行中的操作，外面接住错误。
  - 回调自己造一个任务，操作在回调结束时在跑，之后才写成。

## 第二组：`async_return` 里设的计时器

- **P2.1** 与派发里设的一致：到期触发，带 `name`、`payload`、`generation_fence`，可取消、可改期。
- **P2.2** 事务回滚（`async_return` 报错、之后的钩子报错）时不留下；可重试的冲突重来一次之后只有一份。
- **P2.3** 被跳过的任务（过期、孤儿、未成功）不设。
- **P2.4** 每个控制器的钩子都收到，与登记的先后无关。
- **同类**：起点上造上下文而不给钩子的地方，`ComputationContext::new` 的非测试调用共 5 处：`controller.mbt:1564` 与 `scheduler.mbt:1675`（给了）、`engine.mbt:1254`（本组）、`scoped_sequence.mbt:2348`、`:2410`、`recompute_executor.mbt:4069`（要核对会不会走到应用的 `schedule_timer`）。

## 第三组：清理没有准入的定义

- **P3.1** 清理里每一个被用到的条目，都是这一次调用准入过的那一个；此外的定义 0 条语句。
- **时机**：准入与遍历之间（`capabilities()`）；循环之中（`on_tasks_deleted`、下游的计算、`before_commit`、`after_commit`、驱动开事务）。
- **P3.2** 中途登记合法的定义，这一次不清理，下一次照常清理；不合法的，下一次整个被拒绝。
- **同类**：引擎里先对一组条目准入、隔着应用的代码再遍历活数组的地方：`attach`、`on_setup`、`on_mutations_propagated`、`entry_on`。

## 第四组：任务表名与记录的逻辑名相同

- **P4.1** 从分发处列的名字。清理发出的事件以任务表名为 `record_name`。读它的地方：
  - `Scheduler::route_event`：按记录名、`记录名.列名` 找订阅者；`_InteractionEvent_` 与 `_RealDictionary_` 另走一支。订阅的键从依赖串来，前缀 `global:`、`dict:`、`entity:`、`relation:`、`property:` 去掉后按第一个点分开，所以字典名也会成为记录名。
  - 引擎自己的 `on_mutations_propagated`（宿主记录名）；`before_commit` 的钩子（发件箱的 `source_record`、计时触发的宿主、外部过程的宿主）；提交后的副作用按 `record_name`；审计；擦除按记录计划。
  - `_ClockTick_`。
- **因此要拒绝的名字**：实体、过滤实体、合并实体、关系（连接表、外键、对称）、过滤关系、合并关系、字典、`_ClockTick_`；框架表与实体表原来就按物理名拒绝。
- **要单独试的**：
  - 带点的名字。事件的键是 `记录名.列名`，订阅的键是 `记录名.` 加监听的字段；字段若能带点（经关系取的列），任务表名 `Order.customer` 与列 `status` 就会撞上。
  - 只差大小写、只差第 63 字节之后的名字：分发按原样比较，这样的名字拒绝不拒绝都要有理由。
  - 没有在 schema 里声明、只出现在自定义计算依赖里的名字。
- **P4.2** 不多拒绝：以任务表名为来源的计算照常编译、照常收到清理事件；默认名字不受影响。
- **P4.3** 时机与错误同物理名相撞一致：`attach` 前、`setup`、每条用任务表的路，迁移一侧同样，都在任何语句之前。
