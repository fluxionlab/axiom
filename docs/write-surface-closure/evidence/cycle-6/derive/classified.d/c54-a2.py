# M-04 step (8), batch A2: outbox, scheduled triggers, external processes, erasure. Positions are those of 978c3e8.
_A = '裁定：第 54 圈，位置取自 978c3e8。'
_E = ('（M-04 第 (8) 步 A2；引到的命令输出在 `evidence/cycle-54/lane-a/`：`p1/p1.txt`、`b3/b3.txt`、`b3/p2-probes.tsv`、`b3/p2-run.txt`，都取自 a71651b，'
      '引到的声明在 978c3e8 上文字相同（依据另外写明的除外），见 `evidence/cycle-54/lane-c-a2/cited-a71651b.txt`）')
_CLS = '由声明驱动的框架写'
_G = 'A2'
# Where a driver or a transaction given by the caller comes from.
_DRV = ('调用方给的 driver 有两种来源，都不改变归类：一是应用自己打开的（OOS-05）；二是内核持有的，取用它的 `Controller::driver` 带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:417`），'
        '但开放 trait 的四个建库钩子方法不带能力就把它交给应用（`:906`、`:951`、`:962`、`:963`，OOS-03），应用可以留下来再传给本行。'
        '两种 driver 上应用本来就能执行任意 SQL，而本行发的语句、表、列与变更种类不随 driver 变，所以不增加能力。')
_TX = ('调用方给的事务有两种来源，都不改变归类：一是应用在自己打开的 driver 上开的（OOS-05）；二是内核的，由开放 trait 的钩子方法参数（`src/runtime/pkg.generated.mbti:908`、`:909`、`:910`、`:935`、`:936`、`:953`、`:956`）'
       '与清理回调的 `AsyncCleanupHookContext.tx`（`src/async_computations/pkg.generated.mbti:59`）交给应用，都不带能力（OOS-03）。两种事务上应用本来就能执行任意 SQL，')
# What the two framework tables are, for the rows that only move entries already there.
_OUT = ('写集：框架表 `_Outbox_`，表名是常量 `outbox_table_name`（`src/async_computations/managed_effects_ddl.mbt:3`），表与列由框架的建表语句定死（`compile_outbox_ddl`，`:32`），不随 schema 变。')
_TRG = ('写集：框架表 `_ScheduledTrigger_`，表名是常量 `scheduled_trigger_table_name`（`src/async_computations/managed_effects_ddl.mbt:7`），表与列由框架的建表语句定死（`compile_scheduled_trigger_ddl`，`:179`），不随 schema 变。')
_LIT = '语句里的标识符都是源码里的字面量，调用方的值全部作参数绑定。'
_NOSPEC = '本行只改已有的行，不读任何订阅或触发器的声明，所以这些行当初由哪一份 schema 的声明写入，与本行写什么无关。'
_FW = '框架表算作写面（P-4 补充结论八），所以本行留在人口里。'
_PA = '按 P-1 口径 (a) 写哪张表、哪几列、哪种变更静态确定，值可以来自调用方。'

GROUPS += [
    ('M-04 第 (8) 步 A2', _G,
     '`evidence/cycle-54/lane-a/` 下的 `p1/p1.txt`、`b3/b3.txt`、`b3/p2-run.txt`（逐行语义裁定，不按共用条件成组）',
     '无：逐行裁定；孪生行在 `evidence/cycle-54/lane-c-a2/proposal.md` 列出',
     15),
]


def _setup(pos, stmts, extra, tables):
    return (_A + _E + '本行（' + pos + '）只建框架表：' + stmts + '`execute_managed_ddl`（`src/async_computations/managed_effects_ddl.mbt:315`）把编译好的语句逐条在 driver 上执行，'
            '语句全部是 `CREATE TABLE IF NOT EXISTS` 与 `CREATE INDEX IF NOT EXISTS`，不写任何行；`b3/b3.txt` 本行也只到这一处。' + extra +
            '写集：' + tables + '，表名、列与索引都是源码里的常量。调用方给的存储只取 `schema_dialect`，决定方言与标识符的长度上限，选不了建哪张表，也与引擎或控制器持哪一份 schema 无关。'
            '与已锁定的 SN-007 建框架表的部分同理：固定的框架对象，写集静态确定，按 P-1 口径 (a) 成立。'
            '本行是公开类型实现的公开 trait 方法，内核在建库时调用（`src/runtime/controller.mbt:2147`、`:2185`），应用也可以自己调用：'
            'driver 是应用自己的（OOS-05），或是同一类钩子方法交来的内核的（`src/runtime/pkg.generated.mbti:906`、`:951`、`:962`、`:963`，OOS-03），两种上应用本来就能执行任意 SQL，本行仍只发这几条语句，不增加能力。'
            '应用的实体与框架表同名是 OOS-24，不改变本行。不带前提。')


