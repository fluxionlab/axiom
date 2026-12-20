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
    'TR-002': ('G1', 'ManagedRuntime::create_fact', '本项关闭',
        _G1 + '本行：接收者 `ManagedRuntime` 由应用经根门面的 `new_managed_controller`（`src/pkg.generated.mbti:148`）构造。'
        '`src/facade.mbt:714`–`:720` 的方法体只有一句 `self.controller.create_fact(entity_name, data)`（`:719`），把调用方给的实体名与数据原样交给 TR-133，'
        '自身不加任何检查；它在 TR-133 之上多给的只是一个从根包可调用的入口。' + _P1 +
        'REQ-02：转发随被转发者一并关闭，与 TR-133 同在 M-05 第 (11) 步删除。'),
    'TR-003': ('G1', 'ManagedRuntime::create_facts_batch', '本项关闭',
        _G1 + '本行：接收者 `ManagedRuntime` 由应用经根门面的 `new_managed_controller`（`src/pkg.generated.mbti:148`）构造。'
        '`src/facade.mbt:726`–`:732` 的方法体只有一句 `self.controller.create_facts_batch(entity_name, rows)`（`:731`），把调用方给的实体名与各行数据原样交给 TR-134，'
        '自身不加任何检查；它在 TR-134 之上多给的只是一个从根包可调用的入口。' + _P1 +
        'REQ-02：转发随被转发者一并关闭，与 TR-134 同在 M-05 第 (11) 步删除。'),
    # ---------------------------------------------------------------- G1: TransactionalAuditContext
    'TR-098': ('G1', 'TransactionalAuditContext::create_fact', '本项关闭',
        _G1 + '本行：' + _AUD_ROUTE +
        '`src/runtime/audit.mbt:168`–`:192`：`entity_name`、`data` 由回调给，方法体对所写对象的检查只有 `self.derived_guard.check_write`（`:182`），'
        '随后在外层事务 `self.tx` 上调 `insert_entity_row_in_tx`（`:184`）。写集由回调选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (2)–(3) 步。'),
    'TR-099': ('G1', 'TransactionalAuditContext::create_facts_batch', '本项关闭',
        _G1 + '本行：' + _AUD_ROUTE +
        '`src/runtime/audit.mbt:197`–`:226`：`entity_name`、`rows` 由回调给，方法体对所写对象的检查只有逐行的 `self.derived_guard.check_write`（`:212`），'
        '随后在外层事务 `self.tx` 上调 `insert_entity_rows_in_tx`（`:218`）。写集由回调选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (2)–(3) 步。'),
    # ---------------------------------------------------------------- G1: BusinessTransactionScope
    'TR-102': ('G1', 'BusinessTransactionScope::create_fact', '本项关闭',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:681`–`:742`：`entity_name`、`data` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_write`（`:687`），'
        '随后在业务事务 `self.tx` 上调 `insert_entity_row_in_tx`（`:701`）。另有开头的 `assert_usable()`（`:686`），只判作用域是否仍可用。' + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-103': ('G1', 'BusinessTransactionScope::create_facts_batch', '本项关闭',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:749`–`:818`：`entity_name`、`rows` 由调用方给，方法体对所写对象的检查只有逐行的 `self.controller.derived_guard.check_write`（`:757`），'
        '随后在业务事务 `self.tx` 上调 `insert_entity_rows_in_tx`（`:775`）。另有开头的 `assert_usable()`（`:754`），只判作用域是否仍可用。' + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-104': ('G1', 'BusinessTransactionScope::update_fact', '本项关闭',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:821`–`:905`：`entity_name`、`match_exp`、`patch` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_write`（`:828`），'
        '随后在业务事务 `self.tx` 上调 `ERStorage::update_in_tx`（`:856`）。另有开头的 `assert_usable()`（`:827`），只判作用域是否仍可用。' + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-105': ('G1', 'BusinessTransactionScope::delete_fact', '本项关闭',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:908`–`:967`：`entity_name`、`match_exp` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_delete`（`:914`），'
        '随后在业务事务 `self.tx` 上调 `ERStorage::delete_in_tx`（`:922`）。另有开头的 `assert_usable()`（`:913`），只判作用域是否仍可用。' + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-106': ('G1', 'BusinessTransactionScope::create_relation', '本项关闭',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:970`–`:1035`：`relation_name`、`source_id`、`target_id`、`properties` 由调用方给，'
        '方法体对所写对象的检查只有 `self.controller.derived_guard.check_relation_write`（`:978`），随后在业务事务 `self.tx` 上调 `insert_relation_link_in_tx`（`:992`）。另有开头的 `assert_usable()`（`:977`），只判作用域是否仍可用。'
        + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-107': ('G1', 'BusinessTransactionScope::update_relation', '本项关闭',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:1038`–`:1101`：`relation_name`、`link_id`、`properties` 由调用方给，'
        '方法体对所写对象的检查只有 `self.controller.derived_guard.check_relation_write`（`:1045`），随后在业务事务 `self.tx` 上调 `ERStorage::update_relation_by_id_in_tx`（`:1059`）。另有开头的 `assert_usable()`（`:1044`），只判作用域是否仍可用。'
        + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    'TR-108': ('G1', 'BusinessTransactionScope::delete_relation', '本项关闭',
        _G1 + '本行：' + _BTS_ROUTE +
        '`src/runtime/business_transaction.mbt:1104`–`:1159`：`relation_name`、`source_id`、`target_id` 由调用方给，'
        '方法体对所写对象的检查只有 `self.controller.derived_guard.check_relation_delete`（`:1111`），随后在业务事务 `self.tx` 上调 `ERStorage::delete_relation_in_tx`（`:1119`）。另有开头的 `assert_usable()`（`:1110`），只判作用域是否仍可用。'
        + _P1 + '删除在 M-06 第 (4)–(6) 步。'),
    # ---------------------------------------------------------------- G1: StorageTransactionScope
    'TR-109': ('G1', 'StorageTransactionScope::create_fact', '本项关闭',
        _G1 + '本行：' + _STS_ROUTE +
        '`src/runtime/business_transaction.mbt:1435`–`:1463`：`entity_name`、`data` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_write`（`:1441`），'
        '随后在存储事务 `self.tx` 上调 `insert_entity_row_in_tx`（`:1445`）。另有开头的 `assert_active()`（`:1440`），只判存储事务是否仍在进行。' + _P1 +
        '删除在 M-06 第 (1) 步，`StorageTransactionScope` 与 `run_in_storage_transaction` 随之删除（P-3）。'),
    'TR-110': ('G1', 'StorageTransactionScope::create_facts_batch', '本项关闭',
        _G1 + '本行：' + _STS_ROUTE +
        '`src/runtime/business_transaction.mbt:1466`–`:1498`：`entity_name`、`rows` 由调用方给，方法体对所写对象的检查只有逐行的 `self.controller.derived_guard.check_write`（`:1473`），'
        '随后在存储事务 `self.tx` 上调 `insert_entity_rows_in_tx`（`:1478`）。另有开头的 `assert_active()`（`:1471`），只判存储事务是否仍在进行。' + _P1 +
        '删除在 M-06 第 (1) 步，`StorageTransactionScope` 与 `run_in_storage_transaction` 随之删除（P-3）。'),
    # ---------------------------------------------------------------- G1: Controller
    'TR-133': ('G1', 'Controller::create_fact', '本项关闭',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4597`–`:4656`：`entity_name`、`data` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_write`（`:4602`），'
        '随后在自开的事务（`with_hooked_transaction`，`:4606`）里调 `insert_entity_row_in_tx`（`:4610`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    'TR-134': ('G1', 'Controller::create_facts_batch', '本项关闭',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4663`–`:4754`：`entity_name`、`rows` 由调用方给，方法体对所写对象的检查只有逐行的 `self.derived_guard.check_write`（`:4669`），'
        '随后在自开的事务（`with_hooked_transaction`，`:4674`、`:4693`）里调 `insert_entity_rows_in_tx`（`:4675`、`:4695`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    'TR-136': ('G1', 'Controller::delete_fact', '本项关闭',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4828`–`:4867`：`entity_name`、`match_exp` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_delete`（`:4833`），'
        '随后在自开的事务（`with_hooked_transaction`，`:4840`）里调 `ERStorage::delete_in_tx`（`:4842`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    'TR-137': ('G1', 'Controller::create_relation', '本项关闭',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4871`–`:4932`：`relation_name`、`source_id`、`target_id`、`properties` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_relation_write`（`:4878`），'
        '随后在自开的事务（`with_hooked_transaction`，`:4881`）里调 `insert_relation_link_in_tx`（`:4885`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    'TR-138': ('G1', 'Controller::update_relation', '本项关闭',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4937`–`:4992`：`relation_name`、`link_id`、`properties` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_relation_write`（`:4943`），'
        '随后在自开的事务（`with_hooked_transaction`，`:4946`）里调 `ERStorage::update_relation_by_id_in_tx`（`:4950`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    'TR-139': ('G1', 'Controller::delete_relation', '本项关闭',
        _G1 + '本行：' + _RT_NEW +
        '`src/runtime/controller.mbt:4996`–`:5036`：`relation_name`、`source_id`、`target_id` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_relation_delete`（`:5002`），'
        '随后在自开的事务（`with_hooked_transaction`，`:5008`）里调 `ERStorage::delete_relation_in_tx`（`:5010`）。' + _P1 + '删除在 M-05 第 (11) 步。'),
    # ---------------------------------------------------------------- driver package
    'HX-042': ('driver', 'with_isolated_pg_db', '范围外并已登记',
        '满足 1 节 (viii)-2 的共用条件。本行：`src/driver/pg_common.mbt:461`–`:515`：从环境变量 `AXIOM_PG_URL` 等取测试库基址（`test_pg_base_url()`，`:466`，定义在 `:391`），'
        '新建一个 `axiom_test_` 前缀的空库（`:493`），用 `PostgresDriver::open` 在它上面开一个 driver（`:503`）交给回调（`:509`），结束后删库（`:513`）。'
        '交出的 driver 是本函数替调用方新开的，连着一个刚建的空库，没有任何内核对象持有它；调用方要让内核在其上运行，得自己把它交给 `Controller::new`，'
        '那就是应用自带的 driver。根门面的同名重导出（`src/pkg.generated.mbti:216`）并入本行。' + _OOS05),
    'HX-043': ('driver', 'with_transaction', '本项关闭',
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
