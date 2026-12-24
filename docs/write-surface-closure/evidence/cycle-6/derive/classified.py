# Rows classified by the group steps of M-02 (step 2 onward), keyed by row id.
# The calibration rows of step 1 stay in calibration.py and are not repeated here.
# GROUPS: (step, group key, shared-condition commands, out-of-group counterexample, judgments).
# ROWS:   row id -> (group key, symbol as printed in the row, classification, basis).
# apply() asserts that every listed row exists, carries the same symbol and is still unclassified.

GROUPS = [
    ('M-02 第 2 步', 'G1',
     '1 节 (viii)-1 的 (a)(b)(c)',
     '`ActionWriteContext` 的 7 行 TR-113–TR-119（其中 TR-115 已锁定）：在 (a) 的输出里，但接收者在 (b) 里只有 `Controller::register_action` 一条途径，不满足 (b)',
     5),
    ('M-02 第 2 步', 'driver',
     '1 节 (viii)-2 的 (a)(b)',
     'HX-054 `Controller::driver`：交出 driver，但不在 `src/driver/pkg.generated.mbti`，不满足 (a)；它交出的是 `Controller` 持有的 driver',
     3),
]

_G1 = 'G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。'
_P1 = '写集由调用方选定，按 P-1 口径 (a) 不透明。'
_RT_NEW = '接收者 `Controller` 由应用经 `Controller::new`（`src/runtime/pkg.generated.mbti:398`）自己构造。'
_BTS_ROUTE = ('接收者只经 `Controller::run_in_business_transaction`、`StorageTransactionScope::run_in_business_transaction`、'
              '`BusinessTransactionScope::run_in_business_transaction` 与 `with_savepoint` 的回调参数取得'
              '（`src/runtime/pkg.generated.mbti:431`、`:771`、`:203`、`:206`），这些入口都不带交互名。')
_STS_ROUTE = '接收者只经 `Controller::run_in_storage_transaction` 的回调参数取得（`src/runtime/pkg.generated.mbti:433`），该入口不带交互名。'
_AUD_ROUTE = ('接收者只经 `Controller::register_transactional_audit_callback` 的回调参数取得（`src/runtime/pkg.generated.mbti:426`），注册时不带交互名。'
              '回调由 `Controller::run_transactional_audit_callbacks_in_tx`（`src/runtime/audit.mbt:595`）在 `TransactionalAudit` 交互的派发事务'
              '（`src/runtime/controller.mbt:3661`）与业务事务（`src/runtime/business_transaction.mbt:1759`）提交前调用'
              "（出处：`git grep -n -E 'run_transactional_audit_callbacks_in_tx\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`，3 行，含定义）。"
              '它在派发事务里执行，但一个回调服务于全部这类交互，写什么不由任何交互的声明决定，所以不是交互之内的写。'
              '依据 P-3 及其立项期补充结论：两个写方法删除，回调保留为只读观察者。')
_OOS05 = ('归评审账本 OOS-05（应用自带 driver 上的原始 SQL，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），'
          '即 P-4 补充结论一所定的 P-14 (ii) 残余。')

