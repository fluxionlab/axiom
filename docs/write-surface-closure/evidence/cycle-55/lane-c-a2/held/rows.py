# Rows of batch A2 taken out of the generator input (classified.d/c54-a2.py), with the text they had at 1f73dd4f; not read by the generator.
# Self-contained, in the format of a batch input. Positions are those of 9b829e7b. Why each is held: N-180, and section 3 of ../proposal.md.
ROWS = {}
_A = '裁定：第 55 圈，位置取自 9b829e7。'
_E = ('（M-04 第 (8) 步 A2；命令输出：`evidence/cycle-55/lane-c-a2/reached.txt` 取自 9b829e7；`evidence/cycle-54/lane-a/` 的 `p1/p1.txt`、`b3/p2-probes.tsv`、`b3/p2-run.txt` 取自 4219524，'
      '所涉的写函数与规则在两个提交上文字相同；本行引到的别的声明，改过的只按 9b829e7 上的代码写，逐条比对见 `evidence/cycle-55/lane-c-a2/cited-4219524.txt`）')
_CLS = '由声明驱动的框架写'
_G = 'A2'
_TX = ('调用方给的事务有两种来源，都不改变归类：一是应用在自己打开的 driver 上开的（OOS-05）；二是内核的，由开放 trait 的钩子方法参数（`src/runtime/pkg.generated.mbti:885`、`:886`、`:887`、`:913`、`:914`、`:932`、`:935`）'
       '与清理回调的 `AsyncCleanupHookContext.tx`（`src/async_computations/pkg.generated.mbti:59`）交给应用，都不带能力（OOS-03）。两种事务上应用本来就能执行任意 SQL，')
