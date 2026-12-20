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
        '定向扫查（M-02 第 4 步，按第 0 节派生的汇点集与句柄基础集）：`TransactionalAuditContext` 的方法经调用到达写汇点（含新汇点 S5）的仍只有 TR-098、TR-099（附录 C）；派生的句柄基础集上，签名以这个类型为接收者交出句柄的位置没有新增（附录 D）。结论不变。'),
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
        '定向扫查（M-02 第 4 步，按第 0 节派生的汇点集与句柄基础集）：经这个句柄另可取得大对象存储——`ERStorage::blob_store`（HX-118）、`ERStorage::ensure_blob_store`（HX-119）——其 `put`、`delete` 是汇点 S5（第 1 节 (ix)）；`ERStorage` 的方法经调用到达 S5 的都已是 SW 行（附录 C 中 storage 包的 27 行）。N-16 已由主 agent 依 P-15 定为本项的写面（设计 D-16），HX-118、HX-119 归本项关闭、加闸（M-03），所以结论不变，前提另含 HX-118、HX-119 加闸。`ERStorage::set_blob_store` 只改句柄绑定的存储、不经 S1–S5、签名不交出句柄，按契约 1 的定义不成行；设计 D-16 (v) 要求裁定它，见第 1 节 (x) 末条。'),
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
        '定向扫查（M-02 第 4 步，按第 0 节派生的汇点集与句柄基础集）：经这个句柄另可取得大对象存储——`ERStorage::blob_store`（HX-118）、`ERStorage::ensure_blob_store`（HX-119）——其 `put`、`delete` 是汇点 S5（第 1 节 (ix)）；`ERStorage` 的方法经调用到达 S5 的都已是 SW 行（附录 C 中 storage 包的 27 行）。N-16 已由主 agent 依 P-15 定为本项的写面（设计 D-16），HX-118、HX-119 归本项关闭、加闸（M-03），所以结论不变，前提另含 HX-118、HX-119 加闸。`ERStorage::set_blob_store` 只改句柄绑定的存储、不经 S1–S5、签名不交出句柄，按契约 1 的定义不成行；设计 D-16 (v) 要求裁定它，见第 1 节 (x) 末条。'),
    'HX-081': ('存储与 driver 直接交出', 'ERStorage::with_blob_store', '本项关闭（处置：保留；前提：SW-001–SW-044 加闸，M-03）',
        _G4 + '本行：`src/storage/er_storage.mbt:59`–`:73` 的方法体只有一次 `ERStorage::new(...)` 调用（`:66`），多绑定一个调用方给的大对象存储；'
        '句柄不持有 driver（(viii)-4 (b)）。在本提交上它与 HX-080 一样能配合调用方自己的 driver 写基础事实（F-5）。设计 D-03 保留本符号、不加闸。'
        + _RULE + _ST_GATE + '调用方 driver 上的原始 SQL 不经这个句柄（OOS-05）。所以本行交出的写由 SW-001–SW-044 的加闸消除，不剩写。'
        '前提：SW-001–SW-044 加闸；本行在 M-07 第 (2) 步判为带前提、重新裁定。'
        '定向扫查（M-02 第 4 步，按第 0 节派生的汇点集与句柄基础集）：经这个句柄另可取得大对象存储——`ERStorage::blob_store`（HX-118）、`ERStorage::ensure_blob_store`（HX-119）——其 `put`、`delete` 是汇点 S5（第 1 节 (ix)）；`ERStorage` 的方法经调用到达 S5 的都已是 SW 行（附录 C 中 storage 包的 27 行）。N-16 已由主 agent 依 P-15 定为本项的写面（设计 D-16），HX-118、HX-119 归本项关闭、加闸（M-03），所以结论不变，前提另含 HX-118、HX-119 加闸。`ERStorage::set_blob_store` 只改句柄绑定的存储、不经 S1–S5、签名不交出句柄，按契约 1 的定义不成行；设计 D-16 (v) 要求裁定它，见第 1 节 (x) 末条。'),
})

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
