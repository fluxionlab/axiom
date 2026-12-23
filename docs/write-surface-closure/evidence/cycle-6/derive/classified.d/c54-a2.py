# M-04 step (8), batch A2: outbox, scheduled triggers, external processes, erasure hooks. Positions are those of 9b829e7b.
_A = '裁定：第 55 圈，位置取自 9b829e7。'
_E = ('（M-04 第 (8) 步 A2；命令输出：`evidence/cycle-55/lane-c-a2/reached.txt` 取自 9b829e7；`evidence/cycle-54/lane-a/` 的 `p1/p1.txt`、`b3/p2-probes.tsv`、`b3/p2-run.txt` 取自 4219524，'
      '所涉的写函数与规则在两个提交上文字相同；本行引到的别的声明，改过的只按 9b829e7 上的代码写，逐条比对见 `evidence/cycle-55/lane-c-a2/cited-4219524.txt`）')
_CLS = '由声明驱动的框架写'
_G = 'A2'
# Where a driver or a transaction given by the caller comes from.
_DRV = ('调用方给的 driver 有两种来源，都不改变归类：一是应用自己打开的（OOS-05）；二是内核持有的，取用它的 `Controller::driver` 带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:411`），'
        '但开放 trait 的四个建库钩子方法不带能力就把它交给应用（`:883`、`:930`、`:941`、`:942`，OOS-03），应用可以留下来再传给本行。'
        '两种 driver 上应用本来就能执行任意 SQL，而本行发的语句、表、列与变更种类不随 driver 变，所以不增加能力。')
_TX = ('调用方给的事务有两种来源，都不改变归类：一是应用在自己打开的 driver 上开的（OOS-05）；二是内核的，由开放 trait 的钩子方法参数（`src/runtime/pkg.generated.mbti:885`、`:886`、`:887`、`:913`、`:914`、`:932`、`:935`）'
       '与清理回调的 `AsyncCleanupHookContext.tx`（`src/async_computations/pkg.generated.mbti:59`）交给应用，都不带能力（OOS-03）。两种事务上应用本来就能执行任意 SQL，')
# What the two framework tables are, for the rows that only move entries already there.
_OUT = ('写集：框架表 `_Outbox_`，表名是常量 `outbox_table_name`（`src/async_computations/managed_effects_ddl.mbt:3`），表与列由框架的建表语句定死（`compile_outbox_ddl`，`:32`），不随 schema 变。')
_TRG = ('写集：框架表 `_ScheduledTrigger_`，表名是常量 `scheduled_trigger_table_name`（`src/async_computations/managed_effects_ddl.mbt:7`），表与列由框架的建表语句定死（`compile_scheduled_trigger_ddl`，`:179`），不随 schema 变。')
_LIT = '语句里的标识符都是源码里的字面量，调用方的值全部作参数绑定。'
_NOSPEC = '本行只改或删已有的行，不读订阅或触发器的声明：函数体与它到达的本包声明都不读引擎所持的 schema（`reached.txt` 本行 0 处）。'
_FW = '框架表算作写面（P-4 补充结论八），所以本行留在人口里。'
_PA = '按 P-1 口径 (a) 写哪张表、哪几列、哪种变更静态确定，值可以来自调用方。'

GROUPS += [
    ('M-04 第 (8) 步 A2', _G,
     '`evidence/cycle-55/lane-c-a2/reached.txt`，`evidence/cycle-54/lane-a/` 下的 `p1/p1.txt`、`b3/p2-run.txt`（逐行语义裁定，不按共用条件成组）',
     '无：逐行裁定；孪生行在 `evidence/cycle-55/lane-c-a2/proposal.md` 列出',
     19),
]


# The comparison of the schema an engine was built from with the one of its controller.
_CMP = ('两份 schema 相同，指同一个值或写成文本逐字相同（`same_declarations`，`src/async_computations/engine_schema.mbt:67`），相同之后引擎改用控制器的那一个值（`:78`）；引擎所持的 schema 只能经带核对的方法取得，绕开的写法在全包非测试代码里 0 处（`checks.txt` 列出每一处读）。')
# before_commit and on_erase_subject: only a transaction is given.
_REG = ('声明取自 `self.schema.declared()`（`src/async_computations/engine_schema.mbt:155`）：引擎登记到控制器时由 `on_registered` 与那个控制器的 schema 比较（`Controller::register_hook`，`src/runtime/controller.mbt:1326`；`register_pii_erasure_hook`，`:1469`），'
        '从没有登记过、或登记过的控制器里有一个声明不同，都在写之前抛 `Unsupported`。所以经登记的控制器走到这里时，所用的声明就是那个控制器的声明，不论登记经不经 `attach`。' + _CMP)