def _settle(sig, how):
    return (_A + _E + '本行（' + sig + '）' + how + '写都在 `settle_external_process_impl`（`src/async_computations/external_process.mbt:1606`–`:1989`）里，`b3/b3.txt` 本行「别的含写汇点的声明」一栏也只有它。'
            '它先取结果的副本（`:1616`），再按名字在控制器的 schema 里找外部过程的声明（`:1617`），找不到即报错；此后所用的声明都是这一份，与引擎所持的 schema 无关。然后在框架的可重试事务里（`:1632`）写三处：'
            '(1) 宿主行：实体是声明的 `host_entity`，行是调用方给的 id，且它的围栏列必须等于调用方给的正数（`:1664`），否则不写；列是声明里这一种结果的补丁清单（`on_started` 等五份，`:1786`–`:1792`）所列的属性，由 `eval_field_patches`（`src/async_computations/field_patch_eval.mbt:1221`）逐项求值，'
            '编译时已核对每个属性都声明在宿主实体上（`src/core/compile.mbt:1972`–`:1974`）；经 `ERStorage::compare_and_set_record_in_tx`（`src/async_computations/external_process.mbt:1833`，SW-013）以同一围栏为条件写入。'
            '(2) 结算标记：`_RealDictionary_` 的一行，键是固定前缀加声明的名字与这个宿主的 id（`src/async_computations/scheduled_trigger.mbt:4265`；前缀在 `src/storage/internal_state_key.mbt:516`），宿主行已确认存在；经 `ERStorage::set_global_value_in_tx`（`src/async_computations/external_process.mbt:1917`，SW-034）。'
            '(3) 结果是终态且声明了 `timeout_ms` 时，把这个过程、这个宿主还在等待的超时行改为已取消（`:1928`；`cancel_pending_external_process_timeouts_in_tx`，`:940`，P1 排除表所列）。'
            '生命周期后果：附录 F SW-013、SW-034 两行「由声明决定」的全部对象；SW-013 的 K4 在一般的调用方是由补丁选定的，在本行补丁的列全部出自声明，没有调用方选定的列。'
            '宿主行有改动时，改动经 `Controller::propagate_mutations_with_phase1_in_tx`（`:1944`，TR-125）传播，由此发生的写归 TR-125 与它所到的各行，本行不选定其中任何对象。'
            '调用方给的是过程的名字、宿主 id、围栏、结果的种类与内容、时刻与重试选项：名字与种类在声明之内选，内容只作补丁表达式的输入，id 与围栏选行。P-1 的结论点名 `settle_external_process` 归这一类。按 P-1 口径 (a) 写哪个实体的哪些列、哪一族键由声明静态确定。不带前提。')


def _purge(pos, stmt, table, check, extra):
    return (_A + _E + '本行（' + pos + '）只发一条 `DELETE`（' + stmt + '），不经存储写方法，也不经 D-19 的规则：它不是替计算写。' + table +
            '变更种类固定为删行，行固定为状态在给定清单里的，' + check + extra + _LIT + _NOSPEC + _PA + _FW + _DRV + '不带前提。')


def _claim(sig, own):
    return (_A + _E + '本行（' + sig + '）' + own + '语句在 `OutboxEngine::claim_outbox_batch_in_tx` 里，按方言二选一，每次调用只发一条：PostgreSQL 上是带 `FOR UPDATE SKIP LOCKED` 的 `UPDATE … RETURNING`（`src/async_computations/outbox.mbt:2798`，执行在 `:2823`），'
            'SQLite 上是按子查询选行的 `UPDATE … RETURNING`（`:2904`，执行在 `:2975`）。它们经 `query` 发出，仍是写。' + _OUT +
            '列固定为 `status`、`lease_owner`、`lease_expires_at_ms`、`updated_at_ms`（`src/async_computations/outbox.mbt:2801`–`:2813`、`:2907`–`:2919`），'
            '行固定为到了可投递时刻的 `Pending` 与租约已到期的 `Leased`，写成 `Leased`；不改载荷，不新增也不删除条目。调用方给租约持有者的名字、主题过滤、条数、租约时长与当前时刻：名字写进 `lease_owner`，其余只影响选中哪些行与到期的时刻。'
            + _LIT + '主题清单在调用之后还能被调用方改动是 OOS-39，只影响选中哪些行。' + _NOSPEC + _PA + _FW)


