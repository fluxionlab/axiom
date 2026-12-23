# 升级说明：写入只经声明

写给使用 axiom 的应用开发者。从 `e225a675` 升到 `3292a25a`，公开接口与行为有下面这些变化，各节按紧要程度排列。

一句话：应用不能再直接写库。基础事实经交互处理器或事件源写入，计算只能写 schema 里声明给它的目标。读的方法没有变。

带 `@kernel.Cap` 参数的函数，应用调用不到：这个类型在 axiom 的内部包里，模块之外造不出它的值。

## 1. 先做：停旧版本，处理库里已有的数据

库里保存的几种内部格式变了，**没有随附升级工具**。顺序是：停掉全部旧版本进程，备份，处理下面三类数据，再启动新版本。新版本在一个控制器里查过一次没有旧数据之后就不再查；此后仍在运行的旧版本再写入的旧数据，不一定会被发现。

### 1.1 计算的内部状态

`_RealDictionary_` 里计算状态的键换了格式。库里只要还有一行旧格式的键，访问**任何**计算状态都会报 `StorageError::OlderInternalState`，已删去的计算留下的行也算。用这一句查：

```sql
SELECT "key" FROM "_RealDictionary_"
WHERE substr("key", 1, 8) = '__axiom_'
  AND substr("key", 1, 16) <> '__axiom_state__:'
  AND substr("key", 1, 21) <> '__axiom_ep_settled__:';
```

查出的行要改写成新键或删掉。新键用 `@storage.internal_state_key(owner, slot)` 算出，不要自己拼；`owner` 是计算的 id，序列的计数器则是序列的名字。

- 可以由数据重算的状态（聚合、极值、投影等），删掉之后用一次迁移重算对应的计算。
- 不能重算的，只能改写：序列的计数器、状态机的状态、事件驱动的计算与应用自己存的状态。删掉序列的计数器之后，它从 `initialize_from` 或起始值重新起号，发过的号可能再发一次。
- 由数据产出行的 `Transform` 用状态记着每一行出自哪个来源，删掉会使它认不出已有的行，同样要改写。

### 1.2 计算设的计时器

`_ScheduledTrigger_` 里 `trigger_kind = 'realtime'` 的行，`trigger_key` 换了格式。有这张表的库用这一句查：

```sql
SELECT "id", "trigger_key" FROM "_ScheduledTrigger_"
WHERE "trigger_kind" = 'realtime' AND "status" IN ('pending', 'leased')
  AND substr("trigger_key", 1, 18) <> 'computation_timer:';
```

旧行不会触发：到期时报错，重试用尽后进死信。在它对应的那一行上再设或取消计时器，会报 `OlderInternalState`。改写成 `@storage.ComputationTimer::{ .. }.key()` 算出的键，或删掉之后让计算重新设。以前的迁移与异步回写（`async_return`）弄丢的计时器不会补上，要等宿主行下次更新，或换计算的 `version` 重算。

### 1.3 异步计算的任务表

目标是几列（`Properties`）、声明里的列又不按字典序排列的异步计算，没有写明 `task_record_name` 时，任务表名变了：现在用排过序的列名，例如 `[name, code]` 的任务表由 `_AsyncTask_X_name_code` 变为 `_AsyncTask_X_code_name`。旧表与其中没有应用的任务留在原处，不再被读。上一版的迁移清单对列名长短不同的几列，记下的也可能是第三个名字。升级前等任务做完，或把表改名；写明了 `task_record_name` 的，表名不变；若新鲜度策略是 `ByComputationGlobal`，任务的新鲜度键同样改用排过序的列名，也要先等任务做完。

这样一个库升级后的第一次迁移没有试过，先在副本上走一遍。

### 1.4 以前可能已经错了的派生值

下面几种缺陷已修，但库里的旧值不会自动改正。用到的，重算有关的计算：