# What is left when the caller is not the kernel.
_FWD = ('本行是公开的 trait 方法，应用拿着引擎与一个事务也可以自己调用，或由应用的钩子把它收到的内核事务转给登记在另一个控制器的引擎；这时引擎按自己登记处的声明写，应用自己拿引擎的声明调用 `on_registered` 的，按引擎自己的声明写。这几种都登记在 OOS-03（N-162 (3)、N-175 (4)），'
        '事务是应用自己开的则是 OOS-05。两种事务上应用本来就能执行任意 SQL，本行在哪一种上都只发上面这几种语句，不增加能力。')
_EV = ('事件由内核在提交前交来；自己调用本行的代码可以给编造的事件，应用的钩子还可以往事件数组里追加（OOS-18）或在第一阶段交回（OOS-23）。编造的事件改变的是给哪些记录 id 写与写什么内容，不改变写哪张表、哪几列、按哪些声明写。')


def _setup(pos, check, stmts, extra, tables):
    return (_A + _E + '本行（' + pos + '）先核对引擎的声明与所给存储的 schema 相同（' + check + '，`declared_for`，`src/async_computations/engine_schema.mbt:169`），不同或引擎没有交给过任何控制器即抛 `Unsupported`，不发语句；这个声明在 4219524 之后改过，改的就是这一处核对。'
            '通过之后只建框架表：' + stmts + '`execute_managed_ddl`（`src/async_computations/managed_effects_ddl.mbt:315`）把编译好的语句逐条在 driver 上执行，'
            '语句全部是 `CREATE TABLE IF NOT EXISTS` 与 `CREATE INDEX IF NOT EXISTS`，不写任何行；`reached.txt` 本行也只到这一处。' + extra +
            '写集：' + tables + '，表名、列与索引都是源码里的常量，不取自 schema。调用方给的存储另外只取 `schema_dialect`，决定方言与标识符的长度上限，选不了建哪张表。'
            '与已锁定的 SN-007 建框架表的部分同理：固定的框架对象，写集静态确定，按 P-1 口径 (a) 成立。'
            '本行是公开类型实现的公开 trait 方法，内核在建库时调用（`src/runtime/controller.mbt:2163`、`:2201`），应用也可以自己调用：'
            'driver 是应用自己的（OOS-05），或是同一类钩子方法交来的内核的（`src/runtime/pkg.generated.mbti:883`、`:930`、`:941`、`:942`，OOS-03），两种上应用本来就能执行任意 SQL，本行仍只发这几条语句，不增加能力。'
            '应用的实体与框架表同名是 OOS-24，不改变本行。不带前提。')


# The settlement of one attempt of an external process.
def _settle(sig, how):
    return (_A + _E + '本行（' + sig + '）' + how + '写都在 `settle_external_process_impl`（`src/async_computations/external_process.mbt:1623`–`:2006`）里。'
            '它先取结果的副本（`:1633`），再按名字在控制器的 schema 里找外部过程的声明（`:1634`），找不到即报错；此后实体、列、补丁、是否有超时都取自这一份声明。然后在框架的可重试事务里（`:1649`）写三处：'
            '(1) 宿主行，经 `ERStorage::compare_and_set_record_in_tx`（`:1850`，SW-013）。实体是声明的 `host_entity`（`:1853`）；行是 id 等于调用方所给的那一行，id 是实体表的主键（`src/storage/sql_compiler.mbt:269`–`:270`）；列是声明里这一种结果的补丁清单（`on_started` 等五份，`src/async_computations/external_process.mbt:1803`–`:1809`）所列的属性，由 `eval_field_patches`（`src/async_computations/field_patch_eval.mbt:1221`）逐项求值，'
            '结果的键只有清单里的属性名（`:1236`），编译时已核对每个属性都声明在宿主实体上（`src/core/compile.mbt:1972`–`:1974`）；值由声明的表达式从宿主行、结果的内容与时刻算出。这一行的围栏列必须等于调用方给的正数，写之前核对一次（`src/async_computations/external_process.mbt:1681`），写时又作条件（`:1857`），不等则不写。'
            '(2) 结算标记，经 `ERStorage::set_global_value_in_tx`（`:1934`，SW-034）：`_RealDictionary_` 的一行，值是围栏与结果的种类（`:1928`、`:1930`），键是固定前缀加声明的名字与宿主 id（`src/async_computations/scheduled_trigger.mbt:4292`；前缀在 `src/storage/internal_state_key.mbt:516`），键是这张表的主键（`src/storage/global_state.mbt:20`）。'
            '写它之前宿主行已确认存在、围栏已相等，也没有结算过。(3) 结果是终态且声明了 `timeout_ms` 时，把还在等待的超时行改为已取消（`src/async_computations/external_process.mbt:1945`；`cancel_pending_external_process_timeouts_in_tx`，`:951`，P1 排除表所列）：条件是类别为外部过程超时，名字、宿主实体与宿主 id 都等于本次的，状态为 `pending`（`:976`–`:995`）。'
            '本行选不到别的过程的对象，靠的是过程的名字：一份 schema 之内它不重复，由编译保证（`src/core/compile.mbt:1813`–`:1814`），它又是标识符（`:1812`），不含冒号，所以「名字、冒号、宿主 id」这样拼出的标记键，两个过程、两个宿主行不会得出同一个；'
            '应用声明的全局值也得不出这个键，编译拒绝以 `__axiom_` 开头的字典名（`src/core/schema.mbt:4180`）。跨 schema 版本不在这个保证之内：过程换了宿主实体之后，标记的键里没有宿主实体的名字，登记为 OOS-50，后果是新的一次结算不写。'
            '生命周期后果：附录 F SW-013、SW-034 两行「由声明决定」的全部对象；SW-013 的 K4 在一般的调用方是由补丁选定的，在本行补丁的列全部出自声明，没有调用方选定的列。'
            '宿主行有改动时，改动经 `Controller::propagate_mutations_with_phase1_in_tx`（`src/async_computations/external_process.mbt:1961`，TR-125）传播，由此发生的写归 TR-125 与它所到的各行，本行不选定其中任何对象。'
            '调用方给的是过程的名字、宿主 id、围栏、结果的种类与内容、时刻、重试选项与链深：名字与种类在声明之内选，内容只作补丁表达式的输入，id 与围栏选行。P-1 的结论点名 `settle_external_process` 归这一类。' + _PA + '不带前提。')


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


