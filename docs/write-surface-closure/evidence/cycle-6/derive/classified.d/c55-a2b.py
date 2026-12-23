# M-04 step (8), the rest of batch A2 and the asynchronous engine without the application of a result. Positions are those of b6663a91.
_A = '裁定：第 55 圈，位置取自 b6663a9。'
_E = '（M-04 第 (8) 步 A2b；命令输出 `evidence/cycle-55/lane-d-a2b/facts.txt`，探针 `evidence/cycle-55/lane-d-a2b/probe.txt`）'
_CLS = '由声明驱动的框架写'
_G = 'A2b'
_ST = 'src/async_computations/scheduled_trigger.mbt'
_EN = 'src/async_computations/engine.mbt'
_WA = 'src/runtime/write_authorization.mbt'
_PR = 'src/runtime/protocol.mbt'
_PA = '写哪张表、哪几列、哪种变更由声明与源码静态确定，按 P-1 口径 (a) 成立。不带前提。'
_MUT = '声明编译之后仍可改，登记为 OOS-09。'
_TT = ('框架表 `_ScheduledTrigger_`，表名是常量 `scheduled_trigger_table_name`（`src/async_computations/managed_effects_ddl.mbt:7`）')
_FWT = '框架表算作写面（P-4 补充结论八），所以本行留在人口里。'

# The task table an entry names, once admitted, is the one the schema's binding names.
_PIN = ('任务表由声明定：条目的表名在登记时由定义的目标与 `async_config` 算出（`AsyncComputationEngine::register`，`' + _EN + ':94`、`:110`）；'
        '准入（`admission_refusal`，`:356`）要求 schema 在同一目标上声明了异步计算，且有一条的 `async_config` 与定义的相等（`pin_refusal`，`:294`、`:303`），'
        '并要求这个名字不是这份 schema 的实体表、连接表、框架表或别的目标的任务表（`collision_refusal`，`:252`、`:263`）。'
        '绑定的任务表名由同一个函数从目标与 `async_config` 算出（`controller_tables`，`:197`），所以准入之后条目的表名就是绑定推出的名字。')
_FW = '任务表是框架表，算作写面（P-4 补充结论八），所以本行留在人口里。'

GROUPS += [('M-04 第 (8) 步 A2b：触发器、外部过程与异步引擎余下的行（不含应用异步结果）', _G, '`evidence/cycle-55/lane-d-a2b/`（逐行语义裁定，位置取自 b6663a91）', '无：都不改源码', 12)]

_READ = ('（`' + _EN + '{a}`–`:{z}`）按调用方给的定义 id 取条目，在调用方给的 driver 上发一条 `SELECT` 读它的任务表（`:{q}`），不写，也不交出句柄；'
         '归类按这个 id 所指的任务表上的写。'
         '语句之前，`AsyncComputationEngine::bound_entry`（`:461`）把条目与引擎挂接过的每个控制器的声明各准入一次（`AsyncComputationEngine::bound_refusal`，`:425`），从没有挂接过即拒绝（`:416`；探针 zd3）。')