- 动作或计算接住了一次写到一半的失败，又正常提交（第 4 节）。
- 计算经上下文写了行，却没有把事件交回；依赖这些行的计算没有更新。
- 任务表与某个记录、视图或字典同名（第 6 节）。
- 几列一组的异步计算，为一行当场得出结果时，删掉了其它行还没有应用的任务。

schema 里有任一计算时，迁移与经 `MigrationSetupHook` 的建库会多建一张 `_ScheduledTrigger_` 表。

## 2. 直接写库的代码：改成交互

| 原来 | 现在 |
|---|---|
| `Controller::create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`、`atomic_increment`、`atomic_compare_and_set` | 声明一个交互，用 `Controller::register_action` 登记处理器，在处理器里调 `ActionWriteContext` 的同名方法，再 `dispatch` |
| `BusinessTransactionScope` 上的同样九个方法 | 在业务事务里 `scope.dispatch(…)` 上面那样的交互 |
| `ManagedRuntime::create_fact`、`create_facts_batch` | 同上，经 `ManagedRuntime::dispatch` |
| `Controller::run_in_storage_transaction` 与 `StorageTransactionScope` | `Controller::run_in_business_transaction`；写经 `dispatch`，读用作用域的读方法 |
| `TransactionalAuditContext::create_fact`、`create_facts_batch` | 审计回调只能读；要与业务写入同事务的记录，由交互处理器写，或声明成计算。回调报错仍使事务回滚。「每个事务一行汇总」目前没有声明式的写法 |
| `ERStorage` 的写方法：`create*`、`update*`、`delete*`、`upsert_by_key*`、`compare_and_set_*`、`atomic_*`、`ensure_record_by_key_in_tx`、`set_global_value*`、`lock_global_key_in_tx`、`delete_beyond_cap_window_in_tx`、幂等记录的三个方法 | 带 `Cap`，应用不能调用。改法同第一行；保留期清理用 `Controller::maintain_entity_retention` |
| `with_transaction`（根门面与 `driver` 包） | 根门面不再导出，`driver` 包的带 `Cap`。用 `run_in_business_transaction` |

```moonbit
// 原来
let _ = ctrl.create_fact("Item", { "name": Text("a") })

// 现在：schema 里声明交互 createItem，然后
ctrl.register_action("createItem", async fn(wctx, ictx) {
  let _ = wctx.create_fact("Item", ictx.payload)
})
let _ = ctrl.dispatch("createItem", ctx)
```

为什么：直接写绕过准入条件、策略、载荷校验与事件记录，也能写到声明没有给它的列。

- 应用的测试与导入数据同样经交互。`Controller::test_writer` 只供 axiom 自己的测试，应用取不到它要的参数。
- `BusinessTransactionBoundaryCode` 少了 `NestedStorageTransaction` 与 `DispatchInNonBtTransaction` 两项，匹配它的代码要删掉这两支。

## 3. 业务事务与动作：新的拒绝