_TRG = ('写集：框架表 `_ScheduledTrigger_`，表名是常量 `scheduled_trigger_table_name`（`src/async_computations/managed_effects_ddl.mbt:7`），表与列由框架的建表语句定死（`compile_scheduled_trigger_ddl`，`:179`），不随 schema 变。')
_FW = '框架表算作写面（P-4 补充结论八），所以本行留在人口里。'
_PA = '按 P-1 口径 (a) 写哪张表、哪几列、哪种变更静态确定，值可以来自调用方。'
_CMP = ('两份 schema 相同，指同一个值或写成文本逐字相同（`same_declarations`，`src/async_computations/engine_schema.mbt:67`），相同之后引擎改用控制器的那一个值（`:78`）；引擎所持的 schema 只能经带核对的方法取得，绕开的写法在全包非测试代码里 0 处（`checks.txt` 列出每一处读）。')
_DRAIN = ('写分三部分。(1) 队列行自身：' + _TRG.replace('写集：', '') +
          '领取把到期的 `pending` 与租约过期的 `leased` 行改为 `leased`（`claim_due_triggers_in_tx`，`src/async_computations/scheduled_trigger.mbt:1497`）；此后只按这一行的 id、`leased` 状态、租约持有者与到期时刻改同一行：'
          '记进度（`save_trigger_dispatch_progress`，`:1841`）、记终态（`mark_trigger_status_in_tx`，`:1911`）、记失败或死信（`record_trigger_failure`，`:2637`、`:2715`）、按改期信号改期（`reschedule_trigger_via_defer_signal`，`:3246`；`:3321` 一支改的是同一 id 已回到 `pending` 的行）。列都是字面量，id 是表的主键（`src/async_computations/managed_effects_ddl.mbt:18`）。'
          '改期的时刻可以由后提交回调改写，是 OOS-20：写集不变，只影响时间与走触发还是改期。'
          '(2) 宿主行与结算标记：声明按队列行里的 `spec_name` 在控制器的 schema 里查（`src/async_computations/scheduled_trigger.mbt:4777`、`:4799`），查不到即报错并记为失败；写哪个实体取自查到的声明，不取自队列行里的实体名。'
          '定时触发器写声明的 `host_entity` 里那个 id 的行，列是 `on_due_patches` 所列的属性（`:2981`、`:3937`，写在 `:3002`、`:3958`，SW-013）；外部过程超时写声明的 `on_expired` 所列的属性（`:4528`，写在 `:4544`，SW-013）与该过程、该宿主的结算标记（`:4626`，SW-034），两处都要求宿主行的围栏等于队列行的围栏（`:4382`–`:4383`）。'
          '补丁的属性编译时已核对都声明在宿主实体上（`src/core/compile.mbt:1769`–`:1770`、`:1972`–`:1974`），所以附录 F SW-013 的 K4 在本行也由声明决定，没有调用方选定的列；生命周期后果是附录 F SW-013、SW-034 两行「由声明决定」的全部对象。'
          '队列行对应哪条声明，靠类别与名字区分：两类声明的名字各自在一份 schema 之内不重复，由编译保证（`:1677`–`:1678`、`:1813`–`:1814`）。旧版本的 schema 留下的队列行按名字落到现在的同名声明上，写的仍是现在的声明所列的实体与属性；换过宿主实体的过程以同样的方式认错结算标记，登记为 OOS-50。'
          '(3) 经别的人口行做的写，归那些行，下面只列编号，不陈述它们的归类：派发声明的 `target_interaction`（`src/async_computations/scheduled_trigger.mbt:3582`，TR-131，带内核自己的凭据，`:3578`）与 `target_event_source`（`:3665`，TR-132），两个名字编译时核对过（`src/core/compile.mbt:1748`、`:1758`）；'
          '宿主行的改动与计时器的时钟事件经 `propagate_trigger_events_in_tx`（`src/async_computations/scheduled_trigger.mbt:2222`）传播并交给提交前的钩子（`:2231` TR-125，`:2250` TR-126）。计算的计时器到期时（`execute_realtime_trigger`，`:4094`）本行自己只记终态、交出时钟事件，不写宿主行；这一行是哪个计算的，由计算按键里的 id 认，跨版本的一面由 N-172、N-174 管，不影响本行自己写什么。'
          '`reached.txt` 本行列出的发语句或带能力调用的声明，就是上面引到的这些，另有只读的 `check_spec_match_exp_outside_tx`。'
          '调用方给控制器、时刻、条数、租约持有者与时长、重试选项与链深：只决定何时、领哪些行，选不了写哪个实体或哪些列；给一个偏大的时刻会使还没到期的行提前触发。'
          '所凭的声明：控制器 schema 的 `ScheduledTriggerSpec`（`src/core/ports.mbt:95`）与 `ExternalProcessSpec`（`:137`）。' + _PA + '不带前提。')
