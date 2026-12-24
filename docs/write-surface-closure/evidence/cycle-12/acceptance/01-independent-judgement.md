# 第 12 圈验收者的独立裁定（M-02 第 4 步）

在干净克隆 `513c19f`（`src/` 与 `0a81e35` 相同）上从源码与 `.mbti` 写成。写本文件之前读过的材料：任务文件、设计、验收记录（含末尾工作者提案；提案第 3–5 条超出「编号与计数」，见文末「锚定」）、无归类视图（`gen_population.py --view`）、`handout-derived.tsv` 与 `rebind-*.tsv`、`sites-s5.tsv`、`s5-seeds.tsv` 两份数据表。没有读：`population.md` 的「归类」「依据」两栏、第 0 节的写能力 trait 表、第 1 节 (ix)–(xii) 的文字、第 6 节、`classified.py` 的差异、重跑日志。

## 1. 写能力 trait 表（九份 `.mbti` 的全部开放 trait）

人口：`grep -n 'pub(open) trait' src/pkg.generated.mbti src/*/pkg.generated.mbti` → 12 个（driver 3、runtime 8、storage 1；根门面只有 `pub using` 重导出，原型包没有）。口径按契约 1「写能力的判定口径」。

| trait | 能否改动持久化的基础事实数据 | 依据（源码与 `.mbti`） |
|---|---|---|
| `AdvisoryLockHandle` | 否 | 方法只有 `lock_key`、`is_held`、`release`（`src/driver/pkg.generated.mbti:136`–`:140`）；四个实现（`PostgresAdvisoryLock`、`SqliteAdvisoryLock` 两后端）只释放会话锁，不写表 |
| `DatabaseDriver` | 能（经 Self） | `execute`、`begin_transaction`、`commit` 在实现方自己的连接上执行任意 SQL（`:142`–`:152`）。改动方法的非测试调用点：`driver`、`storage` 之外的 `.execute(` 已是 S3；`storage` 内的在 3.6/3.7；`driver` 包内是 `pg_common.mbt:447`、`:491` 两处 `DatabaseDriver::execute(`（建库、删库）与 `traits.mbt:50`、`:57` 的开事务、提交 |
| `TransactionConn` | 能（经 Self） | `execute` 在实现方持有的事务上执行任意 SQL（`:154`–`:162`）。公开实现 0 个（四个实现类型都是私有的，`FaultInjectingTxConn` 同样） |
| `AsyncTaskLifecycleHook` | 能（经参数） | `on_setup` 收到 `ERStorage` 与 `&DatabaseDriver`，其余三个改动方法收到 `&TransactionConn`（`src/runtime/pkg.generated.mbti:860`–`:866`）。唯一公开实现 `AsyncComputationEngine` 不持有句柄（`engine.mbt:12`–`:17`），写都经参数 |
| `Clock` | 否 | 只有 `now_ms` |
| `ComputationHandle` | 能（经参数） | `resolve_target_ids`、`compute_*`、`apply_event` 收到 `ComputationContext`，它有到达汇点的写方法（3.1 的接收者）。19 个公开实现 |
| `PiiErasureHook` | 能（经参数） | 两个方法都收到 `&TransactionConn`（`:888`–`:891`）；实现 `OutboxEngine::on_erase_subject` 经它删、改 `_Outbox_` 行（`outbox.mbt:2387` 起） |
| `RecordReader` | 否 | 八个方法全是读（`find_*`、`count`、`aggregate`、`get_global_value`、`now_ms`，`:893`–`:902`），参数里没有句柄基础集的类型；九个实现类型各自的写方法另在 3.1 成行，不经这个 trait |
| `RuntimeHook` | 能（经参数） | `on_setup` 收到 `ERStorage` 与 driver，`before_commit`、`on_schedule_timer` 收到 `&TransactionConn`，`after_propagation_before_finalize`、`on_async_scheduled` 收到 `ComputationContext`（`:904`–`:913`）。三个公开实现里 `ExternalProcessEngine`、`ScheduledTriggerEngine` 在 `on_setup` 里把参数存进 `storage_cache`（`external_process.mbt:1024`、`scheduled_trigger.mbt:969`），只在 `resolve_storage_for_tx` 里用来编 SQL，写仍经参数 `tx` 与 `ERStorage` 的 `_in_tx` 方法（S1）；`after_commit` 在三个实现里都是空函数 |
| `SetupAcceptanceHook` | 能（经参数） | 两个方法收到 `ERStorage` 与 driver（`:915`–`:918`）；实现 `MigrationSetupHook` 不持有句柄（`setup_acceptance.mbt:1279`–`:1285`） |
| `TelemetrySink` | 否 | 只有 `emit(TelemetryEvent)`；唯一实现 `InMemoryTelemetrySink` 存在内存里 |
| `ExternalBlobStore` | 能（经 Self） | `put`、`delete` 改动实现方持有的载荷（`src/storage/pkg.generated.mbti:882`–`:886`）；按 D-16 (i) 载荷是基础事实的值。`get` 是读 |

