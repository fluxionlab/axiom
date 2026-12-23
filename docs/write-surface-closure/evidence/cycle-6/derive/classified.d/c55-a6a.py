# M-04 step (8), first part of batch A6: the migration rows that do not wait for the migration run itself, the Lookup handle and the
# four set-up methods of open traits. Positions are those of 8efac751.
_A = '裁定：第 55 圈，位置取自 8efac75。'
_D = '`evidence/cycle-55/lane-c-a6a/'
_E = '（M-04 第 (8) 步 A6 第一部分；命令输出 '
_CLS = '由声明驱动的框架写'
_OUT = '范围外并已登记'
_G = 'A6a'

_REACH = _E + _D + 'reached.txt` 取自 8efac751：本行按名字到达的迁移包声明里，发语句、开事务、带能力调用、调应用处理器的各处）'
_FACTS = _E + _D + 'facts.txt` 取自 8efac751）'
_PA = '写哪张表、哪几列、哪种变更由声明与源码静态确定，按 P-1 口径 (a) 成立。不带前提。'
_ENTRY = '经别的人口行做的写归那些行，下面按编号引用。'
_DRIVER = ('driver 由调用方给，来源有两种，都不改变归类：一是应用自己打开的（OOS-05）；二是内核持有的，取用它的 `Controller::driver` 带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:411`），'
           '但开放 trait 的四个建库钩子方法不带能力就把它交给应用（`:884`、`:931`、`:942`、`:943`，OOS-03）。两种上应用本来就能执行任意 SQL，本行写的表、列与变更种类不随来源变，不增加能力。')

# The fault-injecting wrapper: the statement is the caller's.
_SQL = ('SQL 与参数由发语句的一方给，本行不改，自己不选表与列。内核在包装过的 driver 上发的语句，归发它的行；余下的是应用自己写的 SQL。'
        '包装由 `FaultInjectingDriver::wrap`（HX-051）用调用方给的 driver 造（`src/migration/fault_injector.mbt:394`、`:405`），内核的非测试代码不调用它（facts.txt 第 2 节），所以被包的 driver 由应用给：'
        '它自己打开的，其上的 SQL 归 OOS-05；或内核在建库钩子里不带能力交给它的（`src/runtime/pkg.generated.mbti:884`、`:931`、`:942`、`:943`），归 OOS-03。'
        '剩下的写是原始 SQL，不因别的行关闭而改变，不带前提。')


def _tx(span, call):
    return (_A + _FACTS + '本行（`src/migration/fault_injector.mbt:' + span + '`）把语句与参数原样转给被包的事务连接（`:' + call + '`）。'
            '这个包内私有类型的值由包装的 `begin_transaction` 造（`:586`），被包的是内层 driver 开的事务。' + _SQL)


def _drv(span, straight, call):
    return (_A + _FACTS + '本行（`src/migration/fault_injector.mbt:' + span + '`）把语句与参数原样转给被包的 driver（`:' + straight + '`、`:' + call + '`）。' + _SQL)


# The two rows that simulate the rebuild and give it up.
def _simulated(body):
    return (_A + _REACH + body +
            '模拟（`src/migration/destructive_audit.mbt:448`）在内核的 driver 上开一个事务（`:503`），在里面执行建表改表、回填与重算；事务体的最后一句是抛错（`:556`），'
            '而 `with_transaction` 在事务体正常返回之后才提交（`src/driver/traits.mbt:58`），抛错就回滚（`:53`），所以这个事务里对表的写一处也不留下。'
            '写面之内不随回滚撤销的有两样。(1) 大对象存储里的载荷：重算写到声明为 `ExternalBlobRef` 的列、值超过声明的长度时，载荷先 `put` 进存储（`src/storage/blob_store.mbt:574`、`:597`；`population.md` 第 1 节 (xiii) 的 K5）；'
            '哪些列由 schema 声明，写哪些列由重算的计算的目标与声明的缺省值定。(2) id 计数：PostgreSQL 上是一个序列（`src/storage/er_storage.mbt:258`、`:307`、`:241`），SQLite 上是进程内的数（`:287`、`:347`、`:364`）；它是内核的计数器，不是基础事实（同上 K6）。'
            '事务之外另有 SQLite 上的连接设置 `PRAGMA foreign_keys`（`src/migration/destructive_audit.mbt:487`、`:494`、`:564`、`:581`），不写表。'
            '应用的迁移处理器在模拟之内运行（`src/migration/recompute_executor.mbt:149`、`:3676`、`:3775`，`src/migration/state_machine_migration.mbt:60`），它自己另做的写归 OOS-02。' + _PA)