_DRAIN = ('写分三部分。(1) 队列行自身：' + _TRG.replace('写集：', '') +
          '领取把到期的 `pending` 与租约过期的 `leased` 行改为 `leased`（`claim_due_triggers_in_tx`，`src/async_computations/scheduled_trigger.mbt:1474`）；此后只按这一行的 id、`leased` 状态与租约持有者改同一行：'
          '记进度（`save_trigger_dispatch_progress`，`:1818`）、记终态（`mark_trigger_status_in_tx`，`:1888`）、记失败或死信（`record_trigger_failure`，`:2614`、`:2692`）、按改期信号改期（`reschedule_trigger_via_defer_signal`，`:3223`；`:3298` 一支改的是同一 id 已回到 `pending` 的行）。列都是字面量。'
          '改期的时刻可以由后提交回调改写，是 OOS-20：写集不变，只影响时间与走触发还是改期。'
          '(2) 宿主行与结算标记：声明按队列行里的 `spec_name` 在控制器的 schema 里查（`:4750`、`:4772`），查不到即报错并记为失败；队列行里的实体名不选定本行自己写的对象。'
          '定时触发器写声明的 `host_entity` 里那个 id 的行，列是 `on_due_patches` 所列的属性（`:2958`、`:3914`，写在 `:2979`、`:3935`）；外部过程超时写声明的 `on_expired` 所列的属性（`:4505`，写在 `:4521`）与该过程、该宿主的结算标记（`:4603`）。'
          '补丁的属性编译时已核对都声明在宿主实体上（`src/core/compile.mbt:1769`–`:1770`、`:1972`–`:1974`），所以附录 F SW-013 的 K4 在本行也由声明决定，没有调用方选定的列；生命周期后果是附录 F SW-013、SW-034 两行「由声明决定」的全部对象。'
          '(3) 经别的人口行做的写，归那些行，下面只列编号，不陈述它们的归类：派发声明的 `target_interaction`（`src/async_computations/scheduled_trigger.mbt:3559`，TR-131，带内核自己的凭据 `:3555`）与 `target_event_source`（`:3642`，TR-132），两个名字编译时核对过（`src/core/compile.mbt:1748`、`:1758`）；'
          '宿主行的改动与定时器的时钟事件经 `propagate_trigger_events_in_tx`（`src/async_computations/scheduled_trigger.mbt:2199`）传播并交给提交前的钩子（`:2208` TR-125，`:2227` TR-126）。'
          '`b3/b3.txt` 本行「别的含写汇点的声明」一栏里，属于本包的有九个：上面的领取、记进度、记终态、记失败、改期，三个执行函数，与经派发到达的擦除钩子实现；其余属于内核别的包，经 (3) 的派发与传播到达。`execute_realtime_trigger`（`:4071`）自己只记终态与交出时钟事件，不写宿主行。'
          '调用方给控制器、时刻、条数、租约持有者与时长、重试选项与链深：只决定何时、领哪些到期的行，选不了写哪个实体或哪些列；给一个偏大的时刻会提前触发，但触发之前还要按宿主行现在的截止时刻、围栏与匹配条件复核。'
          '所凭的声明：控制器 schema 的 `ScheduledTriggerSpec`（`src/core/ports.mbt:95`）与 `ExternalProcessSpec`（`:137`）。按 P-1 口径 (a) 成立。不带前提。')