- **隔离级别要够。** 在业务事务里派发的交互需要更严的级别时，报 `RuntimeError::InsufficientIsolation(interaction~, required~, actual~, business_transaction_name~)`，什么都不执行。照 `required` 打开业务事务。登记了动作处理器的非 `Get` 交互，所需级别取全部计算绑定里最严的一级。逐项匹配 `RuntimeError` 的代码要加这一支。
- **保存点里只用回调收到的作用域。** 在 `with_savepoint` 的回调里用外层的变量派发、开保存点或读，报 `Reentrant`。一个作用域上不能同时开两个保存点。
- **一次一件事。** 派发运行时，同一作用域上的读、另一次派发、开保存点都报 `Reentrant`；有读在运行时，派发与开保存点报 `Reentrant`。要先等前一件做完。读与读可以同时发起，但 native 的 PostgreSQL 驱动仍会拒绝同一连接上真正同时发出的第二条语句。
- **`Abort` 之下，任何一次没有成功的派发都使事务不能提交**，包括因参数不合法或上面几条而被拒绝的，接住了错误也一样。
- **过期不能再用。** 留着 `ActionWriteContext` 或业务事务的作用域，在动作、保存点或事务结束之后再调用，会报错；作用域的 `is_active` 为 `false`。读结束时它的作用域已经结束的，报 `Aborted`。
- **结束之前要等完自己启动的操作。** 动作返回时还有它启动的读写在运行，派发失败并回滚；在业务事务里，整个事务不能提交，`Continue` 之下也一样。保存点的回调结束时还有派发或保存点在运行，报 `Aborted`。
- **取消派发**（例如 `@async.with_timeout`）会回滚这次派发。PostgreSQL 的 native 上，若正等着语句的回答，会失去连接，整个事务不能提交。js 上这种等待不能取消，派发可能照常完成并返回结果。
- `ActionWriteContext::schedule_erase_subject` 现在 `raise RuntimeError`：动作结束之后再登记会报错，以前可能悄悄丢掉。

## 4. 接住写失败的代码

- **一次写要么整个生效，要么一行不留。** 动作或计算接住一次失败的写之后继续，这次写不留下行，也不引起下游计算，派发可以提交，PostgreSQL 上也一样。以前 SQLite 上会留下写了一半的行，而派生值不更新。
- **并发冲突不能吞掉。** 冲突（SQLSTATE `40001`、`40P01`、`55P03`，`SQLITE_BUSY`，`RetryableWriteConflict`）与 `RequireSerializableRetry`，接住之后正常返回、`reject` 或抛别的错误，内核都照常重试整次派发；次数用完时报冲突。业务事务里，`40001`、`40P01`、`RetryableWriteConflict` 在这次派发的保存点上重试，其余的直接失败。
- **PostgreSQL 上，语句失败、错误被接住、又没有回滚到保存点的事务，现在提交时报错。** 以前报成功，其实什么都没有写。业务事务、普通派发里的 `before_commit` 钩子都是这样。要接住错误继续做，把那条语句放进 `with_savepoint`，在它外面接住。
- 上下文里失败的**读**没有这层保护：PostgreSQL 上接住之后，事务仍不能提交。
- 撤不回去的失败写报 `RuntimeError::Driver(TransactionCapability("a write that failed could not be taken back; the transaction cannot commit"))`，接住了也不能提交。
- 同一个上下文上同时发起的操作，排队依次执行。
- **自己实现 `DatabaseDriver` 的**：现在每次写都会调用 `savepoint`、`release_savepoint`，失败时还有 `rollback_to_savepoint`；名字以 `axiom_write` 开头，释放之后会再用。`commit` 在数据库其实回滚时必须报错。不支持保存点的驱动，写会使派发失败。
- **开销**：每次写多两条语句。实测 SQLite 上一次派发最多慢约一成；PostgreSQL 上逐行写慢 16% 至 33%，批量写最多慢约 3%。逐行写很多行的，改用 `create_facts_batch`。

## 5. 自定义计算

### 5.1 登记

| 原来 | 现在 |
|---|---|
| `Controller::register_computation(handle)`、`ComputationRegistry::register_handle(handle)` | 在 schema 里声明 `Custom` 计算，用 `ComputationCallbacks::register_custom_handlers` 登记回调，或用 `Controller::register_custom_computation_factory(名字, 工厂)`（要读绑定的用 `register_custom_computation_binding_factory`）登记工厂；名字是 `CustomComputationSpec` 的 `name` |
| 同上，handle 是异步的 | `AsyncComputationEngine::attach`；自己写的异步 handle 用 `Controller::register_declared_computation` 或 `ComputationRegistry::register_declared_handle`，schema 在同一目标上要有带 `async_config` 的声明 |
| 直接造 `ComputationContext`、`Scheduler`，调 `Scheduler::initialize_all`、`propagate` 或 `Controller` 的 `propagate_mutations_*`、`run_in_retryable_framework_transaction`、`notify_before_commit_in_tx`、幂等记录的两个方法 | 都带 `Cap`；`initialize_all_with_async_hooks` 与 `propagate_with_async_hooks` 不再公开。经 `setup` 与 `dispatch` 运行计算 |