_SYSTEM = ('`ensure_v2_port_system_tables`（`src/migration/setup_acceptance.mbt:1094`）建框架表 `_Outbox_` 与 `_ScheduledTrigger_` 及其索引（`:1101`、`:1108`），'
           '语句是 `CREATE TABLE IF NOT EXISTS` 与 `CREATE INDEX IF NOT EXISTS`，表名与列是源码里的常量（`src/async_computations/managed_effects_ddl.mbt:3`、`:7`、`:32`、`:179`），不写行；'
           '两张表各建不建由 schema 有没有相应的声明定（`src/migration/ddl_executor.mbt:196`、`:205`）。')


# The set-up methods of open traits.
def _hook(decl, calls):
    return (_A + _FACTS + '本行是开放 trait 的方法（`src/runtime/pkg.generated.mbti:' + decl + '`），参数里有内核自己的 `ERStorage` 与 `&DatabaseDriver`，不带能力；内核在建库时把两者交给应用的实现（' + calls + '）。'
            '应用在这个 driver 上能执行任意 SQL，写哪张表、哪几列由应用选定，不经任何声明；这一情形登记为 OOS-03，它点了本方法的名。'
            '经参数里的 `ERStorage` 剩下的写不改变归类：写方法都带 `@kernel.Cap`，不带的是读、按 schema 建表的 `ERStorage::setup`（SN-007）与新建存储的两个函数（facts.txt 第 4 节）；'
            '别的公开函数里，参数收 `ERStorage` 而不带能力的有 TR-071 一个（' + _D + 'consumers.txt`），归它自己的行。'
            '归类由参数里的 driver 定。原始 SQL 不因别的行关闭而改变，不带前提。')


GROUPS += [
    ('M-04 第 (8) 步 A6 第一部分', _G,
     '`evidence/cycle-55/lane-c-a6a/reached.txt`、`facts.txt`、`consumers.txt`（逐行语义裁定，不按共用条件成组）',
     '无：逐行裁定。孪生行三组：TR-088 与 TR-089；TR-090 与 TR-091；HX-062、HX-073 与 HX-079。HX-078 就地重裁，另计 1 个',
     12),
]

