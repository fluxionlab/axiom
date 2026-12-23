# M-04 step (8), rows adjudicated in cycles 30 to 34 whose cited declarations changed since, adjudicated again on 3292a25a (ledger N-236,
# N-247 (2), N-257), the second step: HX-002, HX-042, HX-044 to HX-051, HX-056, HX-057, HX-063 to HX-065, HX-071, HX-072, HX-075, HX-120, HX-124,
# SN-007; and the sentences N-257 names in TR-101 and TR-164.
# The class of none of them changes. TR-101 and TR-164 keep their basis but for _EDITS. The other rows carried up to two texts, of two commits;
# each now has one, of 3292a25a, that rests on none of the shared conditions of section 1 (viii).
#
# Files are taken in the order of their names, and c55-t5.py adjudicated TR-101 after c55-t1.py: hence t6, not t2.
_NEW = '裁定：第 55 圈，位置取自 3292a25。'
_REVIEW = '`docs/write-surface-closure/write-surface-closure-review.md` '
_CARRY = '按契约 1 C 类「前提随结论」，只交出事务连接或 driver 的行，剩下的写是原始 SQL，不因别的行关闭而改变，不带前提。'
_OOS3 = f'评审账本 OOS-03（{_REVIEW}第 16 行）'
_OOS5 = f'评审账本 OOS-05（应用自带 driver 上的原始 SQL，{_REVIEW}第 18 行）'
_SETUP = 'HX-062、HX-073、HX-078、HX-079'

_EDITS = {
    'TR-101': [
        ('所写的记录与列由 schema 的个人数据注解决定。',
         '所写的同 TR-112 依据中的 (a)(b)(c)（同一私有函数）：实体、关系、列与变更种类由声明与框架确定，记录由主体 id 选出。'),
        ('`RuntimeHook::before_commit`（`:3946`，HX-075）。',
         '`RuntimeHook::before_commit`（`:3946`，HX-075）；尾段擦除里的传播、第一阶段钩子与 `PiiErasureHook`（各处见 TR-112 依据；TR-167、HX-074、HX-071、HX-072）。'),
        ('；写哪些对象由被派发交互的声明决定。', '。本行自己写什么同 TR-131 依据所写：除了处理器排入的擦除请求所选的主体，由被派发交互的声明决定。'),
    ],
    'TR-164': [
        ('（同文件 `:200`、`:290`、`:374`）驱动下游派生计算；',
         '（同文件 `:200`、`:290`、`:374`）驱动下游派生计算，之后都调 `Controller::notify_before_commit_in_tx`（同文件 `:208`、`:298`、`:382`），'
         '把事件交给每个登记的 `RuntimeHook::before_commit`（HX-075）；'),
    ],
}


def _edit(rid):
    def new(basis):
        assert basis.startswith(_NEW) and basis.count('裁定：第') == 1, rid
        for old, now in _EDITS[rid]:
            assert basis.count(old) == 1, (rid, old)
            basis = basis.replace(old, now)
        return basis
    return new


def _opened(kind, handed, positions):
    return (f'本行{kind}（{positions}），返回的 driver 由应用自己持有：{handed}。'
            '应用把它交给 `Controller::new`（`src/runtime/pkg.generated.mbti:425`）之后，手里仍有这个 driver，能在上面执行任意 SQL，不经任何声明。'
            f'剩下的写是应用自带 driver 上的原始 SQL，归{_OOS5}。{_CARRY}')


def _implementer(pos, mbti, does):
    return (f'本行是 `pub(open)` trait `DatabaseDriver`（`src/driver/traits.mbt:25`）的方法（`:{pos}`；`src/driver/pkg.generated.mbti:{mbti}`），{does}，参数交出 `&TransactionConn`。'
            '收到它的是 trait 的实现方，也就是 driver 本身；实现方已在 `query`、`execute`（同文件 `:146`、`:147`）与 `begin_transaction`（`:148`）里经手这个 driver 上的全部 SQL，'
            f'参数里的事务连接不给它更多能力。应用可以自己实现这个 trait，这正是 OOS-05 登记的对象：剩下的写归{_OOS5}。{_CARRY}')


