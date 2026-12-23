# M-04 step (8), the application of an asynchronous result, the handles of the engines and the output variants. Positions are those of b6663a91.
_A = '裁定：第 55 圈，位置取自 b6663a9。'
_E = '（M-04 第 (8) 步 A4b；命令输出 `evidence/cycle-55/lane-d-a4b/facts.txt`，探针 `evidence/cycle-55/lane-d-a4b/probe.txt`）'
_CLS = '由声明驱动的框架写'
_G = 'A4b'
_MB = 'src/async_computations/pkg.generated.mbti'
_ST = 'src/async_computations/scheduled_trigger.mbt'
_EP = 'src/async_computations/external_process.mbt'
_OB = 'src/async_computations/outbox.mbt'
_MW = 'src/async_computations/managed_worker.mbt'
_EN = 'src/async_computations/engine.mbt'
_HA = 'src/async_computations/handle.mbt'
_WA = 'src/runtime/write_authorization.mbt'
_PR = 'src/runtime/protocol.mbt'
_SC = 'src/runtime/scheduler.mbt'
_CT = 'src/runtime/controller.mbt'
_PA = '写哪个对象、哪几列、哪种变更由声明与源码静态确定，按 P-1 口径 (a) 成立。不带前提。'
_MUT = '声明编译之后仍可改，登记为 OOS-09。'
_SAME = '剩下的写属同一类，所以本行归这一类。按 P-1 口径 (a) 成立。不带前提。'

_PIN = ('任务表由声明定：条目的表名在登记时由定义的目标与 `async_config` 算出（`AsyncComputationEngine::register`，`' + _EN + ':94`、`:110`）；'
        '准入（`admission_refusal`，`:356`）要求 schema 在同一目标上声明了异步计算，且有一条的 `async_config` 与定义的相等（`pin_refusal`，`:294`、`:303`），'
        '并要求这个名字不是这份 schema 的实体表、连接表、框架表或别的目标的任务表（`collision_refusal`，`:252`、`:263`）。')

# Where the kernel branches on a result of `async_return`, and whose target it is.
_TWO = ('内核按它分支的位置有两处（facts.txt 第 1 节；`AsyncReturnApplyResult::settled` 交回同一种变体，不计在内）。')
_TGT = ('目标由声明定：应用任务结果时，定义先对照控制器的 schema 准入（`AsyncComputationEngine::admitted_entry`，`' + _EN + ':1073`），属主是 schema 在这个目标上声明的 id 与这个目标（`AsyncComputationEngine::handle_async_return`，`:1074`）；'
        '当场给出结果时，handle 的目标在解析时对照 schema 的绑定固定下来（`ComputationRegistry::resolve_schema_handles`，`' + _PR + ':2196`、`:2212`），不经声明直接登记 handle 的两个入口带 `@kernel.Cap`（`ComputationRegistry::register_handle`、`Controller::register_computation`，`src/runtime/pkg.generated.mbti:305`、`:444`）。')
_HTGT = ('目标由声明定：handle 的目标在解析时对照 schema 的绑定固定下来（`ComputationRegistry::resolve_schema_handles`，`' + _PR + ':2196`、`:2212`），'
         '不经声明直接登记 handle 的两个入口带 `@kernel.Cap`（`ComputationRegistry::register_handle`、`Controller::register_computation`，`src/runtime/pkg.generated.mbti:305`、`:444`）。')
_OUT = '本行是异步定义的 `compute` 交回的结果的一个变体'
_RES = '本行是异步定义的 `async_return` 交回的结果的一个变体'
_ONE = ('内核处理它的位置有一处（facts.txt 第 1 节）：`execute_compute_outcome_in_tx` 的这一分支（`' + _HA + ':{n}`），由 `AsyncComputationHandle` 的两个计算方法 `compute_full` 与 `compute_incremental` 调用（`:537`、`:551`）。')