- 计算能写什么由 schema 里的声明定，不由 handle 自己说。工厂交回的 handle，目标要与声明相同，否则 `setup` 失败。
- handle 自己报的 `id` 不再使用，一律用声明的 id。`on_async_scheduled` 钩子收到的也是声明的 id，应用按 id 分辨的代码要核对。`_ScheduledTrigger_` 的 `spec_name` 列对计算的计时器也存声明的 id。

### 5.2 交回结果与写入

- 不再交回事件：`ComputationOutput::Mutations`、`AsyncComputeOutcome::SyncMutations`、`AsyncReturnApplyResult::Mutations` 没有载荷；`StateMutationFn` 与 `ComputationCallbacks::register_state_mutation` 的回调返回 `Unit`；`ComputationHandle::compute_batch_incremental` 返回 `Bool`，`true` 表示这一批已经处理完，`false` 表示由调度器逐个再交。原来返回 `Some(events)` 的改成 `true`，`None` 改成 `false`。
- 引起下游计算的，是存储层为实际写入记下的事件，与返回哪一种结果无关。经上下文写了行再返回 `Skip` 的，下游照样更新；用 `set_owned_global_value` 写全局值也会引起下游。值没有变就没有事件。
- 结果里有别的声明的列，或不存在的列，报 `RuntimeError::ComputationFailed`，带计算 id。计算自己调上下文的方法越出目标，报 `DerivedFieldWriteForbidden`，异步的 `async_return` 里也是。
- 只有目标里写明了 `_isDeleted_` 的计算，才能以它为真来删宿主行。
- 序列（`ScopedSequence`）给的号，建行之后不能再改，也不能清空。
- `ScopedSequenceHandle::reserve_sequence_range*` 只接受与 schema 里声明完全相同的序列。
- `invalidate_unapplied_tasks` 在没有宿主行的目标（全局值、实体、关系）上给出一行的范围时，报 `Unsupported`；以前会删掉整张任务表。

### 5.3 计算自己的状态

`lock_internal_state`、`atomic_increment_internal_state`、`atomic_compare_and_set_internal_state` 不再收字符串键，改收 `@storage.InternalStateSlot`。应用自己取名的状态用 `Application(name~)`。读用新增的 `get_internal_state`；`get_global_value` 拒绝以 `__axiom_` 开头的键。`set_internal_state` 带 `Cap`，改用上面两个原子方法写。

```moonbit
// 原来
let _ = ctx.atomic_increment_internal_state("__axiom_my_counter", Int(1L))
// 现在
let _ = ctx.atomic_increment_internal_state(Application(name="my_counter"), Int(1L))
```

旧版要求键以 `__axiom_` 开头，所以这些行都在第 1.1 节的查询结果里；要留着的，改写成 `internal_state_key(声明的计算 id, Application(name=…))`。

键由内核加上计算的 id，两个计算用同样的名字也不会相撞，一个计算读不到别的计算的状态。

### 5.4 计时器

`ComputationContext::schedule_timer` 不再收 `TimerScheduleRequest`，改为逐项给出：

```moonbit
ctx.schedule_timer(host_id=Some(id), due_at_ms=due, name=Some("expiry"), payload_json=Some(json))
ctx.schedule_timer(host_id=Some(id), due_at_ms=0L, name=Some("expiry"), cancel=true)
```