计数：能 8 个（经 Self 3：`DatabaseDriver`、`TransactionConn`、`ExternalBlobStore`；经参数 5：`AsyncTaskLifecycleHook`、`ComputationHandle`、`PiiErasureHook`、`RuntimeHook`、`SetupAcceptanceHook`），否 4 个。

## 2. 汇点集的新增部分（S5）

`rg '\.(put|delete)\('` 在非测试源码里 10 行，按接收者类型分：`ExternalBlobStore` 的调用 6 处——`compliance.mbt:1285`（`delete`），`blob_store.mbt:530`、`:553`，`controller.mbt:2864`、`:2876`、`:2888`（`put`）；其余 4 行是别的接收者（`admission_snapshot.mbt` 三处 `Map::put` 一类、`pg_js.mbt:88` 的 JS 字符串）。所在声明 3 个：`Controller::reclaim_committed_external_blobs`、`Controller::serialize_interaction_payload_json`（两者私有）、`ERStorage::offload_external_blob_fields`（私有，被 3.6 的写方法调用）。`DatabaseDriver`、`TransactionConn` 的改动方法已由 S1–S4 覆盖，`driver` 包内多出的是上表那四处。

## 3. 句柄基础集与排除

- 基础集：8 个能写的 trait；它们的公开实现 28 个类型（29 行 `pub impl`，`OutboxEngine` 实现两个 trait）；3.1 的接收者中不在上面的 11 个（`ActionWriteContext`、`BusinessTransactionScope`、`ComputationContext`、`ManagedRuntime`、`ManagedWorker`、`MigrationEngine`、`PostCommitContext`、`Scheduler`、`ERStorage`、`TransactionalAuditContext`、`StorageTransactionScope`），加私有的 `FaultInjectingTxConn`。
- 排除：只排除 `Controller`（D-05）。其余类型没有一个需要排除：排除是为了少收行，不排除只会多收，人口宁可多收；我没有找到应当排除而被收进的类型。
- 闭合：对公开可读字段与枚举载荷（值的位置）闭合，加 `AsyncCleanupHookContext`、`AsyncReturnContext` 两个，到不动点。公开类型 49 个，加 `FaultInjectingTxConn` 为 50。
- 交出位置：我用自己写的一次性脚本（`scripts/independent_handout.py`，一次性取数，不维护，不入契约）对这 49 个类型在九份 `.mbti` 上取返回值、公开字段、回调参数、函数类型别名的参数、开放 trait 方法参数，`Self` 按接收者解析：153 处。与 `handout-derived.tsv` 按位置比对，双方各自多出的都是 0。153 处在人口里都有落点：151 处在某一行的位置栏或交出栏里出现；`src/pkg.generated.mbti:24`、`:26` 是 `facade.mbt:416`–`:417` 的 `pub using` 重导出，按既有做法并入 SC-018、SC-019。
- 下一步第 2 条点名的四个符号：`Controller::blob_store`、`ERStorage::blob_store`、`ERStorage::ensure_blob_store`、`Controller::initialize_scheduler_only` 都是交出位置，应当成行。

## 4. 改绑

非测试源码中声明为 `mut` 且类型含基础集类型的字段 5 个：`ExternalProcessEngine.storage_cache`、`ScheduledTriggerEngine.storage_cache`、`ERStorage.blob_store`、`Controller.read_replica_driver`、`Controller.scheduler`（`Controller.telemetry_sink` 的类型不在基础集）。`Ref` 字段里没有基础集类型。对它们的赋值 7 处：