_TRIG = ('引擎的字段都是私有的（`ScheduledTriggerEngine`，`' + _ST + ':167`–`:172`），能用的是它的公开方法与 `RuntimeHook` 的实现（facts.txt 第 2 节）。'
         '发写语句或使别的行写的有七个，即 TR-035 至 TR-038 与 TR-040 至 TR-042：`on_setup`、`on_schedule_timer`、`before_commit`、`drain_due_triggers`、`reclaim_expired_leases`、`cancel_trigger`、`cleanup_terminal_triggers`，都已裁为本类，不带前提。'
         '`ScheduledTriggerEngine::attach` 把引擎登记为一个控制器的钩子（`:217`），此后的写仍是上面三个钩子方法的。'
         '其余的不写：`new` 造引擎；`ScheduledTriggerEngine::find_trigger`、`ScheduledTriggerEngine::find_trigger_by_key`、`ScheduledTriggerEngine::list_triggers` 发的是 `SELECT`（`:4854`、`:4885`、`:4917`）；别的钩子方法不发语句（`on_registered`、`requires_full_old_record`、`on_rollback`、`after_propagation_before_finalize`、`after_commit`、`on_async_scheduled`，`:954`、`:976`、`:985`、`:993`、`:1473`、`:1482`）。'
         '写集是这七行的。' + _MUT + _SAME)
_PROC = ('引擎的字段都是私有的（`ExternalProcessEngine`，`' + _EP + ':443`–`:450`），能用的是它的公开方法与 `RuntimeHook` 的实现（facts.txt 第 2 节）。'
         '发写语句或使别的行写的有四个，即 TR-015 至 TR-018：`on_setup`、`after_propagation_before_finalize`、`before_commit`、`settle_external_process`，都已裁为本类，不带前提。'
         '`ExternalProcessEngine::attach` 把引擎登记为一个控制器的钩子（`:495`），此后的写仍是上面三个钩子方法的。'
         '其余的不写：`new` 造引擎；别的钩子方法不发语句（`on_registered`、`requires_full_old_record`、`on_rollback`、`after_commit`、`on_async_scheduled`，`:1063`、`:1085`、`:1096`、`:1600`、`:1609`；`on_schedule_timer` 取缺省实现，`' + _PR + ':2310`）。'
         '写集是这四行的。' + _MUT + _SAME)
_WORK = ('worker 的字段除 `config` 外都是私有的（`ManagedWorker`，`' + _MW + ':137`–`:148`），`config` 是配置的值（`ManagedWorkerConfig`，`' + _MB + ':249`）。能用的是它的公开方法（facts.txt 第 2 节）。'
         '使别的行写的有三个，即 TR-022 至 TR-024：`poll_outbox_once`、`poll_triggers_once`、`tick_once`，都已裁为本类，不带前提。'
         '其余的不发语句：`new` 造 worker，`ManagedWorker::register_outbox_handler`、`ManagedWorker::register_external_process_handler`、`ManagedWorker::ignore_topic` 改 worker 自己的映射（`' + _MW + ':198`、`:238`、`:264`），`ManagedWorker::unregistered_topics`、`ManagedWorker::verify_topic_closure`、`ManagedWorker::registered_topics` 读声明与这些映射（`:271`、`:305`、`:319`）。'
         '登记的处理器收到的是条目与命令的值，不是句柄（`' + _MB + ':241`、`:242`）。'
         '写集是这三行的。' + _MUT + _SAME)

GROUPS += [('M-04 第 (8) 步 A4b：应用异步结果、各引擎的句柄与输出变体', _G, '`evidence/cycle-55/lane-d-a4b/`（逐行语义裁定，位置取自 b6663a91）', '无：都不改源码', 12)]