_ERASE = ('所做的写都经登记在控制器上的擦除钩子：列表是私有字段（`src/runtime/controller.mbt:1103`），由 `Controller::register_pii_erasure_hook`（`:1462`）加入。写归钩子所在的行，下面只列编号，不陈述它们的归类：内核自己的实现只有 `OutboxEngine`（TR-027；`git grep -n "PiiErasureHook for" 978c3e8 -- src`，其余在测试里），应用的实现是 HX-071、HX-072。'
          '本行自己没有写语句，不选定写哪张表、哪一列，也不改动调用方给的主体种类、主体 id 与模式。它不是内核跨包管道：非测试的调用点只有同包的 `erase_subject_in_tx`（`src/runtime/compliance.mbt:2257`；这个声明在 a71651b 之后改过，这一处调用没有变）与 `src/runtime/controller.mbt:1497`'
          '（`git grep -n notify_pii_erasure_hooks 978c3e8 -- src`，其余在测试里），它公开不是因为包的边界，D-04 列举的已知成员里也没有它。'
          'D-04 要「写不出声明绑定的加闸」，本行写得出：内核的钩子只取上下文里的主体与模式（默认实现，`src/runtime/protocol.mbt:2331`），写哪些行、哪些列由它按引擎所持的 schema 的 `@pii` 注解选定（`src/async_computations/outbox.mbt:2405`），不由调用方选；`Controller::erase_subject`（TR-112）擦除 `_Outbox_` 的那一步走的就是本行这条路。应用的钩子写什么由应用的实现定，与经 TR-112 到达时相同。'
          + _TX + '并且也能直接调用同一个钩子（它是公开 trait 的方法），所以本行不增加能力。与 TR-128、TR-129 按入口行写的方式相同：本行不带前提，所引的行改判不改变本行。暂定类别是内核跨包管道（规则 C6），理由如上，不取。')