| 位置 | 所在声明 | 改绑点？ | 理由 |
|---|---|---|---|
| `er_storage.mbt:81` | `ERStorage::set_blob_store`（公开） | 是 | 换掉已绑定的存储，`None` 时内核新建空存储（`:77`–`:89`） |
| `controller.mbt:1140` | `Controller::set_read_replica_driver`（公开） | 是 | 换掉副本 driver |
| `external_process.mbt:1024` | `ExternalProcessEngine` 的 `on_setup`（`pub impl`） | 是 | 公开调用方可再调一次，换掉缓存的 `ERStorage` |
| `scheduled_trigger.mbt:969` | `ScheduledTriggerEngine` 的 `on_setup`（`pub impl`） | 是 | 同上 |
| `blob_store.mbt:479` | `ERStorage::ensure_blob_store` | 否 | 只在 `None` 时赋值（`:473`–`:483`），契约列明 |
| `controller.mbt:1471` | `Controller::reset_scheduler` | 否 | 契约列明：调度器由内核按注册表重建，不持有基础事实值（OOS-11） |
| `controller.mbt:1785` | `Controller::ensure_scheduler`（私有） | 否 | 同上 |

闭包：`ERStorage::set_blob_store` 的非测试调用方只有 `Controller::set_blob_store`（`controller.mbt:1166`），`set_read_replica_driver` 没有非测试调用方。两个 `on_setup` 已是行（经 trait 派发由 `Controller::setup`、`setup_with_mode` 调用，二者也已是行）。新行 3 个：`Controller::set_read_replica_driver`、`Controller::set_blob_store`、`ERStorage::set_blob_store`。

## 5. 定向扫查（已锁定的「只交出句柄」行，按新汇点集与基础集）

新汇点只在 `ExternalBlobStore` 上；九份 `.mbti` 中交出 `ExternalBlobStore` 的只有 `Controller::blob_store`、`ERStorage::blob_store`、`ERStorage::ensure_blob_store` 三个访问器（另有 `InMemoryBlobStore::new` 交出应用自建的实例，属 OOS-12 一类）；改绑存储的只有两个 `set_blob_store`。所以只有交出 `ERStorage`（或 `Controller`）的锁定行受影响：

- **HX-001**（`AsyncCleanupHookContext.storage`）、**HX-080**（`ERStorage::new`）、**HX-081**（`ERStorage::with_blob_store`）：经交出的 `ERStorage` 新增可达 `ERStorage::blob_store`、`ensure_blob_store`（取得存储后 `put`/`delete` 载荷）与 `ERStorage::set_blob_store`（改绑）。前两者按 D-16 (ii) 在 M-03 加闸，可作为与 SW 加闸同形的前提；`set_blob_store` 的行尚未归类，所以这三行只能带条件锁定，前提另含该行归「本项关闭」且处置为删除、改为私有或加闸。我的结论：在这两条前提下「本项关闭（保留）」不变。HX-081 自身围绕调用方的存储新建 `ERStorage`，不改绑内核持有的对象（D-16 (v) 修订）。
- **HX-078**（`SetupAcceptanceHook::before_setup`）：参数里的 `ERStorage` 同上，新增可达三个访问器与 `set_blob_store`；driver 参数仍属 OOS-05/OOS-03。结论「范围外并已登记」在前提（访问器加闸）下不变，但须在归类 `ERStorage::set_blob_store` 的那一步复核。
- **HX-053**（`Controller.storage`）：处置为改为私有，扩大的汇点集不改变它。
- **HX-058**（`TransactionalAuditContext` 回调）、**HX-056**（`ActionWriteContext`）、**HX-085/HX-086**（`BusinessTransactionScope`）、**HX-002**（事务连接）、**HX-050/HX-051**（driver）：这些类型的公开方法与字段里没有大对象存储或 `ERStorage`（`grep blob` 只在 `Controller`、`ERStorage` 上命中；交出 `ERStorage` 的位置清单见第 3 节），新汇点不增加它们的剩余写，结论不变。

## 锚定

提案（验收记录末尾）第 3–5 条写到处置的分布与扫查句的内容（前提 HX-118、HX-119、HX-126），超出契约允许验收者先读的「编号与计数」。我是在读验收记录「下一步要达成的结果」时连同它读到的。第 7 条本身已写明四行改带条件锁定，所以第 5 节的结论与验收记录的要求同源，不能单独作为独立性的证据；独立的部分是第 1–4 节（trait 表、S5、基础集与交出位置的独立脚本、改绑的字段与赋值枚举）和第 5 节对「只有交出 `ERStorage` 的行受影响」的源码核对。