ROWS.update({
    'TR-036': (_G, 'impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_schedule_timer', _CLS,
        _A + _E + '本行（`' + _ST + ':1074`–`:1104`）替运行中的计算设定或取消一个定时器。'
        '写集：' + _TT + '。写有两处：请求是取消时，把这个触发键的一行改为已取消（`cancel_scheduled_trigger_by_key_in_tx`，`' + _ST + ':1084`、`:534`）；'
        '否则新建或改写这个触发键的一行（`upsert_scheduled_trigger_in_tx`，`:1092`、`:386`）。列由两条语句的源码定，写入的类别固定为 `RealTime`（`:1095`）。'
        '哪一行由触发键定，触发键在表上唯一（`compile_scheduled_trigger_ddl`，`src/async_computations/managed_effects_ddl.mbt:190`–`:191`）。写之前 `ComputationContext::require_own_timer`（`' + _ST + ':1081`；`' + _PR + ':635`，HX-174）核对请求：'
        '键里的计算 id 须是上下文属主的 id（`ComputationContext::own_timer`，`:667`），请求的计算 id、记录名与记录 id 须与属主和触发键推出的相同（`:645`–`:647`），'
        '属主的目标许不许带宿主由 `authorize_computation_write` 定（`' + _WA + ':302`–`:306`），没有属主即拒绝（`:323`）；不符即抛错。属主取自 schema 的绑定，来源见 TR-145。'
        '引擎的声明另须与上下文的 schema 相同（`' + _ST + ':1080`；`EngineSchema::declared_for`，`src/async_computations/engine_schema.mbt:169`）。'
        '计时器的名字、宿主 id、到期时间、围栏与载荷由计算给。'
        '事务与上下文是两个参数，写在所给的事务上：应用自己调用时，它可以是应用自己开的（OOS-05），也可以是钩子收到的（OOS-03），表、列与变更种类不随它变。'
        + _MUT + _FWT + _PA),
    'TR-038': (_G, 'ScheduledTriggerEngine::drain_due_triggers', _CLS,
        _A + _E + '本行（`' + _ST + ':4696`–`:4826`）领取到期的触发器行，逐行执行。第一句核对引擎的声明与 `controller.schema` 相同（`:4706`；`EngineSchema::bound_to` 与 `EngineSchema::require`，`src/async_computations/engine_schema.mbt:112`、`:187`），不同即报错。'
        '执行按行的类别分三种：声明的触发器与外部过程的超时，按行里记的名字在 `controller.schema` 里找声明（`' + _ST + ':4777`、`:4799`），找不到就记一次失败（`:4812`）；'
        '计算的定时器不找声明，自己只改这一行的状态，再把一个时钟事件交给传播（`ScheduledTriggerEngine::execute_realtime_trigger`，`:4217`、`:4246`）。'
        '本行自己写三处。(1) ' + _TT + '：领取（`claim_due_triggers_in_tx`，`' + _ST + ':1497`，写 `status`、`lease_owner`、`lease_expires_at_ms`、`updated_at_ms`），'
        '改状态（`mark_trigger_status_in_tx`，`:1911`），存派发进度（`save_trigger_dispatch_progress`，`:1841`），改期（`reschedule_trigger_via_defer_signal`，`:3202`），记失败（`ScheduledTriggerEngine::record_trigger_failure`，`:2313`）；'
        '都是 `UPDATE`，列由语句的源码定，在领取的四列之外还有 `attempts`、`due_at_ms`、`last_error`、`dispatch_progress_json`、`fired_at_ms`。领取按状态、到期时间与租约选行，至多 `limit` 行；其余的按领到的行的 id 改。'
        '(2) 宿主行，经 `ERStorage::compare_and_set_record_in_tx`（SW-013），三处：`ScheduledTriggerEngine::execute_spec_trigger_atomic`（`:3002`）、`ScheduledTriggerEngine::execute_spec_trigger_with_dispatch`（`:3958`）、`ScheduledTriggerEngine::execute_external_process_timeout_trigger`（`:4544`）。'
        '实体是声明的 `host_entity`（`:3005`、`:3961`、`:4547`）；列是声明的 `on_due_patches` 或 `on_expired` 所列的属性，由 `eval_field_patches` 求值，结果的键取自清单（`src/async_computations/field_patch_eval.mbt:1236`），'
        '编译时已核对每个属性都声明在宿主实体上（`validate_scheduled_triggers`，`src/core/compile.mbt:1770`；`validate_external_processes`，`:1974`）；行是触发器行记的宿主 id；声明换了宿主实体之后，旧的触发器行按同一个 id 落到新宿主上，登记为 OOS-50。'
        '其中声明为 `ExternalBlobRef` 的列，超限的值由同一个方法写进大对象存储（`ERStorage::compare_and_set_record_in_tx_inner`，`src/storage/concurrency_primitives.mbt:194`）。'
        '(3) 外部过程超时的结算标记，经 `ERStorage::set_global_value_in_tx`（`' + _ST + ':4626`，SW-034）：`_RealDictionary_` 的一行，键是固定前缀加声明的名字与宿主 id（`external_process_settled_dict_key`，`:4292`）。'
        '探针 zd2 列出声明触发器的一次运行发出的写语句，其中也有下面各行的写。'
        '经别的人口行做的写归那些行：传播与提交前的钩子（`propagate_trigger_events_in_tx`，`:2231`、`:2250`；TR-125、TR-126），派发声明的目标交互（`:3582`，TR-131）与目标事件源（`:3665`，TR-132）。'
        '调用方给的是控制器、时刻、批量、租约的执行者与时长、重试选项与链深，选的是行与值；改期的时间来自派发结果里的信号（`:3593`），也是值。'
        '生命周期后果：附录 F SW-013、SW-034 两行「由声明决定」的全部对象；SW-013 的 K4 在一般的调用方是由补丁选定的，在本行补丁的列全部出自声明，没有调用方选定的列，'
        '编译也不让它们落到关系的外键上（`src/core/compile.mbt:1770`、`:1974`；`check_column_owners`，`:2521`；`evidence/cycle-55/lane-d-a2b-acceptor/probes/out.txt` 的 ze2、ze7）。'
        + _MUT + _FWT + _PA),
    'TR-039': (_G, 'drain_due_triggers', _CLS,
        _A + _E + '本行（`' + _ST + ':4831`–`:4850`）以 `controller.schema` 造一个 `ScheduledTriggerEngine`（`:4840`），把参数原样转给它的 `drain_due_triggers`（`:4841`，TR-038）。没有自己的写。'
        '按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：TR-038 是「由声明驱动的框架写」。不带前提。'),
    'TR-006': (_G, 'ManagedRuntime::drain_due_triggers', _CLS,
        _A + _E + '本行（`src/facade.mbt:1010`–`:1041`）把参数连同自己的控制器原样转出：有触发器引擎时转给它的 `drain_due_triggers`（`:1021`，TR-038），没有时转给同名的自由函数（`:1031`，TR-039）。没有自己的写。'
        '按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：两行都是「由声明驱动的框架写」。不带前提。'),
    'TR-023': (_G, 'ManagedWorker::poll_triggers_once', _CLS,
        _A + _E + '本行（`src/async_computations/managed_worker.mbt:538`–`:650`）取得咨询锁之后，以自己的控制器与配置转出一次排空：有触发器引擎时转给它的 `drain_due_triggers`（`:576`、`:620`，TR-038），没有时转给同名的自由函数（`:586`、`:630`，TR-039）。'
        '没有自己的写：锁向 driver 取（`:554`），driver 不支持时改用进程内的一张映射（`:572`）。'
        '按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：两行都是「由声明驱动的框架写」。不带前提。'),
    'TR-024': (_G, 'ManagedWorker::tick_once', _CLS,
        _A + _E + '本行（`src/async_computations/managed_worker.mbt:655`–`:672`）依次调 `ManagedWorker::poll_outbox_once`（`:660`，TR-022）与 `ManagedWorker::poll_triggers_once`（`:661`，TR-023），再把两份报告合成一份。没有自己的写。'
        '按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：两行都是「由声明驱动的框架写」。不带前提。'),
    'TR-016': (_G, 'impl @runtime.RuntimeHook for ExternalProcessEngine :: after_propagation_before_finalize', _CLS,
        _A + _E + '本行（`src/async_computations/external_process.mbt:1110`–`:1324`）的写有一处：调 `ComputationContext::advance_external_process_fence`（`:1272`；`' + _PR + ':1478`，TR-163），把外部过程的宿主行上的围栏列写成新的数。'
        '过程在 schema 声明的外部过程里逐个取（`src/async_computations/external_process.mbt:1145`），宿主实体须等于事件的记录名（`:1146`）；触发条件是声明的。'
        '实体与列由那份声明定：`host_entity` 与 `attempt_fence_property`，更新的补丁是这一列（`' + _PR + ':1517`–`:1519`）。'
        '行取自调用方给的事件：行是事件的记录 id（`src/async_computations/external_process.mbt:1275`）。'
        '放行不凭计算的属主，也不凭计算绑定：上下文须是给运行期钩子用的（`' + _PR + ':1488`；`ComputationContext::for_runtime_hook`，`:258`），'
        '规则 `authorize_computation_write` 要求没有计算属主，且实体与列就是所点名的外部过程声明的（`' + _WA + ':307`–`:317`）。'
        '控制器把这种上下文借给第一阶段的钩子，应用自己的钩子也在内（`Controller::ask_phase1_hooks`，`src/runtime/controller.mbt:3147`）：它可以连同自己造的事件交给本行，由此选定哪一个声明的过程、哪一行、写成几，写的仍是声明的围栏列（探针 zd1）。'
        '同一个钩子的 `before_commit` 在同一个事务里拿到事务连接，本来就能执行任意 SQL，登记为 OOS-03，与 OOS-23 同理。'
        '引擎的声明须与上下文的 schema 相同（`src/async_computations/external_process.mbt:1115`；`EngineSchema::declared_for`，`src/async_computations/engine_schema.mbt:169`）。'
        '本行另返回推进围栏产生的事件（`src/async_computations/external_process.mbt:1323`），内核拿去传播（`src/runtime/controller.mbt:3155`–`:3156`），由此的写归传播所到的各行；'
        '又把待提交的命令登记在引擎的私有字段里（`src/async_computations/external_process.mbt:1321`），由 TR-017 写进框架表。'
        + _MUT + _PA),
    'TR-014': (_G, 'AsyncComputationEngine::cleanup_async_tasks', _CLS,
        _A + _E + '本行（`' + _EN + ':1686`–`:1769`）对每个条目各开一个框架事务（`:1725`，HX-059），在里面调 `cleanup_single_task_table_in_tx`（`:1729`，AD-008）删它的任务表里的行。'
        '条目是调用时已登记的全部，先逐个对控制器的声明准入，得到自己的一份数组（`:1713`；`AsyncComputationEngine::admit_all`，`:386`–`:388`）；运行途中登记的不在内（探针 zd3）。'
        + _PIN +
        '变更是删行，状态由调用方给，不是终态的在开事务之前就拒绝（`:1702`、`:1709`）。'
        '调用方给的回调 `on_tasks_deleted` 在事务里运行，它拿到的存储与事务是 HX-001、HX-002；删除事件的传播归 TR-124。'
        + _MUT + _FW + _PA),
    'AD-008': (_G, 'cleanup_single_task_table_in_tx', _CLS,
        _A + _E + '本行（`' + _EN + ':1379`–`:1597`）是包内私有函数，在所给的事务上删所给条目的任务表里的行。非测试源码里有一处调用，在 `AsyncComputationEngine::cleanup_async_tasks` 里（`:1729`，TR-014），条目在那里先已准入（`:1713`）。'
        + _PIN +
        '变更是删行：支持 `FOR UPDATE` 的库按先锁住的 id 分批删（`:1516`），否则一条语句删完（`:1536`）。行是状态在所给清单之内、所在的新鲜度键下没有 `pending` 或 `success` 行的（`:1441`–`:1476`），清单由 TR-014 核对过都是终态。'
        '删到行之后，先调调用方给的回调（`:1582`），它拿到的存储与事务是 HX-001、HX-002；再把删除事件交给 `Controller::propagate_mutations_in_tx`（`:1588`，TR-124）。事件在回调之前已造好（`:1560`）。'
        + _MUT + _FW + _PA),
    'AD-006': (_G, 'AsyncComputationEngine::list_tasks', _CLS, _A + _E + '本行' + _READ.format(a=':900', z=925, q=914) + _PIN + _MUT + _FW + _PA),
    'AD-007': (_G, 'AsyncComputationEngine::find_task', _CLS, _A + _E + '本行' + _READ.format(a=':929', z=955, q=945) + _PIN + _MUT + _FW + _PA),
    'AD-010': (_G, 'impl @runtime.ComputationHandle for AsyncComputationHandle :: id', _CLS,
        _A + _E + '本行（`src/async_computations/handle.mbt:397`–`:399`）交回定义里的 id，一个字符串；不发语句，不交出句柄。'
        '归类按以这个 id 为属主的计算能做的写：上下文的属主取 handle 的 id 与目标（`ComputationOwner::of_handle`，`' + _WA + ':26`），写之前拿它与 schema 对照（`authorize_computation_write`，`:163`）。'
        '控制器的调度器用的 handle 出自 `ComputationRegistry::resolve_schema_handles`（`Controller::ensure_scheduler`，`src/runtime/controller.mbt:1952`），那里给每个 handle 固定一个 id：'
        '作为已声明的异步计算登记的（HX-140、HX-141；引擎挂接时也走这里，SC-004），是绑定的 id（`' + _PR + ':2199`）；'
        '工厂造的，是绑定的 id（`ComputationRegistry::build_handle_from_binding`，`:1927`）；这两种都不取本行交回的（探针 zd4）。'
        '直接登记的，目标上有声明时是声明的 id，没有时才取本行交回的（`:2203`–`:2210`），这个入口带 `@kernel.Cap`（`ComputationRegistry::register_handle`，`:1767`）。另造一个调度器也要 `@kernel.Cap`（`Scheduler::new`，`src/runtime/scheduler.mbt:1177`）。'
        + _MUT + _PA),
    'AD-011': (_G, 'impl @runtime.ComputationHandle for AsyncComputationHandle :: resolve_target_ids', _CLS,
        _A + _E + '本行（`src/async_computations/handle.mbt:489`–`:526`）交回一个事件要重算的宿主行的 id。自己不发写语句，不交出句柄；归类按以这些行为宿主的写。'
        '目标是一列或几列时调度器调它（`resolve_target_hosts`，`src/runtime/scheduler.mbt:1311`），再对每个 id 运行计算、应用输出。'
        '所以 id 选的是行；写哪个实体的哪几列由目标定，目标在解析 handle 时固定成 schema 的绑定的（`ComputationRegistry::resolve_schema_handles`，`' + _PR + ':2198`；`ComputationRegistry::build_handle_from_binding`，`:1927`）。'
        'id 由定义里的 `resolve_target_ids` 给（`src/async_computations/handle.mbt:495`）；没有这个函数而目标是一列时，取事件的记录 id（`:504`）或目标记录的全部行的 id（`:509`–`:521`）。'
        '定义里的函数是应用的代码，经 `lend_to_definition`（`:293`）借到属主是这个计算的上下文（`Scheduler::propagate_with_async_hooks`，`src/runtime/scheduler.mbt:2059`）；'
        '它经上下文的写方法做的写归那些方法各自的行，写之前以这个属主问规则 `authorize_computation_write`（`' + _WA + ':163`），写自己的目标列放行，写同一行别的列被拒绝（探针 zd4）。'
        + _MUT + _PA),
})