ROWS.update({
    'TR-015': (_G, 'impl @runtime.RuntimeHook for ExternalProcessEngine :: on_setup', _CLS,
        _setup('`src/async_computations/external_process.mbt:1051`–`:1059`',
               '依次调 `setup_outbox_table`（`:1057`）与 `setup_scheduled_trigger_table`（`:1058`）。',
               '它另把给定的存储记进引擎的私有字段 `storage_cache`（`src/async_computations/external_process.mbt:1056`），那是进程内的状态，供提交前的钩子读库时用。',
               '框架表 `_Outbox_` 与 `_ScheduledTrigger_` 及其索引（`src/async_computations/managed_effects_ddl.mbt:3`、`:7`、`:32`、`:179`）')),
    'TR-025': (_G, 'impl @runtime.RuntimeHook for OutboxEngine :: on_setup', _CLS,
        _setup('`src/async_computations/outbox.mbt:1951`–`:1957`', '调 `setup_outbox_table`（`:1956`）。', '',
               '框架表 `_Outbox_` 及其索引（`src/async_computations/managed_effects_ddl.mbt:3`、`:32`）')),
    'TR-035': (_G, 'impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_setup', _CLS,
        _setup('`src/async_computations/scheduled_trigger.mbt:942`–`:949`', '调 `setup_scheduled_trigger_table`（`:948`）。',
               '它另把给定的存储记进引擎的私有字段 `storage_cache`（`src/async_computations/scheduled_trigger.mbt:947`），那是进程内的状态，供提交前的钩子读库时用。',
               '框架表 `_ScheduledTrigger_` 及其索引（`src/async_computations/managed_effects_ddl.mbt:7`、`:179`）')),
    'TR-018': (_G, 'ExternalProcessEngine::settle_external_process', _CLS,
        _settle('`src/async_computations/external_process.mbt:1994`–`:2010`', '不用引擎自己（`:2005`），把全部参数交给实现（`:2006`）。')),
    'TR-019': (_G, 'settle_external_process', _CLS,
        _settle('`src/async_computations/external_process.mbt:2015`–`:2029`', '把全部参数交给实现（`:2025`）。')),
    'TR-022': (_G, 'ManagedWorker::poll_outbox_once', _CLS,
        _A + _E + '本行（`src/async_computations/managed_worker.mbt:335`–`:508`）自己没有写语句，每一步写都是对别的人口行的调用：收回过期租约（`:359`，TR-032）、领取一批（`:364`，TR-029）、结算外部过程（`:394`，TR-019）、确认（`:411`、`:449`，TR-030）、记失败（`:434`、`:470`、`:485`，TR-031）。'
        '`b3/b3.txt` 本行「别的含写汇点的声明」一栏就是这五行的写语句所在的声明，没有别的。按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：五行都是「由声明驱动的框架写」（TR-032 已锁定，其余四行在本批）。'
        '本行自己定的只有：driver 取自控制器（`:357`，内核铸造能力）；主题是登记过处理函数的那些（`:349`）；租约持有者、条数、时长取自配置；结算哪个过程、哪个宿主、哪个围栏取自领到的条目里的命令（`:381`），交给结算之后仍按控制器的声明与围栏核对。'
        '应用的处理函数只收到条目或命令，不收到事务、driver 或存储，它返回的结果只是结算的值。引擎可以由应用给（`:353`），它持的 schema 不一定是控制器的；所转的四个引擎方法里只有记失败读它，用来找出要从错误文本里抹去的机密列，不影响写哪张表、哪几列。不带前提。'),
    'TR-023': (_G, 'ManagedWorker::poll_triggers_once', _CLS,
        _A + _E + '本行（`src/async_computations/managed_worker.mbt:520`–`:631`）自己没有写语句：先在控制器的 driver 上取会话级的建议锁（driver 不支持时用进程内的互斥标记，`src/async_computations/managed_worker.mbt:129`），取不到就返回；取到后只调一次排空，有应用给的引擎时调 TR-038，没有时调 TR-039，结束时放锁。锁不落任何行。'
        '按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：两行都是「由声明驱动的框架写」，都在本批。交给它们的控制器是本行自己的，条数、租约时长、持有者与链深取自配置，时刻与重试选项取自调用方，没有一样选定写哪个实体或哪些列；'
        '应用给的引擎即使持另一份 schema，排空仍在控制器的 schema 里查声明（`src/async_computations/scheduled_trigger.mbt:4750`、`:4772`）。不带前提。'),
    'TR-024': (_G, 'ManagedWorker::tick_once', _CLS,
        _A + _E + '本行（`src/async_computations/managed_worker.mbt:636`–`:653`）依次调 TR-022（`:641`）与 TR-023（`:642`），把两份报告合成一份，没有别的语句；时刻与重试选项原样交给两者。按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：两行都是「由声明驱动的框架写」，都在本批。不带前提。'),
    'TR-028': (_G, 'OutboxEngine::claim_outbox_batch_in_tx', _CLS,
        _claim('`src/async_computations/outbox.mbt:2678`–`:2989`', '在调用方给的事务上领取一批条目。') + _TX +
        '而本行在哪一种上都只发上面这一条语句，表、列与变更种类不随事务变，所以不增加能力。不带前提。'),
    'TR-029': (_G, 'OutboxEngine::claim_outbox_batch', _CLS,
        _claim('`src/async_computations/outbox.mbt:3043`–`:3094`', '核对参数之后在调用方给的 driver 上自开一个 `ReadCommitted` 事务（`:3076`），在其中只调一次 TR-028（`:3081`），自己没有别的语句。') + _DRV + '不带前提。'),
    'TR-030': (_G, 'OutboxEngine::ack_outbox', _CLS,
        _A + _E + '本行（`src/async_computations/outbox.mbt:3100`–`:3164`）只发一条 `UPDATE`（`:3115`，执行在 `:3152`），不经存储写方法，也不经 D-19 的规则：它不是替计算写。' + _OUT +
        '列固定为 `status`、`lease_owner`、`lease_expires_at_ms`、`acked_at_ms`、`updated_at_ms`（`src/async_computations/outbox.mbt:3118`–`:3130`），行至多一行：给定 id、状态是 `Leased`、持有者是给定的名字、租约没有到期（`:3134`–`:3148`），写成 `Acked`，租约两列写空。'
        '调用方给条目 id、持有者与时刻；持有者只是一个名字，知道它就能确认别的工作者领走的条目，后果是那一条不再投递，不改载荷。' + _LIT + _NOSPEC + _PA + _FW + _DRV + '不带前提。'),
    'TR-031': (_G, 'OutboxEngine::fail_outbox', _CLS,
        _A + _E + '本行（`src/async_computations/outbox.mbt:3312`–`:3559`）在调用方给的 driver 上自开一个 `ReadCommitted` 事务（`:3331`），先读这一条目并核对状态与持有者（`:3364`、`:3383`），再按失败次数二选一发一条 `UPDATE`：'
        '超过重试上限写成 `DeadLetter`（`:3438`，执行在 `:3472`），否则写回 `Pending` 并推迟可投递时刻（`:3495`，执行在 `:3533`）。`collect_target_record_secrets_in_tx`（`:3416`；定义 `:3171`）只读。它不经存储写方法，也不经 D-19 的规则：它不是替计算写。' + _OUT +
        '列固定为 `status`、`attempts`、`last_error`、`lease_owner`、`lease_expires_at_ms`、`updated_at_ms`，写回 `Pending` 的一支另有 `available_at_ms`（`src/async_computations/outbox.mbt:3441`–`:3457`、`:3498`–`:3518`）；行至多一行，仍以 id、`Leased` 与持有者为条件。'
        '调用方给条目 id、持有者、错误文本与代码、要抹去的机密值与时刻：错误文本去掉机密之后进 `last_error`，次数与推迟的时长由条目自己的列算出。抹去哪些机密列按引擎所持的 schema 找（`:3417`），它不一定是控制器的，影响的只是 `last_error` 的内容。'
        + _LIT + _NOSPEC + _PA + _FW + _DRV + '不带前提。'),
    'TR-033': (_G, 'OutboxEngine::replay_dead_letter', _CLS,
        _A + _E + '本行（`src/async_computations/outbox.mbt:3624`–`:3706`）只发一条 `UPDATE`（`:3673`，执行在 `:3702`），不经存储写方法，也不经 D-19 的规则：它不是替计算写。' + _OUT +
        '列固定为 `status`、`attempts`、`available_at_ms`、`lease_owner`、`lease_expires_at_ms`、`last_error`、`updated_at_ms`（`src/async_computations/outbox.mbt:3676`–`:3694`），行固定为状态是 `DeadLetter` 的（`:3698`），写成 `Pending`，次数归零，租约两列与错误写空。'
        '调用方给条目 id 的清单、主题与时刻，前两样只缩小行的范围，都不给时是全部死信。后果是死信被重新投递，载荷不变，不新增条目。' + _LIT + _NOSPEC + _PA + _FW + _DRV + '不带前提。'),
    'TR-034': (_G, 'OutboxEngine::cleanup_terminal_entries', _CLS,
        _purge('`src/async_computations/outbox.mbt:3711`–`:3778`', '`:3773`，执行在 `:3774`', _OUT,
               '清单里每一项先核对是终态（`src/async_computations/outbox.mbt:3725`；`OutboxStatus::is_terminal`，`:36`），不是即报错，空清单也报错；调用方另可用年龄与主题缩小范围。',
               '清单在核对之后还要再读一次来拼参数（`:3745`），中间调了时钟（`:3740`）与 driver 的 `dialect`（`:3741`），两者都可以由应用实现；即使它们改了清单，变的也只是删哪些行，表与变更种类不变。')),
    'TR-042': (_G, 'ScheduledTriggerEngine::cleanup_terminal_triggers', _CLS,
        _purge('`src/async_computations/scheduled_trigger.mbt:5058`–`:5120`', '`:5108`，执行在 `:5116`', _TRG,
               '清单里每一项先核对是终态（`src/async_computations/scheduled_trigger.mbt:5074`；`ScheduledTriggerStatus::is_terminal`，`:48`），不是即报错，空清单不发语句；调用方另可用年龄缩小范围。',
               '清单在核对之后还要再读一次来拼参数（`:5093`），中间调了 driver 的 `dialect`（`:5089`），它可以由应用实现；即使它改了清单，变的也只是删哪些行，表与变更种类不变。')),
    'TR-036': (_G, 'impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_schedule_timer', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:1052`–`:1082`）第一句是 `ctx.require_own_timer(request)`（`:1059`），通过之后读一次有没有旧格式的定时行（`:1060`，有即报错），再二选一写一处：取消（`cancel_scheduled_trigger_by_key_in_tx`，`:1062`；定义 `:524`）或设定（`upsert_scheduled_trigger_in_tx`，`:1070`；定义 `:376`）。'
        '两个写函数在 P1 的排除表里，依据是它们的键族；本行自己问了 D-19 的规则。`ComputationContext::require_own_timer`（`src/runtime/protocol.mbt:552`）要求：键能解出一个定时器，且它的计算就是上下文的属主（`:579`）；以请求种类 `Timer` 问 `authorize_computation_write`（规则在 `src/runtime/write_authorization.mbt:318`–`:322`）；'
        '请求里的计算 id、记录名与记录 id 都与属主的绑定和键一致（`src/runtime/protocol.mbt:561`–`:564`），任一不符即抛错，不写。属主只能来自 schema 声明（D-11、D-12，`src/runtime/write_authorization.mbt:39`；上下文的构造带 `@kernel.Cap`，`src/runtime/protocol.mbt:184`）。'
        + _TRG + '写的是这个计算自己的一个定时器的那一行，类别固定为 `RealTime`；键含计算的 id，与声明的触发器、外部过程超时两族键的前缀不相交（`evidence/cycle-53/lane-a/p1/facts.md`）。引擎自己的 schema 在本行里不读（`src/async_computations/scheduled_trigger.mbt:1058`）。'
        '调用方给到期时刻、围栏、载荷、是否取消与宿主 id，都是值或在自己的定时器之间选。按 P-1 口径 (a) 写哪张表、哪一族键由绑定静态确定。本行是公开的 trait 方法，拿着引擎的代码可以绕开 `ComputationContext::schedule_timer` 直接调用，所以才在这里再问一次规则；上下文的构造带能力，不带能力的公开方法有 33 个（`b3/b3.txt` 文件头，`src/runtime/pkg.generated.mbti:226`–`:262`），没有一个换属主，所以给什么请求都超不出上下文的属主。'
        + _TX + '而本行仍只写属主自己的定时器，所以不增加能力。P2 覆盖请求种类 `Timer`，拒绝与接受各有探针，两个目标通过。不带前提。'),
    'TR-038': (_G, 'ScheduledTriggerEngine::drain_due_triggers', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:4670`–`:4799`）先在一个短事务里领取到期的行（`:4721`），再逐行按类别执行（`:4746` 起），出错的记为失败（`:4785`）。引擎自己只提供租约时长、重试次数与退避，声明不取自引擎。' + _DRAIN),
    'TR-039': (_G, 'drain_due_triggers', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:4804`–`:4823`）用控制器的 schema 建一个引擎（`:4813`），只调一次 TR-038（`:4814`），自己没有写语句。' + _DRAIN),
    'TR-040': (_G, 'ScheduledTriggerEngine::reclaim_expired_leases', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:4962`–`:5003`）只发一条 `UPDATE`（`:4970`，执行在 `:4994`），不经存储写方法，也不经 D-19 的规则：它不是替计算写。' + _TRG +
        '列固定为 `status`、`lease_owner`、`lease_expires_at_ms`、`updated_at_ms`（`src/async_computations/scheduled_trigger.mbt:4973`–`:4981`），行固定为状态是 `leased` 而租约已到期的（`:4985`–`:4991`），写回 `pending`，租约两列写空；不动到期时刻、次数与进度。'
        '调用方只给 driver 与时刻。给一个偏大的时刻，会把还没到期的租约收回，原来的执行者此后按 id 与租约复核时发现租约已失而不写，这一行再被领取一次。' + _LIT + _NOSPEC + _PA + _FW + _DRV + '不带前提。'),
    'TR-041': (_G, 'ScheduledTriggerEngine::cancel_trigger', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:5007`–`:5053`）只发一条 `UPDATE`（`:5016`，执行在 `:5043`），不经存储写方法，也不经 D-19 的规则：它是运维入口，不是替计算写。' + _TRG +
        '列固定为 `status`、`lease_owner`、`lease_expires_at_ms`、`dispatch_progress_json`、`updated_at_ms`（`src/async_computations/scheduled_trigger.mbt:5019`–`:5029`），行至多一行：键等于给定的键、状态是 `pending` 或 `leased` 的（`:5033`–`:5041`），写成 `cancelled`，其余三列写空。'
        '调用方给的键可以是三族里的任何一个：声明的触发器、外部过程的超时、计算的定时器。所以本行能取消一个计算自己的定时器，而计算之间做不到这一点（D-19 的 `Timer`）；这是调用方选行，不是选写入的种类：它不新建行，不改键、宿主、到期时刻与载荷，只让已有的一行不再触发。'
        + _LIT + _NOSPEC + _PA + _FW + _DRV + '不带前提。'),
    'TR-122': (_G, 'Controller::notify_pii_erasure_hooks_with_context_in_tx', _CLS,
        _A + _E + '本行是入口行（契约 1 C 类「前提随结论」）。方法体（`src/runtime/controller.mbt:1474`–`:1484`）只有一个循环：对每个擦除钩子调 `on_erase_subject_with_context`（`:1481`），把调用方给的事务与上下文原样交给它，合计返回的行数。' + _ERASE),
    'TR-123': (_G, 'Controller::notify_pii_erasure_hooks_in_tx', _CLS,
        _A + _E + '本行是入口行（契约 1 C 类「前提随结论」）。方法体（`src/runtime/controller.mbt:1489`–`:1498`）用给定的主体种类、主体 id 与模式构造上下文（`:1496`），只调一次 TR-122（`:1497`）。' + _ERASE),
})