_ERASE = ('所做的写都经登记在控制器上的擦除钩子：列表是私有字段（`src/runtime/controller.mbt:1103`），由 `Controller::register_pii_erasure_hook`（`:1465`）加入。写归钩子所在的行，下面只列编号，不陈述它们的归类：内核自己的实现只有 `OutboxEngine`（TR-027；`git grep -n "PiiErasureHook for" 9b829e7b -- src`，其余在测试里），应用的实现是 HX-071、HX-072。'
          '本行自己没有写语句，不选定写哪张表、哪一列，也不改动调用方给的主体种类、主体 id 与模式。'
          '交给钩子的事务不加闸，理由四点。一，本行不交出内核的事务：事务是调用方带来的，本行只把它转给登记的钩子，调用方原来没有的句柄，它和钩子都不因此得到。二，经本行写不出没有声明的基础事实：内核的那个实现只写 `_Outbox_`（`src/async_computations/outbox.mbt:2574`、`:2609`），'
          '哪些条目、哪些字段由登记处控制器的 `@pii` 注解选定；应用的实现写什么由应用自己的代码定，用的是调用方本来就持有的事务。所以 D-05 的条件「不带能力参数的公开方法里没有一个能不经声明写基础事实」（HX-082、HX-083 以它为前提，N-168）在本行成立。'
          '三，它不是内核跨包管道：非测试的调用点只有同包的 `erase_subject_in_tx`（`src/runtime/compliance.mbt:2267`）与 `src/runtime/controller.mbt:1501`（`git grep -n notify_pii_erasure_hooks 9b829e7b -- src`，其余在测试里），它公开不是因为包的边界，D-04 列举的已知成员里也没有它；'
          '同处的 `notify_before_commit_in_tx` 列在 D-04 里，它收的是事件数组，由别的包调用。四，D-04 要「写不出声明绑定的加闸」，本行写得出，就是上面的 `@pii` 注解。'
          '与经 `Controller::erase_subject`（TR-112）到达时的区别：单独调用本行只擦发件箱一侧，不擦事实行。内核的钩子只取上下文里的主体与模式（默认实现，`src/runtime/protocol.mbt:2262`），快照与大对象清单它不读；它删除已有的条目或换成假名。'
          '引擎另按事务号记下这个主体（`src/async_computations/outbox.mbt:2436`），同一事务号随后的提交前钩子取出它（`:2027`–`:2034`），这个主体的新条目不写出，或换成假名再写（`:2319`–`:2363`）。应用自带的事务可以报出别的事务号，那个事务里这个主体的新条目就不写出或被换成假名；受影响的仍是同一张表、同样的列，不涉及基础事实，属同一登记（OOS-03、OOS-05）。经本行做到这一点只要控制器，不要引擎；而 `ManagedRuntime` 的引擎是公开字段（`src/pkg.generated.mbti:223`），拿着它直接调用钩子效果相同。' + _TX + '并且也能直接调用同一个钩子（它是公开 trait 的方法），所以本行不增加能力。'
          '与已锁定的入口行 TR-128、TR-129 写法相同：本行不带前提，所引的行改判不改变本行。暂定类别是内核跨包管道（规则 C6），理由如上，不取。')