def _purge(pos, stmt, table, check, extra):
    return (_A + _E + '本行（' + pos + '）只发一条 `DELETE`（' + stmt + '），不经存储写方法，也不经 D-19 的规则：它不是替计算写。' + table +
            '变更种类固定为删行，行固定为状态在给定清单里的，' + check + extra + _LIT + _NOSPEC + _PA + _FW + _DRV + '不带前提。')


def _claim(sig, own):
    return (_A + _E + '本行（' + sig + '）' + own + '语句在 `OutboxEngine::claim_outbox_batch_in_tx` 里，按方言二选一，每次调用只发一条：PostgreSQL 上是带 `FOR UPDATE SKIP LOCKED` 的 `UPDATE … RETURNING`（`src/async_computations/outbox.mbt:2824`，执行在 `:2849`），'
            'SQLite 上是按子查询选行的 `UPDATE … RETURNING`（`:2930`，执行在 `:3001`）。它们经 `query` 发出，仍是写。' + _OUT +
            '列固定为 `status`、`lease_owner`、`lease_expires_at_ms`、`updated_at_ms`（`src/async_computations/outbox.mbt:2827`–`:2839`、`:2933`–`:2945`），'
            '行固定为到了可投递时刻的 `Pending` 与租约已到期的 `Leased`，写成 `Leased`；不改载荷，不新增也不删除条目。调用方给租约持有者的名字、主题过滤、条数、租约时长与当前时刻：名字写进 `lease_owner`，其余只影响选中哪些行与到期的时刻。'
            + _LIT + '主题清单在调用之后还能被调用方改动是 OOS-39，只影响选中哪些行。' + _NOSPEC + _PA + _FW)


