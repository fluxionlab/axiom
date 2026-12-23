# 第 55 圈 B 路第三步：验收者自己的裁定

写在读工作者的 diff、`population.md` 顶端文字与 `evidence/cycle-55/lane-b-t3/` 之前。

- 读的提交：人口与账本取 `752e3694`；设计取任务分支 `claude/charming-noyce-71b73c`（含 N-263 至 N-265）；代码是 M4 = `3292a25a`，`git diff 3292a25a 8a62466c -- src` 为空。
- 不独立的地方：派发要求读账本 N-265，它写着「没有应当关闭的行」「5 个判断」、`ensure_group_host_by_key` 经内建 handle 到得了、TR-072 比 TR-071 少一项宿主检查。这四点我先看到了，下面各条仍从源码自己追。

## HX-066 至 HX-070（`ComputationHandle` 的五个方法）

归类：由声明驱动的框架写。处置：不关闭。裁定步：M-04 末。五行一个判断。

依据必须写到：
1. 五个都是开放 trait 的方法，内核把 `ComputationContext` 交给实现方；`compute_batch_incremental` 有缺省实现（交回 `false`，不用上下文），其余没有。
2. 上下文经 `PinnedHandle::lend` 借出（`protocol.mbt:1998`–`:2005`，五处 `:2056`、`:2063`、`:2076`、`:2088`、`:2101`），回调结束即收回。属主由调度器取 `ComputationOwner::of_handle`（`scheduler.mbt:1703`、`:1938`、`:2063`），迁移同（`recompute_executor.mbt:4085`、`keyset_batch.mbt:1593`、`:1690`）；异步送达不经这五个方法。
3. 目标由谁定：工厂交回的要与绑定声明的相同；例外是 `RecordStateMachine` 的绑定，可以报声明的属主列（绑定的列加 spec 的 `all_owned_properties`）里的一组（`protocol.mbt:1928`–`:1950`、`state_machine_target`）。`register_declared_handle` 的钉成绑定的目标（`:2203`、`:2212`）。直接登记的两个入口带能力。id 都是绑定的 id。
4. 能写什么：不带能力的十二个写方法（建、改、按键建或改、删实体行；建、改、删连接；一列；数值增量；两种 CAS；字典项）加内部状态的 CAS、加一、上锁（PostgreSQL 上可插占位行）与 `schedule_timer`；每个先问规则。许可的对象按目标分。
5. 转一道：把上下文交给内建 handle 的公开方法，内建 handle 铸造能力调 `ensure_group_host_by_key`（`agg_common.mbt:2268`、`:2328`）与 `set_internal_state`（`:2928`）；借出（`trace_and_callbacks.mbt:760`、`handle.mbt:301`）不增加能力；仍以上下文自己的属主问规则。`advance_external_process_fence` 经外部过程引擎的公开方法也调得到，但 `allow_external_process_fence` 在 `with_owner_scope` 与 `ComputationContext::new` 里都是假，被拒。`TR-070` 收上下文、不带能力，写序列计数器，也以属主问规则。
6. 计时器：`schedule_timer` 把请求交给各个 `RuntimeHook::on_schedule_timer`（HX-077），定时触发引擎写 `_ScheduledTrigger_`；应用自己的钩子在那里拿到事务连接，归 HX-077。
7. 五个方法不同的事实：`resolve_target_ids` 内核只在目标是 `Property` 或 `Properties` 时调（`scheduler.mbt:1309`–`:1312`），交回的 id 选哪些宿主行；`compute_full` 另由迁移调；`compute_batch_incremental` 只在一处调（`:2185`），交回真时逐个通知异步钩子作废任务；`apply_event` 只给 `EventBased`；交回的 `ComputationOutput` 由内核写，归 OV-001 至 OV-006。
8. 计算族四样：P1 的写声明、属主的绑定、P2 覆盖的请求种类（EntityRows、RelationLinks、RecordColumns、GroupHost、GlobalValue、InternalState、Timer 都有拒绝与接受）、生命周期后果引附录 F：S2 的 `insert_entity_row_in_tx`、`insert_relation_link_in_tx`、`upsert_entity_row_by_key_in_tx`、`ensure_entity_row_by_key_in_tx`，与 SW-003、SW-006、SW-009、SW-013、SW-015、SW-027、SW-029、SW-032、SW-034、SW-036、SW-039。
9. 声明编译之后可改：OOS-09。不带前提。