# the six methods of open hook traits that are given the kernel's transaction: (.mbti line, signature, what the kernel calls it from)
_HOOKS = {
    'HX-063': (880, 'on_sync_output_produced(Self, &@driver.TransactionConn, String, ComputationTarget, String?)',
               '内核的调用点是 `src/runtime/async_hook.mbt:97`，目标是给这个钩子另做的一份（`:100`）'),
    'HX-064': (881, 'on_async_scheduled(Self, &@driver.TransactionConn, String, ComputationTarget, String?, @json.Json)',
               '内核的调用点是 `src/runtime/async_hook.mbt:75`，目标与载荷是给这个钩子另做的一份（`:78`、`:80`）'),
    'HX-065': (882, 'on_mutations_propagated(Self, &@driver.TransactionConn, Array[@storage.RecordMutationEvent])',
               '内核的调用点是 `src/runtime/scheduler.mbt:2340`，事件是给这个钩子另做的一份（`detached_events`，`src/runtime/protocol.mbt:356`）'),
    'HX-071': (908, 'on_erase_subject(Self, &@driver.TransactionConn, String, String, PiiErasureMode)',
               '内核经 HX-072 的缺省实现调它（`src/runtime/protocol.mbt:2474`），实现方自己写了 HX-072 的方法时不经这里'),
    'HX-072': (909, 'on_erase_subject_with_context(Self, &@driver.TransactionConn, PiiErasureHookContext)',
               '内核的调用点是 `src/runtime/controller.mbt:1595`，在擦除的事务里（`src/runtime/compliance.mbt:2300`）'),
    'HX-075': (927, 'before_commit(Self, &@driver.TransactionConn, Array[@storage.RecordMutationEvent])',
               '内核的调用点只有 `src/runtime/controller.mbt:1881`，在 `Controller::notify_before_commit_in_tx`（`:1874`）里；'
               '事件是给这个钩子另做的一份（`detached_events`，`src/runtime/protocol.mbt:356`）'),
}


def _hook(rid):
    line, signature, called = _HOOKS[rid]
    return ('（M-03 第 (4) 步 A 批）本行是 `pub(open)` trait 的方法，`src/runtime/pkg.generated.mbti:' + str(line) + '` `' + signature + '`。'
            '所在的三个 trait 是 `AsyncTaskLifecycleHook`（`:877`）、`PiiErasureHook`（`:906`）与 `RuntimeHook`（`:923`）。'
            '应用注册钩子用不带能力参数的 `register_async_hook`（`:440`）、`register_hook`（`:449`）、`register_pii_erasure_hook`（`:450`）；'
            '`RuntimeHook` 另有带 `@kernel.Cap` 的 `register_engine_hook`（`:448`），由内核自己的三个引擎用。' + called + '。'
            '参数里可写的只有内核的事务连接，其余参数的类型都不在句柄基础集（第 1 节 (x)）里。'
            '持有事务连接就能在内核的事务里执行任意 SQL，不经任何声明。本任务不关闭开放 trait 与回调参数里的事务连接：它属 P-4 (c)，登记为'
            f'{_OOS3}，另立任务。{_CARRY}')