ROWS.update({
    'TR-023': (_G, 'ManagedWorker::poll_triggers_once', _CLS,
        _A + _E + '本行（`src/async_computations/managed_worker.mbt:538`–`:650`）自己没有写语句：第一句核对三个引擎的声明与控制器相同（`:543`；`require_own_engines`，`:339`），不同即报错；再在控制器的 driver 上取会话级的建议锁（`:554`；driver 不支持时用进程内的互斥标记，`:129`），取不到就返回；取到后只调一次排空，有应用给的引擎时调 TR-038（`:576`、`:620`），没有时调 TR-039（`:586`、`:630`），结束时放锁。锁不落任何行。'
        '按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：两行都是「由声明驱动的框架写」，都在本批。交给它们的控制器是本行自己的，条数、租约时长、持有者与链深取自配置，时刻与重试选项取自调用方，没有一样选定写哪个实体或哪些列。不带前提。'),
    'TR-024': (_G, 'ManagedWorker::tick_once', _CLS,
        _A + _E + '本行（`src/async_computations/managed_worker.mbt:655`–`:672`）依次调 TR-022（`:660`）与 TR-023（`:661`），把两份报告合成一份，没有别的语句；时刻与重试选项原样交给两者。按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：两行都是「由声明驱动的框架写」，都在本批。不带前提。'),
    'TR-036': (_G, 'impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_schedule_timer', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:1074`–`:1104`）先过两道核对，再写一处。第一道（`:1080`，`declared_for`，`src/async_computations/engine_schema.mbt:169`）：引擎的声明必须与上下文所属控制器的 schema 相同，引擎也必须交给过控制器，否则抛 `Unsupported`。' + _CMP +
        '第二道是 `ctx.require_own_timer(request)`（`src/async_computations/scheduled_trigger.mbt:1081`；定义 `src/runtime/protocol.mbt:541`）：触发键要能解出一个计时器，且它的计算 id 就是上下文属主的 id（`:573`）；以请求种类 `Timer` 问 D-19 的规则（`:549`；规则在 `src/runtime/write_authorization.mbt:309`–`:313`）；'
        '请求里的计算 id、记录名与记录 id 都与属主的绑定和键一致（`src/runtime/protocol.mbt:550`–`:553`），任一不符即抛错。随后读一次有没有旧格式的计时行（`src/async_computations/scheduled_trigger.mbt:1082`，有即报错），再二选一：取消（`:1084`；`cancel_scheduled_trigger_by_key_in_tx`，`:534`）或设定（`:1092`；`upsert_scheduled_trigger_in_tx`，`:386`）。'
        '两个写函数在 P1 的排除表里，`reached.txt` 本行也只到这两个。' + _TRG +
        '行由触发键定（表上唯一，`src/async_computations/managed_effects_ddl.mbt:190`–`:191`），键由计算的 id、计时器的名字与宿主 id 编码，前两段带长度（`src/storage/computation_timer_key.mbt:24`），不同的三样得不出同一个键；类别固定为 `RealTime`，另两族键的前缀是 `spec:` 与 `extproc:`。'
        '本行选不到别的计算的计时器，靠的是计算的 id：属主只能来自 schema 声明（D-11、D-12，`src/runtime/write_authorization.mbt:30`；上下文的构造带 `@kernel.Cap`，`src/runtime/protocol.mbt:179`），而一份 schema 之内两条绑定的 `computation_id` 不重复，由编译保证（`src/core/compile.mbt:2618`–`:2628`；`src/core/open_schema.mbt:123`）。跨 schema 版本不在这个保证之内：旧版本留下的计时行是谁的，由 N-172、N-174 处理。'
        '调用方给到期时刻、围栏、载荷、是否取消与宿主 id，都是值或在自己的计时器之间选。' + _PA + '本行是公开的 trait 方法，拿着引擎的代码可以绕开 `ComputationContext::schedule_timer` 直接调用，所以才在这里再问一次规则；不带能力的上下文公开方法有 33 个，没有一个交回上下文或收属主（`reached.txt` 末行），所以给什么请求都超不出上下文的属主。'
        + _TX + '而本行仍只写属主自己的计时器，所以不增加能力。P2 覆盖请求种类 `Timer`，拒绝与接受各有探针，两个目标通过。' + _FW + '不带前提。'),
    'TR-038': (_G, 'ScheduledTriggerEngine::drain_due_triggers', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:4696`–`:4826`）第一句把引擎的声明与 `controller.schema` 比较（`:4706`；`bound_to` 与 `require`，`src/async_computations/engine_schema.mbt:112`、`:187`），不同即报 `InvalidConfiguration`，不领取；再在一个短事务里领取到期的行（`src/async_computations/scheduled_trigger.mbt:4748`），逐行按类别执行（`:4773` 起），出错的记为失败（`:4812`）。此后引擎只提供租约时长、重试次数与退避，声明都取自控制器。' + _DRAIN),
    'TR-039': (_G, 'drain_due_triggers', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:4831`–`:4850`）用控制器的 schema 建一个引擎（`:4840`），只调一次 TR-038（`:4841`），自己没有写语句。' + _DRAIN),
    'TR-122': (_G, 'Controller::notify_pii_erasure_hooks_with_context_in_tx', _CLS,
        _A + _E + '本行是入口行（契约 1 C 类「前提随结论」）。方法体（`src/runtime/controller.mbt:1478`–`:1488`）只有一个循环：对每个擦除钩子调 `on_erase_subject_with_context`（`:1485`），把调用方给的事务与上下文原样交给它，合计返回的行数。' + _ERASE),
    'TR-123': (_G, 'Controller::notify_pii_erasure_hooks_in_tx', _CLS,
        _A + _E + '本行是入口行（契约 1 C 类「前提随结论」）。方法体（`src/runtime/controller.mbt:1493`–`:1502`）用给定的主体种类、主体 id 与模式构造上下文（`:1500`），只调一次 TR-122（`:1501`）。' + _ERASE),
})