ROWS.update({
    'TR-088': (_G, 'impl @driver.TransactionConn for FaultInjectingTxConn :: query', _OUT, _tx('490`–`:499', '496')),
    'TR-089': (_G, 'impl @driver.TransactionConn for FaultInjectingTxConn :: execute', _OUT, _tx('502`–`:511', '508')),
    'TR-090': (_G, 'impl @driver.DatabaseDriver for FaultInjectingDriver :: query', _OUT, _drv('550`–`:562', '556', '559')),
    'TR-091': (_G, 'impl @driver.DatabaseDriver for FaultInjectingDriver :: execute', _OUT, _drv('565`–`:578', '572', '575')),
    'TR-086': (_G, 'MigrationEngine::generate_migration_diff', _CLS, _simulated(
        '本行（`src/migration/diff.mbt:4034`–`:4071`）读库里存的清单与目录，与 `controller.schema` 比较，交回差异。它发的语句里，不是读的都在删行范围的模拟里：'
        '调用方在选项里要这个范围（`:4335`），且重建计划里有可能删行的计算（`src/migration/destructive_audit.mbt:759`），才运行。')),
    'TR-087': (_G, 'MigrationEngine::validate_approved_diff', _CLS, _simulated(
        '本行（`src/migration/diff_validation.mbt:1593`–`:1746`）按库里存的清单、目录与 `controller.schema` 重算差异，核对调用方给的批准，交回计划。它发的语句里，不是读的都在删行范围的模拟里：'
        '批准的抬头核对通过、决定不重复（`:1634`），且重建计划里有可能删行的计算（`src/migration/destructive_audit.mbt:759`），才运行。'
        '本行另开的一个事务（`src/migration/computation_succession.mbt:243`）里只有读。')),
    'TR-092': (_G, 'save_migration_manifest', _CLS,
        _A + _REACH + '本行（`src/migration/manifest.mbt:4367`–`:4386`）在调用方给的 driver 上发两条语句：建表（`:4375`；`CREATE TABLE IF NOT EXISTS`，`:4278`），再按主键插入或更新一行（`:4377`、`:4323`）。'
        '写集：框架表 `_MigrationManifest_`（`:4`）里 `key` 等于常量 `current`（`:8`）的一行，列是 `key`、`model_hash`、`generator_version`、`manifest_json`、`updated_at`；表名、列与键都是源码里的常量。'
        '清单与时间由调用方给，是值，作参数绑定。' + _DRIVER + _PA),
    'TR-094': (_G, 'discard_unfinished_migration_run', _CLS,
        _A + _REACH + '本行（`src/migration/run_state.mbt:1086`–`:1160`）在调用方给的 driver 上自开一个事务（`:1096`），在里面删行。'
        '写集：框架表 `_MigrationOpLog_`（`:7`）里 `migration_id` 等于所给 id 的行（`:1126`、`:1132`；没有这张表时不删，`:1125`），与 `_MigrationRunState_`（`:3`）里 `id` 等于它的一行（`:1136`、`:1142`；`id` 是主键，`:241`）；表名与列都是源码里的常量。'
        '没有这一次运行时不删（`:1112`），它的状态是 `succeeded` 时拒绝（`:1116`）。调用方给的 id 用来选行，作参数绑定。' + _DRIVER + _PA),
    'TR-095': (_G, 'MigrationEngine::create_migration_baseline', _CLS,
        _A + _REACH + '本行（`src/migration/setup_acceptance.mbt:1059`–`:1091`）是入口行：' + _ENTRY +
        '它的写是对 TR-092 的一次调用（`:1085`）：在所给控制器自己的 driver 上存一份清单，清单由 `controller.schema` 与引擎里的函数版本得出（`:1064`）。'
        '写集就是那一行的写集：框架表 `_MigrationManifest_` 里键为 `current` 的一行。本行另发的语句是读（`:1065`）。调用方给的是控制器，选不了表与列。' + _PA),
    'TR-096': (_G, 'MigrationEngine::setup', _CLS,
        _A + _REACH + '本行（`src/migration/setup_acceptance.mbt:1154`–`:1290`）是入口行：' + _ENTRY +
        '写在安装一支里（`run_install`，`:1116`；从 `:1186`、`:1206` 进入），有三处。(1) `Controller::setup_with_mode`（`:1121`，TR-128）。'
        '(2) ' + _SYSTEM + '(3) 存清单（`src/migration/setup_acceptance.mbt:1138`，TR-092），清单由 `controller.schema` 与引擎里的函数版本得出（`:1161`）。'
        '其余各支发的语句是读，另在进程内建调度器（`:1170`、`:1216`、`:1277`；`src/runtime/controller.mbt:1568`、`:1874`）。'
        '调用方的选项决定装不装、接受哪些已存的模型，选不了表与列。' + _PA),
    'TR-097': (_G, 'impl @runtime.SetupAcceptanceHook for MigrationSetupHook :: after_setup', _CLS,
        _A + _REACH + '本行（`src/migration/setup_acceptance.mbt:1480`–`:1505`）在私有字段 `last_mode` 为空时写（`:1487`），有两处，都在参数里的 driver 上。'
        '(1) ' + _SYSTEM + '(2) 存清单（`src/migration/setup_acceptance.mbt:1498`，TR-092），清单由参数里的 schema 与钩子里的函数版本得出（`:1494`）；那一处的写归 TR-092。'
        '内核在建库时调用本行，给的是控制器自己的 schema、存储与 driver（`src/runtime/controller.mbt:2208`）。实现是公开的，应用也可以自己调用，参数由它给：schema 决定建不建那两张表与清单的内容，存储给方言与标识符的长度上限，都选不了别的表与列。' + _DRIVER + _PA),
    'HX-122': (_G, 'LookupHandle::new', _CLS,
        _A + _FACTS + '本行（`src/computations/lookup.mbt:468`–`:486`）由 id、目标与 `LookupSpec` 造一个计算 handle，自己不发语句，不收应用的回调（`:476`）；归类按经这个 handle 做的写。'
        'handle 自己不写：它的方法对上下文的调用都是读（facts.txt 第 5 节；两个助手在 `src/computations/agg_common.mbt:2062`、`:2815`），交回的输出是 `Skip` 或 `RecordPatch`（`src/computations/lookup.mbt:828`、`:967`、`:969`、`:1212`、`:1227`、`:1240`）。写由内核应用 `RecordPatch` 时做，归 OV-002。'
        '写哪条记录、哪几列由声明定：应用把自己造的 handle 交给内核有两条路，经工厂（`src/runtime/protocol.mbt:1755`）或经 `register_declared_computation`（`src/runtime/pkg.generated.mbti:451`），不经声明直接登记的两个入口带 `@kernel.Cap`（`:305`、`:445`）。'
        '前一条路上，handle 报出的目标要与绑定声明的相同，状态机的绑定则要是声明的属主列里的一组（`src/runtime/protocol.mbt:1773`、`:1776`）；后一条路要求 schema 在它报出的目标上声明了异步计算（`:2030`）。'
        '两条路都把目标与 id 固定下来（`:1789`、`:2039`）。补丁的列取自 handle 自己的 `LookupSpec`，应用给什么都可以，内核在写之前以全部列问授权规则，不属于目标的列即拒绝（`src/runtime/scheduler.mbt:1437`、`src/migration/computation_writes.mbt:61`；`src/runtime/write_authorization.mbt:170`）。' + _PA),
    'HX-062': (_G, 'trait AsyncTaskLifecycleHook::on_setup', _OUT, _hook('884', '`src/runtime/controller.mbt:2190`、`:2228`')),
    'HX-073': (_G, 'trait RuntimeHook::on_setup', _OUT, _hook('931', '`src/runtime/controller.mbt:2187`、`:2225`')),
    'HX-079': (_G, 'trait SetupAcceptanceHook::after_setup', _OUT, _hook('943', '`src/runtime/controller.mbt:2208`')),
})

# Locked before with a sentence left for the end of M-04: adjudicated again in place, id -> (class, text appended to the basis).
AGAIN = {
    'HX-078': (_OUT, _A + _FACTS + '本行（`src/runtime/pkg.generated.mbti:942`，由 `src/runtime/controller.mbt:2173` 交出）的参数仍是内核的 `ERStorage` 与 `&DatabaseDriver`，不带能力。'
        '上文留到 M-04 末复核的一句现在成立：HX-052 与 TR-165–TR-168 都已带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:243`、`:735`、`:736`、`:741`、`:742`），'
        '公开函数里参数收 `ERStorage` 而不带能力的剩 TR-071 一个（' + _D + 'consumers.txt`；`src/computations/pkg.generated.mbti:222`），它已裁定，经它的写归它自己的行；经参数里的 `ERStorage` 不再到达调用方选定的写。'
        '归类由参数里的 driver 定：应用在它上面能执行任意 SQL，属 OOS-03，不因别的行关闭而改变。归类不变，不带前提。'),
}