_TEXT = {
    'HX-002': '（M-03 第 (4) 步 B 批）`AsyncCleanupHookContext` 是 `pub(all) struct`（`src/async_computations/pkg.generated.mbti:60`），本行是它的字段 `tx`（`:62`）。'
              '填进去的是 `cleanup_async_tasks`（TR-014，`src/async_computations/engine.mbt:1687`）为每张任务表开的框架可重试事务：在 `:1726` 开，经 `:1730` 传给 '
              '`cleanup_single_task_table_in_tx`（`:1380`），在 `:1576` 放进上下文，在 `:1583` 交给调用方传入的回调 `on_tasks_deleted`。'
              '同一上下文的 `storage` 字段是 HX-001 的事。持有 `&TransactionConn` 就能在内核的事务里执行任意 SQL，不经任何声明。'
              f'本任务不关闭回调参数里的事务连接：它属 P-4 (c)，登记为{_OOS3}，另立任务。{_CARRY}',
    'HX-042': '（M-03 第 (4) 步 B 批）本行 `src/driver/pkg.generated.mbti:21`，方法 `src/driver/pg_common.mbt:484` 起：测试库的基址取自环境变量（`test_pg_base_url()`，`:489`），'
              '库名带前缀 `axiom_test_`（`:492`）；新建这个空库（`:516`），用 `PostgresDriver::open` 在它上面开一个 driver（`:526`）交给回调（`:532`），结束后删库（`:536`）。'
              '交出的 driver 是本函数替调用方新开的，交出时没有内核对象持有它；要让内核在其上运行，调用方得自己把它交给 `Controller::new`（`src/runtime/pkg.generated.mbti:425`），那就是应用自带的 driver。'
              f'根门面的同名重导出（`src/pkg.generated.mbti:216`）并入本行。剩下的写是原始 SQL，归{_OOS5}。{_CARRY}',
    'HX-044': '（M-03 第 (4) 步 B 批）' + _opened('按调用方给的 `url` 新开连接池', '连到应用指定的库',
                                            '`src/driver/pkg.generated.mbti:94`；定义 `src/driver/pg_native.mbt:537`、`src/driver/pg_js.mbt:666`'),
    'HX-045': '（M-03 第 (4) 步 B 批）' + _opened('按调用方给的 `path` 打开 SQLite 库', '连到应用指定的文件',
                                            '`src/driver/pkg.generated.mbti:130`；定义 `src/driver/sqlite_native.mbt:162`、`src/driver/sqlite_js.mbt:307`'),
    'HX-046': '（M-03 第 (4) 步 B 批）' + _opened('新开一个内存库，方法体只调 HX-045 `SqliteDriver::open`', '连着一个新的内存库',
                                            '`src/driver/pkg.generated.mbti:131`；定义 `src/driver/sqlite_native.mbt:156`、`src/driver/sqlite_js.mbt:301`'),
    'HX-047': '（M-03 第 (4) 步 B 批）本行是 `pub(open)` trait `DatabaseDriver`（`src/driver/traits.mbt:25`）的方法（`:30`；`src/driver/pkg.generated.mbti:148`），在 `Self` 上开事务并返回事务连接。'
              '能调用它的是已持有该 driver 的一方，它不扩大持有者的能力：持有者本可直接调同一 trait 的 `query`、`execute`（同文件 `:146`、`:147`）。'
              '应用手里的 driver 有两种来路：自己打开或自己实现的，在其上开的事务里剩下的写归' + _OOS5 + '；内核在建库时经开放 trait 的方法参数交给应用钩子的内核自己的 driver（'
              + _SETUP + f'），钩子留下它，建库之后仍能在上面开事务，剩下的写归{_OOS3}。两种都是原始 SQL，都已登记。{_CARRY}',
    'HX-048': '（M-03 第 (4) 步 B 批）' + _implementer(35, 149, '提交该事务'),
    'HX-049': '（M-03 第 (4) 步 B 批）' + _implementer(36, 150, '回滚该事务'),
    'HX-050': '（M-03 第 (4) 步 B 批）本行 `src/migration/pkg.generated.mbti:359`；`src/migration/fault_injector.mbt:473`–`:477` 返回私有字段 `inner`（`:381`）。'
              '`FaultInjectingDriver` 是含私有字段的 `pub struct`（`:380`–`:383`），只经 HX-051 `wrap`（`:394` 起，`:405` 赋值）取得；内核的非测试代码不调用 `wrap`。'
              '所以本方法交回的就是调用方自己交给 `wrap` 的 driver，不给调用方它原来没有的东西。那个 driver 有两种来路，剩下的写都是原始 SQL：应用自己打开或自己实现的，归'
              + _OOS5 + '；内核在建库时交给应用钩子的内核自己的 driver（' + _SETUP + f'），归{_OOS3}。{_CARRY}',
    'HX-051': '（M-03 第 (4) 步 B 批）本行 `src/migration/pkg.generated.mbti:363`；`src/migration/fault_injector.mbt:394` 起用调用方给的 driver 与故障注入配置构造包装（`:405`），返回 `Self`。'
              '包装的 `DatabaseDriver` 实现（`:538` 起，至 `:627` 起的 `close`）把查询、执行、开事务等转给 `inner`，只在配置的位置注入故障。内核的非测试代码不调用本函数；'
              '根门面重导出类型 `FaultInjectingDriver`（`src/facade.mbt:506`，`src/pkg.generated.mbti:589`）。交出的包装能做的就是调用方给的 driver 能做的。'
              '那个 driver 有两种来路，剩下的写都是原始 SQL：应用自己打开或自己实现的，归' + _OOS5 + '；内核在建库时交给应用钩子的内核自己的 driver（' + _SETUP + f'），归{_OOS3}。{_CARRY}',
    'HX-056': '本行 `src/runtime/pkg.generated.mbti:438`；`src/runtime/controller.mbt:1322`–`:1337` 只按调用方给的交互名存处理器（`:1336`），名字对应的交互是 `ActionKind::Get` 时拒绝（`:1328`–`:1333`）；'
              '方法体不写库，也不调用处理器。处理器只在派发尝试 `Controller::execute_dispatch_attempt_in_tx_inner`（`:3441` 起）里被取出（`:3653`），按的是已解析的交互声明的名字，'
              '所以注册的名字不对应已声明交互的处理器不会被取到；在这里构造 `ActionWriteContext`（`:3657`，全仓唯一的构造点）交给它（`:3676`）。'
              '派发的路有两条，执行处理器的私有函数各在 `src/runtime/controller.mbt:4190` 与业务事务作用域的 `src/runtime/business_transaction.mbt:628` 被调。'
              '`ActionWriteContext` 只有私有字段（`src/runtime/pkg.generated.mbti:82`），按设计契约 1 C 类「只交出句柄、自身不到达写汇点的行」一条（关闭落地之后被交出的句柄还剩的写）归类。它的公开方法（`:85`–`:108`）里：'
              '到达写汇点的是 TR-113 至 TR-121，本项不删除其中任何一个（P-14 (i)）；'
              '`schedule_erase_subject`（`:106`，HX-204）只排入擦除请求，擦除由派发的尾段做，是派发的入口行自己的写（见 TR-131 依据）；'
              '`defer_scheduled_trigger`（`:93`）只放一个改期时刻，随派发结果交出，到期排空（TR-038、TR-039）据以改期它正在排空的那一行；'
              '`dispatch`（`:96`）总是报 `NestedDispatch`；其余不写库。'
              '前两种是所派发交互自己的写，属第 2、3 项要建立的交互写集声明与决策钩子；第三种是排空自己的写，本行的处理器只给时刻，不给写入对象。'
              f'TR-120、TR-121 的已复现缺陷登记为 OOS-08、OOS-10（{_REVIEW}第 21、31 行），修复按 P-9 归第 2 项，不改变这一归属。与已锁定的 TR-115 同类。',
    'HX-057': '（M-03 第 (4) 步 B 批）按设计契约 1 C 类「交出对象剩下的写分属两类以上」（复评 c32）裁定。本行（`src/runtime/pkg.generated.mbti:452`）经回调参数交出 `PostCommitContext`；'
              '方法体 `src/runtime/post_commit.mbt:601`–`:612` 只按交互名把回调存入列表，不写库。被交出类型的写方法所在行 TR-142 归交互之内的写，TR-143、TR-144 归由声明驱动的框架写，'
              '剩下的写分属两类，「只交出句柄」一条不适用。三条理由：'
              '(1) 交出位置：九份 `.mbti` 里，除 `PostCommitContext` 自己的声明、方法与 trait 实现之外，写到这个类型的有 2 行，即本行的回调参数与根门面的类型重导出 `src/pkg.generated.mbti:847`；'
              '没有返回值、公开字段或开放 trait 方法参数位置。'
              '(2) 公开方法与字段。12 个公开方法（`src/runtime/pkg.generated.mbti:661`–`:672`）中 `dispatch`、`dispatch_event_source`、`erase_subject` 是 TR-142、TR-143、TR-144；'
              '其余 9 个不在人口里，也不到达汇点集：方法体（`src/runtime/post_commit.mbt:247`–`:364`）对私有字段的使用只有 `ERStorage` 的读方法与 `ReadExecutor::Driver(…).hydrate_lookups`（`:359`），以及 `now_ms` 只读 `current_ms`（`:248`）。'
              '`impl RecordReader`（`src/runtime/pkg.generated.mbti:673`）的 trait（`:912` 起）只有读方法与 `now_ms`，实现（`src/runtime/record_reader.mbt:614`–`:690`）只逐个转到上面同名的方法。'
              '公开字段是 `interaction_name`、`event_id`（字符串）、`interaction_ctx`（`InteractionContext`）、`mutations`（`Array[@storage.RecordMutationEvent]`）、'
              '`after_dispatch_context`（`Map[String, @json.Json]`），类型都不在句柄基础集里，没有自己成行的字段。后三个字段交出后可被回调改动。'
              '回调收到上下文的途径有两条，构造点是同一个（`src/runtime/post_commit.mbt:687`，在 `run_post_commit_handlers`（`:670`）里）：'
              '重跑回调的 `Controller::rerun_post_commit`（`:889`，调用在 `:937`），它在回调之后只返回各回调的结果，不再读这三个对象（`:948`–`:956`）；'
              '事务提交之后的 `run_post_commit_phase`（`:837`，调用在 `:850`），由交互派发（`src/runtime/controller.mbt:4276`）、事件源派发（`:4783`）与业务事务（`src/runtime/business_transaction.mbt:1291`）调。'
              '后一条途径上，内核在回调之后读同一对象的位置是：'
              '`interaction_ctx`：`run_post_commit_phase` 在回调之后不再读它，派发结果里也没有它；内核不据以写入。'
              '`mutations`：回调之后交给记录变更副作用（`src/runtime/post_commit.mbt:862`；`SideEffectContext` 只有读方法，见 TR-131 依据）与各 `RuntimeHook::after_commit`（`:870`），'
              '内核的三个实现都不读事件数组（`src/async_computations/external_process.mbt:1602`、`src/async_computations/outbox.mbt:2386`、`src/async_computations/scheduled_trigger.mbt:1477`，方法体为 `()`）；'
              '同一对象放进派发结果（`src/runtime/controller.mbt:4312`、`:4819`；`src/runtime/business_transaction.mbt:1303`）。'
              '读派发结果这两个字段的内核代码只有调度器的到期排空（`DispatchResult` 的读方法 `src/runtime/controller.mbt:88`、`:150` 没有内核调用方）：'
              '`src/async_computations/scheduled_trigger.mbt:3593`–`:3594` 从 `res.mutations` 取宿主的新到期时间与是否改动了控制列。'
              '路 B（`:3627`–`:3628` 匹配新到期时间）据新到期时间调只读的 `confirm_trigger_rescheduled_pending`（`:3387` 起，只有一条 `SELECT`，`:3394`、`:3408`），'
              '数据库里那一行确实已是待触发、尝试数 0、到期时间相符时才短路返回；「是否改动了控制列」只传给路 A 的 `reschedule_trigger_via_defer_signal`（`:3210` 起），'
              '在租约已不在自己手里时决定是否先读那一行的状态（`:3298`）；另两处只取长度计数（`:3650`、`:3676`）。'
              '`after_dispatch_context`：同一对象放进派发结果（`src/runtime/controller.mbt:4321`、`:4828`；`src/runtime/business_transaction.mbt:1312`），排空的路 A 读其中的保留键'
              '（`src/runtime/controller.mbt:440`–`:441`，调用点 `src/async_computations/scheduled_trigger.mbt:3601`），据以改期正在排空的 `_ScheduledTrigger_` 行'
              '（复评 c32 的探针 `evidence/cycle-33/review-c32/05-post-commit-defer-probe.txt`）。'
              '后两个字段被回调改动时，内核据以写入的是调度器到期排空这一已成行入口（TR-038、TR-039；TR-006 转发）的写：'
              '写集由定时触发的声明与框架表静态确定，回调只提供改期时间，或在「触发」「改期」两种写之间选一种，不给新的写入对象；按 P-1 口径 (a) 属条件 2 的第二种情形，'
              f'已登记为评审账本 OOS-20（{_REVIEW}第 76 行），是否属缺陷由 OOS-20 记为未定。条件 2 成立。'
              '(3) 写方法所在各行 TR-142、TR-143、TR-144 都已裁定，依据写明唯一构造点与私有字段 `driver`、`storage`、`controller`（`src/runtime/post_commit.mbt:234`–`:236`）。条件 3 成立。'
              '三条成立，`PostCommitContext` 按设计契约 1「句柄基础集 · 排除」从句柄基础集排除（同 D-05 对 `Controller` 的做法）；本行只因交出它而成行，归类「非人口成员」，处置「不适用」，不计入未归类数。'
              '是否成员由 M-07 第 (2) 步的重新派生确定，派生的排除名单加入 `PostCommitContext`。前提：TR-142、TR-143、TR-144 的裁定（条件 3 陈述了它们的状态），三行都已裁定。',
    'HX-120': '（M-03 第 (4) 步首批校准）`src/storage/pkg.generated.mbti:487` `InMemoryBlobStore::new() -> Self`，方法体 `src/storage/blob_store.mbt:379`–`:381` 返回一个空的新存储'
              '（私有字段 `blobs`、`puts`，`:373`–`:376`），不读、不改任何内核对象。交出的存储由调用者新建、由调用者持有，对它 `put`（`:402`）、`delete`（`:416`）只改这个新存储。'
              '应用新建的存储进入内核对象只经构造时的绑定：`ERStorage::new(blob_store~)`、`ERStorage::with_blob_store`（`src/storage/pkg.generated.mbti:323`、`:339`）、'
              '`Controller::new(blob_store~)`（`src/runtime/pkg.generated.mbti:425`）、`new_managed_controller(blob_store~)`（`src/pkg.generated.mbti:148`）；'
              '九份 `.mbti` 中签名里有 `ExternalBlobStore`、不带能力参数的公开函数就是这四个。绑定之后应用手里仍有引用，可以直接 `put`、`delete` 载荷，'
              f'这是评审账本 OOS-12 登记的残余（{_REVIEW}第 36 行，设计 D-16 (iv)）。'
              '内核自建的同类存储（`src/storage/er_storage.mbt:42`、`src/storage/blob_store.mbt:481`）由内核自己持有，交出它的 HX-116、HX-118、HX-119 都带 `@kernel.Cap`'
              '（`src/runtime/pkg.generated.mbti:396`、`src/storage/pkg.generated.mbti:273`、`:298`）。类型由根门面重导出（`src/pkg.generated.mbti:631`）。不带前提。与暂定类别（规则 C5）相同。',
    'HX-124': '（M-03 第 (4) 步 B 批）本行 `src/runtime/pkg.generated.mbti:463`，签名不带能力参数；方法体 `src/runtime/controller.mbt:1245`–`:1250` 把私有字段 `read_replica_driver`（`:1163`）'
              '换成调用方给的 driver 或 `None`（`:1249`）。按契约 1「改绑」看被换掉的句柄内核此后用来做什么。'
              '字段在构造（`:1221`）、本方法与访问器 HX-055（`:1258`，带 `@kernel.Cap`，`src/runtime/pkg.generated.mbti:434`）之外，非测试代码只在 `src/runtime/controller.mbt:4113` 读它：'
              '计划为 `ExecutionMode::ReadOnlyQuery`（`:4111`）且 `route_to_read_replica`（`:4112`）时，方言与主 driver 相同（`:4115`）就把它包成 `ReadExecutor::Driver`（`:4128`）'
              '交给 `Controller::execute_readonly_get_dispatch`（`:4127`；定义 `:3232` 起）。'
              '`ReadExecutor` 是 `priv enum`（`src/runtime/read_query.mbt:5`）；该文件对存储的调用只有读方法（`find`、`find_one`、`find_relations`、`get_global_value`、`count`、`aggregate`、`find_page`、'
              '`hydrate_equi_joins` 及各自的 `_in_tx` 形式）与不执行语句的 `bool_exp_to_match_exp`、`table_map`，没有原始 `.execute(`、`.query(`。'
              '持有它的字段有三个，都是 `priv`：`src/runtime/controller.mbt:192`、`src/runtime/audit.mbt:32`、`src/runtime/post_commit.mbt:87`。'
              '换上的 driver 由调用方给，替换它只改变只读查询读到哪里，不改任何存储对象，也不改任何写集。'
              f'设计 D-17 (ii)（主 agent 依 P-15 代定）：不属于本项的写面，登记为评审账本 OOS-13（{_REVIEW}第 37 行），本项不改动它；与 OOS-09、OOS-11 同族（内核对象构造之后仍可变）。不带前提。',
    'SN-007': '（M-03 第 (4) 步 B 批）本行 `src/storage/pkg.generated.mbti:327`，签名不带能力参数，设计 D-03 写明 `setup` 不加闸。方法体 `src/storage/er_storage.mbt:543`–`:634` 只发 DDL 与序列同步，不写任何记录行：'
              '按 `self.table_map` 的实体顺序建表（`:561`），补建延迟外键（`:571`），建实体索引与约束（`:583`），按 `relation_order` 建连接表（`:598`）；'
              '框架表 `_RealDictionary_`（`:606`；`src/storage/global_state.mbt:37`）与 `_DispatchIdempotency_`（`src/storage/er_storage.mbt:607`；`src/storage/idempotency.mbt:81`）；'
              'PostgreSQL 上 `CREATE SEQUENCE IF NOT EXISTS`（`src/storage/er_storage.mbt:614`），再按已有记录的最大 id 推进序列（`:622`；`setval`，`:251`）；'
              'SQLite 上只读出最大 id 同步内存计数（`:630`）。storage 包非测试源码的代码行里没有 `DROP`，`ALTER` 只在 `src/storage/sql_compiler.mbt:237`，即只在约束不存在时添加外键的那一条。'
              '声明与写集来源：`table_map` 由 `ERStorage::new` 从 schema 编译而来（`src/storage/er_storage.mbt:49`），字段私有（`:9`），取它的访问器 HX-207 带 `@kernel.Cap`（`:64`–`:67`），'
              '所以建哪些表、列、索引、约束与连接表由 schema 声明静态确定；两张框架表与序列是固定的框架对象；序列推进到的值由已有数据决定。'
              '调用方只给 driver 与 `ignore_unsupported_index_methods`（只决定是否跳过方言不支持的索引方法），选不了写集。按 P-1 口径 (a) 属由声明驱动。'
              '内核持有的 `ERStorage`，schema 就是内核编译过的 schema。九份 `.mbti` 中 `@storage.ERStorage` 出现在下列位置：'
              '交到应用手里的是公开字段 `src/async_computations/pkg.generated.mbti:61`（HX-001）与开放 trait 方法参数 `src/runtime/pkg.generated.mbti:878`、`:925`、`:936`、`:937`（' + _SETUP + '）；'
              '带 `@kernel.Cap` 的是 `:240`（HX-052）、`:467`（HX-127）、`:731`（TR-166）、`:736`（TR-168）；'
              '只作参数接收它的是 `src/computations/pkg.generated.mbti:222`（TR-071）。'
              'schema 由调用方给的 `ERStorage`（HX-080、HX-081）配应用自己的 driver，是应用自己的数据库（OOS-05）；'
              '配开放 trait 方法参数交来的内核 driver 时，那个 driver 上本来就能执行任意原始 SQL（OOS-03），`setup` 不增加能力。不带前提。',
}
_TEXT.update({_r: _hook(_r) for _r in _HOOKS})


def _anew(rid):
    def new(basis):   # the last adjudication of these is of cycles 6 to 34
        assert '裁定：第 55 圈' not in basis and '3292a25' not in basis, rid
        return _NEW + _TEXT[rid]
    return new


_CLASS = {
    '范围外并已登记': ('HX-002', 'HX-042', *(f'HX-{_n:03}' for _n in range(44, 52)), *_HOOKS, 'HX-120', 'HX-124'),
    '交互之内的写（属第 2、3 项）': ('HX-056', 'TR-101'),
    '非人口成员': ('HX-057',),
    '由声明驱动的框架写': ('SN-007', 'TR-164'),
}
AGAIN = {_r: (_c, (_edit if _r in _EDITS else _anew)(_r)) for _c, _rows in _CLASS.items() for _r in _rows}