ROWS.update({
    'TR-013': (_G, 'AsyncComputationEngine::handle_async_return', _CLS,
        _A + _E + '本行（`' + _EN + ':1065`–`:1323`）把一个异步任务的结果应用到它的目标上。'
        '调用方给的是控制器、定义的 id、任务的 id 与派发选项：定义的 id 在引擎里选一个条目，任务的 id 在它的任务表里选一行。'
        '第一条语句之前，条目对照这个控制器的 schema 准入（`AsyncComputationEngine::admitted_entry`，`:1073`）。写有两部分。'
        '(1) 任务表：`mark_task_status_in_tx`（`:1018`）发 `UPDATE`，按任务的 id 改 `status` 一列，值是 `skipped`（`:1172`、`:1206`、`:1250`）或 `applied`（`:1304`）。' + _PIN + '任务表是框架表，算作写面（P-4 补充结论八）。'
        '(2) 目标：属主是 schema 在这个目标上声明的 id 与这个目标（`:1074`），内核以它造上下文（`Controller::rebuild_context`，`' + _CT + ':1602`），借给定义的 `async_return`（`lend_to_definition`，`' + _HA + ':293`），'
        '再由 `apply_return_result_in_tx`（`:206`）按交回的变体写：字典项归 TR-150（`:240`），一列归 TR-159（`:250`、`:268`），实体的行归 TR-154 与 TR-151（`replace_entity_records_in_tx`，`:139`、`:141`），关系的连接归 TR-157 与 TR-155（`replace_relation_links_in_tx`，`:161`、`:168`）；变体与目标不合时抛错（`:222`、`:233`、`:283`）。'
        '`async_return` 自己经上下文做的写归上下文的各个写方法。它们写之前以上下文的属主问规则（`ComputationContext::authorize_write`，`' + _WA + ':363`；`authorize_computation_write`，`:163`）；'
        '探针 zg1：四种目标各试写自己的目标与六样别的东西，放行的是自己的目标。这一点靠借出的上下文与原来的同一个属主（`ComputationContext::lend`，`' + _PR + ':292`）与这几个写方法共用的 `ComputationContext::write`（`:321`）。'
        '写集里目标的部分是附录 F SW-034、SW-036、SW-039、SW-027、SW-029 与 `insert_entity_row_in_tx`、`insert_relation_link_in_tx` 各行「由声明决定」的全部对象；由补丁或字段选定的 K4（外键列）：建实体的行时规则拒绝外键列（`' + _WA + ':222`），改一列时只在目标自己就是那一列时写得到。'
        '目标是 `_isDeleted_` 时写的也是这一列，不删行（探针 zg5），登记为 OOS-60。'
        '传播与提交前的钩子归 TR-124（`' + _EN + ':1296`）与 TR-126（`:1310`）。'
        + _MUT + _PA),
    'TR-127': (_G, 'Controller::recompute_time_dependent', _CLS,
        _A + _E + '本行是入口行（契约 1 C 类「前提随结论」）：经别的人口行做的写归那些行，下面只按编号引用，不陈述它们的归类。设计契约 1 C 类「裁定步」把本行列为转给 TR-167 的转发行，TR-167 还没有裁定，所以没有归类可引；本行的归类就本行自己作出。本行（`' + _CT + ':1890`–`:1933`）除接收者外不收参数。'
        '它在一个事务里自己造一条时钟事件（`_ClockTick_` 的 `Update`，时刻取自控制器的时钟，`:1900`、`:1894`），'
        '交给 `Scheduler::propagate_with_async_hooks`（`:1909`，TR-167），存储、调度器与两组钩子都是控制器自己的；再把派生的事件交给提交前的钩子（`Controller::notify_before_commit_in_tx`，`:1922`，TR-126）。'
        '时钟事件自己不写进库，也不在交给提交前的钩子的事件里（`:1919`）。本行没有自己的写。'
        'TR-167 的签名带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:741`），能力由本行铸造；契约 1 B (7) 要问的是调用方选定的写入对象有没有转交给加闸符号，本行的调用方没有东西可选。'
        '运行哪些计算、写哪些目标由 schema 的绑定定：调度器由控制器的注册表对照它的 schema 解析出的 handle 建成（`Controller::ensure_scheduler`，`' + _CT + ':1952`）。探针 zg4 列出两次运行的写语句。'
        + _MUT + _PA),
    'HX-092': (_G, 'AsyncComputationEngine::new', _CLS,
        _A + _E + '本行（`' + _EN + ':64`–`:73`；`' + _MB + ':100`）交出一个空的异步引擎。自己不写；归类按经这个引擎还能做的写。'
        '引擎的字段都是私有的（`AsyncComputationEngine`，`' + _EN + ':51`–`:59`），能用的是它的公开方法（facts.txt 第 2 节）。'
        '发写语句或使别的行写的有四个，即 TR-011 至 TR-014：`complete_task_as_worker`、`invalidate_unapplied_tasks`、`handle_async_return`、`cleanup_async_tasks`，都已裁为本类，不带前提。'
        '`attach` 向一个控制器登记钩子与各定义的 handle，此后的写见 HX-145。'
        '其余的不写：`AsyncComputationEngine::register`、`AsyncComputationEngine::task_table_name`、`AsyncComputationEngine::registered_computation_ids` 不发语句（`:78`、`:475`、`:484`），`AsyncComputationEngine::list_tasks` 与 `AsyncComputationEngine::find_task` 发的是 `SELECT`（`:900`、`:929`）。'
        '清理的回调收到的存储与事务连接是另两个交出位置，归 HX-001 与 HX-002；`handle_async_return` 借给定义的回调的上下文（`ComputationContext::lend`，`' + _PR + ':292`）见 TR-013。'
        '写集是上面各行的。' + _MUT + _SAME),
    'HX-094': (_G, 'ExternalProcessEngine::new', _CLS,
        _A + _E + '本行（`' + _EP + ':455`；`' + _MB + ':218`）以调用方给的 schema 造一个外部过程引擎交出。自己不写；归类按经这个引擎还能做的写。' + _PROC),
    'HX-090': (_G, 'ManagedRuntime.external_processes', _CLS,
        _A + _E + '本行是公开字段（`ManagedRuntime`，`src/facade.mbt:638`；`src/pkg.generated.mbti:225`），交出这个运行时造好并挂接到它的控制器的外部过程引擎（`new_managed_controller`，`src/facade.mbt:689`），schema 没有声明外部过程时是空的（`:672`）。自己不写；归类按经这个引擎还能做的写。' + _PROC),
    'HX-095': (_G, 'ManagedWorker::new', _CLS,
        _A + _E + '本行（`' + _MW + ':156`–`:176`；`' + _MB + ':238`）以调用方给的控制器、引擎与配置造一个 worker 交出；没有给发件箱引擎时以控制器的 schema 造一个（`' + _MW + ':166`）。自己不写；归类按经这个 worker 还能做的写。' + _WORK),
    'HX-091': (_G, 'ManagedRuntime::new_worker', _CLS,
        _A + _E + '本行（`src/facade.mbt:1047`–`:1058`；`src/pkg.generated.mbti:242`）以运行时自己的控制器与引擎调 `ManagedWorker::new`（`src/facade.mbt:1051`，HX-095），把 worker 交出。自己不写；归类按经这个 worker 还能做的写。' + _WORK),
    'HX-096': (_G, 'OutboxEngine::new', _CLS,
        _A + _E + '本行（`' + _OB + ':109`；`' + _MB + ':288`）以调用方给的 schema 造一个发件箱引擎交出。自己不写；归类按经这个引擎还能做的写。'
        '引擎的字段都是私有的（`OutboxEngine`，`' + _OB + ':101`–`:104`），能用的是它的公开方法与两个钩子 trait 的实现（facts.txt 第 2 节）。'
        '发写语句的有十个，即 TR-025 至 TR-034：`on_setup`、`before_commit`、`on_erase_subject`、`claim_outbox_batch_in_tx`、`claim_outbox_batch`、`ack_outbox`、`fail_outbox`、`reclaim_expired_leases`、`replay_dead_letter`、`cleanup_terminal_entries`，都已裁为本类，不带前提。'
        '另有 `on_erase_subject_with_context` 取缺省实现，转给 `on_erase_subject`（`' + _PR + ':2419`）；`OutboxEngine::attach` 把引擎登记为一个控制器的两种钩子（`' + _OB + ':141`、`:142`），此后的写仍是上面三个钩子方法的。'
        '其余的不写：`OutboxEngine::find_entry` 与 `OutboxEngine::list_entries` 发的是 `SELECT`（`:3812`、`:3841`），别的钩子方法不发语句（`on_registered`、`after_propagation_before_finalize`、`requires_full_old_record`、`after_commit`、`on_async_scheduled`，`:1971`、`:1989`、`:2005`、`:2386`、`:2395`、`:2408`；`on_schedule_timer`、`on_rollback` 取缺省实现，`' + _PR + ':2310`、`:2317`）。'
        '写集是这十行的。' + _MUT + _SAME),
    'HX-097': (_G, 'ScheduledTriggerEngine::new', _CLS,
        _A + _E + '本行（`' + _ST + ':178`；`' + _MB + ':355`）以调用方给的 schema 造一个触发器引擎交出。自己不写；归类按经这个引擎还能做的写。' + _TRIG),
    'HX-089': (_G, 'ManagedRuntime.triggers', _CLS,
        _A + _E + '本行是公开字段（`ManagedRuntime`，`src/facade.mbt:637`；`src/pkg.generated.mbti:224`），交出这个运行时造好并挂接到它的控制器的触发器引擎（`new_managed_controller`，`src/facade.mbt:682`），schema 没有要用它的声明时是空的（`:669`）。自己不写；归类按经这个引擎还能做的写。' + _TRIG),
    'OV-011': (_G, 'AsyncComputeOutcome::Resolved(result~ : @json.Json, args~ : @json.Json)', _CLS,
        _A + _E + _OUT + '（`AsyncComputeOutcome`，`' + _MB + ':117`），带结果与参数两段 JSON，不带表名、列名与变更种类。' + _ONE.format(n=342) +
        '这一分支把上下文借给定义的 `async_return`（`lend_to_definition`，`:343`），两段 JSON 原样交给它（`:350`），内核自己不存它们；再按 `async_return` 交回的变体处理：'
        '`Value` 换成 `ComputationOutput::Value`（`:353`），此后归 OV-001；`EntityRecords` 与 `RelationLinks` 经 `apply_return_result_in_tx` 写（`:356`），归 OV-015、OV-016；`Mutations` 与 `NoOp` 不写（`:359`）。后四种都交回 `ComputationOutput::Mutations`，归 OV-003。'
        '`async_return` 自己经上下文做的写归上下文的各个写方法，写之前以上下文的属主问规则（`authorize_computation_write`，`' + _WA + ':163`）；这一点靠借出的上下文与原来的同一个属主（`ComputationContext::lend`、`ComputationContext::write`，`' + _PR + ':292`、`:321`）。'
        '探针 zg2 列出每种变体在每种目标上的写语句。' + _HTGT + _MUT + _PA),
    'OV-012': (_G, 'AsyncComputeOutcome::Async(args~ : @json.Json, freshness_key~ : String?)', _CLS,
        _A + _E + _OUT + '（`AsyncComputeOutcome`，`' + _MB + ':118`），带参数与新鲜度键，不带表名、列名与变更种类。' + _ONE.format(n=365) +
        '这一分支不发语句：它定下新鲜度键（`resolve_freshness_key`，`:366`），把键与参数包成一段 JSON（`encode_async_schedule_envelope`，`:373`），换成 `ComputationOutput::AsyncScheduled` 交回（`:374`），此后归 OV-005。两样都是值。'
        + _HTGT + _MUT + _PA),
    'OV-014': (_G, 'AsyncReturnApplyResult::Value(@driver.SqlValue)', _CLS,
        _A + _E + _RES + '（`AsyncReturnApplyResult`，`' + _MB + ':138`），带一个值，不带表名、列名与变更种类。' + _TWO +
        '(1) `apply_return_result_in_tx` 的这一分支（`' + _HA + ':237`）在应用任务结果时走到（`AsyncComputationEngine::handle_async_return`，`' + _EN + ':1286`，TR-013），按定义的目标写：字典项的一行归 TR-150（`' + _HA + ':240`）；一列归 TR-159（`:250`、`:268`），行是任务所记的宿主，没有宿主、行不在或值相同时不写；目标是几列、实体或关系时抛错（`:283`）。'
        '(2) `compute` 当场给出结果时，`execute_compute_outcome_in_tx` 把它换成 `ComputationOutput::Value` 交回（`:353`），此后归 OV-001。'
        '两个方法经 `ComputationContext::write`（`' + _PR + ':321`）写，写之前以这个键、这一列问规则（`ComputationContext::set_owned_global_value`、`ComputationContext::update_owned_property`，`' + _PR + ':951`、`:1344`；`authorize_computation_write`，`' + _WA + ':296`、`:251`）。'
        '写集是附录 F SW-034、SW-036、SW-039 各行「由声明决定」的全部对象；SW-036 的 K4（外键列）只在目标自己就是那一列时写得到。目标是 `_isDeleted_` 时，(1) 写的也是这一列，不删行（探针 zg5），登记为 OOS-60。'
        + _TGT + _MUT + _PA),
    'OV-015': (_G, 'AsyncReturnApplyResult::EntityRecords(Array[Map[String, @driver.SqlValue]])', _CLS,
        _A + _E + _RES + '（`AsyncReturnApplyResult`，`' + _MB + ':139`），带一批行。' + _TWO +
        '(1) `apply_return_result_in_tx` 的这一分支（`' + _HA + ':215`）：定义的目标是实体时由 `replace_entity_records_in_tx` 写（`:218`），不是实体时抛错（`:222`）。写有两种，都经上下文的写方法：删这个实体的全部行（`:139`），归 TR-154；按给的各行建行（`:141`），归 TR-151。'
        '(2) `compute` 当场给出结果时，`execute_compute_outcome_in_tx` 调同一个函数（`:356`），再交回 `ComputationOutput::Mutations`，归 OV-003。'
        '实体名取自定义的目标，行的列与值由 `async_return` 给。两个方法经 `ComputationContext::write`（`' + _PR + ':321`）写，写之前以这个实体名与所给的列问规则（`ComputationContext::delete_owned_entity`、`ComputationContext::create_owned_entity`，`' + _PR + ':1171`、`:979`）：'
        '实体不是属主的目标，或有一列是外键或归别的声明拥有，即拒绝（`authorize_computation_write`，`' + _WA + ':216`、`:222`）；归别的声明拥有的列里唯一的例外是许可手填的序列列（声明带 `allow_manual_value=true`，`:181`），只在建行时可以给它值。'
        '写集是附录 F SW-027 与 `insert_entity_row_in_tx` 两行「由声明决定」的全部对象；后者由字段选定的 K4 在这里没有，规则拒绝外键列。'
        + _TGT + _MUT + _PA),
    'OV-016': (_G, 'AsyncReturnApplyResult::RelationLinks(Array[AsyncRelationLink])', _CLS,
        _A + _E + _RES + '（`AsyncReturnApplyResult`，`' + _MB + ':140`），带一批连接。' + _TWO +
        '(1) `apply_return_result_in_tx` 的这一分支（`' + _HA + ':226`）：定义的目标是关系时由 `replace_relation_links_in_tx` 写（`:229`），不是关系时抛错（`:233`）。写有两种，都经上下文的写方法：读出这个关系现有的连接，按两端逐对删（`:153`、`:161`），归 TR-157；按给的各条建连接（`:168`），归 TR-155。'
        '(2) `compute` 当场给出结果时，`execute_compute_outcome_in_tx` 调同一个函数（`:356`），再交回 `ComputationOutput::Mutations`，归 OV-003。'
        '关系名取自定义的目标，连接的两端、附带属性与值由 `async_return` 给。两个方法经 `ComputationContext::write`（`' + _PR + ':321`）写，写之前以这个关系名与所给的属性问规则（`ComputationContext::delete_owned_relation`、`ComputationContext::create_owned_relation`，`' + _PR + ':1273`、`:1199`）：'
        '关系不是属主的目标，或有一个属性归别的声明拥有，即拒绝（`authorize_computation_write`，`' + _WA + ':228`、`:235`）；唯一的例外是许可手填的序列列（声明带 `allow_manual_value=true`，`:181`），只在建连接时可以给它值。'
        '写集是附录 F SW-029 与 `insert_relation_link_in_tx` 两行「由声明决定」的全部对象。'
        + _TGT + _MUT + _PA),
    'OV-018': (_G, 'AsyncReturnApplyResult::NoOp', _CLS,
        _A + _E + _RES + '（`AsyncReturnApplyResult`，`' + _MB + ':142`），没有载荷，给不出表、列、行与值。' + _TWO +
        '(1) `apply_return_result_in_tx` 的这一分支什么都不做（`' + _HA + ':214`）；任务的状态照样改为 `applied`，归 TR-013。'
        '(2) `compute` 当场给出结果时，`execute_compute_outcome_in_tx` 把它换成 `ComputationOutput::Mutations` 交回（`:359`），此后归 OV-003。'
        '`async_return` 自己经借出的上下文做的写（`ComputationContext::lend`、`ComputationContext::write`，`' + _PR + ':292`、`:321`）归上下文的各个写方法，内核收下它们的事件不看变体（`AsyncComputationEngine::handle_async_return`，`' + _EN + ':1295`；`apply_computation_output`，`' + _SC + ':1556`）。'
        + _TGT + _MUT + _PA),
})