## HX-076（`RuntimeHook::on_async_scheduled`）

归类：由声明驱动的框架写。处置：不关闭。一个判断。与上一组不同之处，依据必须写到：
- 参数只有上下文、id、目标的副本、宿主 id、载荷的副本，没有事务连接（对照 HX-077、HX-064）。
- 调用在 `tell_async_scheduled`（`scheduler.mbt:1526` 起）一处，它有两个调用方：`AsyncScheduled` 输出（`:1566`）与 `IncrementalPlan::Async`（`:2220`）。迁移不调。
- 属主是交回这个输出或计划的计算，不是钩子；所以钩子能写的是那个计算的目标、内部状态与计时器。钩子由应用用 `register_hook` 登记，不经声明；写哪里仍由绑定定。计算不必是声明了 `async_config` 的。
- 内核自己的三个实现都是空的。钩子写的事件由调用方取走再传播（`:1567`、`:2227`）。
- 不能推进围栏。生命周期后果同上一组。

## TR-072（`reserve_sequence_range`）

归类：由声明驱动的框架写。处置：不关闭。一个判断。设计点名：D-19 (d)「区间预留」，N-46，P-1 保留。
- 写两处，都在 `allocate_steps_in_tx_for_spec`（`scoped_sequence.mbt:2103`）：首次播种（`:2161`，SW-003）与加步长（`:2174`，SW-009）；`_RealDictionary_` 里这条序列、这个范围的一行，没有别的对象。
- 属主：`owner_of_declared_sequence`（`:2405`）取自控制器的 schema，规格不等即在开事务之前抛错；写之前再比一次（`:2110`）。
- 存储、事务都是控制器自己的（`controller.storage`、`run_in_retryable_framework_transaction`），调用方给的只有规格、范围键与个数。
- 与 TR-071 的不同：没有 `ensure_non_reenterable_host` 一步（OOS-67）；不收存储与 driver。事务里不跑 `before_commit`。
- P2：`InternalState`。

## AD-009（`execute_compute_outcome_in_tx`）

归类：由声明驱动的框架写。处置：不关闭。一个判断。
- `def.id` 只到四处：两次 `apply_return_result_in_tx` 的第一个参数、`Resolved` 分支里的一次、`lend_to_definition`。前者只进 `output_write_error` 的报错；后者进借期的名字与 `lift_async_callback_error` 的报错。不进表名、列名、行选择、状态键。
- 写到哪里由 `def.target` 与上下文的属主定：写实体行与连接都经 `delete_owned_entity`、`create_owned_entity`、`delete_owned_relation`、`create_owned_relation`；属主与 `def.target` 不同时被规则拒。`Value` 交调度器按钉住的目标写。`Async` 只编成载荷，任务行由钩子按绑定推出的表名写（TR-009）；信封里没有 id。
- `Resolved` 把上下文借给应用的 `async_return`（交出位置另成行）。
- `attach` 把 `def.id` 换成声明的 id；应用自己造的 `AsyncComputationHandle` 由工厂交回时 `def.id` 可以是任意字符串，仍只进报错。报错的文字可能被别的入口存下（定时触发排空的 `last_error`）：id 可以出现在内容里，不定写到哪里。
- 生命周期后果：SW-027、SW-029、S2 `insert_entity_row_in_tx`、`insert_relation_link_in_tx`。P2：EntityRows、RelationLinks。

## HX-056、HX-057

- HX-057：恰删「被写的是 `_ScheduledTrigger_` 中正在排空的那一行，」；补 `now_ms` 只读 `current_ms`（`post_commit.mbt:248`–`:250`，属实）。
- HX-056：把「按 1 节 (viii) 的归类口径」改为直接引设计契约 1 C 类「只交出句柄」一条；其余不动。
- 两行合计一个判断，归类、处置不变。

判断合计：HX-066 至 HX-070 一个，HX-076 一个，TR-072 一个，AD-009 一个，两行改字一个，共 5 个。
