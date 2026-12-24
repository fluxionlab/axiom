# 读成果之前自己列的清单

只读过：`main` 与 M4（3292a25a）的 `.mbti` 差异、账本与验收记录里提到「升级说明」的条目、OOS 登记、lane-c-survey 第 3 节。没有读过 `upgrade-notes.md`、工作者的提案与注释差异。

## 甲、接口：必须说到的

- **A1** Controller 与 ManagedRuntime 的事实写方法删去（`create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create/update/delete_relation`、两个原子写）。改用 `dispatch` 加交互的动作；要说明初始数据、后台任务、导入怎样写。
- **A2** `BusinessTransactionScope` 的九个写方法删去。
- **A3** `StorageTransactionScope` 与 `run_in_storage_transaction` 删去，连同两个 `RuntimeError` 分支 `NestedStorageTransaction`、`DispatchInNonBtTransaction`。
- **A4** `TransactionalAuditContext` 的两个写方法删去。
- **A5** `ERStorage` 的全部写方法、`table_map`（字段变成带能力的方法）、`blob_store`、`ensure_blob_store` 带能力参数；`set_blob_store` 删去，存储怎样给。
- **A6** `with_transaction`（driver 带能力；根包不再导出）。
- **A7** `Controller` 的字段 `storage`、方法 `driver`、`read_replica_driver`、`blob_store`、`register_computation`、`run_in_retryable_framework_transaction` 等带能力；`set_blob_store`、`notify_pii_erasure_hooks_in_tx` 删去；读大对象改用 `read_external_blob`，新错误 `ExternalBlobReadError`。
- **A8** `register_computation` / `register_handle` 的替代是 `register_declared_computation` / `register_declared_handle`。
- **A9** `Scheduler` 的构造、`initialize_all`、`propagate` 带能力，两个 `*_with_async_hooks` 不公开，字段 `source_map` 去掉；应用没有直接替代。
- **A10** `ComputationContext`：`new`、`table_map`、`set_internal_state`、`ensure_group_host_by_key`、`advance_external_process_fence` 带能力；内部状态的键由文本换成 `InternalStateSlot`；`schedule_timer` 换参数；新增 `get_internal_state`。
- **A11** 状态变更回调 `StateMutationFn` 返回 `Unit`；`ComputeResult::Mutations`、异步的 `SyncMutations` / `Mutations` 不带载荷；`compute_batch_incremental` 返回 `Bool`。
- **A12** `TimerScheduleRequest` 多必填的 `computation_id`。
- **A13** `AsyncComputationEngine::attach`、`schedule_erase_subject` 会抛错。
- **A14** 新的错误分支 `RuntimeError::InsufficientIsolation`、`StorageError::OlderInternalState`、`ExternalBlobReadError`：穷举匹配的代码要加分支。
- **A15** trait 新增 `on_registered`、`keeps_tasks_of`（有默认实现）。

## 乙、行为：必须说到的

- **B1** 旧格式计算状态：有一行就全部拒绝；先停旧版本；查的 SQL；处理；检查只做一次。
- **B2** 异步任务表名随 `Properties` 列序规范化；旧表留着的任务怎样办。
- **B3** `spec_name` 与钩子收到的计算 id 是声明的 id；旧格式计时器到期报错。
- **B4** 全局目标的计时器没有宿主行；宿主只能是自己目标的行；取消。
- **B5** 动作、计算的上下文过期即报错；结束时还有操作在运行则失败；业务事务里作废，`Continue` 也一样。
- **B6** 保存点回调要用收到的那一个；两个并发派发后一个被拒；派发期间经作用域的读被拒；锁记录时不能开保存点。
- **B7** 每次写全有或全无（保存点，每次多两条语句）；接住的并发冲突照样重来，包括应用自己的 `reject`；以前写了一半的不会自动改正。
- **B8** PostgreSQL 上接住语句错误又返回，从前报成功而没写，现在报错；含 `before_commit` 钩子。
- **B9** `fail_outbox` 要求引擎已挂接；`drain_due_triggers`。
- **B10** 计时器表：迁移会建；从前丢掉的计时器不补；`RealTime` 换目标选 `changed`。
- **B11** 任务表名与记录名相同被拒；`__axiom_` 开头的字典名编译拒绝；编译新拒绝的几种声明；写声明之外的目标被拒。
- **B12** 迁移也核对写声明；补丁与原值相同没有事件。
- **B13** 重算不清应用自己的状态。
- **B14** 取消派发在 PostgreSQL native 与 js 上不同。

## 丙、前提与限度

schema 编译后不要改（OOS-09：改了属主、策略、执行方式会怎样；只有派生字段的判断与已造好的映射不受影响）；钩子拿到事务连接（OOS-03）；动作的原子写不查派生列、不驱动下游（OOS-08、OOS-10）；没有挂计时器引擎时计时器丢掉（OOS-51）；异步计算两种悄悄丢（OOS-28、OOS-66）。

## 丁、我认为最可能写错的说法

1. 让应用改用某个其实带能力参数的方法（`Scheduler::initialize_all`、`set_internal_state`、`register_computation`、`with_transaction`）。
2. 旧数据的两句 SQL：`LIKE` 里 `_` 是通配符；漏掉或误删框架自己的保留键；新格式的行被误报。
3. 处理旧状态行的顺序与后果：删掉之后有没有东西会重建，哪些（应用自己的状态、状态机、序列计数器）重算不出来、删了就丢数据或重号。
4. 旧任务表：只说改名，没说未完成的任务与新表已存在的情形；「旧版本要先停」只写在后面。
5. 「有计算就多一张计时器表」；「计时器会补上」。
6. 初始数据的写法：`dispatch` 需要声明哪种交互、隔离级别、策略；示例能不能编译。
7. `schedule_erase_subject` 等「只有标了 noraise 才要改」的说法。
8. 限度一节把 OOS-09 说得比实际窄（以为只影响自己的目标）或说成内核会查。
9. 取消、重试次数、哪些错误「可重试」。
