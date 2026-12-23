# M-04 step (8), the migration engine, the asynchronous output variant and the rows decision D-04 names. Positions are those of b6663a91.
_A = '裁定：第 55 圈，位置取自 b6663a9。'
_D = '`evidence/cycle-55/lane-d-a6b/'
_E = '（M-04 第 (8) 步 A6b；命令输出 ' + _D + 'facts.txt`）'
_CLS = '由声明驱动的框架写'
_GATE = '本项关闭（处置：加闸）'
_G = 'A6b'
_MB = 'src/runtime/pkg.generated.mbti'
_MM = 'src/migration/pkg.generated.mbti'
_PR = 'src/runtime/protocol.mbt'
_SC = 'src/runtime/scheduler.mbt'
_WA = 'src/runtime/write_authorization.mbt'
_M = 'src/migration/'
_PA = '写哪个对象、哪几列、哪种变更由声明与源码静态确定，按 P-1 口径 (a) 成立。不带前提。'
_MUT = '声明编译之后仍可改，登记为 OOS-09。'
_SAME = '剩下的写属同一类，所以本行归这一类。按 P-1 口径 (a) 成立。不带前提。'
_HTGT = ('handle 的目标在解析时对照 schema 的绑定固定下来（`ComputationRegistry::resolve_schema_handles`，`' + _PR + ':2196`、`:2212`），'
         '不经声明直接登记 handle 的两个入口带 `@kernel.Cap`（`ComputationRegistry::register_handle`、`Controller::register_computation`，`' + _MB + ':305`、`:444`）。')

def _gated(sym, n):
    return (_G, sym, _GATE, _A + _E + '设计 D-04，「立项时已知的成员」一句点名本符号。加闸由契约 1 B (3) 判定（facts.txt 第 9 节）：签名带 `@kernel.Cap`（`' + _MB + f':{n}`）。')

GROUPS += [('M-04 第 (8) 步 A6b：迁移引擎、异步输出变体与 D-04 点名的五行', _G, _D + '`（逐行语义裁定，位置取自 b6663a91）',
            '无：都不改源码', 4)]