- 触发键与记录名由内核填。同一行上的几个计时器用 `name` 区分。收到到期的触发时，用 `ctx.own_timer(trigger_key)` 认出是不是自己的、是哪一个。
- 目标是一列或几列的计算必须给 `host_id`；全局值的计算必须给 `None`，用 `name` 区分。全局值的计时器因此没有「宿主行已删就跳过」，要自己取消，或在重算时处理已不存在的行。
- 实现 `RuntimeHook::on_schedule_timer` 的钩子收到的 `TimerScheduleRequest` 多了 `computation_id`，`TimerScheduleRequest::new` 必须给它。存之前可以用 `ctx.require_own_timer(request)` 核对。
- 异步计算的 `async_return` 里设的计时器现在会触发，以前丢掉。
- **同一个计算里同时设几个计时器**：控制器上只有经 `attach` 挂上的引擎时，照常排队。应用自己用 `register_hook` 登记的钩子，它的 `on_schedule_timer` 一旦让出（等待数据库或别的任务；js 上调用 `Promise::from_async` 也算），设计时器的那个计算的上下文就拒绝其它一切操作，读与已在排队的也算，直到钩子结束。改法是一个接一个地做；钩子里用它收到的那个上下文。从不让出的钩子没有影响。同一条语句可能在 PostgreSQL 上让出、在 SQLite 上不让出。

### 5.5 上下文只在回调期间有效

留着 `ComputationContext` 到回调结束之后再用，报错。回调结束时它启动的操作还在运行，派发失败，业务事务不能提交；建库与迁移里的回调相同，失败时数据不变，改正之后可以重跑。外层回调接住这个错误的，要等那个操作做完再返回；若它发生在一次写里面（例如 `on_schedule_timer` 钩子里），等完了也不能提交。

### 5.6 表名、列名与计算图

| 原来 | 现在 |
|---|---|
| `ctx.table_map()`、`ERStorage.table_map`、`Controller.storage.table_map` | `EntityToTableMap::from_schema(schema)`；计算里 `schema` 是 `ctx.schema()`，钩子里是 `storage.schema`。它要走遍整个 schema，反复用的留着 |
| `Scheduler.source_map` | `Controller::build_source_map()`，每次调用都新算一份，改它不影响内核 |

## 6. 引擎、钩子与后台进程

- **`AsyncComputationEngine` 一律用 `attach`**，它不再实现 `AsyncTaskLifecycleHook`，不能交给 `register_async_hook`。`attach` 现在 `raise AsyncError`：任务表与 schema 里别的表、记录、视图、字典或框架表同名时拒绝。遇到这种情形，给任务表换名（`task_record_name`）并迁移，再重算以前可能算错的派生值。
- 每个异步定义，在 schema 里要有目标相同、异步配置也相同的声明，否则 `setup`、送达结果与清理都会报错。一个计算只能有一个异步定义，两个引擎各持一个也不行，报 `DuplicateComputation`。
- **引擎的 schema 要与控制器的相同**（各自编译的、内容相同的也算）。不同时，`setup`、每次提交与擦除报 `RuntimeError::Unsupported`；`ManagedWorker` 的轮询、`drain_due_triggers`、`settle_external_process` 报 `AsyncError::InvalidConfiguration`，不认领。以前按引擎的那一份写。用自由函数 `drain_due_triggers` 处理挂着这种引擎的控制器时，触发器的尝试次数会被用完。
- 用 `attach` 而不用 `register_hook`。同一个引擎直接登记到两个声明不同的控制器，两边都会拒绝。
- 应用的钩子若把调用转给一个引擎，要把新增的 `on_registered` 也转过去（`RuntimeHook` 与 `PiiErasureHook` 都有，带默认实现）。应用自己实现 `AsyncTaskLifecycleHook` 来存异步任务的，要实现新增的 `keeps_tasks_of`，对自己存任务的目标返回 `true`；同一个目标有两个钩子这样回答时，报 `DuplicateComputation`。
- **`OutboxEngine::fail_outbox` 只接受已交给控制器的引擎**，否则报 `AsyncError::InvalidConfiguration`，条目不变。只有 driver 的后台进程，要先用同一份 schema 建一个控制器，再 `attach`。
- `Controller::driver`、`Controller::read_replica_driver` 带 `Cap`，`Controller.storage` 不再是公开字段。需要 driver 的代码留着自己建控制器时用的那一个；读数据用 `Controller` 的读方法。要传 `ERStorage` 的（例如 `reserve_sequence_range`），用 `ERStorage::new(schema, dialect)` 自己建一个，它只能读。
- 钩子收到的事件与目标、工厂收到的声明是副本，改它们不再影响内核。