ROWS.update({
    'TR-015': (_G, 'impl @runtime.RuntimeHook for ExternalProcessEngine :: on_setup', _CLS,
        _setup('`src/async_computations/external_process.mbt:1071`–`:1080`', '`:1076`',
               '依次调 `setup_outbox_table`（`src/async_computations/external_process.mbt:1078`）与 `setup_scheduled_trigger_table`（`:1079`）。',
               '它另把给定的存储记进引擎的私有字段 `storage_cache`（`src/async_computations/external_process.mbt:1077`），那是进程内的状态，供提交前的钩子读库时用。',
               '框架表 `_Outbox_` 与 `_ScheduledTrigger_` 及其索引（`src/async_computations/managed_effects_ddl.mbt:3`、`:7`、`:32`、`:179`）')),
    'TR-017': (_G, 'impl @runtime.RuntimeHook for ExternalProcessEngine :: before_commit', _CLS,
        _A + _E + '本行（`src/async_computations/external_process.mbt:1331`–`:1597`）做两类写：给第一阶段暂存的每个命令插入一条发件箱条目（`:1430`，`insert_outbox_entry_in_tx`），声明了 `timeout_ms` 时另取消旧的超时、设定新的一条（`:1449`、`:1467`）；宿主行被删或离开进行中状态时取消它的超时（`:1384`、`:1499`、`:1585`）。'
        '三个写函数都在 P1 排除表里，`reached.txt` 本行也只到这三个。宿主行上的围栏不由本行推进：那在第一阶段的钩子里（`:1272`），经 D-19 的规则。写集：框架表 `_Outbox_` 与 `_ScheduledTrigger_`，表名是常量（`src/async_computations/managed_effects_ddl.mbt:3`、`:7`），表与列由框架的建表语句定死（`:32`、`:179`），不随 schema 变。'
        '条目的主题与来源实体、超时行的类别、名字与宿主实体取自声明（`src/async_computations/external_process.mbt:1354`、`:1370`），宿主 id 与围栏取自暂存的命令，载荷由声明从宿主行算出。' + _REG +
        '超时行选不到别的过程或别的触发器的行，靠的是键 `extproc:<过程名>:<宿主 id>:<围栏>`（`src/async_computations/external_process.mbt:526`；触发键在表上唯一，`src/async_computations/managed_effects_ddl.mbt:190`–`:191`）：过程名在一份 schema 之内不重复（`src/core/compile.mbt:1813`–`:1814`），又是标识符（`:1812`），不含冒号，围栏是末段的整数，所以两个不同的三元组得不出同一个键；另两族键的前缀是 `spec:` 与 `computation_timer:`。取消按类别、过程名、宿主实体与宿主 id 选行（`src/async_computations/external_process.mbt:976`–`:995`）。'
        '暂存的命令在引擎的私有字段里，按事务号存放，由同一个引擎的第一阶段钩子放进去（`:1321`），那个钩子也先核对声明（`:1115`）。' + _FWD + _EV + '应用自带的事务还可以报出别的事务号，取走那一个事务暂存的命令，写到自己的事务里；写的仍是上面两张表、同样的列，属同一登记（OOS-03、OOS-05）。' + _PA + _FW + '不带前提。'),
    'TR-018': (_G, 'ExternalProcessEngine::settle_external_process', _CLS,
        _settle('`src/async_computations/external_process.mbt:2014`–`:2030`', '第一句把引擎的声明与 `controller.schema` 比较（`:2025`；`bound_to` 与 `require`，`src/async_computations/engine_schema.mbt:112`、`:187`），不同即报 `InvalidConfiguration`，什么都不读；相同才把其余参数交给实现（`src/async_computations/external_process.mbt:2026`），引擎不传进去。')),
    'TR-019': (_G, 'settle_external_process', _CLS,
        _settle('`src/async_computations/external_process.mbt:2035`–`:2049`', '不收引擎，把全部参数交给实现（`:2045`）。')),
    'TR-022': (_G, 'ManagedWorker::poll_outbox_once', _CLS,
        _A + _E + '本行（`src/async_computations/managed_worker.mbt:356`–`:526`）自己没有写语句，每一步写都是对别的人口行的调用：收回过期租约（`:377`，TR-032）、领取一批（`:382`，TR-029）、结算外部过程（`:412`，TR-019）、确认（`:429`、`:467`，TR-030）、记失败（`:452`、`:488`、`:503`，TR-031）。'
        '`reached.txt` 本行列出的声明，除取 driver 的本行自己之外，就是这五行的写语句所在的声明。按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：五行都是「由声明驱动的框架写」（TR-032 已锁定，其余四行在本批）。'
        '本行自己定的只有：driver 取自控制器（`:375`，内核铸造能力）；主题是登记过处理函数的那些（`:370`）；租约持有者、条数、时长取自配置；结算哪个过程、哪个宿主、哪个围栏取自领到的条目里的命令（`:399`），交给结算之后仍按控制器的声明与围栏核对。'
        '应用的处理函数只收到条目或命令，不收到事务、driver 或存储，它返回的结果只是结算的值。引擎可以由应用给：构造时各取一份只与本控制器比较过的副本（`:165`–`:169`），本行第一句核对三个引擎（`:361`；`require_own_engines`，`:339`），有一个的声明与控制器不同就报错，不领取。不带前提。'),
    'TR-023': (_G, 'ManagedWorker::poll_triggers_once', _CLS,
        _A + _E + '本行（`src/async_computations/managed_worker.mbt:538`–`:650`）自己没有写语句：第一句核对三个引擎的声明与控制器相同（`:543`；`require_own_engines`，`:339`），不同即报错；再在控制器的 driver 上取会话级的建议锁（`:554`；driver 不支持时用进程内的互斥标记，`:129`），取不到就返回；取到后只调一次排空，有应用给的引擎时调 TR-038（`:576`、`:620`），没有时调 TR-039（`:586`、`:630`），结束时放锁。锁不落任何行。'
        '按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：两行都是「由声明驱动的框架写」，都在本批。交给它们的控制器是本行自己的，条数、租约时长、持有者与链深取自配置，时刻与重试选项取自调用方，没有一样选定写哪个实体或哪些列。不带前提。'),
    'TR-024': (_G, 'ManagedWorker::tick_once', _CLS,
        _A + _E + '本行（`src/async_computations/managed_worker.mbt:655`–`:672`）依次调 TR-022（`:660`）与 TR-023（`:661`），把两份报告合成一份，没有别的语句；时刻与重试选项原样交给两者。按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类：两行都是「由声明驱动的框架写」，都在本批。不带前提。'),
    'TR-025': (_G, 'impl @runtime.RuntimeHook for OutboxEngine :: on_setup', _CLS,
        _setup('`src/async_computations/outbox.mbt:1979`–`:1986`', '`:1984`', '调 `setup_outbox_table`（`src/async_computations/outbox.mbt:1985`）。', '',
               '框架表 `_Outbox_` 及其索引（`src/async_computations/managed_effects_ddl.mbt:3`、`:32`）')),
    'TR-026': (_G, 'impl @runtime.RuntimeHook for OutboxEngine :: before_commit', _CLS,
        _A + _E + '本行（`src/async_computations/outbox.mbt:2013`–`:2383`）对提交的每个事件与每条发件箱声明（`:2036`）逐一比对，合上的插入一条（`:2365`，经 `insert_outbox_entry_in_tx`，`:1809`，P1 排除表所列），`reached.txt` 本行也只到这一处写。' + _OUT +
        '变更种类固定为新增一行，不改也不删已有的条目；列由插入语句的字面量定死，状态固定为 `Pending`；声明的名字、主题与重试参数取自声明，来源记录与 id 取自事件，载荷由声明的载荷映射从事件的记录算出。' + _REG + _FWD + _EV + _PA + _FW + '不带前提。'),
    'TR-027': (_G, 'impl @runtime.PiiErasureHook for OutboxEngine :: on_erase_subject', _CLS,
        _A + _E + '本行（`src/async_computations/outbox.mbt:2423`–`:2618`）先查出可能提到这个主体的条目（`:2480`），逐条核对（`:2524`），再按模式二选一：`Erase` 删行（`:2602`，执行在 `:2609`），`Pseudonymize` 逐行改（`:2552`，执行在 `:2574`）。' + _OUT +
        '改的列固定为 `payload_json`、`old_record_json`、`subject_refs_json`、`updated_at_ms`（`src/async_computations/outbox.mbt:2555`–`:2567`），不新增行，不改主题与状态；改与删都按条目的主键 id（`src/async_computations/managed_effects_ddl.mbt:18`）。' + _LIT +
        '哪些条目属于这个主体、载荷里哪些字段要换成假名，由 `@pii` 注解与主体 id 定（`build_subject_pii_maps`，`src/async_computations/outbox.mbt:2441`；定义 `:1380`）。引擎另按事务号记下这个主体（`src/async_computations/outbox.mbt:2436`），同一事务号随后的提交前钩子取出它（`:2027`–`:2034`），这个主体的新条目不写出，或换成假名再写（`:2319`–`:2363`）。应用自带的事务可以报出别的事务号，那个事务里这个主体的新条目就不写出或被换成假名；受影响的仍是同一张表、同样的列，不涉及基础事实，属同一登记（OOS-03、OOS-05）。' + _REG + _FWD +
        '调用方给主体种类、主体 id、模式与事务：内核在 `Controller::erase_subject` 的事务里经 TR-122 调用它；单独调用只擦除发件箱而不擦除事实行，效果是条目少了或换成了假名。' + _PA + _FW + '不带前提。'),
    'TR-028': (_G, 'OutboxEngine::claim_outbox_batch_in_tx', _CLS,
        _claim('`src/async_computations/outbox.mbt:2704`–`:3015`', '在调用方给的事务上领取一批条目。') + _TX +
        '而本行在哪一种上都只发上面这一条语句，表、列与变更种类不随事务变，所以不增加能力。不带前提。'),
    'TR-029': (_G, 'OutboxEngine::claim_outbox_batch', _CLS,
        _claim('`src/async_computations/outbox.mbt:3069`–`:3120`', '核对参数之后在调用方给的 driver 上自开一个 `ReadCommitted` 事务（`:3102`），在其中只调一次 TR-028（`:3107`），自己没有别的语句。') + _DRV + '不带前提。'),
    'TR-030': (_G, 'OutboxEngine::ack_outbox', _CLS,
        _A + _E + '本行（`src/async_computations/outbox.mbt:3126`–`:3190`）只发一条 `UPDATE`（`:3141`，执行在 `:3178`），不经存储写方法，也不经 D-19 的规则：它不是替计算写。' + _OUT +
        '列固定为 `status`、`lease_owner`、`lease_expires_at_ms`、`acked_at_ms`、`updated_at_ms`（`src/async_computations/outbox.mbt:3144`–`:3156`），行至多一行：给定 id、状态是 `Leased`、持有者是给定的名字、租约没有到期或没有期限（`:3160`–`:3174`），写成 `Acked`，租约两列写空。'
        '调用方给条目 id、持有者与时刻；持有者只是一个名字，知道它就能确认别的工作者领走的条目，后果是那一条不再投递，不改载荷。' + _LIT + _NOSPEC + _PA + _FW + _DRV + '不带前提。'),
    'TR-031': (_G, 'OutboxEngine::fail_outbox', _CLS,
        _A + _E + '本行（`src/async_computations/outbox.mbt:3345`–`:3588`）第一句取引擎的声明（`:3355`，`require`，`src/async_computations/engine_schema.mbt:187`）：引擎没有交给过任何控制器，或交给过的控制器里有一个声明不同，都报 `InvalidConfiguration`，不读也不写。' + _CMP +
        '通过之后在调用方给的 driver 上自开一个 `ReadCommitted` 事务（`src/async_computations/outbox.mbt:3365`），先读这一条目并核对状态、持有者与租约（`:3398`、`:3417`、`:3422`），再按失败次数二选一发一条 `UPDATE`：'
        '超过重试上限写成 `DeadLetter`（`:3467`，执行在 `:3501`），否则写回 `Pending` 并推迟可投递时刻（`:3524`，执行在 `:3562`）。`collect_target_record_secrets_in_tx`（`:3450`；定义 `:3197`）只读。它不经存储写方法，也不经 D-19 的规则：它不是替计算写。' + _OUT +
        '列固定为 `status`、`attempts`、`last_error`、`lease_owner`、`lease_expires_at_ms`、`updated_at_ms`，写回 `Pending` 的一支另有 `available_at_ms`（`src/async_computations/outbox.mbt:3470`–`:3486`、`:3527`–`:3547`）；行至多一行：主键 id 等于给定的，且仍是 `Leased`、仍是这个持有者。'
        '调用方给条目 id、持有者、错误文本与代码、要抹去的机密值与时刻：错误文本去掉机密之后进 `last_error`，次数与推迟的时长由条目自己的列算出。引擎的声明只用来找出目标记录的机密列，从错误文本里抹去它们的值，不影响写哪张表、哪几列。'
        + _LIT + _PA + _FW + _DRV + '不带前提。'),
    'TR-033': (_G, 'OutboxEngine::replay_dead_letter', _CLS,
        _A + _E + '本行（`src/async_computations/outbox.mbt:3653`–`:3735`）只发一条 `UPDATE`（`:3702`，执行在 `:3731`），不经存储写方法，也不经 D-19 的规则：它不是替计算写。' + _OUT +
        '列固定为 `status`、`attempts`、`available_at_ms`、`lease_owner`、`lease_expires_at_ms`、`last_error`、`updated_at_ms`（`src/async_computations/outbox.mbt:3705`–`:3723`），行固定为状态是 `DeadLetter` 的（`:3727`），写成 `Pending`，次数归零，租约两列与错误写空。'
        '调用方给条目 id 的清单、主题与时刻，前两样只缩小行的范围，都不给时是全部死信。后果是死信被重新投递，载荷不变，不新增条目。' + _LIT + _NOSPEC + _PA + _FW + _DRV + '不带前提。'),
    'TR-034': (_G, 'OutboxEngine::cleanup_terminal_entries', _CLS,
        _purge('`src/async_computations/outbox.mbt:3740`–`:3807`', '`:3802`，执行在 `:3803`', _OUT,
               '清单里每一项先核对是终态（`src/async_computations/outbox.mbt:3754`；`OutboxStatus::is_terminal`，`:36`），不是即报错，空清单也报错；调用方另可用年龄与主题缩小范围。',
               '清单在核对之后还要再读一次来拼参数（`:3774`），中间调了时钟（`:3769`）与 driver 的 `dialect`（`:3770`），两者都可以由应用实现；即使它们改了清单，变的也只是删哪些行，表与变更种类不变（OOS-43）。')),
    'TR-042': (_G, 'ScheduledTriggerEngine::cleanup_terminal_triggers', _CLS,
        _purge('`src/async_computations/scheduled_trigger.mbt:5085`–`:5147`', '`:5135`，执行在 `:5143`', _TRG,
               '清单里每一项先核对是终态（`src/async_computations/scheduled_trigger.mbt:5101`；`ScheduledTriggerStatus::is_terminal`，`:48`），不是即报错，空清单不发语句；调用方另可用年龄缩小范围。',
               '清单在核对之后还要再读一次来拼参数（`:5120`），中间调了 driver 的 `dialect`（`:5116`），它可以由应用实现；即使它改了清单，变的也只是删哪些行，表与变更种类不变（OOS-43）。')),
    'TR-035': (_G, 'impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_setup', _CLS,
        _setup('`src/async_computations/scheduled_trigger.mbt:962`–`:970`', '`:967`', '调 `setup_scheduled_trigger_table`（`src/async_computations/scheduled_trigger.mbt:969`）。',
               '它另把给定的存储记进引擎的私有字段 `storage_cache`（`src/async_computations/scheduled_trigger.mbt:968`），那是进程内的状态，供提交前的钩子读库时用。',
               '框架表 `_ScheduledTrigger_` 及其索引（`src/async_computations/managed_effects_ddl.mbt:7`、`:179`）')),
    'TR-036': (_G, 'impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_schedule_timer', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:1074`–`:1104`）先过两道核对，再写一处。第一道（`:1080`，`declared_for`，`src/async_computations/engine_schema.mbt:169`）：引擎的声明必须与上下文所属控制器的 schema 相同，引擎也必须交给过控制器，否则抛 `Unsupported`。' + _CMP +
        '第二道是 `ctx.require_own_timer(request)`（`src/async_computations/scheduled_trigger.mbt:1081`；定义 `src/runtime/protocol.mbt:541`）：触发键要能解出一个计时器，且它的计算 id 就是上下文属主的 id（`:573`）；以请求种类 `Timer` 问 D-19 的规则（`:549`；规则在 `src/runtime/write_authorization.mbt:309`–`:313`）；'
        '请求里的计算 id、记录名与记录 id 都与属主的绑定和键一致（`src/runtime/protocol.mbt:550`–`:553`），任一不符即抛错。随后读一次有没有旧格式的计时行（`src/async_computations/scheduled_trigger.mbt:1082`，有即报错），再二选一：取消（`:1084`；`cancel_scheduled_trigger_by_key_in_tx`，`:534`）或设定（`:1092`；`upsert_scheduled_trigger_in_tx`，`:386`）。'
        '两个写函数在 P1 的排除表里，`reached.txt` 本行也只到这两个。' + _TRG +
        '行由触发键定（表上唯一，`src/async_computations/managed_effects_ddl.mbt:190`–`:191`），键由计算的 id、计时器的名字与宿主 id 编码，前两段带长度（`src/storage/computation_timer_key.mbt:24`），不同的三样得不出同一个键；类别固定为 `RealTime`，另两族键的前缀是 `spec:` 与 `extproc:`。'
        '本行选不到别的计算的计时器，靠的是计算的 id：属主只能来自 schema 声明（D-11、D-12，`src/runtime/write_authorization.mbt:30`；上下文的构造带 `@kernel.Cap`，`src/runtime/protocol.mbt:179`），而一份 schema 之内两条绑定的 `computation_id` 不重复，由编译保证（`src/core/compile.mbt:2618`–`:2628`；`src/core/open_schema.mbt:123`）。跨 schema 版本不在这个保证之内：旧版本留下的计时行是谁的，由 N-172、N-174 处理。'
        '调用方给到期时刻、围栏、载荷、是否取消与宿主 id，都是值或在自己的计时器之间选。' + _PA + '本行是公开的 trait 方法，拿着引擎的代码可以绕开 `ComputationContext::schedule_timer` 直接调用，所以才在这里再问一次规则；不带能力的上下文公开方法有 33 个，没有一个交回上下文或收属主（`reached.txt` 末行），所以给什么请求都超不出上下文的属主。'
        + _TX + '而本行仍只写属主自己的计时器，所以不增加能力。P2 覆盖请求种类 `Timer`，拒绝与接受各有探针，两个目标通过。' + _FW + '不带前提。'),
    'TR-037': (_G, 'impl @runtime.RuntimeHook for ScheduledTriggerEngine :: before_commit', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:1111`–`:1470`）对提交的每个事件与每条触发器声明（`:1132`、`:1345`）逐一比对，宿主实体合上的，设定（`:1169`、`:1308`、`:1453`）、取消（`:1140`、`:1229`、`:1430`）或只换载荷（`:1206`、`:1330`），'
        '分别经 `upsert_scheduled_trigger_in_tx`（`:386`）、`cancel_scheduled_trigger_by_key_in_tx`（`:534`）、`refresh_pending_trigger_payload_in_tx`（`:578`），三者都在 P1 排除表里，`reached.txt` 本行也只到这三个；其余语句都是读。' + _TRG +
        '类别固定为 `Spec`；到期时刻、围栏与载荷取自宿主行上声明所指的列。' + _REG +
        '本行选不到别的触发器的行，靠的是键 `spec:<声明名>:<宿主 id>`（`src/async_computations/scheduled_trigger.mbt:231`；触发键在表上唯一，`src/async_computations/managed_effects_ddl.mbt:190`–`:191`）：声明名在一份 schema 之内不重复（`src/core/compile.mbt:1677`–`:1678`），又是标识符（`:1676`），不含冒号，所以两个不同的二元组得不出同一个键；另两族键的前缀是 `extproc:` 与 `computation_timer:`。最后一处取消（`src/async_computations/scheduled_trigger.mbt:1430`）的键是按类别与声明名查出来的（`:1394`）。'
        + _FWD + _EV + _PA + _FW + '不带前提。'),
    'TR-038': (_G, 'ScheduledTriggerEngine::drain_due_triggers', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:4696`–`:4826`）第一句把引擎的声明与 `controller.schema` 比较（`:4706`；`bound_to` 与 `require`，`src/async_computations/engine_schema.mbt:112`、`:187`），不同即报 `InvalidConfiguration`，不领取；再在一个短事务里领取到期的行（`src/async_computations/scheduled_trigger.mbt:4748`），逐行按类别执行（`:4773` 起），出错的记为失败（`:4812`）。此后引擎只提供租约时长、重试次数与退避，声明都取自控制器。' + _DRAIN),
    'TR-039': (_G, 'drain_due_triggers', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:4831`–`:4850`）用控制器的 schema 建一个引擎（`:4840`），只调一次 TR-038（`:4841`），自己没有写语句。' + _DRAIN),
    'TR-040': (_G, 'ScheduledTriggerEngine::reclaim_expired_leases', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:4989`–`:5030`）只发一条 `UPDATE`（`:4997`，执行在 `:5021`），不经存储写方法，也不经 D-19 的规则：它不是替计算写。' + _TRG +
        '列固定为 `status`、`lease_owner`、`lease_expires_at_ms`、`updated_at_ms`（`src/async_computations/scheduled_trigger.mbt:5000`–`:5008`），行固定为状态是 `leased` 而租约已到期的（`:5012`–`:5018`），写回 `pending`，租约两列写空；不动到期时刻、次数与进度。'
        '调用方只给 driver 与时刻。给一个偏大的时刻，会把还没到期的租约收回，原来的执行者此后按 id 与租约复核时发现租约已失而不写，这一行再被领取一次。' + _LIT + _NOSPEC + _PA + _FW + _DRV + '不带前提。'),
    'TR-041': (_G, 'ScheduledTriggerEngine::cancel_trigger', _CLS,
        _A + _E + '本行（`src/async_computations/scheduled_trigger.mbt:5034`–`:5080`）只发一条 `UPDATE`（`:5043`，执行在 `:5070`），不经存储写方法，也不经 D-19 的规则：它是运维入口，不是替计算写。' + _TRG +
        '列固定为 `status`、`lease_owner`、`lease_expires_at_ms`、`dispatch_progress_json`、`updated_at_ms`（`src/async_computations/scheduled_trigger.mbt:5046`–`:5056`），行至多一行：键等于给定的键、状态是 `pending` 或 `leased` 的（`:5060`–`:5068`），写成 `cancelled`，其余三列写空。'
        '调用方给的键可以是三族里的任何一个：声明的触发器、外部过程的超时、计算的定时器。所以本行能取消一个计算自己的定时器，而计算之间做不到这一点（D-19 的 `Timer`）；这是调用方选行，不是选写入的种类：它不新建行，不改键、宿主、到期时刻与载荷，只让已有的一行不再触发。'
        + _LIT + _NOSPEC + _PA + _FW + _DRV + '不带前提。'),
    'TR-122': (_G, 'Controller::notify_pii_erasure_hooks_with_context_in_tx', _CLS,
        _A + _E + '本行是入口行（契约 1 C 类「前提随结论」）。方法体（`src/runtime/controller.mbt:1478`–`:1488`）只有一个循环：对每个擦除钩子调 `on_erase_subject_with_context`（`:1485`），把调用方给的事务与上下文原样交给它，合计返回的行数。' + _ERASE),
    'TR-123': (_G, 'Controller::notify_pii_erasure_hooks_in_tx', _CLS,
        _A + _E + '本行是入口行（契约 1 C 类「前提随结论」）。方法体（`src/runtime/controller.mbt:1493`–`:1502`）用给定的主体种类、主体 id 与模式构造上下文（`:1500`），只调一次 TR-122（`:1501`）。' + _ERASE),
})