ROWS.update({
    'OV-005': (_G, 'ComputationOutput::AsyncScheduled(@json.Json)', _CLS,
        _A + _E + '本行是计算交给内核应用的输出变体，带一个载荷（`ComputationOutput`，`' + _PR + ':108`，`' + _MB + ':280`），不带表名、列名与变更种类。'
        '内核应用输出变体的函数有两个（facts.txt 第 1 节），对本变体都不自己发语句。'
        '(1) 运行期：`apply_computation_output` 的这一分支（`' + _SC + ':1560`）把载荷交给两组钩子。'
        '`tell_async_scheduled`（`:1561`、`:1531`）把以这个计算为属主的上下文借给每个 `RuntimeHook::on_async_scheduled`（HX-076）；钩子经它做的写归上下文的各个写方法，写之前以这个属主问规则（`authorize_computation_write`，`' + _WA + ':163`），'
        '这一点靠借出的上下文与原来的同一个属主（`ComputationContext::lend`、`ComputationContext::write`，`' + _PR + ':292`、`:321`）。'
        '`notify_async_scheduled`（`' + _SC + ':1563`，`src/runtime/async_hook.mbt:75`）调用每个 `AsyncTaskLifecycleHook::on_async_scheduled`：异步引擎在这里写这个计算的任务表，归 TR-009；应用自己的钩子收到内核的事务连接，归 HX-064。'
        '(2) 迁移：`apply_migration_computation_output_in_tx` 的这一分支抛错（`' + _M + 'recompute_executor.mbt:2689`），不写。'
        '调度器里把上下文这样交给钩子的位置有两处，另一处在 `Scheduler::propagate_with_async_hooks`（`' + _SC + ':2217`、`:2220`），经 `IncrementalPlan::Async`，不经本变体；交给同两组钩子，写归同样的各行。'
        '交给钩子的 id 与目标取自 handle，宿主 id 由调度器给，载荷由计算给。' + _HTGT + _MUT + _PA),
    'TR-093': (_G, 'MigrationEngine::migrate', _CLS,
        _A + '（M-04 第 (8) 步 A6b；命令输出 ' + _D + 'reached.txt`：本行按名字到达的迁移包声明里，发语句、开事务、带能力调用、调应用处理器的各处；探针 ' + _D + 'probe.txt`）'
        '本行（`' + _M + 'migrate.mbt:389`–`:434`）是入口行：经别的人口行做的写归那些行，下面按编号引用。'
        '主体是 `MigrationEngine::migrate_with_lock`（`:449`）：把库里存的清单与 `controller.schema` 比较，经 TR-087 核对批准（`:605`），再在控制器自己的 driver 上写；选项 `dry_run` 时核对之后就返回（`:626`）。写集有四组。'
        '(1) 框架表 `_MigrationLock_`（`migration_lock_table_name`，`' + _M + 'lock.mbt:3`；只在 SQLite 上）、`_MigrationRunState_` 与 `_MigrationOpLog_`（`migration_run_state_table_name`、`migration_op_log_table_name`，`' + _M + 'run_state.mbt:3`、`:7`）、'
        '`_MigrationManifest_`（`save_migration_manifest_in_tx`，`' + _M + 'manifest.mbt:4398`）：建表与补列，写锁、运行记录、操作记录与清单的行；表名与列是源码里的常量。'
        '(2) 表结构，由存着的清单、库的目录与现在的 schema 之差定（`plan_migration_schema`，`' + _M + 'diff.mbt:1631`）：'
        '建表、加列、建索引与 id 序列（`apply_pre_recompute_ddl_with_op_log`，`' + _M + 'ddl_executor.mbt:1295`），同一函数也建框架表 `_RealDictionary_`（`:1570`），并照现在的 schema 建异步计算的任务表（`:1597`）、`_Outbox_`（`:1616`）、`_ScheduledTrigger_`（`:1624`）及它们的索引；'
        '改列与检查约束，SQLite 上重建整张表并抄行（`execute_sqlite_table_evolution_with_op_log`，`' + _M + 'column_promotion.mbt:1417`），PostgreSQL 上改表（`apply_postgres_table_evolution_in_tx`，`:1527`）；'
        '对齐约束与受管索引（`apply_pre_recompute_constraint_cleanup_in_tx`、`ensure_entity_identity_indexes_in_tx`、`reconcile_post_recompute_constraints_in_tx`、`reconcile_post_recompute_managed_indexes_in_tx`，`' + _M + 'ddl_executor.mbt:1678`、`:1776`、`:1896`、`:2087`）；'
        '删去 schema 里已没有的记录的空表（`assert_and_drop_empty_fact_tables_in_tx`，`:1845`），表名取自批准，核对要求它等于由两份清单得出的那一张（`validate_approved_diff_pure`，`' + _M + 'diff_validation.mbt:1080`）。'
        '(3) 新增且声明了缺省值的事实列（`plan_migration_schema`，`' + _M + 'diff.mbt:2014`），在这一列为空的行上补值（`apply_fact_backfill_row_in_tx`，`' + _M + 'recompute_executor.mbt:204` SW-039、`:215` SW-036；`try_backfill_fact_property_set_sql_in_tx`，`' + _M + 'set_backfill.mbt:1006`）。'
        '(4) 重算的计算的输出与状态。属主取自 schema 的绑定（`rebuilt_computation_owner`，`' + _M + 'computation_writes.mbt:11`；`seed_scoped_sequences_in_tx`，`' + _M + 'recompute_executor.mbt:4653`），'
        '内核替计算做的写之前都以这个属主问规则（`authorize_rebuild_write`，`' + _M + 'computation_writes.mbt:34`；`authorize_computation_write`，`' + _WA + ':163`），不符即抛错。'
        '输出：目标所在的行里目标的列，或删去这一行（`write_computation_columns_in_tx`，`' + _M + 'computation_writes.mbt:82` SW-027、`:87` SW-029、`:105` SW-039、`:111` SW-036）；'
        '目标的字典项（`write_migration_scalar_value_in_tx`，`' + _M + 'recompute_executor.mbt:2612`，HX-193）；'
        '目标的实体或关系里原有的行，删去（`delete_computation_rows_in_tx`，`' + _M + 'computation_writes.mbt:129`、`:153`；`delete_rows_of_replaced_computation_in_tx`，`' + _M + 'computation_succession.mbt:328`、`:341`）；'
        '目标的一列或几列，用一条 `UPDATE` 算出（`try_recompute_lookup_set_sql_in_tx`、`try_recompute_abelian_agg_set_sql_in_tx`、`try_recompute_extremum_set_sql_in_tx`，`' + _M + 'set_backfill.mbt:1969`、`:2749`、`:3034`）。'
        '状态：`_RealDictionary_` 里这个计算自己的内部键（`clear_computation_state_in_tx`，`' + _M + 'computation_succession.mbt:126`，HX-183；`write_persisted_sm_state_in_tx`，`' + _M + 'state_machine_migration.mbt:38`，SW-034；`seed_scoped_sequences_in_tx`，`' + _M + 'recompute_executor.mbt:4801`，SW-034；`try_recompute_abelian_agg_set_sql_in_tx`，`' + _M + 'set_backfill.mbt:2705`）。'
        '另删两种框架行：`_ScheduledTrigger_` 里某个计算还没有触发的计时器（`clear_waiting_timers_in_tx`，`' + _M + 'computation_succession.mbt:109`），与异步计算的任务表里还没有应用的行（`invalidate_async_task_table_by_name_in_tx`，`' + _M + 'recompute_executor.mbt:1657`）；任务表名由 schema 或存着的清单里的异步计算定。'
        '计算自己经上下文做的写归上下文的各个写方法，写之前以上下文的属主问同一条规则；上下文由 `Controller::rebuild_context`（HX-203）造（`run_migration_recomputations_in_tx`，`:4077`；`run_batched_short_tx_phase2`，`' + _M + 'keyset_batch.mbt:1582`、`:1678`），'
        '属主取自 handle，这一点靠 `ComputationContext::lend` 与 `ComputationContext::write`（`' + _PR + ':292`、`:321`）；它要的计时器交给控制器的钩子（`ComputationContext::schedule_timer`，`:624`，HX-077），触发器引擎的写归 TR-036。' + _HTGT +
        '生命周期后果：附录 F SW-027、SW-029、SW-034、SW-036、SW-039 各行「由声明决定」的全部对象；SW-036 的 K4 在一般的调用方是由补丁选定的，在本行补丁的列全部出自声明，没有调用方选定的列。'
        'SQLite 上的 `PRAGMA foreign_keys`（`execute_sqlite_table_evolution_with_op_log`，`' + _M + 'column_promotion.mbt:1392`）是连接设置，不写表。'
        '调用方给的批准与处理器表在开头各取一份（`' + _M + 'migrate.mbt:398`、`:399`）；批准决定重算哪些计算、旧数据怎样处置与状态名的对应，写到的表与列仍由上面各项定。'
        '应用的迁移处理器在途中运行（`resolve_default_backfill_value`，`' + _M + 'recompute_executor.mbt:149`；`run_migration_recomputations_in_tx`，`:3676`、`:3775`；`run_batched_short_tx_phase2`，`' + _M + 'keyset_batch.mbt:997`、`:1200`；`resolve_remapped_sm_output_value`，`' + _M + 'state_machine_migration.mbt:60`）：'
        '交回的是值，写到第 (3) 组的列或属主的目标与状态；它自己另做的写归 OOS-02，它收到的控制器归 HX-083。' + _MUT + _PA),
    'HX-114': (_G, 'MigrationEngine::as_setup_hook', _CLS,
        _A + '（M-04 第 (8) 步 A6b；命令输出 ' + _D + 'facts.txt` 与 ' + _D + 'reached.txt`）本行（`' + _M + 'setup_acceptance.mbt:1304`；`' + _MM + ':539`）以引擎的函数版本与给的选项造一个建库钩子交出。自己不写；归类按经这个钩子还能做的写。'
        '钩子的字段都是私有的（`MigrationSetupHook`，`' + _M + 'setup_acceptance.mbt:1295`–`:1300`），能用的是它的两个公开方法与 `SetupAcceptanceHook` 的两个方法（facts.txt 第 4 节）。'
        '写的有一个，即 TR-097 `after_setup`，已裁为本类，不带前提。'
        '其余的不写：`before_setup` 发的语句是读（`:1332`；reached.txt），`MigrationSetupHook::last_error` 与 `MigrationSetupHook::last_mode` 只返回字段（`:1318`、`:1325`）。'
        '写集是那一行的。' + _MUT + _SAME),
    'HX-115': (_G, 'MigrationEngine::new', _CLS,
        _A + '（M-04 第 (8) 步 A6b；命令输出 ' + _D + 'facts.txt` 与 ' + _D + 'reached.txt`）本行（`' + _M + 'setup_acceptance.mbt:1036`；`' + _MM + ':544`）以给的函数版本与一个开关造一个迁移引擎交出。自己不写；归类按经这个引擎还能做的写。'
        '引擎的字段都是私有的（`MigrationEngine`，`' + _M + 'setup_acceptance.mbt:1031`、`:1032`），能用的是它的公开方法（facts.txt 第 4 节）。'
        '发写语句或使别的行写的有五个，即 TR-086、TR-087、TR-093、TR-095、TR-096：`generate_migration_diff`、`validate_approved_diff`、`migrate`、`create_migration_baseline`、`setup`，都裁为本类，不带前提。'
        '`as_setup_hook` 交出一个建库钩子，归 HX-114。`MigrationEngine::build_manifest` 由 schema 得出清单，不发语句（`:1049`；reached.txt）。'
        '写集是上面各行的。' + _MUT + _SAME),
    'TR-124': _gated('Controller::propagate_mutations_in_tx', 434),
    'TR-125': _gated('Controller::propagate_mutations_with_phase1_in_tx', 435),
    'TR-126': _gated('Controller::notify_before_commit_in_tx', 430),
    'TR-140': _gated('Controller::claim_idempotency_in_tx', 402),
    'TR-141': _gated('Controller::finish_idempotency_in_tx', 419),
})