ROWS = {
    # ---------------------------------------------------------------- G1: ManagedRuntime
    'TR-002': ('G1', 'ManagedRuntime::create_fact', '本项关闭（处置：删除）',
        _G1 + '本行：接收者 `ManagedRuntime` 由应用经根门面的 `new_managed_controller`（`src/pkg.generated.mbti:148`）构造。'
        '`src/facade.mbt:714`–`:720` 的方法体只有一句 `self.controller.create_fact(entity_name, data)`（`:719`），把调用方给的实体名与数据原样交给 TR-133，'
        '自身不加任何检查；它在 TR-133 之上多给的只是一个从根包可调用的入口。' + _P1 +
        'REQ-02：转发随被转发者一并关闭，与 TR-133 同在 M-05 第 (11) 步删除。'),
    'TR-003': ('G1', 'ManagedRuntime::create_facts_batch', '本项关闭（处置：删除）',
        _G1 + '本行：接收者 `ManagedRuntime` 由应用经根门面的 `new_managed_controller`（`src/pkg.generated.mbti:148`）构造。'
        '`src/facade.mbt:726`–`:732` 的方法体只有一句 `self.controller.create_facts_batch(entity_name, rows)`（`:731`），把调用方给的实体名与各行数据原样交给 TR-134，'
        '自身不加任何检查；它在 TR-134 之上多给的只是一个从根包可调用的入口。' + _P1 +
        'REQ-02：转发随被转发者一并关闭，与 TR-134 同在 M-05 第 (11) 步删除。'),
    # ---------------------------------------------------------------- G1: TransactionalAuditContext
    'TR-098': ('G1', 'TransactionalAuditContext::create_fact', '本项关闭（处置：删除）',
        _G1 + '本行：' + _AUD_ROUTE +
        '`src/runtime/audit.mbt:168`–`:192`：`entity_name`、`data` 由回调给，方法体对所写对象的检查只有 `self.derived_guard.check_write`（`:182`），'
        '随后在外层事务 `self.tx` 上调 `insert_entity_row_in_tx`（`:184`）。写集由回调选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (2)–(3) 步。'),
    'TR-099': ('G1', 'TransactionalAuditContext::create_facts_batch', '本项关闭（处置：删除）',
        _G1 + '本行：' + _AUD_ROUTE +
        '`src/runtime/audit.mbt:197`–`:226`：`entity_name`、`rows` 由回调给，方法体对所写对象的检查只有逐行的 `self.derived_guard.check_write`（`:212`），'
        '随后在外层事务 `self.tx` 上调 `insert_entity_rows_in_tx`（`:218`）。写集由回调选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (2)–(3) 步。'),
    # ---------------------------------------------------------------- G1: BusinessTransactionScope
    'TR-102': ('G1', 'BusinessTransactionScope::create_fact', '本项关闭（处置：删除）',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:681`–`:742`：`entity_name`、`data` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_write`（`:687`），'
        '随后在业务事务 `self.tx` 上调 `insert_entity_row_in_tx`（`:701`）。另有开头的 `assert_usable()`（`:686`），只判作用域是否仍可用。' + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-103': ('G1', 'BusinessTransactionScope::create_facts_batch', '本项关闭（处置：删除）',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:749`–`:818`：`entity_name`、`rows` 由调用方给，方法体对所写对象的检查只有逐行的 `self.controller.derived_guard.check_write`（`:757`），'
        '随后在业务事务 `self.tx` 上调 `insert_entity_rows_in_tx`（`:775`）。另有开头的 `assert_usable()`（`:754`），只判作用域是否仍可用。' + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-104': ('G1', 'BusinessTransactionScope::update_fact', '本项关闭（处置：删除）',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:821`–`:905`：`entity_name`、`match_exp`、`patch` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_write`（`:828`），'
        '随后在业务事务 `self.tx` 上调 `ERStorage::update_in_tx`（`:856`）。另有开头的 `assert_usable()`（`:827`），只判作用域是否仍可用。' + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-105': ('G1', 'BusinessTransactionScope::delete_fact', '本项关闭（处置：删除）',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:908`–`:967`：`entity_name`、`match_exp` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_delete`（`:914`），'
        '随后在业务事务 `self.tx` 上调 `ERStorage::delete_in_tx`（`:922`）。另有开头的 `assert_usable()`（`:913`），只判作用域是否仍可用。' + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-106': ('G1', 'BusinessTransactionScope::create_relation', '本项关闭（处置：删除）',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:970`–`:1035`：`relation_name`、`source_id`、`target_id`、`properties` 由调用方给，'
        '方法体对所写对象的检查只有 `self.controller.derived_guard.check_relation_write`（`:978`），随后在业务事务 `self.tx` 上调 `insert_relation_link_in_tx`（`:992`）。另有开头的 `assert_usable()`（`:977`），只判作用域是否仍可用。'
        + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-107': ('G1', 'BusinessTransactionScope::update_relation', '本项关闭（处置：删除）',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:1038`–`:1101`：`relation_name`、`link_id`、`properties` 由调用方给，'
        '方法体对所写对象的检查只有 `self.controller.derived_guard.check_relation_write`（`:1045`），随后在业务事务 `self.tx` 上调 `ERStorage::update_relation_by_id_in_tx`（`:1059`）。另有开头的 `assert_usable()`（`:1044`），只判作用域是否仍可用。'
        + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-108': ('G1', 'BusinessTransactionScope::delete_relation', '本项关闭（处置：删除）',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:1104`–`:1159`：`relation_name`、`source_id`、`target_id` 由调用方给，'
        '方法体对所写对象的检查只有 `self.controller.derived_guard.check_relation_delete`（`:1111`），随后在业务事务 `self.tx` 上调 `ERStorage::delete_relation_in_tx`（`:1119`）。另有开头的 `assert_usable()`（`:1110`），只判作用域是否仍可用。'
        + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    # ---------------------------------------------------------------- G1: StorageTransactionScope
    'TR-109': ('G1', 'StorageTransactionScope::create_fact', '本项关闭（处置：删除）',
        _G1 + '本行：' + _STS_ROUTE +
        '`src/runtime/business_transaction.mbt:1435`–`:1463`：`entity_name`、`data` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_write`（`:1441`），'
        '随后在存储事务 `self.tx` 上调 `insert_entity_row_in_tx`（`:1445`）。另有开头的 `assert_active()`（`:1440`），只判存储事务是否仍在进行。' + _P1 +
        '删除在 M-06 第 (1) 步，`StorageTransactionScope` 与 `run_in_storage_transaction` 随之删除（P-3）。'),
    'TR-110': ('G1', 'StorageTransactionScope::create_facts_batch', '本项关闭（处置：删除）',
        _G1 + '本行：' + _STS_ROUTE +
        '`src/runtime/business_transaction.mbt:1466`–`:1498`：`entity_name`、`rows` 由调用方给，方法体对所写对象的检查只有逐行的 `self.controller.derived_guard.check_write`（`:1473`），'
        '随后在存储事务 `self.tx` 上调 `insert_entity_rows_in_tx`（`:1478`）。另有开头的 `assert_active()`（`:1471`），只判存储事务是否仍在进行。' + _P1 +
        '删除在 M-06 第 (1) 步，`StorageTransactionScope` 与 `run_in_storage_transaction` 随之删除（P-3）。'),
    # ---------------------------------------------------------------- G1: Controller
    'TR-133': ('G1', 'Controller::create_fact', '本项关闭（处置：删除）',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4597`–`:4656`：`entity_name`、`data` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_write`（`:4602`），'
        '随后在自开的事务（`with_hooked_transaction`，`:4606`）里调 `insert_entity_row_in_tx`（`:4610`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    'TR-134': ('G1', 'Controller::create_facts_batch', '本项关闭（处置：删除）',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4663`–`:4754`：`entity_name`、`rows` 由调用方给，方法体对所写对象的检查只有逐行的 `self.derived_guard.check_write`（`:4669`），'
        '随后在自开的事务（`with_hooked_transaction`，`:4674`、`:4693`）里调 `insert_entity_rows_in_tx`（`:4675`、`:4695`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    'TR-136': ('G1', 'Controller::delete_fact', '本项关闭（处置：删除）',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4828`–`:4867`：`entity_name`、`match_exp` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_delete`（`:4833`），'
        '随后在自开的事务（`with_hooked_transaction`，`:4840`）里调 `ERStorage::delete_in_tx`（`:4842`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    'TR-137': ('G1', 'Controller::create_relation', '本项关闭（处置：删除）',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4871`–`:4932`：`relation_name`、`source_id`、`target_id`、`properties` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_relation_write`（`:4878`），'
        '随后在自开的事务（`with_hooked_transaction`，`:4881`）里调 `insert_relation_link_in_tx`（`:4885`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    'TR-138': ('G1', 'Controller::update_relation', '本项关闭（处置：删除）',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4937`–`:4992`：`relation_name`、`link_id`、`properties` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_relation_write`（`:4943`），'
        '随后在自开的事务（`with_hooked_transaction`，`:4946`）里调 `ERStorage::update_relation_by_id_in_tx`（`:4950`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    'TR-139': ('G1', 'Controller::delete_relation', '本项关闭（处置：删除）',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4996`–`:5036`：`relation_name`、`source_id`、`target_id` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_relation_delete`（`:5002`），'
        '随后在自开的事务（`with_hooked_transaction`，`:5008`）里调 `ERStorage::delete_relation_in_tx`（`:5010`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    # ---------------------------------------------------------------- driver package
    'HX-042': ('driver', 'with_isolated_pg_db', '范围外并已登记',
        '满足 1 节 (viii)-2 的共用条件。本行：`src/driver/pg_common.mbt:461`–`:515`：从环境变量 `AXIOM_PG_URL` 等取测试库基址（`test_pg_base_url()`，`:466`，定义在 `:391`），'
        '新建一个 `axiom_test_` 前缀的空库（`:493`），用 `PostgresDriver::open` 在它上面开一个 driver（`:503`）交给回调（`:509`），结束后删库（`:513`）。'
        '交出的 driver 是本函数替调用方新开的，连着一个刚建的空库，没有任何内核对象持有它；调用方要让内核在其上运行，得自己把它交给 `Controller::new`，'
        '那就是应用自带的 driver。根门面的同名重导出（`src/pkg.generated.mbti:216`）并入本行。' + _OOS05),
    'HX-043': ('driver', 'with_transaction', '本项关闭（处置：加闸）',
        '满足 1 节 (viii)-2 的共用条件，但归类不凭它：P-4 (a) 点名本符号。本行：`src/driver/traits.mbt:45`–`:59`：在调用方给的 driver 上开事务（`:50`），'
        '把 `&TransactionConn` 交给回调（`:56`），再提交（`:57`）；它不比调用方直接调同一 driver 的 `begin_transaction`（HX-047）多给能力。'
        'P-4 补充结论一定为撤出根门面（`src/pkg.generated.mbti:218` 的重导出）并做到模块之外不可调用。处置：设计 D-03，加 `@kernel.Cap` 参数并撤出根门面，M-03 第 (2) 步。'),
    'HX-044': ('driver', 'PostgresDriver::open', '范围外并已登记',
        '满足 1 节 (viii)-2 的共用条件。本行：按调用方给的 `url` 新开连接池并返回（`src/driver/pg_native.mbt:524`、`src/driver/pg_js.mbt:652`）。'
        '交出的 driver 由应用自己打开、连到应用指定的库；应用把它交给 `Controller::new`（`src/runtime/pkg.generated.mbti:398`）之后仍持有它。' + _OOS05),
    'HX-045': ('driver', 'SqliteDriver::open', '范围外并已登记',
        '满足 1 节 (viii)-2 的共用条件。本行：按调用方给的 `path` 打开 SQLite 库并返回（`src/driver/sqlite_native.mbt:162`、`src/driver/sqlite_js.mbt:307`）。'
        '交出的 driver 由应用自己打开、连到应用指定的文件；应用把它交给 `Controller::new` 之后仍持有它。' + _OOS05),
    'HX-046': ('driver', 'SqliteDriver::open_memory', '范围外并已登记',
        '满足 1 节 (viii)-2 的共用条件。本行：新开一个内存库，方法体只有 `SqliteDriver::open(":memory:")`（`src/driver/sqlite_native.mbt:156`、`src/driver/sqlite_js.mbt:301`），'
        '在 HX-045 之上不多给任何东西。交出的 driver 由应用自己打开；应用把它交给 `Controller::new` 之后仍持有它。' + _OOS05),
    'HX-047': ('driver', 'trait DatabaseDriver::begin_transaction', '范围外并已登记',
        '满足 1 节 (viii)-2 的共用条件。本行：`pub(open)` trait 的方法（`DatabaseDriver`，`src/driver/traits.mbt:25`），在 `Self` 上开事务并返回事务连接。'
        '能调用它的是已持有该 driver 的一方，它不扩大持有者的能力：持有者本可直接调同一 trait 的 `execute`、`query`（`src/driver/pkg.generated.mbti:145`–`:146`）。'
        '内核把自己持有的 driver 交出去的公开符号（例如 HX-054）各有自己的行，按各自的依据归类，不在本行。' + _OOS05),
    'HX-048': ('driver', 'trait DatabaseDriver::commit', '范围外并已登记',
        '满足 1 节 (viii)-2 的共用条件。本行：`pub(open)` trait 的方法参数交出 `&TransactionConn`，收到它的是 `DatabaseDriver` 的实现方。'
        '实现方就是 driver 本身，已能在 `execute`、`query`（`src/driver/pkg.generated.mbti:145`–`:146`）上执行任意 SQL；参数里的事务连接不给它更多能力。'
        '应用可以自己实现这个 trait，这正是 OOS-05 登记的对象。' + _OOS05),
    'HX-049': ('driver', 'trait DatabaseDriver::rollback', '范围外并已登记',
        '满足 1 节 (viii)-2 的共用条件。本行：`pub(open)` trait 的方法参数交出 `&TransactionConn`，收到它的是 `DatabaseDriver` 的实现方，用来回滚该事务。'
        '实现方就是 driver 本身，已能在 `execute`、`query`（`src/driver/pkg.generated.mbti:145`–`:146`）上执行任意 SQL；参数里的事务连接不给它更多能力。'
        '应用可以自己实现这个 trait，这正是 OOS-05 登记的对象。' + _OOS05),
}


# ================================================================ M-02 step 3
GROUPS += [
    ('M-02 第 3 步', 'G1 接收者交出途径',
     '1 节 (viii)-3 的 (a)(b) 与两组共用的归类口径',
     'TR-111 `Controller::run_in_business_transaction`：在 (a) 的输出里（`src/runtime/pkg.generated.mbti:431`），但它是 3.1 的行，自身经汇点追踪到达写汇点，归类还要裁定它自己的写，不在本组；'
     'HX-057 `Controller::register_post_commit`：同样以回调参数交出句柄（`:422`），但交出的是 `PostCommitContext`，不是四个 G1 接收者类型之一，不在 (a) 的输出里',
     6),
    ('M-02 第 3 步', '存储与 driver 直接交出',
     '1 节 (viii)-4 的 (a)(b) 与两组共用的归类口径',
     'HX-006 `AsyncReturnContext.comp_ctx` 与 HX-052 `ComputationContext::new`：在 (a) 的输出里，但交出的是 `ComputationContext`，不满足共用条件的类型要求，留给 `ComputationContext` 一组',
     6),
]

_G3 = '满足 1 节 (viii)-3 的共用条件。'
_G4 = '满足 1 节 (viii)-4 的共用条件。'
_RULE = '按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。'
_BTS_HOLD_HEAD = ('接收者 `BusinessTransactionScope` 是含私有字段的 `pub struct`（`src/runtime/pkg.generated.mbti:174`），模块之外造不出。'
                  '按 (viii)-3 (a)，签名交出它的有四条：`Controller::run_in_business_transaction`（`:431`，TR-111）、'
                  '`StorageTransactionScope::run_in_business_transaction`（`:771`，HX-061）、`BusinessTransactionScope::run_in_business_transaction`（`:203`，HX-085）'
                  '与 `BusinessTransactionScope::with_savepoint`（`:206`，HX-086）。')
_BTS_HOLD_TAIL = ('其中 `:771`、`:203` 的方法体从不调用回调（`src/runtime/business_transaction.mbt:1419`–`:1432`、`:185`–`:197`），'
                  '`:206` 交出的是接收者自身；所以作用域实际只经 `:431` 从别的接收者交出，`:206` 只把已持有的作用域再交回。')
_BTS_RESIDUAL = ('被交出的类型在人口里到达写汇点的是 TR-100–TR-108（(viii)-3 (b)）。TR-102–TR-108 归本项关闭，在 M-06 第 (4)–(6) 步删除（设计 D-06）；'
                 '剩下 TR-100 `dispatch_internal` 与 TR-101 `dispatch`：前者只转调后者（`src/runtime/business_transaction.mbt:260`–`:277`），'
                 '后者按名字查已声明的交互、查不到报 `UnknownInteraction`（`:312`–`:316`），经可见性闸与载荷校验（`:317`、`:318`）后派发它，写集由该交互决定；'
                 '这两行自身另行归类，H-3 的隔离级缺陷在 M-06 第 (7) 步处置。剩下的写是交互派发，归交互之内的写。'
                 '设计 D-06 保留 `run_in_business_transaction`、作用域的 `dispatch` 与读方法。'
                 '前提：(1) TR-102–TR-108 删除；本提交上被交出的作用域仍带这 7 个归本项关闭的写方法。(2) TR-100、TR-101 归交互之内的写；这两行尚未归类，归类它们的一步须与本行一致，不一致时本行随之改判。'
                 '本行在 M-07 第 (2) 步判为带前提、重新裁定。')
_ST_GATE = ('3.6 的 SW-001–SW-044 是 `ERStorage` 的全部写方法（(vi)-4 机械派生），设计 D-03 给它们加 `@kernel.Cap` 参数（M-03 第 (1) 步）；'
            '之后经这个句柄只剩读与 3.7 的 SN-001–SN-007（只到达 DDL 或会话设置），都在调用方传入的 driver 或事务上。')

ROWS.update({
    # ---------------------------------------------------------------- G1 receiver hand-out routes
    'HX-056': ('G1 接收者交出途径', 'Controller::register_action', '交互之内的写（属第 2、3 项）',
        _G3 + '本行：`src/runtime/controller.mbt:1204`–`:1219` 只按调用方给的交互名存处理器（`:1218`），名字对应的交互是 `ActionKind::Get` 时拒绝（`:1209`–`:1217`）；'
        '方法体不写库，也不调用处理器。处理器只在派发尝试 `Controller::execute_dispatch_attempt_in_tx_inner`（`:3171` 起）里被取出：'
        '该函数收到的是已解析的交互声明（参数 `interaction : @core.Interaction`，`:3174`），按它的名字（`:3188`）取处理器（`:3381`），'
        '并在派发事务上构造 `ActionWriteContext` 交给它（`:3383` 起）；注册的名字不对应已声明交互的处理器不会被取到。'
        '交出的 `ActionWriteContext` 是含私有字段的 `pub struct`（`src/runtime/pkg.generated.mbti:71`），只经本行取得（(viii)-1 (b)）。'
        '它到达写汇点的方法是 TR-113–TR-121（(viii)-3 (b)），本项不删除其中任何一个（P-14 (i)）。' + _RULE +
        '关闭落地之后剩下的写仍是 TR-113–TR-121，都只在所派发交互的处理器里可用，属第 2、3 项要建立的交互写集声明与决策钩子。'
        'TR-120、TR-121 的已复现缺陷登记为 OOS-08、OOS-10，修复按 P-9 归第 2 项，不改变这一归属。与已锁定的 TR-115 同类。'),
    'HX-058': ('G1 接收者交出途径', 'Controller::register_transactional_audit_callback', '本项关闭（处置：保留；前提：TR-098、TR-099 删除，M-06）',
        _G3 + '本行：`src/runtime/audit.mbt:338`–`:344` 只把回调存入列表（`:343`），方法体不写库；`name` 是回调自己的名字，不筛选交互。'
        '回调由 `Controller::run_transactional_audit_callbacks_in_tx`（`:595`）在 `TransactionalAudit` 交互的派发事务与业务事务提交前调用'
        "（出处：`git grep -n -E 'run_transactional_audit_callbacks_in_tx\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`，3 行，含定义），"
        '收到 `TransactionalAuditContext`（含私有字段的 `pub struct`，`src/runtime/pkg.generated.mbti:826`，模块之外造不出）。'
        '该类型到达写汇点的方法只有 TR-098、TR-099（(viii)-3 (b)），两行归本项关闭，在 M-06 第 (2)–(3) 步删除（设计 D-06）；'
        '其余公开方法（`src/runtime/pkg.generated.mbti:839`–`:851`）是读、时间与隔离级，其中 `dispatch` 的方法体只抛 `NestedDispatch`（`src/runtime/audit.mbt:230`–`:244`）。'
        + _RULE + '关闭落地之后交出的上下文不剩任何写，回调成为只读观察者，仍可抛错中止事务；本符号按 P-3 立项期补充结论与设计 D-06 保留，'
        '它交出的写由 TR-098、TR-099 的删除消除。前提：TR-098、TR-099 删除；本行在 M-07 第 (2) 步判为带前提、重新裁定。'
        '定向扫查（M-02 第 4 步）：`TransactionalAuditContext` 经调用到达写汇点（含 S5）的方法仍只有 TR-098、TR-099（附录 C），派生的句柄基础集上没有以它为接收者的新增交出位置（附录 D），所以结论不变。'),
    'HX-060': ('G1 接收者交出途径', 'Controller::run_in_storage_transaction', '本项关闭（处置：删除）',
        _G3 + '本行：`src/runtime/business_transaction.mbt:1604`–`:1638` 在 Controller 自己的 driver 上开一个调用方选隔离级的事务（`with_hooked_transaction`，`:1614`），'
        '构造 `StorageTransactionScope`（`:1615`–`:1621`）交给回调（`:1623`），不带交互名；方法体自身不经汇点追踪到达写汇点。'
        '交出的作用域到达写汇点的方法是 TR-109、TR-110（(viii)-3 (b)），归本项关闭；作用域的 `dispatch` 只抛 `DispatchInNonBtTransaction`（`:1399`–`:1414`），'
        '`run_in_business_transaction` 从不调用回调（HX-061）。设计 D-06 点名删除本符号，连同 `StorageTransactionScope` 类型与根门面对它的重导出'
        '（`src/pkg.generated.mbti:1053`），依据 P-3 结论；M-06 第 (1) 步。删除型处置，由契约 1 B (2) 核对。'),
    'HX-061': ('G1 接收者交出途径', 'StorageTransactionScope::run_in_business_transaction', '本项关闭（处置：删除）',
        _G3 + '本行：`src/runtime/business_transaction.mbt:1419`–`:1432` 的方法体从不调用回调 `_f`，只抛 `BusinessTransactionBoundary`（`NestedStorageTransaction`）；'
        '签名上交出 `BusinessTransactionScope`，运行时什么也不交出。接收者 `StorageTransactionScope` 是含私有字段的 `pub struct`（`src/runtime/pkg.generated.mbti:757`），'
        '只经 `Controller::run_in_storage_transaction`（`:433`，HX-060）取得。设计 D-06 删除 `StorageTransactionScope` 类型（P-3 结论），本方法随类型删除，M-06 第 (1) 步。'
        '删除型处置，由契约 1 B (2) 核对。'),
    'HX-085': ('G1 接收者交出途径', 'BusinessTransactionScope::run_in_business_transaction', '交互之内的写（属第 2、3 项；前提：TR-102–TR-108 删除，M-06）',
        _G3 + '本行：`src/runtime/business_transaction.mbt:185`–`:197` 的方法体从不调用回调 `_f`，只抛 `BusinessTransactionBoundary`（`Reentrant`，`:190`）；'
        '签名上交出的是 `Self`（第 9 圈卡片 3 补出的行），即接收者自身的类型，运行时什么也不交出，在接收者之上不多给能力。'
        + _BTS_HOLD_HEAD + _BTS_HOLD_TAIL + _RULE + _BTS_RESIDUAL),
    'HX-086': ('G1 接收者交出途径', 'BusinessTransactionScope::with_savepoint', '交互之内的写（属第 2、3 项；前提：TR-102–TR-108 删除，M-06）',
        _G3 + '本行：`src/runtime/business_transaction.mbt:614`–`:678` 在业务事务里开一个保存点（`:629`），把接收者自己交给回调（`let value = f(self)`，`:633`），'
        '成功则释放保存点，失败则回滚到保存点并截掉这段里记下的事件与延迟派发，再把错误抛出；方法体自身不经汇点追踪到达写汇点（不在 3.1）。'
        '签名上交出的是 `Self`（第 9 圈卡片 3 补出的行），交出的就是调用方已经持有的接收者，不多给能力。'
        + _BTS_HOLD_HEAD + _BTS_HOLD_TAIL + _RULE + _BTS_RESIDUAL),
    # ---------------------------------------------------------------- storage and driver handles handed out directly
    'HX-001': ('存储与 driver 直接交出', 'AsyncCleanupHookContext.storage', '本项关闭（处置：保留；前提：SW-001–SW-044 加闸，M-03）',
        _G4 + '本行：`AsyncCleanupHookContext` 只由 `AsyncComputationEngine::cleanup_async_tasks`（TR-014）交给调用方传入的回调 `on_tasks_deleted`：'
        '`src/async_computations/engine.mbt:1265`–`:1272` 在框架的可重试事务里调用 `cleanup_single_task_table_in_tx`，后者在 `:1118`–`:1126` 构造上下文、`:1127` 调用回调；'
        '字段 `storage` 填的是内核持有的 `controller.storage`（`:1119`）。类型是 `pub(all) struct`（`src/async_computations/pkg.generated.mbti:53`），'
        '模块之外也能自己构造，但那要先有一个 `ERStorage`，不增加能力。' + _RULE + _ST_GATE +
        '同一上下文的 `tx` 字段是另一行（HX-002），它带来的原始 SQL 不经这个句柄。所以本字段交出的写由 SW-001–SW-044 的加闸消除，不剩写；'
        '本字段不在任何删除或加闸清单上（设计 D-03 只给写方法加闸，F-7 把它列为句柄的来源之一）。'
        '不归 OOS-03 的理由：P-4 补充结论三把经 (c) 类句柄拿到的 `ERStorage` 的写在本项关闭（逐个写方法加闸），OOS-03 只记下这些句柄在 D-03 之后剩读与建表；'
        '已锁定的 HX-078 归 OOS-03，是因为它另交出内核的 `&DatabaseDriver`（可执行原始 SQL），本字段不带 driver，同一上下文里的事务连接是 HX-002。'
        '前提：SW-001–SW-044 加闸；本行在 M-07 第 (2) 步判为带前提、重新裁定。'
        '定向扫查（M-02 第 4 步）：经这个句柄另可经 HX-118 `ERStorage::blob_store`、HX-119 `ERStorage::ensure_blob_store` 取得大对象存储，其 `put`、`delete` 是汇点 S5（第 1 节 (ix)），`ERStorage` 经调用到达 S5 的方法都已是 SW 行（附录 C），还可经 HX-126 `ERStorage::set_blob_store` 改绑存储（第 1 节 (xii)），设计 D-16 (ii) 已把前两个访问器定为本项关闭、处置加闸（M-03），所以结论不变，前提另含 HX-118、HX-119 加闸，且 HX-126 归本项关闭、处置为删除、改为私有或加闸（契约 1 B (3a)；这三行本步未归类），归类 HX-126 的那一步须复核本行，不一致时随之改判。'),
    'HX-002': ('存储与 driver 直接交出', 'AsyncCleanupHookContext.tx', '范围外并已登记',
        _G4 + '本行：字段 `tx` 填的是 `cleanup_async_tasks`（TR-014）为每张任务表开的框架可重试事务（`src/async_computations/engine.mbt:1265`–`:1272` 交入，'
        '`:1120` 放进上下文），上下文经回调参数 `on_tasks_deleted` 交给调用方的代码（`:1127`）。持有 `&TransactionConn` 就能在内核的事务里执行任意 SQL，不经任何声明。'
        + _RULE + '本任务不关闭回调参数里的事务连接：它属 P-4 (c)，登记为评审账本 OOS-03'
        '（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行：开放扩展 trait 与回调参数里的事务连接，可执行原始 SQL，另立任务）。'
        '与已锁定的 HX-078 同一处置。'),
    'HX-050': ('存储与 driver 直接交出', 'FaultInjectingDriver::inner', '范围外并已登记',
        _G4 + '本行：`src/migration/fault_injector.mbt:473`–`:477` 返回私有字段 `inner`（`:381`）。该字段只在 `FaultInjectingDriver::wrap` 里由调用方给的 driver 赋值（`:394`–`:421`，`:405`）；'
        '类型是含私有字段的 `pub struct`（`:380`–`:383`），只经 `wrap`（HX-051）取得。内核的非测试代码不调用 `wrap`'
        "（`git grep -n -E 'FaultInjectingDriver::wrap\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 只有定义行 `:394`）。"
        '所以本方法交回的总是调用方自己交给 `wrap` 的 driver，不是内核持有的对象。' + _RULE +
        '剩下的是应用自带 driver 上的原始 SQL，归评审账本 OOS-05（`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），即 P-4 补充结论一所定的 P-14 (ii) 残余。'),
    'HX-051': ('存储与 driver 直接交出', 'FaultInjectingDriver::wrap', '范围外并已登记',
        _G4 + '本行：`src/migration/fault_injector.mbt:394`–`:421` 用调用方给的 `inner` driver 与故障注入配置构造包装（`:405`），返回类型写作 `Self`'
        '（第 9 圈卡片 3 的 `Self` 位置核对里它是 9 处之一）。包装的 `DatabaseDriver` 实现（`:538`–`:629`）把查询、执行、开事务等转给 `inner`，'
        '只在配置的位置注入故障。内核的非测试代码不调用本函数（检索同 HX-050）；根门面重导出类型 `FaultInjectingDriver`（`src/facade.mbt:505`）。'
        '交出的包装能做的就是调用方自己的 driver 能做的。' + _RULE +
        '剩下的是应用自带 driver 上的原始 SQL，归评审账本 OOS-05（`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），即 P-4 补充结论一所定的 P-14 (ii) 残余。'),
    'HX-053': ('存储与 driver 直接交出', 'Controller.storage', '本项关闭（处置：改为私有）',
        _G4 + '本行：`src/runtime/controller.mbt:1050` 的公开只读字段，值是 `Controller::new` 按 schema 为本控制器构造的 `ERStorage`（`:1099`）。'
        '在本提交上，它与 `Controller::driver()`（HX-054）组合即可不经声明写基础事实（F-5 的写法，句柄换成内核持有的那一个）。'
        'P-4 (a) 点名本符号；设计 D-03：改为私有字段，另设带 `@kernel.Cap` 参数的访问器，M-03 第 (2) 步。处置是改为私有，由契约 1 B (2) 核对。'
        '它不依赖 SW-001–SW-044 的加闸才成立：字段从模块之外的 `.mbti` 中消失。'),
    'HX-054': ('存储与 driver 直接交出', 'Controller::driver', '本项关闭（处置：加闸）',
        _G4 + '本行：`src/runtime/controller.mbt:1455`–`:1457` 返回控制器的主 driver（`Controller::new` 的参数 `driver`，`:1091`）。经它可以执行原始 SQL、开事务。'
        '拿到一个不是自己构造的 `Controller` 的代码（HX-082 `ManagedRuntime.controller`、HX-083 `MigrationHandlerContext.controller`）经它拿到的不是自己开的 driver（设计 D-05）。'
        'P-4 (a) 点名本符号；设计 D-03：加 `@kernel.Cap` 参数，M-03 第 (2) 步；内核内的调用方铸造能力。'),
    'HX-055': ('存储与 driver 直接交出', 'Controller::read_replica_driver', '本项关闭（处置：加闸）',
        _G4 + '本行：`src/runtime/controller.mbt:1145`–`:1149` 返回控制器持有的只读副本 driver；它来自 `Controller::new` 的参数 `read_replica_driver`（`:1095`）'
        '或 `Controller::set_read_replica_driver`（`:1136`–`:1141`），内核只在只读查询的路由里用它（`:3849` 起）。经它可以执行原始 SQL，副本 driver 也可以就是主库的 driver。'
        '与 HX-054 同形：拿到一个不是自己构造的 `Controller` 的代码经它拿到的不是自己开的 driver（设计 D-05），所以不归 OOS-05。'
        '设计 D-15（主 agent 依 P-15 代定，回答本步工作者的问题）：与 `driver()` 同样关闭，M-03 加 `@kernel.Cap` 参数，与 D-03 的 `driver()` 在同一步。'),
    'HX-080': ('存储与 driver 直接交出', 'ERStorage::new', '本项关闭（处置：保留；前提：SW-001–SW-044 加闸，M-03）',
        _G4 + '本行：`src/storage/er_storage.mbt:24`–`:55` 按调用方给的 schema 与方言新建句柄（`:44`–`:54`），句柄不持有 driver（(viii)-4 (b)）。'
        '在本提交上，配合调用方自己的 driver 与 `with_transaction` 即可不经 `Controller` 写基础事实（F-5）。设计 D-03 保留本符号、不加闸。'
        + _RULE + _ST_GATE + '调用方 driver 上的原始 SQL 不经这个句柄（OOS-05）。所以本行交出的写由 SW-001–SW-044 的加闸消除，不剩写。'
        '前提：SW-001–SW-044 加闸；本行在 M-07 第 (2) 步判为带前提、重新裁定。'
        '定向扫查（M-02 第 4 步）：经这个句柄另可经 HX-118 `ERStorage::blob_store`、HX-119 `ERStorage::ensure_blob_store` 取得大对象存储，其 `put`、`delete` 是汇点 S5（第 1 节 (ix)），`ERStorage` 经调用到达 S5 的方法都已是 SW 行（附录 C），还可经 HX-126 `ERStorage::set_blob_store` 改绑存储（第 1 节 (xii)），设计 D-16 (ii) 已把前两个访问器定为本项关闭、处置加闸（M-03），所以结论不变，前提另含 HX-118、HX-119 加闸，且 HX-126 归本项关闭、处置为删除、改为私有或加闸（契约 1 B (3a)；这三行本步未归类），归类 HX-126 的那一步须复核本行，不一致时随之改判。'),
    'HX-081': ('存储与 driver 直接交出', 'ERStorage::with_blob_store', '本项关闭（处置：保留；前提：SW-001–SW-044 加闸，M-03）',
        _G4 + '本行：`src/storage/er_storage.mbt:59`–`:73` 的方法体只有一次 `ERStorage::new(...)` 调用（`:66`），多绑定一个调用方给的大对象存储；'
        '句柄不持有 driver（(viii)-4 (b)）。在本提交上它与 HX-080 一样能配合调用方自己的 driver 写基础事实（F-5）。设计 D-03 保留本符号、不加闸。'
        + _RULE + _ST_GATE + '调用方 driver 上的原始 SQL 不经这个句柄（OOS-05）。所以本行交出的写由 SW-001–SW-044 的加闸消除，不剩写。'
        '前提：SW-001–SW-044 加闸；本行在 M-07 第 (2) 步判为带前提、重新裁定。'
        '定向扫查（M-02 第 4 步）：经这个句柄另可经 HX-118 `ERStorage::blob_store`、HX-119 `ERStorage::ensure_blob_store` 取得大对象存储，其 `put`、`delete` 是汇点 S5（第 1 节 (ix)），`ERStorage` 经调用到达 S5 的方法都已是 SW 行（附录 C），还可经 HX-126 `ERStorage::set_blob_store` 改绑存储（第 1 节 (xii)），设计 D-16 (ii) 已把前两个访问器定为本项关闭、处置加闸（M-03），所以结论不变，前提另含 HX-118、HX-119 加闸，且 HX-126 归本项关闭、处置为删除、改为私有或加闸（契约 1 B (3a)；这三行本步未归类），归类 HX-126 的那一步须复核本行，不一致时随之改判。'),
})


# ================================================================ M-02 step 5
GROUPS += [
    ('M-02 第 5 步', '大对象存储访问器',
     '1 节 (viii)-5 的 (a)(b)',
     'HX-120 `InMemoryBlobStore::new`（`src/storage/pkg.generated.mbti:455`）：同样交出存储，但它是没有接收者的构造函数，返回新建的存储，不是某个内核对象持有的那一个，不在 (a) 的输出里；'
     'HX-081 `ERStorage::with_blob_store`：签名里有存储，但它接收调用方的存储、交出的是 `ERStorage`',
    4),
    ('M-02 第 5 步', '改绑',
     '1 节 (viii)-6 的 (a)(b)',
     'TR-015、TR-035（两个引擎的 `on_setup`）：所在声明是改绑点（附录 E），但它们是 3.1 的行，自身经汇点追踪到达写汇点，归类还要裁定它们自己的写，不在 (a) 的输出里；'
     'HX-119 `ERStorage::ensure_blob_store`：对同一字段 `blob_store` 赋值（`src/storage/blob_store.mbt:479`），但只在未绑定时赋值，附录 E 判为不是改绑点',
    4),
]

_G5 = '满足 1 节 (viii)-5 的共用条件。'
_KERNEL_ERS = ('内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079'
               '（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，'
               '去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）')
_G6 = '满足 1 节 (viii)-6 的共用条件。'
_BLOB_WRITE = ('经它拿到的存储上，`put` 写入载荷、`delete` 删去载荷，都是汇点 S5（第 1 节 (ix)），不经声明、不发事件、不在事务里；'
               '复评 c10 实测经 HX-116 拿到内核自建的存储后 `delete` 删去了一条基础事实的载荷，行里的描述符不变'
               '（`evidence/cycle-11/review-c10/verification.txt` 第 6 节）。按设计 D-16 (i)，载荷是 `ExternalBlobRef` 列的值的一部分，改动或删除载荷就是写基础事实；'
               '写哪条载荷由调用方选定，按 P-1 口径 (a) 不透明。')
_BLOB_TAIL = ('设计 D-16 (ii) 点名本符号：经内核对象交出可改动载荷的存储，归本项关闭，处置加闸，与存储一侧同在 M-03；'
              '模块之外读取载荷的途径由 D-16 (iii) 的只读入口提供（M-03 定签名，先交红测试）。'
              '应用自己构造并传入的存储实例应用手里本来就有引用，归 OOS-12（D-16 (iv)，`docs/write-surface-closure/write-surface-closure-review.md` 第 36 行），'
              '不影响本行：本行交出的是内核对象持有的那一个，调用者不必是它的构造者。')
_BLOB_LOSS = ('内核自己不解引用描述符，载荷只在绑定的存储里。换掉之后，行里既有的描述符经内核（HX-116、HX-118、HX-119，以及 D-16 (iii) 将设的只读入口）解析不到载荷，'
              '此后新写入的载荷进新存储。复评 c10 续答实测：经 HX-125 以 `None` 改绑之后，内核的存储解析同一描述符由 true 变为 false，行里的列不变'
              '（`evidence/cycle-12/review-c10-reply/verification.txt` 第 2 节）。按设计 D-16 (i)、(v)，载荷是列值的一部分，这是对基础事实值的改动，'
              '被改动的是调用时全部 `ExternalBlobRef` 列的既有载荷，不由任何交互、事件源或计算绑定声明，按 P-1 口径 (a) 不透明。')

ROWS.update({
    # ---------------------------------------------------------------- blob store accessors
    'HX-116': ('大对象存储访问器', 'Controller::blob_store', '本项关闭（处置：加闸）',
        _G5 + '本行：`src/runtime/controller.mbt:1171`–`:1175` 只有一句 `self.storage.blob_store()`（`:1174`），即 HX-118 作用在控制器自己的 `ERStorage`（`:1099` 构造）上，'
        '返回内核持有的存储：构造时调用方给的，或 schema 声明了 `ExternalBlobRef` 而调用方没给时内核新建的 `InMemoryBlobStore`（`src/storage/er_storage.mbt:35`–`:43`）。'
        '它在 HX-118 之上多给的：不必先取得 `ERStorage` 句柄，任何持有 `Controller` 的代码都能调用，包括拿到不是自己构造的 `Controller` 的迁移处理器与受管运行时的使用者'
        '（HX-082、HX-083，设计 D-05）。' + _BLOB_WRITE +
        "非测试调用方 0（`git grep -n -E 'Controller::blob_store|\\.blob_store\\(\\)' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行："
        '本方法的定义行 `:1171`、方法体 `:1174` 对 HX-118 的调用与 `src/runtime/compliance.mbt:1279`，后两处的接收者都是 `ERStorage`）。' + _BLOB_TAIL),
    'HX-118': ('大对象存储访问器', 'ERStorage::blob_store', '本项关闭（处置：加闸）',
        _G5 + '本行：`src/storage/er_storage.mbt:94`–`:96` 返回私有字段 `blob_store`（`:14`），即本 `ERStorage` 绑定的存储，未绑定时为 `None`。'
        '对内核持有的 `ERStorage` 它交出内核持有的存储。' + _KERNEL_ERS + '。'
        + _BLOB_WRITE +
        "不能改为私有：`runtime` 包跨包调用它（`git grep -n -E 'Controller::blob_store|\\.blob_store\\(\\)' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行："
        '`src/runtime/compliance.mbt:1279` 在 `Controller::reclaim_committed_external_blobs` 里提交之后回收载荷，`src/runtime/controller.mbt:1174` 是 HX-116 的方法体，'
        '另一行是 HX-116 的定义行）；加闸后内核内的调用方铸造能力。' + _BLOB_TAIL),
    'HX-119': ('大对象存储访问器', 'ERStorage::ensure_blob_store', '本项关闭（处置：加闸）',
        _G5 + '本行：`src/storage/blob_store.mbt:474`–`:484` 返回已绑定的存储；未绑定时新建一个 `InMemoryBlobStore`、绑定（`:479`）并返回。'
        '`:479` 只在未绑定时赋值，不换掉已绑定的存储，不是改绑点（附录 E，契约 1「改绑」）。返回值不是 `Option`：对内核持有的 `ERStorage` 它总是交出内核持有的存储，'
        '与 HX-118 交出同一个对象，未绑定时先替内核补建。' + _BLOB_WRITE +
        "不能改为私有：`runtime` 包跨包调用它（`git grep -n -E 'ensure_blob_store\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 6 行："
        '定义行 `:474`；`src/storage/blob_store.mbt:529`、`:552` 在 `ERStorage::offload_external_blob_fields` 里；'
        '`src/runtime/controller.mbt:2863`、`:2875`、`:2887` 在 `Controller::serialize_interaction_payload_json`（`:2793` 起）里把超限的交互载荷写进存储，这几处的 `put` 是汇点 S5）；'
        '加闸后内核内的调用方铸造能力。' + _BLOB_TAIL),
    # ---------------------------------------------------------------- rebinding
    'HX-124': ('改绑', 'Controller::set_read_replica_driver', '范围外并已登记',
        _G6 + '本行：`src/runtime/controller.mbt:1136`–`:1141` 把私有字段 `read_replica_driver`（`:1054`）换成调用方给的 driver 或 `None`（改绑点 `:1140`，附录 E）。'
        '按契约 1「改绑」看被换掉的句柄内核此后用来做什么。'
        "`git grep -n -E 'read_replica_driver' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 13 行："
        '`src/facade.mbt:651`、`:662` 是 `new_managed_controller` 的参数与转交；`src/runtime/controller.mbt:1054` 字段声明，`:1088`、`:3792` 文档注释，'
        '`:1095`、`:1112` 是 `Controller::new` 的参数与初始化，`:1136`、`:1140` 本方法的声明与赋值，`:1145`、`:1148` 访问器 HX-055 的声明与方法体（D-15 加闸），'
        '`:3850` 读取，`:3854` 报错文本。所以字段在构造与本方法之外只在 `:3850` 被读。`:3848`–`:3865`：计划为 `ExecutionMode::ReadOnlyQuery` 且 `route_to_read_replica` 时，'
        '把它包成 `ReadExecutor::Driver(target_driver)` 交给 `Controller::execute_readonly_get_dispatch`（`:2998` 起）。'
        '`ReadExecutor` 是 `priv enum`（`src/runtime/read_query.mbt:5`），它的各方法在 `Driver` 分支只调用 `ERStorage` 的读方法'
        '（`find`、`find_one`、`find_relations`、`get_global_value`、`count`、`aggregate`、`find_page`、`hydrate_equi_joins`，`read_query.mbt:23`–`:288`）；'
        "持有它的字段都不公开（`git grep -n -E 'reader : ReadExecutor' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 6 行，3 个 `priv` 字段与 3 个函数参数）。"
        "内核只经它读，由两条命令得出：`grep -c -E 'execute_readonly_get_dispatch|execute_get_query|ReadExecutor'` 在 `$D/all-edges2.tsv`、`$D/s5-edges.tsv`、`$D/storage-edges.tsv`、`$D/rebind-edges.tsv` 上各为 0，"
        "即这些声明不在任何写汇点的引用闭包里；`grep -c 'src/runtime/read_query.mbt'` 在 `$D/sites-s12.tsv`、`$D/sites-s3.tsv`、`$D/sites-s4.tsv`、`$D/sites-s5.tsv` 上各为 0，即该文件没有汇点调用点。"
        '换上的 driver 由调用方给；替换它改变的是只读查询读到哪里，不改任何存储对象，也不改任何写集。'
        '设计 D-17 (ii)（主 agent 依 P-15 代定，回答本步工作者的问题）：不属于本项的写面，登记为评审账本 OOS-13'
        '（`docs/write-surface-closure/write-surface-closure-review.md` 第 37 行），本项不改动它；与 OOS-09、OOS-11 同族（内核对象构造之后仍可变）。'),
    'HX-125': ('改绑', 'Controller::set_blob_store', '本项关闭（处置：删除）',
        _G6 + '本行：`src/runtime/controller.mbt:1162`–`:1167` 只有一句 `self.storage.set_blob_store(blob_store)`（`:1166`），即对控制器自己的 `ERStorage`（`:1099` 构造）调用 HX-126，'
        '把内核持有的存储换成调用方给的存储，或以 `None` 换成内核新建的空存储。它在 HX-126 之上多给的：不必先取得 `ERStorage` 句柄，任何持有 `Controller` 的代码都能调用，'
        '包括拿到不是自己构造的 `Controller` 的迁移处理器与受管运行时的使用者（HX-082、HX-083，设计 D-05）。' + _BLOB_LOSS +
        "调用方：非测试 0（`git grep -n -E 'set_blob_store\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行，即两个定义行与本方法体 `:1166`）；"
        "测试与可执行文档 0（`git grep -n -E 'set_blob_store\\(' HEAD -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'` → 0 行）。"
        '处置：设计 D-17 (i) 删除，大对象存储只在构造时绑定，经 `Controller::new(blob_store~)`（`src/runtime/pkg.generated.mbti:398`）与 `new_managed_controller(blob_store~)`'
        '（`src/pkg.generated.mbti:148`）；与 D-16 的三个访问器同在 M-03。REQ-02：转发随被转发者 HX-126 一并删除。删除型处置，由契约 1 B (2) 核对。'),
    'HX-126': ('改绑', 'ERStorage::set_blob_store', '本项关闭（处置：删除）',
        _G6 + '本行：`src/storage/er_storage.mbt:77`–`:90` 把私有字段 `blob_store`（`:14`）换成调用方给的存储；参数为 `None` 且 schema 声明了 `ExternalBlobRef` 时换成内核新建的空 `InMemoryBlobStore`（`:85`）。'
        '这两种情形都换掉已绑定的存储（改绑点 `:81`，附录 E）。第三种：参数为 `None` 而 schema 没有声明 `ExternalBlobRef` 时解绑为 `None`（`:87`）；'
        '判定函数 `schema_declares_external_blob_ref`（`src/storage/blob_store.mbt:426`–`:439`）查实体列与交互载荷两处的声明，此时两处都没有，'
        '内核写进存储的两处（附录 A.3：`ERStorage::offload_external_blob_fields` 与 `Controller::serialize_interaction_payload_json`）都只对声明了 `ExternalBlobRef` 的列或载荷项写，'
        '所以这时存储里没有内核写进的载荷，解绑不使内核写过的载荷失去解析；本行的归类由前两种情形决定。'
        '拿到内核持有的 `ERStorage` 的代码都能调用它，' + _KERNEL_ERS + '。' + _BLOB_LOSS +
        "调用方：非测试只有 HX-125（`src/runtime/controller.mbt:1166`；`git grep -n -E 'set_blob_store\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行，另两行是定义行）；"
        "测试与可执行文档 0（`git grep -n -E 'set_blob_store\\(' HEAD -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'` → 0 行）。"
        '处置：设计 D-17 (i) 删除，大对象存储只在构造时绑定，经 `ERStorage::new(blob_store~)`（`src/storage/pkg.generated.mbti:292`）与 `ERStorage::with_blob_store`（`:307`）；'
        '与 D-16 的三个访问器同在 M-03。不改为私有、不加闸：内核里除 HX-125 外没有调用方，留下它只会在内核里保留一个改绑能力（D-17 (i)）。删除型处置，由契约 1 B (2) 核对。'),
})

# Re-check of the rows conditionally locked on HX-126 (M-02 step 4, population.md 1 (xi)-2): condition met.
_RECHECK_OLD = '，归类 HX-126 的那一步须复核本行，不一致时随之改判。'
_RECHECK_NEW = ('。复核（M-02 第 5 步）：HX-118、HX-119 归本项关闭、处置加闸（设计 D-16 (ii)），HX-126 归本项关闭、处置删除（设计 D-17 (i)），都在 M-03；'
                '条件满足，结论不变，条件锁定解除。')
for _rid in ('HX-001', 'HX-080', 'HX-081'):
    _g, _s, _c, _b = ROWS[_rid]
    assert _b.count(_RECHECK_OLD) == 1, _rid
    ROWS[_rid] = (_g, _s, _c, _b.replace(_RECHECK_OLD, _RECHECK_NEW))

# ================================================================ M-02 step 6
GROUPS += [
    ('M-02 第 6 步', '存储写方法',
     '1 节 (viii)-7 的 (a)(b)(c)',
     'SN-002 `ERStorage::find_in_tx`：`ERStorage` 的公开方法，经 `.execute(` 发一条语句（`src/storage/er_storage.mbt:2534`），但那是会话设置，它在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里，(a) 的输出里没有它；'
     'HX-118 `ERStorage::blob_store`：`ERStorage` 的公开方法、在人口里，但不到达 storage 包内任何 DML 调用点，(a) 的输出里没有它',
    1),
    ('M-02 第 6 步', 'storage 非 DML',
     '1 节 (viii)-8 的 (a)(b)',
     'SW-036 `ERStorage::update_in_tx`：同样在 (vi)-5 的闭包里（`$D/storage-nondml-edges.tsv`，它经 `find_in_tx` 读旧记录），但同时在 (vi)-4 的闭包里，不在 (a) 的差集里，归存储写方法一组',
    8),
]

_SW = ('3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；'
       '整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。')
_SW_TAIL_T = ('storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。'
            '接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；' + _KERNEL_ERS + '。'
            + '{opaque}'
            '处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。'
            '已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。')
_SW_TAIL = _SW_TAIL_T.replace('{opaque}', '写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。')
_SW_TAIL_IDEM = _SW_TAIL_T.replace('{opaque}', '本方法写的是固定的框架表 `_DispatchIdempotency_`，调用方选的是其中的行键与内容；'
                                   '归类不靠 P-1 的不透明论断，而靠设计 D-03 与任务文件 P-4 的立项期补充结论三（`docs/write-surface-closure/write-surface-closure-task.md` 第 499 行）：`ERStorage` 的写方法逐个做到模块之外不可调用，名单按 (vi)-4 机械派生、整组加闸，不逐个做语义裁定。')
_SN = '满足 1 节 (viii)-8 的共用条件：在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里，所以不到达 storage 包内任何 DML 调用点。'
_SN_READ = ('「除这条设置语句外只读」：附录 A.2 把这六个方法闭包里的 `query` 调用点判为读（`src/storage/er_storage.mbt:2522`、`:5137`，`src/storage/rich_queries.mbt:1610`、`:1667`），'
            "`grep -cE $'\\tERStorage::(find|find_in_tx|find_one|find_one_in_tx|find_page|find_page_in_tx|find_with_query_fn|find_page_with_query_fn|setup)\\t' $D/storage-edges.tsv` → 0，"
            '即这些声明都不在 (vi)-4 的闭包里；它们也不在 S5 闭包里（附录 C 没有 SN 行）。')
_SN_TEXT = ('「设置语句的文本不可由调用方控制」：两处 `tx.execute(hnsw_iterative_scan_sql(mode), [])`（`src/storage/er_storage.mbt:2534`、`src/storage/rich_queries.mbt:1621`）不带参数；'
            '`hnsw_iterative_scan_sql` 是包内私有函数（`src/storage/sql_compiler.mbt:3076`–`:3084`），只按 `mode` 返回三条固定的 `SET LOCAL hnsw.iterative_scan = …` 文本之一，'
            "`git grep -n 'hnsw_iterative_scan_sql' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行（定义与这两处调用）；"
            '`mode` 的类型 `HnswIterativeScan` 是三个无载荷变体的 `pub(all) enum`（`src/storage/pkg.generated.mbti:414`）。`SET LOCAL` 只在当前事务内生效。')
_SN_OOS = ('按设计 D-18（主 agent 依 P-15 代定，回答本步工作者的问题）：读方法里的事务级会话设置不属于本项的写面，'
           '登记为评审账本 OOS-14（`docs/write-surface-closure/write-surface-closure-review.md` 第 42 行），本项不改动本方法；与 D-03「读方法不加闸」一致。')

ROWS.update({
    # ---------------------------------------------------------------- storage write methods (D-03, mechanical)
    'SW-001': ('存储写方法', 'ERStorage::atomic_compare_and_set', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:235`，写入对象由调用方的参数给出（原子目标 `AtomicTarget`（记录字段或全局键）、期望值与新值），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_compare_and_set_in_tx`（`src/storage/atomic.mbt:441`；DML 调用点 `src/storage/atomic.mbt:506`、`src/storage/atomic.mbt:555`、`src/storage/atomic.mbt:620`、`src/storage/atomic.mbt:667`）。' + _SW_TAIL),
    'SW-002': ('存储写方法', 'ERStorage::atomic_compare_and_set_global', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:236`，写入对象由调用方的参数给出（全局键（`String`）、期望值与新值），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_compare_and_set_in_tx`（`src/storage/atomic.mbt:441`；DML 调用点 `src/storage/atomic.mbt:506`、`src/storage/atomic.mbt:555`、`src/storage/atomic.mbt:620`、`src/storage/atomic.mbt:667`）。' + _SW_TAIL),
    'SW-003': ('存储写方法', 'ERStorage::atomic_compare_and_set_global_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:237`，写入对象由调用方的参数给出（全局键（`String`）、期望值与新值），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_compare_and_set_in_tx`（`src/storage/atomic.mbt:441`；DML 调用点 `src/storage/atomic.mbt:506`、`src/storage/atomic.mbt:555`、`src/storage/atomic.mbt:620`、`src/storage/atomic.mbt:667`）。' + _SW_TAIL),
    'SW-004': ('存储写方法', 'ERStorage::atomic_compare_and_set_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:238`，写入对象由调用方的参数给出（原子目标 `AtomicTarget`（记录字段或全局键）、期望值与新值），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::atomic_compare_and_set_in_tx`（`src/storage/atomic.mbt:441`；DML 调用点 `src/storage/atomic.mbt:506`、`src/storage/atomic.mbt:555`、`src/storage/atomic.mbt:620`、`src/storage/atomic.mbt:667`）。' + _SW_TAIL),
    'SW-005': ('存储写方法', 'ERStorage::atomic_delta', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:239`，写入对象由调用方的参数给出（实体名、`MatchExp` 与各列的增量），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_delta_in_tx`（`src/storage/concurrency_primitives.mbt:1619`；DML 调用点 `src/storage/concurrency_primitives.mbt:1725`、`src/storage/concurrency_primitives.mbt:1840`）。' + _SW_TAIL),
    'SW-006': ('存储写方法', 'ERStorage::atomic_delta_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:240`，写入对象由调用方的参数给出（实体名、`MatchExp` 与各列的增量），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::atomic_delta_in_tx`（`src/storage/concurrency_primitives.mbt:1619`；DML 调用点 `src/storage/concurrency_primitives.mbt:1725`、`src/storage/concurrency_primitives.mbt:1840`）。' + _SW_TAIL),
    'SW-007': ('存储写方法', 'ERStorage::atomic_increment', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:241`，写入对象由调用方的参数给出（原子目标 `AtomicTarget`（记录字段或全局键）与增量），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_increment_in_tx`（`src/storage/atomic.mbt:144`；DML 调用点 `src/storage/atomic.mbt:272`、`src/storage/atomic.mbt:343`、`src/storage/atomic.mbt:228`、`src/storage/atomic.mbt:303`、`src/storage/atomic.mbt:383`）。' + _SW_TAIL),
    'SW-008': ('存储写方法', 'ERStorage::atomic_increment_global', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:242`，写入对象由调用方的参数给出（全局键（`String`）与增量），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_increment_in_tx`（`src/storage/atomic.mbt:144`；DML 调用点 `src/storage/atomic.mbt:272`、`src/storage/atomic.mbt:343`、`src/storage/atomic.mbt:228`、`src/storage/atomic.mbt:303`、`src/storage/atomic.mbt:383`）。' + _SW_TAIL),
    'SW-009': ('存储写方法', 'ERStorage::atomic_increment_global_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:243`，写入对象由调用方的参数给出（全局键（`String`）与增量），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_increment_in_tx`（`src/storage/atomic.mbt:144`；DML 调用点 `src/storage/atomic.mbt:272`、`src/storage/atomic.mbt:343`、`src/storage/atomic.mbt:228`、`src/storage/atomic.mbt:303`、`src/storage/atomic.mbt:383`）。' + _SW_TAIL),
    'SW-010': ('存储写方法', 'ERStorage::atomic_increment_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:244`，写入对象由调用方的参数给出（原子目标 `AtomicTarget`（记录字段或全局键）与增量），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::atomic_increment_in_tx`（`src/storage/atomic.mbt:144`；DML 调用点 `src/storage/atomic.mbt:272`、`src/storage/atomic.mbt:343`、`src/storage/atomic.mbt:228`、`src/storage/atomic.mbt:303`、`src/storage/atomic.mbt:383`）。' + _SW_TAIL),
    'SW-011': ('存储写方法', 'ERStorage::claim_dispatch_idempotency_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:246`，写入对象由调用方的参数给出（作用域命名空间、幂等键与时间戳；写的是框架表 `_DispatchIdempotency_`（`src/storage/idempotency.mbt:4`）），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::claim_dispatch_idempotency_in_tx`（`src/storage/idempotency.mbt:221`；DML 调用点 `src/storage/idempotency.mbt:263`）。' + _SW_TAIL_IDEM),
    'SW-012': ('存储写方法', 'ERStorage::compare_and_set_record', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:247`，写入对象由调用方的参数给出（实体名、记录 id、补丁与期望的状态、版本或围栏），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::compare_and_set_record_in_tx_inner`（`src/storage/concurrency_primitives.mbt:113`；DML 调用点 `src/storage/concurrency_primitives.mbt:247`、`src/storage/concurrency_primitives.mbt:387`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-013': ('存储写方法', 'ERStorage::compare_and_set_record_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:248`，写入对象由调用方的参数给出（实体名、记录 id、补丁与期望的状态、版本或围栏），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::compare_and_set_record_in_tx_inner`（`src/storage/concurrency_primitives.mbt:113`；DML 调用点 `src/storage/concurrency_primitives.mbt:247`、`src/storage/concurrency_primitives.mbt:387`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-014': ('存储写方法', 'ERStorage::compare_and_set_relation', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:249`，写入对象由调用方的参数给出（关系名、连接 id、补丁与期望的状态、版本或围栏），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::compare_and_set_relation_in_tx_inner`（`src/storage/concurrency_primitives.mbt:523`；DML 调用点 `src/storage/concurrency_primitives.mbt:698`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-015': ('存储写方法', 'ERStorage::compare_and_set_relation_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:250`，写入对象由调用方的参数给出（关系名、连接 id、补丁与期望的状态、版本或围栏），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::compare_and_set_relation_in_tx_inner`（`src/storage/concurrency_primitives.mbt:523`；DML 调用点 `src/storage/concurrency_primitives.mbt:698`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-016': ('存储写方法', 'ERStorage::create', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:254`，写入对象由调用方的参数给出（实体名与记录数据），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-017': ('存储写方法', 'ERStorage::create_batch', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:255`，写入对象由调用方的参数给出（实体名与多行记录数据），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_batch_in_tx_with_ledger`（`src/storage/er_storage.mbt:1005`；DML 调用点 `src/storage/er_storage.mbt:1274`）、`ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-018': ('存储写方法', 'ERStorage::create_batch_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:256`，写入对象由调用方的参数给出（实体名与多行记录数据），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_batch_in_tx_with_ledger`（`src/storage/er_storage.mbt:1005`；DML 调用点 `src/storage/er_storage.mbt:1274`）、`ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-019': ('存储写方法', 'ERStorage::create_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:257`，写入对象由调用方的参数给出（实体名与记录数据），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-020': ('存储写方法', 'ERStorage::create_relation', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:258`，写入对象由调用方的参数给出（关系名、源 id、目标 id 与关系属性），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-021': ('存储写方法', 'ERStorage::create_relation_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:259`，写入对象由调用方的参数给出（关系名、源 id、目标 id 与关系属性），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-022': ('存储写方法', 'ERStorage::create_with_relations', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:260`，写入对象由调用方的参数给出（实体名与 `WriteWithRelations`（记录数据连同关联的建立与解除）），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）、`ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-023': ('存储写方法', 'ERStorage::create_with_relations_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:261`，写入对象由调用方的参数给出（实体名与 `WriteWithRelations`（记录数据连同关联的建立与解除）），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）、`ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-024': ('存储写方法', 'ERStorage::delete', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:262`，写入对象由调用方的参数给出（实体名与 `MatchExp`），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::delete_in_tx_with_ledger`（`src/storage/er_storage.mbt:3231`；DML 调用点 `src/storage/er_storage.mbt:3720`、`src/storage/er_storage.mbt:3884`、`src/storage/er_storage.mbt:4005`、`src/storage/er_storage.mbt:4026`、`src/storage/er_storage.mbt:3966`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-025': ('存储写方法', 'ERStorage::delete_beyond_cap_window_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:263`，写入对象由调用方的参数给出（实体名、分区列、保留条数与排序列；删除该实体中窗口之外的行（`src/storage/rich_queries.mbt:1775`–`:1784`）），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::delete_beyond_cap_window_in_tx`（`src/storage/rich_queries.mbt:1760`；DML 调用点 `src/storage/rich_queries.mbt:1784`）。' + _SW_TAIL),
    'SW-026': ('存储写方法', 'ERStorage::delete_dispatch_idempotency_entries_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:264`，写入对象由调用方的参数给出（（命名空间, 键）数组；删的是框架表 `_DispatchIdempotency_`（`src/storage/idempotency.mbt:4`）的行），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::delete_dispatch_idempotency_entries_in_tx`（`src/storage/idempotency.mbt:494`；DML 调用点 `src/storage/idempotency.mbt:532`）。' + _SW_TAIL_IDEM),
    'SW-027': ('存储写方法', 'ERStorage::delete_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:265`，写入对象由调用方的参数给出（实体名与 `MatchExp`），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::delete_in_tx_with_ledger`（`src/storage/er_storage.mbt:3231`；DML 调用点 `src/storage/er_storage.mbt:3720`、`src/storage/er_storage.mbt:3884`、`src/storage/er_storage.mbt:4005`、`src/storage/er_storage.mbt:4026`、`src/storage/er_storage.mbt:3966`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-028': ('存储写方法', 'ERStorage::delete_relation', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:266`，写入对象由调用方的参数给出（关系名、源 id 与目标 id），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-029': ('存储写方法', 'ERStorage::delete_relation_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:267`，写入对象由调用方的参数给出（关系名、源 id 与目标 id），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-030': ('存储写方法', 'ERStorage::ensure_record_by_key_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:269`，写入对象由调用方的参数给出（实体名、自然键列与记录数据（按键找不到时插入）），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::ensure_record_by_key_in_tx_inner`（`src/storage/concurrency_primitives.mbt:1193`；DML 调用点 `src/storage/concurrency_primitives.mbt:1405`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-031': ('存储写方法', 'ERStorage::finish_dispatch_idempotency_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:285`，写入对象由调用方的参数给出（作用域命名空间、幂等键、结果与上下文；写的是框架表 `_DispatchIdempotency_`（`src/storage/idempotency.mbt:4`）），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::finish_dispatch_idempotency_in_tx`（`src/storage/idempotency.mbt:335`；DML 调用点 `src/storage/idempotency.mbt:386`）。' + _SW_TAIL_IDEM),
    'SW-032': ('存储写方法', 'ERStorage::lock_global_key_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:291`，写入对象由调用方的参数给出（全局键（`String`）；PostgreSQL 上先发 `INSERT … ON CONFLICT DO NOTHING` 写占位行（`src/storage/global_state.mbt:286`）再加锁读取），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::lock_global_key_in_tx`（`src/storage/global_state.mbt:277`；DML 调用点 `src/storage/global_state.mbt:286`）。' + _SW_TAIL),
    'SW-033': ('存储写方法', 'ERStorage::set_global_value', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:294`，写入对象由调用方的参数给出（全局键与值，upsert `_RealDictionary_`），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::set_global_value`（`src/storage/global_state.mbt:358`；DML 调用点 `src/storage/global_state.mbt:366`）。' + _SW_TAIL),
    'SW-034': ('存储写方法', 'ERStorage::set_global_value_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:295`，写入对象由调用方的参数给出（全局键与值，upsert `_RealDictionary_`），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::set_global_value_in_tx`（`src/storage/global_state.mbt:343`；DML 调用点 `src/storage/global_state.mbt:351`）。' + _SW_TAIL),
    'SW-035': ('存储写方法', 'ERStorage::update', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:297`，写入对象由调用方的参数给出（实体名、`MatchExp` 与补丁），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-036': ('存储写方法', 'ERStorage::update_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:298`，写入对象由调用方的参数给出（实体名、`MatchExp` 与补丁），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-037': ('存储写方法', 'ERStorage::update_relation', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:299`，写入对象由调用方的参数给出（关系名、`MatchExp` 与补丁），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-038': ('存储写方法', 'ERStorage::update_relation_by_id', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:300`，写入对象由调用方的参数给出（关系名、连接 id 与补丁），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-039': ('存储写方法', 'ERStorage::update_relation_by_id_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:301`，写入对象由调用方的参数给出（关系名、连接 id 与补丁），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-040': ('存储写方法', 'ERStorage::update_relation_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:302`，写入对象由调用方的参数给出（关系名、`MatchExp` 与补丁），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-041': ('存储写方法', 'ERStorage::update_with_relations', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:303`，写入对象由调用方的参数给出（实体名、`MatchExp` 与 `WriteWithRelations`），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）、`ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）、`ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-042': ('存储写方法', 'ERStorage::update_with_relations_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:304`，写入对象由调用方的参数给出（实体名、`MatchExp` 与 `WriteWithRelations`），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）、`ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）、`ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-043': ('存储写方法', 'ERStorage::upsert_by_key', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:305`，写入对象由调用方的参数给出（实体名、自然键列与记录数据），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）、`ERStorage::upsert_by_key_in_tx_inner`（`src/storage/concurrency_primitives.mbt:833`；DML 调用点 `src/storage/concurrency_primitives.mbt:1060`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),
    'SW-044': ('存储写方法', 'ERStorage::upsert_by_key_in_tx', '本项关闭（处置：加闸）',
        _SW + '本行：`src/storage/pkg.generated.mbti:306`，写入对象由调用方的参数给出（实体名、自然键列与记录数据），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）、`ERStorage::upsert_by_key_in_tx_inner`（`src/storage/concurrency_primitives.mbt:833`；DML 调用点 `src/storage/concurrency_primitives.mbt:1060`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。' + _SW_TAIL),

    # ---------------------------------------------------------------- storage methods reaching only non-DML statements
    'SN-001': ('storage 非 DML', 'ERStorage::find', '范围外并已登记',
        _SN + '本行：`src/storage/er_storage.mbt:5108`–`:5146`。PostgreSQL 上且调用方给了 `iterative_scan` 时，在调用方给的 driver 上经 `@driver.with_transaction` 自开一个事务（`:5121`），'
        '在其中调用 SN-002；会话设置语句由 SN-002 发出，随这个自开事务结束而失效。其余情形经 `find_with_query_fn` 在 driver 上只读查询（`:5135`–`:5144`，`driver.query` 在 `:5137`）。'
        '它在 SN-002 之上多做的只是代调用方开、关这个短事务，事务里没有别的语句。' + _SN_READ + _SN_TEXT + _SN_OOS),
    'SN-002': ('storage 非 DML', 'ERStorage::find_in_tx', '范围外并已登记',
        _SN + '本行：`src/storage/er_storage.mbt:2508`–`:2541`，在调用方给的事务上调用 `find_with_query_fn`（`:2362` 起），查询经 `tx.query`（`:2522`）。'
        '只在方言为 PostgreSQL 且调用方给了 `iterative_scan` 时，把一个 `before_query` 闭包交给它，闭包在查询之前发会话设置语句（`:2531`–`:2539`）。'
        '`lock_mode` 与 `for_update` 只给 `SELECT` 加行锁，锁随事务释放，不改行数据。' + _SN_READ + _SN_TEXT + _SN_OOS),
    'SN-003': ('storage 非 DML', 'ERStorage::find_one', '范围外并已登记',
        _SN + '本行：`src/storage/er_storage.mbt:5150`–`:5175` 只调用一次 SN-001（`limit=Some(1)`），取第一行或 `None`；'
        '会话设置语句只经 SN-001 → SN-002 发出，本方法自身没有别的语句。' + _SN_READ + _SN_TEXT + _SN_OOS),
    'SN-004': ('storage 非 DML', 'ERStorage::find_one_in_tx', '范围外并已登记',
        _SN + '本行：`src/storage/er_storage.mbt:2547`–`:2576` 在调用方给的事务上只调用一次 SN-002（`limit=Some(1)`），取第一行或 `None`；'
        '会话设置语句只经 SN-002 发出。' + _SN_READ + _SN_TEXT + _SN_OOS),
    'SN-005': ('storage 非 DML', 'ERStorage::find_page', '范围外并已登记',
        _SN + '本行：`src/storage/rich_queries.mbt:1636`–`:1677`。PostgreSQL 上且调用方给了 `iterative_scan` 时，在调用方给的 driver 上经 `@driver.with_transaction` 自开一个事务（`:1650`），'
        '在其中调用 SN-006；会话设置语句由 SN-006 发出，随这个自开事务结束而失效。其余情形经 `find_page_with_query_fn`（`:1203` 起）在 driver 上只读查询（`:1665`–`:1675`，`driver.query` 在 `:1667`）。'
        '它在 SN-006 之上多做的只是代调用方开、关这个短事务。' + _SN_READ + _SN_TEXT + _SN_OOS),
    'SN-006': ('storage 非 DML', 'ERStorage::find_page_in_tx', '范围外并已登记',
        _SN + '本行：`src/storage/rich_queries.mbt:1597`–`:1628`，在调用方给的事务上调用 `find_page_with_query_fn`，查询经 `tx.query`（`:1610`）。'
        '只在方言为 PostgreSQL 且调用方给了 `iterative_scan` 时，把 `before_query` 闭包交给它，闭包在查询之前发会话设置语句（`:1618`–`:1626`）。' + _SN_READ + _SN_TEXT + _SN_OOS),
    'SN-007': ('storage 非 DML', 'ERStorage::setup', '由声明驱动的框架写',
        _SN + '本行：`src/storage/er_storage.mbt:541`–`:632` 只发 DDL 与序列同步，不写任何记录行。逐项（附录 A.2）：'
        '按 `self.table_map` 的实体顺序建表（`:559`），补建延迟外键（`:569`），建实体索引与约束（`:581`），按 `relation_order` 建连接表（`:596`）；'
        '框架表 `_RealDictionary_`（`setup_real_dictionary_table`，`src/storage/global_state.mbt:37`）与 `_DispatchIdempotency_`（`setup_dispatch_idempotency_table`，`src/storage/idempotency.mbt:81`）；'
        'PostgreSQL 上 `CREATE SEQUENCE IF NOT EXISTS`（`:612`），再按已有记录的最大 id 推进序列（`:621`，`setval`，附录 A.2 判为序列）；SQLite 上只读出最大 id 同步内存计数。'
        "这些语句只有建表、建索引（含唯一索引）、建序列，以及只在约束不存在时添加外键的 `DO $$ … IF NOT EXISTS … ALTER TABLE … ADD CONSTRAINT`（`src/storage/sql_compiler.mbt:235`–`:247`）；storage 包的非测试源码里不含 `DROP`，`ALTER` 只出现在这一处（`git grep -n -E 'DROP|ALTER' HEAD -- 'src/storage/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | grep -vE '^HEAD:[^:]+:[0-9]+:[[:space:]]*//'` → 1 行，`src/storage/sql_compiler.mbt:237`）。"
        '声明与写集来源：`table_map` 由 `ERStorage::new` 从调用方给的 schema 编译而来（`EntityToTableMap::from_schema(schema)`，`src/storage/er_storage.mbt:46`），'
        '所以建哪些表、列、索引、约束与连接表由 schema 声明静态确定；两张框架表与序列是固定的框架对象；序列推进到的值由已有数据决定。'
        '调用方只给 driver 与 `ignore_unsupported_index_methods`（后者只决定是否跳过方言不支持的索引方法），选不了写集。按 P-1 口径 (a) 属由声明驱动。'
        '对内核持有的 `ERStorage`，schema 就是内核编译过的 schema；' + _KERNEL_ERS + '。'
        '调用方自己构造的 `ERStorage`（任意 schema）配自己的 driver，是应用自己的数据库（OOS-05）；'
        '配开放 trait 方法参数交来的内核 driver（HX-062、HX-073、HX-078、HX-079）时，那个 driver 上本来就能执行任意原始 SQL（评审账本 OOS-03），`setup` 不增加能力。'
        '设计 D-03 写明 `setup` 不加闸。'),
})


GROUPS += [
    ('M-02 第 7 步', 'ComputationContext 属主守卫写方法',
     '1 节 (viii)-9 的 (a)(b)(c)',
     'TR-147 `ComputationContext::set_internal_state`：在 (a) 的输出里，但守卫是 `require_internal_state_key`（`src/runtime/protocol.mbt:443`），只看键的前缀、不读 `active_owner`，不满足共用条件；'
     'TR-163 `ComputationContext::advance_external_process_fence`：在 (a) 的输出里，守卫是上下文标志 `allow_external_process_fence`（`:936`），不是 (b) 的五个守卫之一；'
     'TR-145 `ComputationContext::schedule_timer`：在 (a) 的输出里，写之前没有任何守卫',
     12),
    ('M-02 第 7 步', 'D-04 点名的交出行',
     '1 节 (viii)-10 的 (a)(b)',
     'TR-147 `ComputationContext::set_internal_state`：在 D-04 的已知成员名单上，但它是 3.1 的行，自身经汇点追踪到达写汇点，不在 (a) 的输出里；'
     'HX-006 `AsyncReturnContext.comp_ctx`：同样交出 `ComputationContext`，但 D-04 的名单上没有它，不在 (a) 的输出里',
     2),
]

_G9 = '满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。'
_CC_LABEL = '由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12）'
_CC_P1 = ('按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。'
          '保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。')
_CC_PREMISE = (
    '前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），'
    '以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：'
    '(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；'
    'SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。'
    '(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。'
    '(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；'
    'handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。'
    '(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），'
    "非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。"
    '(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；'
    'SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。'
    '本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），'
    '经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），'
    '经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。')
_CC_PREMISE_PROPS = (
    '(6) 本行的守卫用 `properties.contains`（`require_property_owner`，`src/runtime/protocol.mbt:498`–`:516`），所以前提另含 D-11 (iii)：属主值不与模块之外共享可变状态。'
    '本提交上 `Properties` 目标的属性数组与应用共享，校验之后往数组里加一列，属主跟着变（`evidence/d2/owner-pinning/02-shared-array-before-copy.txt`）；'
    '工厂还能加宽交给它的声明目标（`evidence/d2/owner-pinning/03-declared-target-widened-by-factory.txt`）。D-11 (iii) 落地后才成立。')
_CC_SM = ('状态机的声明（D-11 (ii)）：绑定目标的属性，加上 `RecordStateMachineSpec` 声明的 `owned_properties` 与 `version_property`'
          '（`src/core/pkg.generated.mbti:1015`、`:1021`），自报的 `Properties` 目标须是它们在同一记录上的子集。')

def _cc(span, body):
    return _G9 + '本行：`src/runtime/protocol.mbt:' + span[0] + '`–`:' + span[1] + '`：' + body + _CC_P1


_ENT = '守卫 `require_entity_owner`（`src/runtime/protocol.mbt:453`–`:465`）只放行 `active_owner == Some(Entity(entity_name))`；'
_REL = '守卫 `require_relation_owner`（`src/runtime/protocol.mbt:468`–`:480`）只放行 `active_owner == Some(Relation(relation_name))`；'
_PATCH = ('守卫 `require_patch_properties_owned`（`src/runtime/protocol.mbt:519`–`:533`）拒绝空补丁，并对补丁的每个键调 `require_property_owner`（`:498`–`:516`），'
          '后者只放行 `Property(entity == 记录名, property == 该键)` 或 `Properties(record == 记录名, properties 含该键)`；')

ROWS.update({
    'TR-150': ('ComputationContext 属主守卫写方法', 'ComputationContext::set_owned_global_value', _CC_LABEL,
        _cc(('601', '611'),
            '守卫 `require_global_owner(key)`（`:606`；定义 `:483`–`:495`）只放行 `active_owner == Some(Global(key))`；随后 `self.storage.set_global_value_in_tx(self.tx, key, value)`（`:607`）写 `_RealDictionary_` 中这一个键的值。'
            '声明：计算绑定的 `BindingTarget::Global(key)`。写集：该全局键的值（设置）；值来自计算。'
            "非测试调用点 1 处：`src/async_computations/handle.mbt:210`（`git grep -n -E '\\.set_owned_global_value\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。")
        + _CC_PREMISE),
    'TR-152': ('ComputationContext 属主守卫写方法', 'ComputationContext::update_owned_entity', _CC_LABEL,
        _cc(('635', '655'),
            _ENT + '随后 `self.storage.update_in_tx`（`:644`）按调用方给的 `match_exp` 与 `patch` 更新该实体的行；`old_record_policy` 只决定是否取完整旧记录快照（`effective_old_record_policy`，`:286` 起），不改写集。'
            '声明：计算绑定的 `BindingTarget::Entity(entity_name)`。写集（M-02 第 7 步返工按附录 F 写集表 `ERStorage::update_in_tx` 一行 改写；分法按设计 D-04「所写对象与写集」）：所写对象是该实体里 `match_exp` 选中的行（更新），列取自补丁，哪些行、什么值来自计算；声明为 `ExternalBlobRef` 的列的载荷写入大对象存储，是该列取值的一部分（K5，设计 D-16 (i)）。没有生命周期后果。调用方选定、落在属主目标之外的对象：补丁里的外键属性（K4）——外键放在该实体上的关系的外键列登记为该实体的列（`src/storage/table_map.mbt:2470`–`:2486`），`update_in_tx` 按补丁新建、改连或解除该关系的连接（`src/storage/er_storage.mbt:2992`，`src/storage/filtered_views.mbt:1962` 起），写哪条关系、连到哪一行都由计算选定（设计 F-17 的 E3；更新一种是读码推断，未执行）。这部分越出属主目标，是缺陷；本行的保留另以设计 D-13 (iv) 的修复为前提（M-04 第 (6) 步，先红后绿）。'
            "非测试调用点 2 处：`src/computations/keyed_projection.mbt:1220`、`src/computations/transform.mbt:439`（`git grep -n -E '\\.update_owned_entity\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。")
        + _CC_PREMISE),
    'TR-153': ('ComputationContext 属主守卫写方法', 'ComputationContext::upsert_owned_entity_by_key', _CC_LABEL,
        _cc(('659', '677'),
            _ENT + '随后 `upsert_entity_row_by_key_in_tx`（`:667`；定义 `src/runtime/row_insert.mbt:114`，汇点 S2）按调用方给的自然键列 `key_properties` 与 `fields` 在该实体里新建或更新一行。'
            '声明：计算绑定的 `BindingTarget::Entity(entity_name)`。写集（M-02 第 7 步返工按附录 F 写集表 `upsert_entity_row_by_key_in_tx`、`ERStorage::upsert_by_key_in_tx` 两行 改写；分法按设计 D-04「所写对象与写集」）：所写对象是该实体里按自然键的一行：不存在时新建（`src/storage/concurrency_primitives.mbt:1060`，`ON CONFLICT DO NOTHING`），存在时按字段更新（`:1153`），键列与取值来自计算；新建时行入口按声明补上时钟默认列与状态机的初始状态、初始版本列，只作插入专用列（K12，`src/runtime/row_insert.mbt:123`–`:130`）；`ExternalBlobRef` 列的载荷是该列取值的一部分（K5，设计 D-16 (i)）。没有生命周期后果。调用方选定、落在属主目标之外的对象：字段里的外键属性（K4）——外键放在该实体上的关系的外键列登记为该实体的列（`src/storage/table_map.mbt:2470`–`:2486`），新建时原样写入（`src/storage/concurrency_primitives.mbt:1018`–`:1030`）、更新时经 `update_in_tx_with_ledger` 写入，建出或改连该关系的连接，写哪条关系、连到哪一行都由计算选定（设计 F-17 的 E3；按键 upsert 一种是读码推断，未执行）。这部分越出属主目标，是缺陷；本行的保留另以设计 D-13 (iv) 的修复为前提（M-04 第 (6) 步，先红后绿）。'
            "非测试调用点 1 处：`src/computations/keyed_projection.mbt:1246`（`git grep -n -E '\\.upsert_owned_entity_by_key\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。")
        + _CC_PREMISE),
    'TR-154': ('ComputationContext 属主守卫写方法', 'ComputationContext::delete_owned_entity', _CC_LABEL,
        _cc(('681', '692'),
            _ENT + '随后 `self.storage.delete_in_tx`（`:688`）按调用方给的 `match_exp` 删除该实体的行。'
            '声明：计算绑定的 `BindingTarget::Entity(entity_name)`。写集（M-02 第 7 步第二次返工按契约 1 C 类「引用的写法」改写；分法按设计 D-04「所写对象与写集」）：所写对象是该实体里 `match_exp` 选中的行（删除），删哪些行由计算给出；生命周期后果是附录 F `ERStorage::delete_in_tx` 一行「由谁决定」中由声明决定的全部对象，计算只选根行，按 P-1 口径 (a) 由声明决定，与经交互删除同一行的效果相同。没有调用方选定、落在属主目标之外的对象：本行只把 `entity_name`（守卫过的属主目标）与 `match_exp` 交给 `delete_in_tx`（`:688`），不对参数另加限制。编译器不对级联建模，登记为 OOS-06。'
            "非测试调用点 5 处：`src/async_computations/handle.mbt:132`、`src/computations/keyed_projection.mbt:1556`、`:2561`、`:2579`、`src/computations/transform.mbt:470`（`git grep -n -E '\\.delete_owned_entity\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。")
        + _CC_PREMISE),
    'TR-155': ('ComputationContext 属主守卫写方法', 'ComputationContext::create_owned_relation', _CC_LABEL,
        _cc(('696', '716'),
            _REL + '随后 `insert_relation_link_in_tx`（`:705`；定义 `src/runtime/row_insert.mbt:78`，汇点 S2）在该关系里新建一条连接，端点 `source_id`、`target_id` 与 `properties` 由调用方给。'
            '声明：计算绑定的 `BindingTarget::Relation(relation_name)`。写集（M-02 第 7 步返工按附录 F 写集表 `insert_relation_link_in_tx`、`ERStorage::create_relation_in_tx` 两行；定向扫查重开，1 节 (xiv) 改写；分法按设计 D-04「所写对象与写集」）：所写对象是该关系的一条新连接，端点与属性值来自计算：连接表布局插入一行，行入口按声明补上的列（K12）与 `ExternalBlobRef` 属性的载荷（K5，设计 D-16 (i)）都在这一行上；内联外键布局改写宿主行的外键列（`src/storage/er_storage.mbt:4254`–`:4281`）。生命周期后果：内联外键布局下，宿主在该关系里原有的连接随之被替换（K7），由关系的基数与布局决定，仍在该关系之内。没有调用方选定、落在属主目标之外的对象。'
            "非测试调用点 7 处：`src/async_computations/handle.mbt:161`、`src/computations/keyed_projection.mbt:1828`、`:1838`、`src/computations/transform.mbt:600`、`:639`、`:656`、`:1307`（`git grep -n -E '\\.create_owned_relation\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。")
        + _CC_PREMISE),
    'TR-156': ('ComputationContext 属主守卫写方法', 'ComputationContext::update_owned_relation_by_id', _CC_LABEL,
        _cc(('720', '738'),
            _REL + '随后 `self.storage.update_relation_by_id_in_tx`（`:728`）按调用方给的连接 id 与补丁更新该关系的一条连接。'
            '声明：计算绑定的 `BindingTarget::Relation(relation_name)`。写集：该关系的连接（按 id 更新），列取自补丁；哪条连接、什么值来自计算。'
            "非测试调用点 2 处：`src/computations/keyed_projection.mbt:1818`、`src/computations/transform.mbt:624`（`git grep -n -E '\\.update_owned_relation_by_id\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。")
        + _CC_PREMISE),
    'TR-157': ('ComputationContext 属主守卫写方法', 'ComputationContext::delete_owned_relation', _CC_LABEL,
        _cc(('742', '760'),
            _REL + '随后 `self.storage.delete_relation_in_tx`（`:750`）删除该关系里调用方给的两个端点之间的连接。'
            '声明：计算绑定的 `BindingTarget::Relation(relation_name)`。写集：该关系的连接（删除）；端点来自计算。'
            "非测试调用点 6 处：`src/async_computations/handle.mbt:154`、`src/computations/keyed_projection.mbt:1826`、`:2045`、`:2768`、`:2783`、`src/computations/transform.mbt:578`（`git grep -n -E '\\.delete_owned_relation\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。")
        + _CC_PREMISE),
    'TR-159': ('ComputationContext 属主守卫写方法', 'ComputationContext::update_owned_property', _CC_LABEL,
        _cc(('809', '843'),
            '守卫 `require_property_owner(record_name, property)`（`:817`；定义 `:498`–`:516`）只放行 `Property(entity == record_name, property == property)` 或 `Properties(record == record_name, properties 含 property)`；'
            '补丁只含这一列（`:818`–`:819`）；记录是关系时经 `self.storage.update_relation_by_id_in_tx`（`:820`–`:821`）按 id 更新连接，否则经 `self.storage.update_in_tx`（`:831`）以 `MatchExp::Eq("id", record_id)` 更新实体的一行。'
            '声明：计算绑定的 `BindingTarget::Property` 或 `Properties`。写集：该记录上声明的这一列（按 id 更新一行）；哪一行、什么值来自计算。'
            "非测试调用点 2 处：`src/async_computations/handle.mbt:248`、`:262`（`git grep -n -E '\\.update_owned_property\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。")
        + _CC_PREMISE + _CC_PREMISE_PROPS),
    'TR-160': ('ComputationContext 属主守卫写方法', 'ComputationContext::atomic_delta_owned', _CC_LABEL,
        _cc(('846', '866'),
            _PATCH + '随后 `self.storage.atomic_delta_in_tx`（`:855`）以 `MatchExp::Eq("id", record_id)` 对该实体的一行做 SQL 加法增量。'
            '声明：计算绑定的 `BindingTarget::Property` 或 `Properties`。写集：该实体上声明的列（按 id 增量更新一行），列取自 `deltas` 的键、都须在声明之内；哪一行、增量多少来自计算。'
            "非测试调用点 1 处：`src/computations/agg_common.mbt:809`（`git grep -n -E '\\.atomic_delta_owned\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。")
        + _CC_PREMISE + _CC_PREMISE_PROPS),
    'TR-161': ('ComputationContext 属主守卫写方法', 'ComputationContext::compare_and_set_owned', _CC_LABEL,
        _cc(('870', '896'),
            _PATCH + '随后 `self.storage.compare_and_set_record_in_tx`（`:882`）按 id 有条件地更新该实体的一行；`expected_state`、`expected_version`、`expected_fence` 只进入更新条件'
            '（`build_cas_match_exp`，`src/storage/concurrency_primitives.mbt:49` 起，调用于 `:203`），不写列。'
            '声明：计算绑定的 `BindingTarget::Property` 或 `Properties`；' + _CC_SM + '写集：该实体上声明的列（按 id 有条件更新一行），列取自补丁的键；哪一行、什么值来自计算。'
            "非测试调用点 1 处：`src/computations/record_state_machine.mbt:1272`（`git grep -n -E '\\.compare_and_set_owned\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。")
        + _CC_PREMISE + _CC_PREMISE_PROPS),
    'TR-162': ('ComputationContext 属主守卫写方法', 'ComputationContext::compare_and_set_relation_owned', _CC_LABEL,
        _cc(('900', '924'),
            _PATCH + '记录名是 `relation_name`；随后 `self.storage.compare_and_set_relation_in_tx`（`:911`）按连接 id 有条件地更新该关系的一条连接，`expected_*` 三个参数只作更新条件（同文件 `src/storage/concurrency_primitives.mbt:675` 调 `build_cas_match_exp`）。'
            '声明：计算绑定的 `BindingTarget::Property` 或 `Properties`（记录为该关系）；' + _CC_SM + '写集：该关系上声明的列（按 id 有条件更新一条连接），列取自补丁的键；哪条连接、什么值来自计算。'
            "非测试调用点 1 处：`src/computations/record_state_machine.mbt:1261`（`git grep -n -E '\\.compare_and_set_relation_owned\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。")
        + _CC_PREMISE + _CC_PREMISE_PROPS),
    'HX-052': ('D-04 点名的交出行', 'ComputationContext::new', '内核跨包管道',
        '满足 1 节 (viii)-10 的共用条件。本行：`src/runtime/protocol.mbt:138`–`:156`：用调用方给的 `storage`、`tx`、`now_ms`、`hooks` 与 `active_owner` 构造上下文并返回（`src/runtime/pkg.generated.mbti:235`）；'
        '自身不写，不对照任何声明。它交出的上下文的属主由调用方任选（`ComputationTarget` 是 `pub(all)`，同文件 `:320`），属主守卫写方法（1 节 (viii)-9）对这个属主一律放行，'
        '所以经它取得的上下文能写调用方选定的任何实体、关系、全局键或列，写集不由声明确定。'
        "非测试调用点 6 处，在三个包：`src/async_computations/engine.mbt:820`，`src/computations/scoped_sequence.mbt:2323`、`:2400`，`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`；"
        "另有同包的 `src/runtime/scheduler.mbt:1712`（`git grep -n -E 'ComputationContext::new\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 8 行，含定义 `src/runtime/protocol.mbt:138`）。它因包边界而公开，是内核跨包管道。"
        '处置：任务文件 P-4 (b) 与立项期补充结论二（`docs/write-surface-closure/write-surface-closure-task.md` 第 498 行）定为模块之外不可调用；设计 D-04 的已知成员，加能力参数（M-04 第 (2) 步），内核内的调用方铸造能力。'
        '同一函数作为定属主位置另成 SC-010 一行，本行只管它交出上下文这一面。'),
})

# ================================================================ M-03 step (4), first calibration batch (cycle 30)
# Row-by-row semantic adjudication on the adjudication commit (its src/ is that of 7a7b9b8). Positions in the
# texts below are on that commit, not on 0a81e35 (the tree of the position column). The command outputs cited
# as premises.txt are evidence/cycle-30/premises.txt (script evidence/cycle-30/premises.sh).
# HX-080 (group 存储与 driver 直接交出) and HX-078 (calibration.py) are re-adjudicated in place.
GROUPS += [
    ('M-03 第 (4) 步', '首批校准',
     '`evidence/cycle-30/premises.sh` 的输出 `evidence/cycle-30/premises.txt`（逐行语义裁定，不按共用条件成组）',
     '无：校准批逐行裁定（设计第 6 节「派发的补充」）。同批另有已锁定的 HX-080、HX-078 两行就地复核，归类与依据仍在各自原处（第 6 节「存储与 driver 直接交出」组、第 5 节）',
     6),
]

_M034 = '（M-03 第 (4) 步首批校准，第 30 圈；本段的位置取自裁定提交，其 `src/` 与 `7a7b9b8` 相同，见 `evidence/cycle-30/premises.txt` 开头）'
_D04_ROUTE = ('把 `ERStorage` 作参数交出去，裁定提交上还有 6 个不带能力参数、接收 `@storage.ERStorage` 的跨包公开函数（premises.txt 第 (2) 节末条）：'
              'HX-052 `ComputationContext::new`（`src/runtime/pkg.generated.mbti:236`，`active_owner~` 由调用方给），'
              'TR-165–TR-168 `Scheduler` 的四个运行方法（同文件 `:705`、`:706`、`:711`、`:712`，handle 由调用方经 `Scheduler::new`（`:709`）给），'
              'TR-071 `ScopedSequenceHandle::reserve_sequence_range`（`src/computations/pkg.generated.mbti:222`）。'
              '经 HX-052 造出属主任意的上下文，再调它的属主写方法（TR-150–TR-162），就写调用方选定的实体与关系，不经声明。'
              '这些行的关闭都在 M-04：HX-052 已锁定为加能力参数（设计 D-04），TR-165–TR-168 在 D-04 的已知成员名单上（附录 H 处置加闸），TR-071 未归类、M-04 末裁定。')

ROWS.update({
    'TR-001': ('首批校准', 'ManagedRuntime::setup', '由声明驱动的框架写',
        '本行' + _M034 + '：`src/facade.mbt:699`–`:709` 的方法体只有一个分支：`mode` 为 `Default` 且不忽略不支持的索引方法时调 `self.controller.setup()`（`:705`，TR-129），'
        '否则调 `self.controller.setup_with_mode(mode, ignore_unsupported_index_methods~)`（`:707`，TR-128），自身没有别的写，调用方给的只有 `mode` 与是否忽略不支持的索引方法。'
        '按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类，取两者中较晚的裁定步。'
        '被转发的两行在附录 H 标 M-03 末，也在第 22 圈验收记录（`evidence/cycle-22/acceptance/04-verification.md` 6.2）列出的、属「`Controller` 的建立与派发」一例而留在 M-03 末的 7 行之中，'
        '所以本行取 M-03 末。它们在裁定提交上未归类，下面按它们的方法体写；归类 TR-128、TR-129 的一步须与本行一致，不一致时本行随之改判。'
        '它们的写（`src/runtime/controller.mbt:2079`–`:2127`、`:2133`–`:2160`）有四种：'
        '(1) `ERStorage::setup`（`:2101`、`:2138`，SN-007）按 schema 声明建表、约束与索引；'
        '(2) 已注册的 `RuntimeHook`、`AsyncTaskLifecycleHook` 的 `on_setup`（`:2105`、`:2108`、`:2142`、`:2145`），参数交出内核的 `ERStorage` 与 driver，是 HX-073、HX-062 两行，钩子自己的写由这两行与实现它们的引擎行（如 TR-015、TR-035）裁定；'
        '(3) 设置钩子的 `before_setup`、`after_setup`（`:2091`、`:2125`，HX-078、HX-079），同样是交出句柄的行；'
        '(4) 在框架事务里调 `Scheduler::initialize_all_with_async_hooks`（`:2113`、`:2150`，TR-165）为调度器的每个 handle 写初值，调度器由 `ensure_scheduler`（`:1812`–`:1826`）经 `resolve_schema_handles` 建出。'
        '(1) 由 schema 声明静态确定（SN-007 已锁定为由声明驱动的框架写），不写行。'
        '(4) 是调度器替计算写入，与已锁定的 TR-164 在同一事务里调 `Scheduler::propagate_with_async_hooks`、本批 TR-142 派发之内的传播同样处理：'
        '由计算族的行在 M-04 末裁定，即调度器的运行方法 TR-165（D-04）、定属主位置 SC-015、直接注册一路 SC-002 与 SC-031（D-11 (i)）、属主写方法 TR-150–TR-162（前提「3.3 的全部定属主来源加闸或钉住」），不作本行的前提。'
        '写集按那些行：TR-150–TR-162 各行依据中按附录 F 写的写集一句（附录 F 的 `insert_entity_row_in_tx`、`ERStorage::create_in_tx`、`ERStorage::update_in_tx`、`ERStorage::delete_in_tx`、`ERStorage::update_relation_by_id_in_tx` 等行；第 3 节本行「到达的汇点」一栏列出同一组存储方法）。'
        '供那些行核对的事实：在裁定提交上 `resolve_schema_handles` 先收直接注册的 handle（`src/runtime/protocol.mbt:1357`–`:1360`），'
        '它们经不带能力参数的 `Controller::register_computation`（`src/runtime/pkg.generated.mbti:414`；方法体 `src/runtime/controller.mbt:1241`–`:1247`）进入，'
        '而 `ManagedRuntime.controller` 是公开字段（`src/pkg.generated.mbti:222`），所以 setup 也为应用自己注册的、目标不由声明给出的 handle 写初值（设计 F-10；premises.txt 第 (7) 节）。'
        '所凭的声明：schema 的实体、关系、属性、约束与索引（(1)）；计算绑定（(4)，经上述计算族的行）。本行自身不选定任何写的对象。'
        '不带前提。与暂定类别（规则 C7）相同。'),
    'TR-113': ('首批校准', 'ActionWriteContext::create_fact', '交互之内的写（属第 2、3 项）',
        '本行' + _M034 + '：与已锁定的 TR-115（`ActionWriteContext::update_fact`，第 5 节校准行）同一接收者、同一途径。'
        '`ActionWriteContext` 只有私有字段（`src/runtime/pkg.generated.mbti:72`–`:73`，`src/runtime/controller.mbt:469`–`:485`），模块之外造不出；'
        '全仓唯一的构造点是 `src/runtime/controller.mbt:3422`（premises.txt 第 (5) 节），在私有的 `execute_dispatch_attempt_in_tx_inner`（`:3209` 起）里，只在非 `Get` 交互且 `self.action_handlers` 里有该交互名的处理器时（`:3419`–`:3421`）构造并交给处理器。'
        '处理器只经 HX-056 `Controller::register_action`（`src/runtime/pkg.generated.mbti:411`；`Get` 交互被拒，`src/runtime/controller.mbt:1223`–`:1238`）注册。'
        '这个私有函数只经私有的 `execute_dispatch_attempt_in_tx`（`:3172`、`:3190`）调用，后者的非测试调用点有两处（premises.txt 第 (5) 节）：'
        '`Controller` 的派发路（`:3971`，在 `dispatch_with_post_commit_depth` 内），先在 schema 里查交互、查不到报 `UnknownInteraction`（`:3875`–`:3878`），经内部可见性闸与载荷校验（`:3879`、`:3880`）；'
        '业务事务作用域的派发（`src/runtime/business_transaction.mbt:413`，在 TR-101 `BusinessTransactionScope::dispatch` 内），同样先查交互（`:312`–`:316`），经可见性闸与载荷校验（`:317`、`:318`）。两处传入的都是查到的声明交互。'
        '方法体 `src/runtime/controller.mbt:500`–`:527`：收集该实体字段里的密值（`:505`–`:513`），调 `derived_guard.check_action_create`（`:514`–`:518`；守卫在 `src/runtime/protocol.mbt:1904`–`:1938`，'
        '非 `Protected` 交互按 `check_write` 拒派生字段，`Protected` 交互只多放行登记的共有属性守卫列），然后在派发事务 `self.tx` 上调 `insert_entity_row_in_tx`（`src/runtime/controller.mbt:519`–`:526`），事件追加进派发的事件数组。'
        '写集（附录 F `insert_entity_row_in_tx` 一行与它所引的 `ERStorage::create_in_tx` 一行）：处理器给的实体里的一行新行；K12 声明的新行列（时钟默认列、状态机的初始状态与版本列）；'
        'K4 字段里的外键属性建出的关系连接；K5 `ExternalBlobRef` 列的载荷；K6 内核的 id 序列。'
        '写哪个实体、哪些字段由处理器选定；形态不在本项改动，交互的写集与决策钩子分给第 2、3 项（P-14 (i)，设计说明第 8 节）。不带前提。与暂定类别（规则 C2）相同。'),
    'TR-142': ('首批校准', 'PostCommitContext::dispatch', '交互之内的写（属第 2、3 项）',
        '本行' + _M034 + '：接收者 `PostCommitContext` 是带私有字段的公开结构（`src/runtime/pkg.generated.mbti:626` 起；`driver`、`storage`、`controller` 私有，`src/runtime/post_commit.mbt:233`–`:237`），'
        '全仓唯一的构造点是 `src/runtime/post_commit.mbt:687`（premises.txt 第 (6) 节），在外层事务提交之后交给经 HX-057 `Controller::register_post_commit`（`src/runtime/pkg.generated.mbti:423`）注册的回调。'
        '方法体 `src/runtime/post_commit.mbt:370`–`:394`：深度到 `max_post_commit_dispatch_depth`（16）即报错（`:376`–`:387`），否则以深度加一调私有的 `Controller::dispatch_with_post_commit_depth`（`:388`–`:393`）。'
        'TR-131 `Controller::dispatch` 也只以深度 0 调这个函数（`src/runtime/controller.mbt:3847`–`:3859`），所以两者是同一条派发路：'
        '按名字在 schema 里查交互、查不到报 `UnknownInteraction`（`:3875`–`:3878`），经内部可见性闸与载荷校验（`:3879`、`:3880`），再按该交互的执行计划派发。'
        '本行写什么由被派发交互的声明决定；它在 TR-131 之上只多一个深度上限。'
        '已锁定的 TR-164 在同一事务里调 `Scheduler::propagate_with_async_hooks` 驱动下游计算，同样不以计算族的关闭为前提。'
        '它不是转发行（被调的是私有函数，不是人口里的另一行），有自己的写，按 C 类「裁定步」一条留在 M-03 末。'
        '派发之内由计算产生的写（调度器传播）由计算族的行在 M-04 末裁定，不是本行归类的前提：本类按入口是交互派发来定。不带前提。与暂定类别（规则 C2）相同。'),
    'HX-120': ('首批校准', 'InMemoryBlobStore::new', '范围外并已登记',
        '本行' + _M034 + '：`src/storage/pkg.generated.mbti:462` `InMemoryBlobStore::new() -> Self`，方法体 `src/storage/blob_store.mbt:379`–`:381` 返回一个空的新存储'
        '（私有字段 `blobs`、`puts`，`:373`–`:376`），不读、不改任何内核对象。交出的存储由调用者新建、由调用者持有，对它 `put`（`:402`）、`delete`（`:416`）只改这个新存储。'
        '新存储进入内核对象只经构造时的绑定：`ERStorage::new(blob_store~)`、`ERStorage::with_blob_store`（`src/storage/pkg.generated.mbti:299`、`:314`）、'
        '`Controller::new(blob_store~)`（`src/runtime/pkg.generated.mbti:398`）、`new_managed_controller(blob_store~)`（`src/pkg.generated.mbti:148`）；'
        '绑定之后应用手里仍有引用，可以直接 `put`、`delete` 载荷，这是评审账本 OOS-12 登记的残余（`docs/write-surface-closure/write-surface-closure-review.md` 第 36 行，设计 D-16 (iv)）。'
        '内核自建的同类存储（`src/storage/er_storage.mbt:39`、`src/storage/blob_store.mbt:481`）不经本行交出，只经加闸的 HX-116、HX-118、HX-119 交出'
        '（`src/runtime/pkg.generated.mbti:364`、`src/storage/pkg.generated.mbti:252`、`:275`）。类型由根门面重导出（`src/pkg.generated.mbti:631`）。'
        '签名里有 `ExternalBlobStore`、不带能力参数的公开函数只有上面四个构造函数（premises.txt 第 (3) 节，九份 `.mbti` 的检索），所以绑定只在构造时。'
        '不带前提。与暂定类别（规则 C5）相同。'),
})

# HX-080: re-adjudicated in place; the class keeps 保留 and its premise becomes the part not yet met.
_HX080_OLD_CLS = '本项关闭（处置：保留；前提：SW-001–SW-044 加闸，M-03）'
_HX080_NEW_CLS = '本项关闭（处置：保留；前提：HX-052、TR-165–TR-168 加闸与 TR-071 的裁定，D-04，M-04）'
assert ROWS['HX-080'][2] == _HX080_OLD_CLS
ROWS['HX-080'] = (ROWS['HX-080'][0], ROWS['HX-080'][1], _HX080_NEW_CLS, ROWS['HX-080'][3] +
    '裁定' + _M034 + '：'
    '(1) 上文所列的前提在裁定提交上成立：SW-001–SW-044 在 `src/storage/pkg.generated.mbti` 的签名都带 `@kernel.Cap`（premises.txt 第 (1) 节，44 行）；'
    'HX-118、HX-119 带 `@kernel.Cap`（同文件 `:252`、`:275`）；HX-126 已删除，九份 `.mbti` 中 `set_blob_store` 0 处（第 (2) 节）。'
    '本符号在 `:299`，方法体 `src/storage/er_storage.mbt:24`–`:55`；未传存储且 schema 声明了 `ExternalBlobRef` 列时自建 `InMemoryBlobStore`（`:35`–`:43`），这个存储只经加闸的 HX-118、HX-119 交出。'
    '经句柄不带能力参数的公开方法只剩读、按描述符取载荷的只读入口 `read_external_blob`（`src/storage/pkg.generated.mbti:300`，D-20）、建表的 `setup`（`:303`，SN-007）与 SN-001–SN-006 的会话设置（OOS-14）（第 (2) 节第 5 条）。'
    '(2) 上文「之后经这个句柄只剩读与 3.7 的 SN-001–SN-007」只看了句柄自己的方法。' + _D04_ROUTE +
    '这与 TR-001、TR-142、TR-164 的处理不同：那里是入口在自己的事务里由调度器替计算写入，写的是计算绑定的目标，由计算族的行裁定；'
    '这里是调用方拿着本行的句柄自己调用 D-04 的成员、自选属主，与上文 SW-001–SW-044 一条同形。' +
    '调用方另需一个事务，它可由调用方自己的 driver 的 `begin_transaction` 开出（`src/driver/pkg.generated.mbti:148`）。'
    '这条路与上文的 SW-001–SW-044 同形——都是调用方的句柄加上调用方自己的 driver，经内核的公开函数写——上文把那一条算作要关闭的写，这一条按同一口径算。'
    '(3) ' + _RULE + '全部关闭落地之后经本行的句柄不剩写，结论仍是本项关闭、处置保留。'
    '写集：全部关闭落地之后，经本行的句柄只到达 SN-007 的建表（schema 声明的表、约束与索引），由声明静态确定。'
    '归类栏的前提改写为未成立的一项（HX-052、TR-165–TR-168 加闸与 TR-071 的裁定，D-04）；已成立的 SW-001–SW-044、HX-118、HX-119、HX-126 一项移出归类栏。'
    '前提在裁定提交上不成立，按「每行取它的前提全部成立的最早一个裁定步」，本行的裁定步是 M-04 末；归类 TR-071 的那一步须复核本行，不一致时随之改判。')

# ================================================================ M-03 step (4), batch A (cycle 32)
# Row-by-row semantic adjudication on the adjudication commit de04ad1 (its src/ is that of 49bba66). Positions in the
# texts below are on that commit, not on 0a81e35 (the tree of the position column). The command outputs cited as
# premises.txt are evidence/cycle-32/premises.txt (script evidence/cycle-32/premises.sh). Every basis below starts with
# the marker _A32; evidence/cycle-32/positions.py lists every `file:line` in the whole basis cell of these rows.
# TR-001 (group 首批校准) is re-checked in place: its conditional lock is released (text appended, class unchanged).
# HX-057 is held out of this batch (main agent's answer in cycle 32): not classified here.
GROUPS += [
    ('M-03 第 (4) 步', 'A 批·处理器写方法',
     '`evidence/cycle-32/premises.sh` 的输出 `evidence/cycle-32/premises.txt` 第 (1)(2) 节',
     'TR-134 `Controller::create_facts_batch`：与 TR-114 同名、同样到达 `insert_entity_rows_in_tx`，但接收者由应用经 `Controller::new` 构造，'
     '不满足第 (1) 节「接收者只在声明交互的派发事务里构造」；组内同一接收者的 TR-113、TR-115 已锁定，不在本组',
     4),
    ('M-03 第 (4) 步', 'A 批·入口',
     '`evidence/cycle-32/premises.sh` 的输出 `evidence/cycle-32/premises.txt` 第 (3)–(6) 节（逐行裁定，不按共用条件成组）',
     '无：入口行与转发行逐行裁定；入口行经别的人口行做的写按契约 1 C 类「前提随结论」只按编号引用。'
     '判断数：TR-131、TR-130、TR-132、TR-143、TR-144、TR-112、TR-128、TR-129 各 1 个，孪生的 TR-004、TR-005 合 1 个，共 9 个；'
     '第 10 个是已锁定的 TR-001 就地复核（条件锁定解除），它的归类与依据仍在第 30 圈的「首批校准」组',
     10),
    ('M-03 第 (4) 步', 'A 批·只交出事务的钩子方法',
     '`evidence/cycle-32/premises.sh` 的输出 `evidence/cycle-32/premises.txt` 第 (7) 节',
     'HX-062 `AsyncTaskLifecycleHook::on_setup`、HX-073 `RuntimeHook::on_setup`：同为开放 trait 的方法，但参数交出 `ERStorage`，'
     '不只是事务连接，按「前提随结论」以消费者为前提（附录 H 规则 U8）；HX-074、HX-077 的参数交出 `ComputationContext`（附录 H 规则 U5）',
     2),
]

_A32 = '裁定：第 32 圈，位置取自 de04ad1。'
_P32 = '（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）'
_AWC32 = ('共用条件（premises.txt 第 (1) 节）：接收者 `ActionWriteContext` 只有私有字段（`src/runtime/pkg.generated.mbti:72`–`:73`；'
          '`src/runtime/controller.mbt:469`–`:485`，15 个字段都是 `priv`），全仓唯一的构造点是 `src/runtime/controller.mbt:3422`，'
          '在私有的 `execute_dispatch_attempt_in_tx_inner`（`:3209` 起）里，只在非 `Get` 交互且 `self.action_handlers` 里有该交互名的处理器时（`:3419`–`:3421`）构造，'
          '交给该处理器（`:3439`）。处理器只经 HX-056 `Controller::register_action`（`src/runtime/pkg.generated.mbti:411`）按交互名注册（`src/runtime/controller.mbt:1237`）。'
          '这个私有函数只经私有的 `execute_dispatch_attempt_in_tx`（`:3172`、`:3190`）调用，后者的非测试调用点有两处：'
          'TR-131 的派发路（`:3971`）与 TR-101 业务事务作用域的派发（`src/runtime/business_transaction.mbt:413`），两处传入的都是在 schema 里查到的声明交互。'
          '所以本组各方法只由某个声明交互的处理器、在该交互的派发事务 `self.tx` 上调用，与已锁定的 TR-113、TR-115 同一接收者、同一途径。')
_AWC32_TAIL = ('写哪个实体或关系、哪些记录与字段由处理器选定；形态不在本项改动，交互的写集与决策钩子分给第 2、3 项（P-14 (i)，设计说明第 8 节）。')
def _awc32(a, b, guard, g, call, w, e, frow):
    return (_A32 + _P32 + _AWC32 +
            f'本行（premises.txt 第 (2) 节本行一条）：方法体 `src/runtime/controller.mbt:{a}`–`:{b}`，先调 `{guard}`（`:{g}`），'
            f'再在派发事务上调 `{call}`（`:{w}`），并把派发的事件数组 `self.events` 传给它（`:{e}`），写出的事件随派发进入传播。'
            f'写集：附录 F {frow} 一行「由声明决定」的全部对象。' + _AWC32_TAIL +
            'TR-114、TR-116–TR-119 五行是孪生行：依据只在符号、`文件:行` 与第 (2) 节同一条命令给出的守卫、写调用及其附录 F 行上不同，合计 1 个判断。'
            '不带前提。与暂定类别（规则 C2）相同。')
_OOS0810 = ('两处缺陷已在基线复现，按 P-9 在台账记 open、修复归第 2 项：不经派生字段守卫（评审账本 OOS-08，`docs/write-surface-closure/write-surface-closure-review.md` 第 21 行；'
            '台账 `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-derived-guard.md`）；提交后不驱动读取目标的下游计算'
            '（OOS-10，同一账本第 31 行；台账 `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md`）。'
            '缺陷不改变类别：写入口仍是声明交互的处理器，修复的位置在第 2 项。')
_ENTRY32 = '本行是入口行（契约 1 C 类「前提随结论」）：经别的人口行做的写归那些行，下面只按编号引用，不陈述它们的归类，也不作本行的前提。'
_FWD32 = '本行是转发行（契约 1 C 类「转发行」，复评 c23）：'

ROWS.update({
    'TR-114': ('A 批·处理器写方法', 'ActionWriteContext::create_facts_batch', '交互之内的写（属第 2、3 项）',
        _awc32(533, 562, 'derived_guard.check_action_create', 548, 'insert_entity_rows_in_tx', 554, 559, '`insert_entity_rows_in_tx`（同 `ERStorage::create_batch_in_tx`，SW-018）')),
    'TR-116': ('A 批·处理器写方法', 'ActionWriteContext::delete_fact', '交互之内的写（属第 2、3 项）',
        _awc32(622, 645, 'derived_guard.check_delete', 627, 'ERStorage::delete_in_tx', 629, 634, 'SW-027 `ERStorage::delete_in_tx`')),
    'TR-117': ('A 批·处理器写方法', 'ActionWriteContext::create_relation', '交互之内的写（属第 2、3 项）',
        _awc32(648, 675, 'derived_guard.check_relation_write', 664, 'insert_relation_link_in_tx', 665, 672, '`insert_relation_link_in_tx`（同 `ERStorage::create_relation_in_tx`，SW-021）')),
    'TR-118': ('A 批·处理器写方法', 'ActionWriteContext::update_relation', '交互之内的写（属第 2、3 项）',
        _awc32(678, 704, 'derived_guard.check_relation_write', 693, 'ERStorage::update_relation_by_id_in_tx', 694, 700, 'SW-039 `ERStorage::update_relation_by_id_in_tx`')),
    'TR-119': ('A 批·处理器写方法', 'ActionWriteContext::delete_relation', '交互之内的写（属第 2、3 项）',
        _awc32(707, 724, 'derived_guard.check_relation_delete', 713, 'ERStorage::delete_relation_in_tx', 714, 720, 'SW-029 `ERStorage::delete_relation_in_tx`')),
    'TR-120': ('A 批·处理器写方法', 'ActionWriteContext::atomic_increment', '交互之内的写（属第 2、3 项）',
        _A32 + _P32 + _AWC32 +
        '本行（premises.txt 第 (2) 节本行一条：guard=NONE、events=NONE）：方法体 `src/runtime/controller.mbt:915`–`:942` 不调派生字段守卫，也不把事件追加进派发的事件数组：'
        '先调 `pre_read_tx_baseline_if_needed`（`:920`），再在派发事务上调 `ERStorage::atomic_increment_in_tx`（`:927`），之后调 `record_tx_baseline_after_atomic`（`:935`）。'
        '写集：附录 F SW-010 一行「由声明决定」的全部对象；目标（`RecordField` 的实体、记录 id 与数值列，或 `GlobalKey` 的键）与增量由处理器选定。' +
        _OOS0810 + _AWC32_TAIL + '不带前提。与暂定类别（规则 C2）相同。'),
    'TR-121': ('A 批·处理器写方法', 'ActionWriteContext::atomic_compare_and_set', '交互之内的写（属第 2、3 项）',
        _A32 + _P32 + _AWC32 +
        '本行（premises.txt 第 (2) 节本行一条：guard=NONE、events=NONE）：方法体 `src/runtime/controller.mbt:946`–`:980` 不调派生字段守卫，也不把事件追加进派发的事件数组：'
        '先调 `pre_read_tx_baseline_if_needed`（`:953`），再在派发事务上调 `ERStorage::atomic_compare_and_set_in_tx`（`:960`），成功时（`:971`）调 `record_tx_baseline_after_atomic`（`:972`）。'
        '写集：附录 F SW-004 一行「由声明决定」的全部对象；目标（`RecordField` 的实体、记录 id 与列，或 `GlobalKey` 的键）、期望值与新值由处理器选定。'
        '其中 `RecordField` 一路的列校验只排除 id、判别列与 identity 列，外键放在该实体上的关系的外键列能过，即可经本行改写关系的连接'
        '（K4，评审账本 N-25，`docs/write-surface-closure/write-surface-closure-review.md` 第 48 行；附录 F SW-004「除点名记录之外还写的对象」一栏）。' +
        _OOS0810 + _AWC32_TAIL + '不带前提。与暂定类别（规则 C2）相同。'),
    'TR-131': ('A 批·入口', 'Controller::dispatch', '交互之内的写（属第 2、3 项）',
        _A32 + _P32 + _ENTRY32 +
        '方法体 `src/runtime/controller.mbt:3847`–`:3859` 只以深度 0 调私有的 `dispatch_with_post_commit_depth`（`:3853`–`:3858`）。'
        '后者（`:3862` 起）按名字在 schema 里查交互、查不到报 `UnknownInteraction`（`:3875`–`:3878`），经内部可见性闸与载荷校验（`:3879`、`:3880`）；'
        '`ReadOnlyQuery` 计划的交互走只读路（`:3889` 起，不开写事务），其余按 `dispatch_static_isolation`（`:3779` 起）与计划给出的隔离级，'
        '在框架可重试事务里执行 `execute_dispatch_attempt_in_tx`（`:3971`）。'
        '本行自己的写都在这一个派发事务里（premises.txt 第 (3) 节）：'
        '(1) 幂等键的认领与结算（`:3287`–`:3288`、`:3725`–`:3726`；附录 F SW-011、SW-031，框架表 `_DispatchIdempotency_` 中该键的一行）；'
        '(2) 准入（快照 `:3334`，条件不成立报 `AdmissionDenied`，`:3359`–`:3363`）之后，在该交互声明的事件实体 `interaction.event_entity_name` 上插入一行事件'
        '（`:3394`–`:3397`；附录 F `insert_entity_row_in_tx`）；载荷项按 `ExternalBlobRef` 声明超限时先写入大对象存储'
        '（`:3377` 调 `serialize_interaction_payload_json`，其中的 `store.put` 在 `:2902`、`:2914`、`:2926`，汇点 S5；开了遥测时，只读路与提交后的遥测也调它，`:3914`、`:4036`）；'
        '(3) 事件行的 `result_ids_json` 列（`:3633`–`:3638`；附录 F SW-036，只在事件实体有这一列时）；'
        '(4) 尾段的主体擦除（`:3509` 起，私有的 `erase_subject_in_tx` 在 `:3555`）：主体取自该交互声明的 `auto_erase_subject`，'
        '或处理器经 `ActionWriteContext::schedule_erase_subject`（`src/runtime/pkg.generated.mbti:96`）排入的请求，所写的记录与列由 schema 的 `@pii` 声明决定（与 TR-112 同一私有函数）。'
        '经别的人口行做的写：处理器经 `ActionWriteContext` 的写（TR-113–TR-121；处理器由 HX-056 注册）；'
        '调度器传播（`src/runtime/controller.mbt:3463`，TR-167）；第一阶段钩子与其后的传播（`:3486`，HX-074）；'
        '`RuntimeHook::before_commit`（`:3755`，HX-075）；事务内审计回调（`:3701`，HX-058）；'
        '提交后阶段（`:4063`，经 HX-057 注册的回调与 TR-142–TR-144）；留存维护（`:4077`，TR-164）。'
        '本行在这些之外只多提交后回收被擦除行引用的大对象（`:4018`）。'
        '核对（premises.txt 第 (8) 节）：附录 A 中所在声明为 `execute_dispatch_attempt_in_tx_inner` 的 4 个、`serialize_interaction_payload_json` 的 3 个、'
        '`reclaim_committed_external_blobs` 的 1 个调用点，在本树上就是上面 (1)–(3) 所引的 `:3287`、`:3394`、`:3633`、`:3725`、`:2902`、`:2914`、`:2926` 与 '
        '`src/runtime/compliance.mbt:1285`，没有别的；这三个文件里没有原始 `.execute(`、`.query(` 调用。'
        '不带写的回调（第 (9) 节）：after-dispatch 处理器（`src/runtime/controller.mbt:3654`；只读路 `:3084`）收到的 `AfterDispatchContext` 只有读方法，它的 `dispatch` 总是报 `NestedDispatch`'
        '（`src/runtime/pkg.generated.mbti:111`–`:128`，`src/runtime/post_commit.mbt:208`–`:222`）；提交后阶段里的记录变更副作用（`src/runtime/post_commit.mbt:862`）'
        '收到的 `SideEffectContext` 同样只有读方法（`src/runtime/pkg.generated.mbti:728`–`:741`）；`RuntimeHook::after_commit`（`src/runtime/post_commit.mbt:870`）'
        '只收到操作名与事件数组（`src/runtime/pkg.generated.mbti:909`），不是人口行。'
        '所以本行自己写什么由被派发交互的声明决定；调用方给的是交互名、载荷与幂等键，交互名须在 schema 里有声明。'
        '交互派发是唯一有交互声明、经准入、落事件行的写入口（任务文件背景「为什么这是一个写面问题」），本行就是这个入口。'
        '不带前提。与暂定类别（规则 C2）相同。'),
    'TR-130': ('A 批·入口', 'Controller::dispatch_internal', '交互之内的写（属第 2、3 项）',
        _A32 + _P32 + _FWD32 +
        '方法体 `src/runtime/controller.mbt:3814`–`:3828` 只调 TR-131 `Controller::dispatch`（`:3823`–`:3827`），'
        '把调用方给的 `InternalDispatchCredential` 放进派发选项（`options.with_internal_credential(credential)`，`:3826`），自身没有别的写（premises.txt 第 (3) 节）。'
        '凭据只在 TR-131 路上的内部可见性闸（`:3879`）起作用，不改变所写的对象。'
        '归类引 TR-131 的归类：交互之内的写；裁定步取两者中较晚的，两者都在 M-03 末。不带前提。与暂定类别（规则 C2）相同。'),
    'TR-004': ('A 批·入口', 'ManagedRuntime::dispatch', '交互之内的写（属第 2、3 项）',
        _A32 + _P32 + _FWD32 +
        '根门面方法 `src/facade.mbt:976`–`:983` 只调 `self.controller.dispatch(interaction_name, ctx, options~)`（`:982`，TR-131），参数原样传入，自身没有别的写（premises.txt 第 (3) 节）。'
        '归类引 TR-131 的归类：交互之内的写；裁定步取两者中较晚的，两者都在 M-03 末。'
        '与 TR-005 是孪生行：依据只在符号、`文件:行` 与被转发行上不同，被转发行由第 (3) 节同一条命令给出，合计 1 个判断。不带前提。与暂定类别（规则 C2）相同。'),
    'TR-005': ('A 批·入口', 'ManagedRuntime::dispatch_internal', '交互之内的写（属第 2、3 项）',
        _A32 + _P32 + _FWD32 +
        '根门面方法 `src/facade.mbt:988`–`:1003` 只调 `self.controller.dispatch_internal(...)`（`:997`，TR-130），凭据与选项原样传入，自身没有别的写（premises.txt 第 (3) 节）。'
        '归类引 TR-130 的归类：交互之内的写；裁定步取两者中较晚的，两者都在 M-03 末。'
        '与 TR-004 是孪生行：依据只在符号、`文件:行` 与被转发行上不同，被转发行由第 (3) 节同一条命令给出，合计 1 个判断。不带前提。与暂定类别（规则 C2）相同。'),
    'TR-132': ('A 批·入口', 'Controller::dispatch_event_source', '由声明驱动的框架写',
        _A32 + _P32 + _ENTRY32 +
        '方法体 `src/runtime/controller.mbt:4199`–`:4211` 只以深度 0 调私有的 `dispatch_event_source_with_post_commit_depth`（`:4205`）。'
        '后者（`:4214` 起）按名字在 schema 里查事件源、查不到报 `UnknownInteraction`（`:4224`–`:4226`），按该事件源的执行计划取是否落事件与隔离级（`:4246`–`:4248`）。'
        '本行自己的写（premises.txt 第 (4) 节）：'
        '(1) 计划要求落事件时，在事件源声明的实体 `es.entity_name` 上插入一行（`:4407`；附录 F `insert_entity_row_in_tx`）。'
        '行数据由 `build_event_source_row_data`（`:4123` 起）构造：实体是内建的交互事件实体时只写交互名、用户、载荷 JSON 与时间（`:4131`–`:4147`）；'
        '其余实体只拷贝载荷里该实体列映射中有的键（`:4157`–`:4163`），再由内核覆盖系统列（`:4164` 起）；写入前过 `derived_guard.check_write`（`:4255`），'
        '它只拒派生实体与派生字段（`src/runtime/protocol.mbt:1991` 起）。列映射含外键放在该实体上的各关系的外键属性（`src/storage/table_map.mbt:2483`–`:2485`；premises.txt 第 (11) 节），'
        '所以载荷可以按调用方给的值建出这些关系的连接（K4）；声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（K5）。'
        '(2) 幂等键的认领与结算（`src/runtime/controller.mbt:4361`–`:4362`、`:4492`–`:4493`；附录 F SW-011、SW-031）。'
        '经别的人口行做的写：调度器传播（`:4427`，TR-167）；第一阶段钩子与其后的传播（`:4437`，HX-074）；`RuntimeHook::before_commit`（`:4521`，HX-075）；'
        '提交后阶段（`:4583`，经 HX-057 注册的回调与 TR-142–TR-144）；留存维护（`:4597`，TR-164）。'
        '核对（premises.txt 第 (8)(9) 节）：附录 A 中所在声明为 `dispatch_event_source_with_post_commit_depth` 的 3 个调用点，在本树上就是上面所引的 `:4361`、`:4407`、`:4492`，没有别的。'
        'after-dispatch 处理器（`:4440`）收到的 `AfterDispatchContext`、提交后阶段里记录变更副作用收到的 `SideEffectContext` 都只有读方法，'
        '`RuntimeHook::after_commit` 只收到值，不带写（出处同 TR-131 依据中这一句）。'
        '所凭的声明：schema 的 `EventSource`（名字、实体、幂等参与方式）与它的执行计划（是否落事件、隔离级），被写实体的列映射，以及外键放在该实体上的关系。'
        '写集：附录 F `insert_entity_row_in_tx` 一行（K12 与它所引的 `ERStorage::create_in_tx` 一行：新行、K4 外键放在该实体上的关系的连接、K5 载荷、K6 id 序列）与 SW-011、SW-031 两行的全部对象。'
        '调用方选定的是事件源名（须有声明）、载荷值与幂等键。被写的实体是事件源声明的实体；可被写的关系是 schema 中外键放在该实体上的那些关系，可写的列是该实体列映射中的列，变更种类是插入，'
        '都由声明静态确定；调用方的值决定新行的字段与新连接连到哪条记录。按 P-1 口径 (a)，写集由声明静态确定，取值可以来自调用方。'
        'D-13 (iv)「实体属主不写别的关系的连接」管计算的实体属主与交给内核写入的计算输出（F-17 的 E3），D-11 (iv) 管计算绑定的自报值；事件源不是计算属主，本行不以这两款的修复为前提。'
        '按列名拷贝载荷、不经条件、策略与载荷校验，已登记为评审账本 OOS-01（`docs/write-surface-closure/write-surface-closure-review.md` 第 14 行，设计 D-09），不改变类别。'
        '不带前提。与暂定类别（规则 C7）相同。'),
    'TR-143': ('A 批·入口', 'PostCommitContext::dispatch_event_source', '由声明驱动的框架写',
        _A32 + _P32 +
        '接收者 `PostCommitContext` 是带私有字段的公开结构（`src/runtime/pkg.generated.mbti:626`；`driver`、`storage`、`controller` 等私有，`src/runtime/post_commit.mbt:233`–`:238`），'
        '全仓唯一的构造点是 `src/runtime/post_commit.mbt:687`，在外层事务提交之后交给经 HX-057 注册的回调（premises.txt 第 (4) 节），与已锁定的 TR-142 同一接收者。'
        '方法体 `:400`–`:424`：深度到 `max_post_commit_dispatch_depth` 即报错（`:406`），否则以深度加一调私有的 `Controller::dispatch_event_source_with_post_commit_depth`（`:418`–`:422`）。'
        'TR-132 也只以深度 0 调这个函数（`src/runtime/controller.mbt:4205`），该函数的非测试调用点只有这两处（第 (4) 节），所以两者是同一条事件源派发路，本行只多一个深度上限。'
        '它不是转发行（被调的是私有函数，不是人口里的另一行），有自己的写，与 TR-142 对 TR-131 的处理相同；本行的写即 TR-132 依据里的 (1)(2) 两项，'
        '经别的人口行做的写同 TR-132 所引各行，只按编号引用（契约 1 C 类「前提随结论」）。'
        '所凭的声明与写集同 TR-132 依据所写：附录 F `insert_entity_row_in_tx` 一行（含 K4 外键放在该实体上的关系的连接、K5 载荷）与 SW-011、SW-031 两行的全部对象；'
        '回调选定的是事件源名（须有声明）、载荷值与幂等键，被写的实体、关系、列与变更种类由声明静态确定、取值来自回调，判断与 TR-132 依据中那一句相同，'
        '不以 D-11 (iv) 或 D-13 (iv) 的修复为前提。不经准入一点同 TR-132（OOS-01）。'
        '不带前提。与暂定类别（规则 C7）相同。'),
    'TR-144': ('A 批·入口', 'PostCommitContext::erase_subject', '由声明驱动的框架写',
        _A32 + _P32 + _FWD32 +
        '接收者同 TR-143（经 HX-057 注册的回调在提交后收到）。方法体 `src/runtime/post_commit.mbt:429`–`:447`：深度到上限即报错（`:436`），'
        '否则调 TR-112 `Controller::erase_subject`（`:446`），主体种类、主体 id、模式与选项原样传入，自身没有别的写（premises.txt 第 (5) 节）。'
        '归类引 TR-112 的归类：由声明驱动的框架写；裁定步取两者中较晚的，两者都在 M-03 末。不带前提。与暂定类别（规则 C7）相同。'),
    'TR-112': ('A 批·入口', 'Controller::erase_subject', '由声明驱动的框架写',
        _A32 + _P32 + _ENTRY32 +
        '方法体 `src/runtime/compliance.mbt:2285`–`:2343`：主体种类或 id 为空即报错；否则在框架可重试事务里（`:2314`）调私有的 `erase_subject_in_tx`（`:2319`；定义 `:1305` 起），'
        '提交后回收被擦除行引用的大对象（`:2336`；`reclaim_committed_external_blobs` 在 `:1285` 调 `ExternalBlobStore::delete`，汇点 S5），再以脱敏后的事件调 `after_commit`（`:2340`）。'
        '本行自己的写（premises.txt 第 (5)(10) 节）都在 `erase_subject_in_tx` 里，被写的行按选法分三种：'
        '(a) schema 为该主体种类声明的 `@pii` 绑定（`plan.pii_bindings_for_subject`，`:1336`）所在的实体与关系中主体匹配的行，按模式 `Erase` 删除、`Pseudonymize(token)` 改写绑定列'
        '（分支在 `:1480`、`:1822`、`:1933`）：关系的连接（`:1837`–`:1838` SW-029，`:1888`–`:1889` SW-039）与实体行（`:2044`–`:2045` SW-027，`:2098`–`:2099` SW-036）；'
        '(b) 交互事件行：在内建的 `_InteractionEvent_` 与 schema 中各交互声明的 `event_entity_name` 这些事件实体里（`:1532`–`:1537`），'
        '`user_id` 等于主体 id、或 `payload_json`、`result_ids_json` 以带边界的记号含主体 id 的行（`:1547`–`:1600`，`text_mentions_subject_id` 在 `:617`），'
        '不论主体种类、也不论该事件实体有无 `@pii` 列，两种模式都删除（`:1725`–`:1738`，经同一处 `:2044` 的 SW-027），正在派发的那一行除外；'
        '其中 `_InteractionEvent_` 里没有匹配 `@pii` 列的行，删除不进入传播（`:1975`–`:1978`、`:2024`–`:2030`），其余随事实变更传播；'
        '(c) 框架表 `_DispatchIdempotency_` 中幂等键、结果或上下文以同样的记号含主体 id 或 (b) 中被删事件 id 的行（`:2196`–`:2236`，候选由 `find_dispatch_idempotency_candidates_in_tx` 在 `:2201` 读出），'
        '删除（`:2237`–`:2238`，SW-026），当前派发自己的键除外。'
        '核对（premises.txt 第 (8) 节）：附录 A 中所在声明为 `erase_subject_in_tx` 的 5 个与 `reclaim_committed_external_blobs` 的 1 个调用点，在本树上就是上面所引的 '
        '`:1837`、`:1888`、`:2044`、`:2098`、`:2237` 与 `:1285`，没有别的；`after_commit`（`:2340`）是 `RuntimeHook` 的方法，只收到操作名与事件数组（`src/runtime/pkg.generated.mbti:909`），不是人口行。'
        '经别的人口行做的写：调度器传播（`src/runtime/compliance.mbt:2177`，TR-167）；第一阶段钩子与其后的传播（`:2186`，HX-074）；`PiiErasureHook`（`:2256`，HX-071、HX-072）；`RuntimeHook::before_commit`（`:2262`，HX-075）。'
        '所凭的声明：schema 的 `@pii` 注解（主体种类、主体键路径与列）、实体与关系的定义、各交互声明的事件实体；另有框架表 `_DispatchIdempotency_`。'
        '写集：附录 F SW-027、SW-029、SW-036、SW-039、SW-026 各行点名的记录与「由声明决定」的全部对象，加上提交后对被引用载荷的删除（S5）。'
        '调用方选定的是主体种类、主体 id 与模式（含假名记号）。在 (a) 里，被写的实体、关系与列由该主体种类的 `@pii` 声明决定；在 (b)(c) 里，被写的是 schema 声明的事件实体与框架表，变更种类是删除；'
        '被写的记录由调用方给的主体 id 选出，(b)(c) 的选法是上述记号匹配，不受主体种类与 `@pii` 声明限制。'
        '实体、关系、列与变更种类都由声明与框架静态确定，取值来自调用方，按 P-1 口径 (a) 成立；D-11 (iv)、D-13 (iv) 管计算的属主与输出，本行不以它们的修复为前提。'
        '不带前提。与暂定类别（规则 C7）相同。'),
    'TR-128': ('A 批·入口', 'Controller::setup_with_mode', '由声明驱动的框架写',
        _A32 + _P32 + _ENTRY32 +
        '方法体 `src/runtime/controller.mbt:2079`–`:2127`（premises.txt 第 (6) 节）：没有设置钩子时 `Attach` 模式跳过初始化（`:2086`）；'
        '有设置钩子时依次调 `before_setup`（`:2091`，HX-078），按返回值整体返回或跳过初始化（`:2092`–`:2093`）。'
        '不跳过时调 `ERStorage::setup`（`:2101`，SN-007），调已注册钩子的 `on_setup`（`:2105` HX-073，`:2108` HX-062），'
        '在框架事务里（`:2112`）调 `Scheduler::initialize_all_with_async_hooks`（`:2113`，TR-165）为调度器的每个 handle 写初值；最后调设置钩子的 `after_setup`（`:2125`，HX-079）。'
        '本行的写都经上述人口行做：建表、约束与索引由 SN-007 按 schema 声明静态确定，不写行；初值由 TR-165 与计算族的行在 M-04 末裁定，与已锁定的 TR-001、TR-164 的处理相同；'
        '钩子的写由 HX-062、HX-073、HX-078、HX-079 与实现它们的行裁定。调用方给的只有模式与是否忽略不支持的索引方法，本行自身不选定任何写的对象。'
        '所凭的声明：schema 的实体、关系、属性、约束与索引；计算绑定（经 TR-165）。'
        '写集：本行自身不调附录 F 的任何一行；经 TR-165 的写集按计算族各行（TR-150–TR-162）依据中按附录 F 写的写集一句。'
        '与已锁定的 TR-001 的依据一致：TR-001 按本行与 TR-129 的方法体写出的四种写，与上面逐条相同。不带前提。与暂定类别（规则 C7）相同。'),
    'TR-129': ('A 批·入口', 'Controller::setup', '由声明驱动的框架写',
        _A32 + _P32 + _ENTRY32 +
        '方法体 `src/runtime/controller.mbt:2133`–`:2160`（premises.txt 第 (6) 节）：有设置钩子时转给 TR-128（`:2135`–`:2136`）；'
        '否则调 `ERStorage::setup`（`:2138`，SN-007），调已注册钩子的 `on_setup`（`:2142` HX-073，`:2145` HX-062），'
        '在框架事务里（`:2149`）调 `Scheduler::initialize_all_with_async_hooks`（`:2150`，TR-165），与 TR-128 不跳过初始化的分支相同。'
        '本行的写都经上述人口行做：SN-007 按 schema 声明建表，不写行；初值由 TR-165 与计算族的行在 M-04 末裁定，与已锁定的 TR-001、TR-164 的处理相同；钩子的写由 HX-062、HX-073 与实现它们的行裁定。'
        '调用方不给任何参数，本行自身不选定任何写的对象。所凭的声明：schema 的实体、关系、属性、约束与索引；计算绑定（经 TR-165）。'
        '写集：本行自身不调附录 F 的任何一行；经 TR-165 的写集按计算族各行（TR-150–TR-162）依据中按附录 F 写的写集一句。'
        '与已锁定的 TR-001 的依据一致。不带前提。与暂定类别（规则 C7）相同。'),
})

_TXH32 = ('共用条件（premises.txt 第 (7) 节）：本组各行是 `pub(open)` trait（`src/runtime/pkg.generated.mbti:861` `AsyncTaskLifecycleHook`、`:889` `PiiErasureHook`、`:905` `RuntimeHook`）的方法，'
          '参数里可写的只有内核的事务连接 `&@driver.TransactionConn`，其余参数的类型都不在句柄基础集（第 1 节 (x)）里：字符串、`ComputationTarget`（`:321` 起，变体只含字符串）、`@json.Json`、'
          '事件数组（`before_commit` 收到的是派发中的事件数组本身，`src/runtime/controller.mbt:3755`）、`PiiErasureMode`、`PiiErasureHookContext`（`src/runtime/pkg.generated.mbti:593` 起，`pub(all)`，只有值字段）。钩子由不带能力参数的 `register_async_hook`、`register_hook`、`register_pii_erasure_hook`'
          '（`:413`、`:420`、`:421`）注册，内核在自己的事务里调用它们。持有事务连接就能在内核的事务里执行任意 SQL，不经任何声明；'
          '本任务不关闭开放 trait 与回调参数里的事务连接：它属 P-4 (c)，登记为评审账本 OOS-03（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行），另立任务。'
          '按契约 1 C 类「只交出句柄」一条，剩下的写是原始 SQL；按「前提随结论」，只交出事务连接的行不因别的行关闭而改变，不带前提。与已锁定的 HX-002、HX-078 同一处置。')
def _txh32(n, sig, site):
    return (_A32 + _P32 + _TXH32 +
            f'本行：`src/runtime/pkg.generated.mbti:{n}` `{sig}`；内核调用点之一 `{site}`（第 (7) 节）。'
            'HX-063–HX-065、HX-071、HX-072、HX-075 六行是孪生行：依据只在符号、`文件:行` 与第 (7) 节同一组命令给出的签名和调用点上不同，合计 1 个判断。'
            '不带前提。与暂定类别（规则 C1）相同。')
ROWS.update({
    'HX-063': ('A 批·只交出事务的钩子方法', 'trait AsyncTaskLifecycleHook::on_sync_output_produced', '范围外并已登记',
        _txh32(864, 'on_sync_output_produced(Self, &@driver.TransactionConn, String, ComputationTarget, String?)', 'src/runtime/scheduler.mbt:1534')),
    'HX-064': ('A 批·只交出事务的钩子方法', 'trait AsyncTaskLifecycleHook::on_async_scheduled', '范围外并已登记',
        _txh32(865, 'on_async_scheduled(Self, &@driver.TransactionConn, String, ComputationTarget, String?, @json.Json)', 'src/runtime/scheduler.mbt:1529')),
    'HX-065': ('A 批·只交出事务的钩子方法', 'trait AsyncTaskLifecycleHook::on_mutations_propagated', '范围外并已登记',
        _txh32(866, 'on_mutations_propagated(Self, &@driver.TransactionConn, Array[@storage.RecordMutationEvent])', 'src/runtime/scheduler.mbt:2355')),
    'HX-071': ('A 批·只交出事务的钩子方法', 'trait PiiErasureHook::on_erase_subject', '范围外并已登记',
        _txh32(890, 'on_erase_subject(Self, &@driver.TransactionConn, String, String, PiiErasureMode)', 'src/runtime/protocol.mbt:1653')),
    'HX-072': ('A 批·只交出事务的钩子方法', 'trait PiiErasureHook::on_erase_subject_with_context', '范围外并已登记',
        _txh32(891, 'on_erase_subject_with_context(Self, &@driver.TransactionConn, PiiErasureHookContext)', 'src/runtime/controller.mbt:1453')),
    'HX-075': ('A 批·只交出事务的钩子方法', 'trait RuntimeHook::before_commit', '范围外并已登记',
        _txh32(908, 'before_commit(Self, &@driver.TransactionConn, Array[@storage.RecordMutationEvent])', 'src/runtime/controller.mbt:3755')),
})

# TR-001: conditional lock released in place (cycle 30 acceptance: released when TR-128, TR-129 are classified in line
# with its basis). Class and step unchanged.
_TR001_CLS = '由声明驱动的框架写'
assert ROWS['TR-001'][2] == _TR001_CLS
ROWS['TR-001'] = (ROWS['TR-001'][0], ROWS['TR-001'][1], _TR001_CLS, ROWS['TR-001'][3] +
    _A32 + _P32 + '条件锁定解除：TR-128、TR-129 在本批归由声明驱动的框架写，依据按各自的方法体'
    '（`src/runtime/controller.mbt:2079`–`:2127`、`:2133`–`:2160`，与上文所引行号相同）写出与上文 (1)–(4) 相同的四种写，与本行的依据一致；'
    '按上文「归类 TR-128、TR-129 的一步须与本行一致」，条件锁定在本步解除，归类与裁定步不变。')

# ================================================================ M-03 step (4), batch B (cycle 34)
# Row-by-row semantic adjudication on the adjudication commit 2997531 (its src/ is that of 49bba66). Positions in the
# texts below are on that commit, not on 0a81e35 (the tree of the position column). The command outputs cited as
# premises.txt are evidence/cycle-34/premises.txt (script evidence/cycle-34/premises.sh).
# The twelve rows of N-43 are re-adjudicated in place (design contract 1 C 「里程碑末的重裁」): each keeps its group
# and its earlier basis; the text appended starts with the marker _A34. HX-057 is adjudicated by contract 1 C
# 「交出对象剩下的写分属两类以上」 (review c32) and gets its own group.
GROUPS += [
    ('M-03 第 (4) 步', 'B 批·重裁',
     '`evidence/cycle-34/premises.sh` 的输出 `evidence/cycle-34/premises.txt` 第 (1)–(6) 节（逐行重裁，不按共用条件成组）',
     '无：N-43 的 12 行（HX-002、HX-042、HX-044–HX-051、HX-124、SN-007）就地重裁，归类与依据仍在各自原组（driver、存储与 driver 直接交出、改绑、storage 非 DML），'
     '本组不列行。判断数：HX-042、HX-047、HX-002、HX-050、HX-051、HX-124、SN-007 各 1 个，孪生的 HX-044–HX-046 合 1 个、HX-048–HX-049 合 1 个，共 9 个',
     9),
    ('M-03 第 (4) 步', 'B 批·交出对象分属两类以上',
     '`evidence/cycle-34/premises.sh` 的输出 `evidence/cycle-34/premises.txt` 第 (0)(7)(8)(8b)(9) 节（设计契约 1 C 类「交出对象剩下的写分属两类以上」的三条理由）',
     '无：本条第一次使用，1 行；同形的 HX-087 按复评 c32 留在 M-06 末，`ComputationContext` 的 47 个交出行在 M-04 末',
     1),
]

_A34 = '裁定：第 34 圈，位置取自 2997531。'
_P34 = '（M-03 第 (4) 步 B 批，就地重裁；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-34/premises.txt`）'
_NOPREM34 = '按契约 1 C 类「前提随结论」，只交出事务连接或 driver 的行，剩下的写是原始 SQL，不因别的行关闭而改变，不带前提。'
_DRV34 = ('复核 1 节 (viii)-2 的共用条件（premises.txt 第 (1)(1b) 节）：(b) 在本树上变为 driver 包另导入 `fluxionlab/axiom/internal/kernel`'
          '（`src/driver/pkg.generated.mbti:4`–`:8`，`src/driver/moon.pkg:1`–`:6`），这是第 29 圈比对报出 (viii)-2 输出变化的原因。'
          '该包的公开面只有不透明类型 `Cap` 与 `Cap::mint()`（`src/internal/kernel/pkg.generated.mbti`），自身不导入任何包（`src/internal/kernel/moon.pkg` 只有 `supported_targets` 一行）；'
          'driver 包的非测试代码只在 `with_transaction` 的参数类型里用它（`src/driver/traits.mbt:46`，HX-043 已加闸）。'
          '所以 driver 包仍看不到 `storage`、`runtime` 的任何值，它交出的句柄仍只能是按调用方给的位置新开的 driver、在调用方的 driver 上开的事务，或 trait 实现方自己的事务；共用条件成立。'
          '(a) 的成员在本树上的 `.mbti` 行：HX-042 `src/driver/pkg.generated.mbti:21`，HX-043 `:23`（带 `@kernel.Cap`，根门面的重导出已撤出），HX-044 `:94`，HX-045 `:130`，HX-046 `:131`，HX-047–HX-049 `:148`–`:150`。'
          '内核持有的 driver 交出的位置 HX-054 `Controller::driver`、HX-055 `Controller::read_replica_driver` 在本树上带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:381`、`:408`，premises.txt 第 (2) 节），不经本组的行。')
_VIII4_34 = ('复核 1 节 (viii)-4 的共用条件（premises.txt 第 (2) 节）：本树上 `src/driver` 之外以返回值或公开字段交出 `ERStorage`、`TransactionConn` 或 driver 的 `.mbti` 行是 '
             '`src/async_computations/pkg.generated.mbti:54`（HX-001）、`:55`（HX-002）、`src/migration/pkg.generated.mbti:359`（HX-050）、`:363`（HX-051），'
             '以及带 `@kernel.Cap` 的 `src/runtime/pkg.generated.mbti:381`（HX-054）、`:408`（HX-055）、`:439`（HX-127，取代 HX-053）；'
             '`ERStorage::new`、`ERStorage::with_blob_store`（HX-080、HX-081）返回 `Self`（`src/storage/pkg.generated.mbti:299`、`:314`）。'
             '`Controller` 的公开字段只剩 `schema`、`derived_guard`、`config`，HX-053 不再是公开字段，这是第 29 圈比对报出 (viii)-4 输出变化的原因；'
             '`ERStorage` 仍不持有 driver（`src/storage/er_storage.mbt:7`–`:17`）。共用条件对本行仍成立。')

assert all(ROWS[_r][2] == '范围外并已登记' for _r in ('HX-002', 'HX-042', 'HX-044', 'HX-045', 'HX-046', 'HX-047', 'HX-048', 'HX-049', 'HX-050', 'HX-051', 'HX-124'))
assert ROWS['SN-007'][2] == '由声明驱动的框架写'
_B34 = {
    'HX-042': _DRV34 +
        '本行：`src/driver/pg_common.mbt:461` 起的方法体与上文所写相同，本树上的位置是取测试库基址 `:466`、库名前缀 `axiom_test_` `:469`、建库 `:493`、'
        '用 `PostgresDriver::open` 开 driver `:503`、交给回调 `:509`、删库 `:513`。交出的仍是本函数新开、连着新建空库的 driver，没有内核对象持有它；'
        '根门面的同名重导出在 `src/pkg.generated.mbti:216`。' + _NOPREM34 +
        '归类不变：范围外并已登记（OOS-05，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行）。',
    'HX-047': _DRV34 +
        '本行：`pub(open)` trait `DatabaseDriver`（`src/driver/traits.mbt:25`）的方法（`:30`），在 `Self` 上开事务并返回事务连接；同一 trait 的 `query`、`execute` 在 `src/driver/pkg.generated.mbti:146`–`:147`。'
        '能调用它的是已持有该 driver 的一方，不扩大能力；上文所引的 HX-054 在本树上加闸（见上），内核持有的 driver 不再经不带能力参数的公开符号交出。' + _NOPREM34 +
        '归类不变：范围外并已登记（OOS-05，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行）。',
    'HX-050': _VIII4_34 +
        '本行（premises.txt 第 (4) 节）：`src/migration/fault_injector.mbt:473`–`:477` 返回私有字段 `inner`（`:381`）；类型仍是含私有字段的 `pub struct`（`:380`–`:383`），只经 `wrap`（HX-051，`:394` 起，`:405` 赋值）取得；'
        '内核的非测试代码仍不调用 `wrap`（`git grep -n -E \'FaultInjectingDriver::wrap\\(\' HEAD -- \'src/*.mbt\' \':!*_test.mbt\' \':!*_wbtest.mbt\'` → 只有定义行 `:394`）。'
        '交回的仍是调用方自己交给 `wrap` 的 driver，不是内核持有的对象。' + _NOPREM34 +
        '归类不变：范围外并已登记（OOS-05，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行）。',
    'HX-051': _VIII4_34 +
        '本行（premises.txt 第 (4) 节）：`src/migration/fault_injector.mbt:394` 起用调用方给的 `inner` driver 与故障注入配置构造包装（`:405`），返回 `Self`；'
        '包装的 `DatabaseDriver` 实现（`:538` 起至 `:627` 起的 `close`）把查询、执行、开事务等转给 `inner`，只在配置的位置注入故障。'
        '内核的非测试代码不调用本函数（检索同 HX-050）；根门面重导出类型 `FaultInjectingDriver`（`src/facade.mbt:505`，`src/pkg.generated.mbti:589`）。'
        '交出的包装能做的就是调用方自己的 driver 能做的。' + _NOPREM34 +
        '归类不变：范围外并已登记（OOS-05，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行）。',
    'HX-002': _VIII4_34 +
        '本行（premises.txt 第 (3) 节）：`AsyncCleanupHookContext` 仍是 `pub(all) struct`（`src/async_computations/pkg.generated.mbti:53`–`:61`），'
        '字段 `tx` 填的是 `cleanup_async_tasks`（TR-014，同文件 `:87`）为每张任务表开的框架可重试事务（`src/async_computations/engine.mbt:1269`–`:1276` 交入，`:1124` 放进上下文，`:1131` 调回调）；'
        '同一上下文的 `storage` 字段现在由带能力参数的访问器取得（`:1123` `controller.storage(@kernel.Cap::mint())`），那是 HX-001 的事。'
        '持有 `&TransactionConn` 仍能在内核的事务里执行任意 SQL，不经任何声明。' + _NOPREM34 +
        '归类不变：范围外并已登记（OOS-03，`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行）。',
    'HX-124': '复核（premises.txt 第 (5) 节）：本方法 `src/runtime/pkg.generated.mbti:435`，签名不带能力参数；方法体 `src/runtime/controller.mbt:1146`–`:1151` 把私有字段 `read_replica_driver`（`:1064`）换成调用方给的 driver 或 `None`（`:1150`）。'
        '`git grep -n -E \'read_replica_driver\' HEAD -- \'src/*.mbt\' \':!*_test.mbt\' \':!*_wbtest.mbt\'` → 13 行，与上文同构：`src/facade.mbt:651`、`:662`；`src/runtime/controller.mbt:1064` 字段，`:1098`、`:3833` 文档注释，'
        '`:1105`、`:1122` 构造，`:1146`、`:1150` 本方法，`:1155`、`:1159` 访问器 HX-055（D-15 加闸，`.mbti` 见下），`:3891` 读取，`:3895` 报错文本；HX-055 的签名 `src/runtime/pkg.generated.mbti:408` 带 `@kernel.Cap`。'
        '字段在构造与本方法之外仍只在 `src/runtime/controller.mbt:3891` 被读：计划为 `ExecutionMode::ReadOnlyQuery` 且 `route_to_read_replica` 时（`:3889`–`:3904`），包成 `ReadExecutor::Driver(target_driver)` 交给 `execute_readonly_get_dispatch`（`:3905`–`:3906`；定义 `:3036` 起）。'
        '`ReadExecutor` 仍是 `priv enum`（`src/runtime/read_query.mbt:5`–`:8`）；该文件对存储的调用只有读方法（`find`、`find_one`、`find_relations`、`get_global_value`、`count`、`aggregate`、`find_page`、`hydrate_equi_joins` 及各自的 `_in_tx` 形式）与纯函数 `bool_exp_to_match_exp`，'
        '没有原始 `.execute(`、`.query(`；持有它的字段仍不公开（`git grep -n -E \'reader : ReadExecutor\'` → 6 行，3 个 `priv` 字段与 3 个函数参数）；'
        '`$D` 的 `all-edges2.tsv`、`s5-edges.tsv`、`storage-edges.tsv`、`rebind-edges.tsv` 上 `execute_readonly_get_dispatch|execute_get_query|ReadExecutor` 各为 0。'
        '与上文相比的变化（第 29 圈比对报出 `type Controller` 不同）：访问器 HX-055 已加闸，内核持有的这个 driver 不再经不带能力参数的符号交出；`Controller` 的其余改动（`storage` 字段私有、HX-054 加闸）不涉及本字段。'
        '换上的 driver 仍由调用方给，替换它只改变只读查询读到哪里，不改任何存储对象，也不改任何写集。不带前提。'
        '归类不变：范围外并已登记（OOS-13，`docs/write-surface-closure/write-surface-closure-review.md` 第 37 行；设计 D-17 (ii)）。',
    'SN-007': '复核（premises.txt 第 (6) 节）：签名仍不带能力参数（`src/storage/pkg.generated.mbti:303`；设计 D-03 写明 `setup` 不加闸）。方法体 `src/storage/er_storage.mbt:527`–`:618` 与上文同构，只发 DDL 与序列同步：'
        '建表 `:545`，延迟外键 `:555`，实体索引与约束 `:567`，连接表 `:582`，框架表 `:590`、`:591`，PostgreSQL 上建序列 `:594`–`:598` 并按已有最大 id 推进 `:602`–`:607`，SQLite 上只读出最大 id（`:613`–`:615`）。'
        'storage 包非测试源码里 `ALTER` 仍只在 `src/storage/sql_compiler.mbt:237`，没有 `DROP`；`table_map` 仍由 `EntityToTableMap::from_schema(schema)` 编译（`src/storage/er_storage.mbt:46`）。'
        '与上文相比的变化只在「内核把自己持有的 `ERStorage` 交到调用方手里的位置」（第 29 圈比对报出 HX-053 所在的 `type Controller` 不同）：本树上 `Controller.storage` 是私有字段，取它的访问器 HX-127 `Controller::storage`（`src/runtime/pkg.generated.mbti:439`）带 `@kernel.Cap`。'
        '九份 `.mbti` 中 `@storage.ERStorage` 出现在 `ERStorage::` 自身方法之外的位置是：公开字段 `src/async_computations/pkg.generated.mbti:54`（HX-001，填的是 `controller.storage(@kernel.Cap::mint())`，`src/async_computations/engine.mbt:1123`），'
        '开放 trait 方法参数 `src/runtime/pkg.generated.mbti:862`、`:906`、`:917`、`:918`（HX-062、HX-073、HX-078、HX-079），把它作参数接收的 `:236`、`:705`、`:706`、`:711`、`:712` 与 `src/computations/pkg.generated.mbti:222`（HX-052、TR-165–TR-168、TR-071），以及 HX-127。'
        '所以交到调用方手里的位置是 HX-001、HX-062、HX-073、HX-078、HX-079，比上文少了 HX-053。`setup` 在这些句柄上做的仍只是按内核编译过的 schema 建表；配开放 trait 方法参数交来的内核 driver 时，那个 driver 上本来就能执行任意原始 SQL（OOS-03），`setup` 不增加能力。'
        '调用方只给 driver 与 `ignore_unsupported_index_methods`，选不了写集；按 P-1 口径 (a)，写集由 schema 声明静态确定。不带前提。归类不变：由声明驱动的框架写。',
}
for _r in ('HX-044', 'HX-045', 'HX-046'):
    _B34[_r] = (_DRV34 + '本行：定义 ' + {'HX-044': '`src/driver/pg_native.mbt:524`、`src/driver/pg_js.mbt:652`（按调用方给的 `url` 新开连接池）',
                                       'HX-045': '`src/driver/sqlite_native.mbt:162`、`src/driver/sqlite_js.mbt:307`（按调用方给的 `path` 打开 SQLite 库）',
                                       'HX-046': '`src/driver/sqlite_native.mbt:156`、`src/driver/sqlite_js.mbt:301`（新开内存库，方法体只调 `SqliteDriver::open`）'}[_r] +
                '，premises.txt 第 (1b) 节。交出的 driver 由应用自己打开；`Controller::new` 仍按参数接收应用的 driver（`src/runtime/pkg.generated.mbti:398`），应用交出之后仍持有它。' + _NOPREM34 +
                'HX-044–HX-046 三行是孪生行：依据只在符号与 `文件:行` 上不同，由第 (1b) 节同一条命令给出，合计 1 个判断。'
                '归类不变：范围外并已登记（OOS-05，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行）。')
for _r, _m, _n in (('HX-048', 31, 149), ('HX-049', 32, 150)):
    _B34[_r] = (_DRV34 + f'本行：`pub(open)` trait `DatabaseDriver` 的方法（`src/driver/traits.mbt:{_m}`，`src/driver/pkg.generated.mbti:{_n}`），参数交出 `&TransactionConn`，收到它的是 trait 的实现方，'
                '实现方就是 driver 本身，已能在 `execute`、`query`（`src/driver/pkg.generated.mbti:146`–`:147`）上执行任意 SQL，参数里的事务连接不给它更多能力；应用自己实现这个 trait 正是 OOS-05 登记的对象。' + _NOPREM34 +
                'HX-048、HX-049 两行是孪生行：依据只在符号与 `文件:行` 上不同，由第 (1b) 节同一条命令给出，合计 1 个判断。'
                '归类不变：范围外并已登记（OOS-05，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行）。')
assert len(_B34) == 12
for _r, _t in _B34.items():
    ROWS[_r] = (ROWS[_r][0], ROWS[_r][1], ROWS[_r][2], ROWS[_r][3] + _A34 + _P34 + _t)

ROWS.update({
    'HX-057': ('B 批·交出对象分属两类以上', 'Controller::register_post_commit', '非人口成员',
        _A34 + '（M-03 第 (4) 步 B 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-34/premises.txt`）'
        '按设计契约 1 C 类「交出对象剩下的写分属两类以上」（复评 c32）裁定。本行经回调参数交出 `PostCommitContext`；方法体只按交互名把回调存入列表，不写库（`src/runtime/post_commit.mbt` 中 `Controller::register_post_commit`，premises.txt 第 (9) 节）。'
        '被交出类型的写方法所在行 TR-142 归交互之内的写，TR-143、TR-144 归由声明驱动的框架写，剩下的写分属两类，上一条「只交出句柄」不适用。三条理由：'
        '(1) 交出位置（第 (7) 节；命令 `grep -nE \'(^|[^A-Za-z0-9_])PostCommitContext([^A-Za-z0-9_]|$)\' src/pkg.generated.mbti src/*/pkg.generated.mbti | grep -vE \':(pub (async )?fn PostCommitContext::|pub (\\([a-z]+\\) )?struct PostCommitContext |pub impl .* for PostCommitContext$)\'`）→ 2 行：'
        '本行的回调参数 `src/runtime/pkg.generated.mbti:423` 与根门面的类型重导出 `src/pkg.generated.mbti:845`；没有返回值、公开字段或开放 trait 方法参数位置。'
        '(2) 公开方法与字段（第 (0)(8)(8b) 节）。12 个公开方法中 `dispatch`、`dispatch_event_source`、`erase_subject` 是 TR-142、TR-143、TR-144；'
        '其余 9 个（`aggregate`、`count`、`find_one`、`find_page`、`find_records`、`find_relations`、`get_global_value`、`hydrate_lookups`、`now_ms`）不在人口里，也不到达汇点集：'
        '`$D` 的 `all-edges2.tsv`、`s5-edges.tsv` 上含 `PostCommitContext` 的边只以这 3 个方法为调用方，`storage-edges.tsv`、`rebind-edges.tsv`、`writeset-edges.tsv` 上为 0；'
        '本树上的方法体（`src/runtime/post_commit.mbt:233`–`:600`）对私有字段的使用只有 `ERStorage` 的读方法与 `ReadExecutor::Driver(…).hydrate_lookups`（`:258`–`:360`、`:470`–`:572`）和三处转入 `Controller`（`:388`、`:418`、`:446`），'
        '没有原始 `.execute(`、`.query(`、`_in_tx(`、`put`、`delete` 调用。`impl RecordReader for PostCommitContext` 的 trait（`src/runtime/pkg.generated.mbti:894`–`:903`）只有读方法与 `now_ms`，实现即上面 `src/runtime/post_commit.mbt:470`–`:572` 的读。'
        '公开字段是 `interaction_name`、`event_id`（字符串）、`interaction_ctx`（`InteractionContext`）、`mutations`（`Array[@storage.RecordMutationEvent]`）、`after_dispatch_context`（`Map[String, @json.Json]`），'
        '类型都不在句柄基础集里（第 (0) 节：在 `0a81e35` 上派生的 50 个类型里只有 `PostCommitContext` 本身），没有自己成行的字段。三个数据字段交出后可被回调改动，内核读同一对象的位置是：'
        '`interaction_ctx`：唯一构造点 `src/runtime/post_commit.mbt:687` 填入的是派发路的 `redacted_ctx`（`src/runtime/controller.mbt:4027`、`:4560`），它只传给 `run_post_commit_phase`（`:4065`、`:4585`），'
        '该函数在回调之后只把 `mutations` 交给记录变更副作用与 `after_commit`，不再读它（`src/runtime/post_commit.mbt:837`–`:876`），派发结果里也没有它；业务事务一路相同（`src/runtime/business_transaction.mbt:1860`–`:1881`）。内核不据以写入。'
        '`mutations`：回调之后交给记录变更副作用（`src/runtime/post_commit.mbt:862`；`SideEffectContext` 只有读方法，见 TR-131 依据）与各 `RuntimeHook::after_commit`（`:870`），'
        '内核的三个实现都不读事件数组（`src/async_computations/external_process.mbt:1550`、`src/async_computations/outbox.mbt:2359`、`src/async_computations/scheduled_trigger.mbt:1403`，参数为 `_events`，方法体为 `()`）；'
        '同一对象放进派发结果（`src/runtime/controller.mbt:4099`、`:4619`；`src/runtime/business_transaction.mbt:1872`）。读派发结果这两个字段的内核代码只有调度器的到期排空（第 (8b) 节的 `git grep`；'
        '`DispatchResult` 的读方法 `src/runtime/controller.mbt:96`、`:115`、`:157` 没有内核调用方）：`src/async_computations/scheduled_trigger.mbt:3505`–`:3509` 从 `res.mutations` 取宿主的新到期时间与是否改动了控制列；'
        '路 B（`:3536` 起，`:3539` 匹配新到期时间）据新到期时间调只读的 `confirm_trigger_rescheduled_pending`（`:3300` 起，只有一条 `SELECT`，`:3307`、`:3321`），数据库里那一行确实已是待触发、尝试数 0、到期时间相符时才短路返回；'
        '「是否改动了控制列」只传给路 A 的 `reschedule_trigger_via_defer_signal`（`:3124` 起，在 `:3211` 决定改写 `_ScheduledTrigger_` 行之前是否先读状态）；另两处只取长度计数（`:3562`、`:3588`）。'
        '`after_dispatch_context`：同一对象放进派发结果（`src/runtime/controller.mbt:4108`、`:4628`；`src/runtime/business_transaction.mbt:1881`），排空的路 A 读其中的保留键（`src/runtime/controller.mbt:440`–`:441`，调用点 `src/async_computations/scheduled_trigger.mbt:3513`），'
        '据以改期正在排空的 `_ScheduledTrigger_` 行（复评 c32 的探针 `evidence/cycle-33/review-c32/05-post-commit-defer-probe.txt`）。'
        '后两个字段被回调改动时，内核据以写入的是调度器到期排空这一已成行入口（TR-038、TR-039；TR-006 转发）的写：被写的是 `_ScheduledTrigger_` 中正在排空的那一行，写集由定时触发的声明与框架表静态确定，'
        '回调只提供改期时间，或在「触发」「改期」两种写之间选一种，不给新的写入对象；按 P-1 口径 (a) 属条件 2 的第二种情形，已登记为评审账本 OOS-20（`docs/write-surface-closure/write-surface-closure-review.md` 第 76 行，其中写明 `res.mutations` 同样被路 B 读取），'
        '是否属缺陷（派发结果交给后提交回调时应是只读副本）由 OOS-20 记为未定。条件 2 成立。'
        '(3) 写方法所在各行 TR-142、TR-143、TR-144 都已锁定（第 30、32 圈），依据写明唯一构造点 `src/runtime/post_commit.mbt:687` 与私有字段 `driver`、`storage`、`controller`（`:233`–`:244`；TR-144 的依据写「接收者同 TR-143」）；'
        '本树上非测试的构造点仍只有这一处（第 (9) 节）。条件 3 成立。'
        '三条成立，`PostCommitContext` 按设计契约 1「句柄基础集 · 排除」从句柄基础集排除（同 D-05 对 `Controller` 的做法）；本行只因交出它而成行，归类「非人口成员」，处置「不适用」，不计入未归类数。'
        '是否成员由 M-07 第 (2) 步的重新派生确定，派生的排除名单加入 `PostCommitContext`。'
        '前提：TR-142、TR-143、TR-144 的裁定（条件 3 陈述了它们的状态）；裁定步取三行中最晚的一个，三行在附录 H 都是「不再裁定」，本行同（附录 H 规则 L5）。'),
})

# One input file per adjudication batch (classified.d/*.py): each appends to GROUPS and ROWS of this module.
# AGAIN of a batch: rows locked before, adjudicated again in place, id -> (class, text appended to the basis). Such a row
# keeps its group; its class here is the new one. Instead of a text to append it may be a function that takes the basis and
# gives the new one, for a row whose sentences or positions no longer hold. A row locked in calibration.py is not in ROWS and is changed in apply().
# A later file may name a row that an earlier one adjudicated again: it is given what the earlier one left. Files are taken in the plain order of
# their names (c55-r2 after c55-r1, but c55-r10 before c55-r2). A function should assert the last marker 裁定：第 N 圈，位置取自 … it expects, so that a
# file named out of order stops here. One file may name a row once: a key written twice in AGAIN is an error, not the last one taken.
# For that, every dict display to the right of `AGAIN =` is made a _Once, nested ones too; AGAIN.update() and |= are not covered.
AGAIN = {}   # id -> [(class, text or function), ...], in that order


def _again(basis, new):
    return new(basis) if callable(new) else basis + new


import ast as _ast, glob as _glob, os as _os


class _Once(dict):
    """The AGAIN of one file, made from (id, value) pairs."""
    def __init__(self, pairs):
        super().__init__()
        for k, v in pairs:
            self[k] = v

    def __setitem__(self, k, v):
        assert k not in self, ('named twice in AGAIN of one file', k)
        super().__setitem__(k, v)


class _Pairs(_ast.NodeTransformer):
    """{k: v, **d} and {k: v for ...} as _Once of their pairs: a dict would keep the last of two equal keys without a word."""
    def visit_Dict(self, n):
        self.generic_visit(n)
        return self._once(_ast.List([_ast.Tuple([k, v], _ast.Load()) if k else _ast.Starred(_ast.Call(_ast.Attribute(v, 'items', _ast.Load()), [], []), _ast.Load())
                                     for k, v in zip(n.keys, n.values)], _ast.Load()))

    def visit_DictComp(self, n):
        self.generic_visit(n)
        return self._once(_ast.ListComp(_ast.Tuple([n.key, n.value], _ast.Load()), n.generators))

    def _once(self, pairs):
        return _ast.Call(_ast.Name('_Once', _ast.Load()), [pairs], [])


def _read(path):
    with open(path, encoding='utf-8') as h:
        tree = _ast.parse(h.read(), path)
    for n in tree.body:
        if isinstance(n, _ast.Assign) and any(isinstance(t, _ast.Name) and t.id == 'AGAIN' for t in n.targets):
            n.value = _Pairs().visit(n.value)
    b = {'GROUPS': [], 'ROWS': {}, 'AGAIN': _Once([]), '_Once': _Once}
    exec(compile(_ast.fix_missing_locations(tree), path, 'exec'), b)
    return b


for _f in sorted(_glob.glob(_os.path.join(_os.path.dirname(_os.path.abspath(__file__)), 'classified.d', '*.py'))):
    _b = _read(_f)
    assert not (set(ROWS) & set(_b['ROWS'])), (_f, sorted(set(ROWS) & set(_b['ROWS'])))
    # What AGAIN of an earlier file says of a row this file defines has not been applied, and nothing later would apply it.
    assert not (set(AGAIN) & set(_b['ROWS'])), ('named in AGAIN of a file that sorts before the one that defines the row; name that file later', _f, sorted(set(AGAIN) & set(_b['ROWS'])))
    GROUPS += _b['GROUPS']
    ROWS.update(_b['ROWS'])
    assert not (set(_b['ROWS']) & set(_b['AGAIN'])), _f
    for _rid, _v in _b['AGAIN'].items():
        AGAIN.setdefault(_rid, []).append(_v)
        if _rid in ROWS:
            _g, _s, _c, _b1 = ROWS[_rid]
            ROWS[_rid] = (_g, _s, _v[0], _again(_b1, _v[1]))


def ids():
    return set(ROWS)


def apply(rows):
    by_id = {r['id']: r for r in rows}
    for rid, (grp, sym, cls, basis) in ROWS.items():
        assert rid in by_id, rid
        r = by_id[rid]
        assert r['sym'].split('（')[0] == sym, (rid, r['sym'], sym)
        assert r['cls'] == '未归类', (rid, r['cls'])
        assert grp in {g[1] for g in GROUPS}, (rid, grp)
        r['cls'], r['basis'] = cls, basis
    for rid, given in AGAIN.items():
        if rid not in ROWS:
            assert by_id[rid]['cls'] != '未归类', rid
            for cls, text in given:
                by_id[rid]['cls'], by_id[rid]['basis'] = cls, _again(by_id[rid]['basis'], text)


def summary():
    """Section 6 of population.md: one block per group, in GROUPS order."""
    out = []
    for step, key, cmds, counter, judg in GROUPS:
        members = sorted((rid for rid, v in ROWS.items() if v[0] == key), key=lambda x: (x.split('-')[0], int(x.split('-')[1])))
        cls = {}
        for rid in members:
            cls.setdefault(ROWS[rid][2], []).append(rid)
        out.append(f'- **{step} · {key} 组**（{len(members)} 行，{judg} 个判断）：共用条件见 {cmds}；组外反例：{counter}。')
        for c, rs in cls.items():
            out.append(f'  - {c}：' + '、'.join(rs) + f'（{len(rs)} 行）')
    return '\n'.join(out)