## 7. schema：原来能编译、现在被拒绝的声明

`Schema::compile` 与 `Schema::new` 都查。

- **一个存储列有两个属主**：报 `DuplicateDerivedOwner`。合并实体与它的输入、视图与它的基表、同一基表的两个视图，所指的同一列算一列；两个视图的条件互斥也不行。关系存成外键时，外键列属于这条关系，不能再有计算、状态机、外部过程或触发器写它；由计算产出的关系，外键列也不能同时是一个普通属性或另一条关系。改法：声明成两列，或去掉一个声明。
- **计算写不进去的键列**：`KeyedProjection` 的键列、`auto_create_host` 的宿主键列归别的声明所有时，报错。以前编译通过，每次写都失败。
- **重名**：同名的两个 `ScopedSequence`；两条计算声明换算之后 id 相同，例如一条显式写 `X.name`，另一条在 `X.name` 上而没有写 id；`Properties` 里重复的列。
- 名字以 `__axiom_` 开头的字典。

删连接与级联删除不再动合并实体里别的输入的行。

## 8. 迁移

- 重算的结果或状态映射里有别的声明的列时，迁移失败；以前照写。
- 目标里有 `_isDeleted_` 的一组属性或 `RecordStateMachine`，重算时会删行，并列进待批准的删除；以前只标记、行还在的，下一次重算时会列出来。
- 计算的 id 换到另一个目标，从空状态开始，应用用 `Application(name~)` 存的也清掉。目标没有换的重算，**不清**应用自己的状态、状态机的状态与序列的计数器；要清的自己处理。
- 由数据产出行的 `Transform` 换了 id，旧行的删除要批准。由事件驱动的计算、`Custom`、`KeyedProjection` 或异步计算换成这种 `Transform`，要分两次迁移：先去掉前一个，再加新的。
- 计算接管合并实体的一个输入时，待批准的行只列这个输入的，比以前短；以前的批准要重做。
- 换了计算 id 或换了计算的列，前一个计算没有应用的异步任务会作废。
- 重算交回的值与行上的全都相同时，不再有更新事件。
- 两个 `RealTime` 互换目标，选 `state-only` 或 `unchanged` 时计时不会接着走，选 `changed`。

## 9. 大对象与擦除

| 原来 | 现在 |
|---|---|
| `Controller::set_blob_store`、`ERStorage::set_blob_store` | 构造时给：`Controller::new(…, blob_store=Some(store))`、`ERStorage::with_blob_store(…)` |
| `controller.blob_store()`、`storage.blob_store()`、`ensure_blob_store()` 之后自己读 | `Controller::read_external_blob(descriptor)` 或 `ERStorage::read_external_blob(descriptor)`；没有内容报 `ExternalBlobReadError::NotFound(uri~)`，存储自己报错为 `Store(err)` |
| `Controller::notify_pii_erasure_hooks_in_tx`、`notify_pii_erasure_hooks_with_context_in_tx` | 前者已删，后者带 `Cap`。用 `Controller::erase_subject`，动作里用 `schedule_erase_subject`；它们会通知全部擦除钩子 |

## 10. 新增、可以不管的

- 逐项匹配错误的代码要加：`RuntimeError::InsufficientIsolation`、`StorageError::OlderInternalState(key~, message~)`。
- 业务事务报出的错误里，事务已经知道的机密值都会抹去，以前有几种情形漏掉。
- 查询声明用：`ComputationBinding::computation_id`、`Schema::accepts_manual_value`、`canonical_target_properties`、`ComputationContext::declared_sequence`。
- 其余新增的公开类型与函数（`ComputationOwner`、`ComputationWriteRequest`、`InternalStateFamily`、`task_table_collision`、`table_name_key` 等）供 axiom 的各个包之间使用，应用不需要。

## 11. 前提与已知限度

**「内核只写声明过的目标」，是相对内核读到的那份 schema 说的。** `Schema` 里的数组在编译之后仍能被改动，内核会照改过的执行。它已登记，本次没有修，是下一项要做的（OOS-09）。在那之前，把编译好的 schema 与造它时用的数组当作只读，`ctx.schema()` 与 `storage.schema` 交出的也是同一份；几个控制器用同一份 schema 时，改一处都受影响。实测的后果：

| 编译之后改了什么 | 结果 |
|---|---|
| 自己绑定的 `spec`，换成别的绑定的序列 | 同一次运行里就能改那个序列的计数器 |
| 自己绑定的 `target`，改成别的实体 | 当时与下一次派发都拒绝；`Controller::reset_scheduler()` 之后接受，行写进那个实体 |
| 互换两个实体的名字 | 没有影响，行仍写进原来的表 |
| 给别的实体的列加 `NowMs` 默认值 | 内核给新行填上这一列 |
| 加一个指向别的实体的 `RecordStateMachine` 绑定 | 新行的这一列写入初始状态 |
| 给别的实体加 `retention` | 调 `maintain_entity_retention()` 时删掉它的行 |
| 清空 `policy_bindings` | 原来拒绝的受保护交互被放行 |
| 清空 `side_effects` | 副作用不再运行 |
| 交互计划的 `persist_interaction_event` 改成 `false` | 照常写，不留事件行 |
| 交互计划的 `execution_mode` 改成 `ReadOnlyQuery` | `dispatch` 正常返回，动作的写没有落库 |

其它限度：

- 钩子收到的事务连接与 driver、应用自己建的 driver，都能执行任意 SQL，内核管不住（OOS-03、OOS-05）。迁移处理器交回什么值，内核也不核对依据（OOS-02）。
- `ActionWriteContext::atomic_increment` 与 `atomic_compare_and_set` 能改写由声明拥有的列与全局键，而且不引起下游计算。只用在没有声明管、也没有计算依赖的列上，否则用 `update_fact`（OOS-08、OOS-10）。
- `dispatch_event_source` 不经准入条件、策略与载荷校验，调用之前自己核对（OOS-01）。
- 没有挂接计时器引擎时，`schedule_timer` 不做事，也不报错。`new_managed_controller` 只在 schema 声明了触发器、外部过程或 `RealTime` 时挂接它；只有别的计算设计时器时，要自己建 `ScheduledTriggerEngine` 并 `attach`。声明成异步、引擎里却没有定义的计算，任务同样悄悄丢掉（OOS-51、OOS-66）。
- 内置计算的登记表 `builtin_computation_registry(schema)` 不与控制器核对，要给同一份 schema（OOS-46）。
- 两个声明得出同一个物理表名或索引名时，不一定报错，例如只差大小写的两个实体，或超过 63 字节的长名（OOS-24）。
- 库迁移之后仍在运行的旧控制器不会被挡住（OOS-27）。
- SQLite 上，别的任务直接在 driver 上执行的语句会落进正开着的事务，随它回滚（OOS-56）。
- 异步送达的结果把 `_isDeleted_` 写成真时，只写这一列，不删行（OOS-60）。
- 登记投递失败时若读不出那一行的机密值，错误文字会原样存进 `_Outbox_.last_error`（OOS-61）。

句末括注的 `OOS-` 编号见 [`write-surface-closure-review.md`](write-surface-closure-review.md)。
