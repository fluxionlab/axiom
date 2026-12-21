# Write-set table of M-02 step 7 rework (contract 1 C, "保留行的写集按存储方法实际写入的对象写").
# One entry per storage write method of population 3.6 (SW-001..SW-044) and per S2 helper of
# src/runtime/row_insert.mbt. Written from the source at the step commit (src/ identical to 0a81e35).
# Each entry: (named record, other objects, decided by, sources). The column 「到达的写声明（派生）」 of
# appendix F is not written here: gen_population.py computes it from storage-edges.tsv and
# writeset-edges.tsv (section 1 (xiii)).
#
# Object kinds used below (section 1 (xiii)-3 lists them with their sources):
#   K1 reliance cascade, K2 join-table links of dying rows, K3 referencing inline FK set to NULL,
#   K4 inline FK property in the caller's fields (a link of a relation whose FK sits on this entity),
#   K5 payload of an ExternalBlobRef column in the blob store, K6 kernel id sequence,
#   K7 the host's previous link in the same inline-FK relation, K8 nested records of other entities,
#   K9 nested links, K10 exclusive-side conflicting links, K11 pruned links of the owner,
#   K12 declared insert-only columns added by the S2 entry.

_K4_NOTE = '（D-04「调用方选定的值落在属主目标之外」；外键列登记为宿主实体的列：`src/storage/table_map.mbt:2470`–`:2486`；关系名与标量属性同名在编译时被拒：`src/core/schema.mbt:3826`–`:3842`）'
_K5 = 'K5 声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（列取值的一部分，设计 D-16 (i)）'
_K5_SRC = '`src/storage/blob_store.mbt:490`（`put` 于 `:530`、`:553`）'
_K6 = 'K6 内核的 id 序列（不是基础事实）'
_DEL_OBJ = ('K1 沿 reliance 关系多跳删除依赖方实体的行；K2 以被删行为端点的连接表关系的连接（删除）；'
            'K3 外键放在别的实体上、指向被删行的关系：存活宿主行的外键置空（发 `Update` 事件），被删集合内的宿主行外键静默置空；'
            'K13 被删行（根行与 K1 的行）自身外键列上存放的连接：外键放在本实体上、被引用一端存活的关系的连接随行删除（不另发语句，不发关系级事件，OOS-15）')
_DEL_BY = ('K1–K3、K13 都是生命周期后果：由关系声明决定——`Relation.is_target_reliance`（`src/core/relation.mbt:73`）、'
           '`reliance_input_types`、基数与布局（`src/storage/table_map.mbt:2419`–`:2446`）；调用方只选根行（`match_exp`）。外键置空的补丁由内核构造，只含 `NULL`')
_DEL_SRC = ('K1 `src/storage/er_storage.mbt:3261`–`:3420`（发现）、`:3943`–`:4026`（删除）；K2 `:3604`–`:3720`；'
            'K3 `:3743`–`:3805`（经 `update_in_tx_with_ledger`）、`:3856`–`:3884`；'
            'K13 随 `:3966`、`:4005`、`:4026` 的行删除，外键列登记于 `src/storage/table_map.mbt:2484`，内核为它采集过滤关系视图成员 `src/storage/er_storage.mbt:3504`–`:3591`、发视图 `Delete` 事件 `:4038` 起；已执行：复评 c18（`evidence/cycle-19/review-c18/probes-output-native.txt`）')

W = {
    'ERStorage::atomic_compare_and_set': (
        '同 `atomic_compare_and_set_in_tx`', '同 `atomic_compare_and_set_in_tx`', '同 `atomic_compare_and_set_in_tx`',
        '`src/storage/atomic.mbt:679`：在自开事务里转调 `atomic_compare_and_set_in_tx`'),
    'ERStorage::atomic_compare_and_set_global': (
        '`_RealDictionary_` 中调用方给的键的一行', '无', '—', '`src/storage/atomic.mbt:747`：转调 `atomic_compare_and_set`，目标 `AtomicTarget::GlobalKey`'),
    'ERStorage::atomic_compare_and_set_global_in_tx': (
        '`_RealDictionary_` 中调用方给的键的一行', '无', '—', '`src/storage/atomic.mbt:726`：转调 `atomic_compare_and_set_in_tx`，目标 `AtomicTarget::GlobalKey`'),
    'ERStorage::atomic_compare_and_set_in_tx': (
        '`RecordField`：调用方给的实体、记录 id 与列；`GlobalKey`：`_RealDictionary_` 中该键的一行（首次写入时插入）',
        'K4 `RecordField` 的列若是外键放在该实体上的关系的外键列，就改写该关系的连接（列校验只排除 `id`、判别列与 identity 列，外键列是 Text 列，能过）；不经视图与外键转移检查',
        'K4 由调用方参数 `property` 与取值决定' + _K4_NOTE + '。读码，未执行',
        '`src/storage/atomic.mbt:106`–`:139`（列校验）、`:441` 起；DML `:506`、`:555`、`:620`、`:667`'),
    'ERStorage::atomic_delta': (
        '同 `atomic_delta_in_tx`', '同 `atomic_delta_in_tx`', '同 `atomic_delta_in_tx`', '`src/storage/concurrency_primitives.mbt:1921`：在自开事务里转调'),
    'ERStorage::atomic_delta_in_tx': (
        '调用方给的实体里 `match_exp` 选中的行，列取自 `deltas` 的键（数值加法增量）',
        '无：补丁碰到外键放在该实体上的关系的外键列时报错',
        '—', '`src/storage/concurrency_primitives.mbt:1672`–`:1677`（拒绝内联外键）；DML `:1725`、`:1840`'),
    'ERStorage::atomic_increment': (
        '同 `atomic_increment_in_tx`', '同 `atomic_increment_in_tx`', '同 `atomic_increment_in_tx`', '`src/storage/atomic.mbt:420`：在自开事务里转调'),
    'ERStorage::atomic_increment_global': (
        '`_RealDictionary_` 中调用方给的键的一行', '无', '—', '`src/storage/atomic.mbt:715`：转调 `atomic_increment`，目标 `AtomicTarget::GlobalKey`'),
    'ERStorage::atomic_increment_global_in_tx': (
        '`_RealDictionary_` 中调用方给的键的一行', '无', '—', '`src/storage/atomic.mbt:704`：转调 `atomic_increment_in_tx`，目标 `AtomicTarget::GlobalKey`'),
    'ERStorage::atomic_increment_in_tx': (
        '`RecordField`：调用方给的实体、记录 id 与数值列；`GlobalKey`：`_RealDictionary_` 中该键的一行（不存在时先插入种子行）',
        '无：`RecordField` 只接受 Int、Float 列，外键列是 Text 列', '—',
        '`src/storage/atomic.mbt:144` 起；DML `:228`、`:272`、`:303`、`:343`、`:383`'),
    'ERStorage::claim_dispatch_idempotency_in_tx': (
        '框架表 `_DispatchIdempotency_` 中调用方给的键的一行', '无', '—', '`src/storage/idempotency.mbt:221` 起；DML `:263`'),
    'ERStorage::compare_and_set_record': (
        '同 `compare_and_set_record_in_tx`', '同 `compare_and_set_record_in_tx`', '同 `compare_and_set_record_in_tx`',
        '`src/storage/concurrency_primitives.mbt:458`：在自开事务里转调'),
    'ERStorage::compare_and_set_record_in_tx': (
        '调用方给的实体里按 id 的一行，列取自补丁；`expected_*` 只作更新条件',
        'K4 补丁里的外键属性改写外键放在该实体上的关系的连接；' + _K5,
        'K4 由调用方补丁决定' + _K4_NOTE + '；K5 列由声明，载荷由调用方',
        '`src/storage/concurrency_primitives.mbt:113` 起；K4 `:324`–`:330`（外键转移）、`:445`；K5 `:193`；DML `:247`、`:387`'),
    'ERStorage::compare_and_set_relation': (
        '同 `compare_and_set_relation_in_tx`', '同 `compare_and_set_relation_in_tx`', '同 `compare_and_set_relation_in_tx`',
        '`src/storage/concurrency_primitives.mbt:752`：在自开事务里转调'),
    'ERStorage::compare_and_set_relation_in_tx': (
        '调用方给的关系里按连接 id 的一条连接，只改附带属性（`id`、`source_id`、`target_id` 被拒）',
        _K5, 'K5 列由声明，载荷由调用方',
        '`src/storage/concurrency_primitives.mbt:523` 起；属性校验 `src/storage/relation_writes.mbt:24` 起（保留列 `:34`）；K5 `:579`；DML `:698`'),
    'ERStorage::create': (
        '同 `create_in_tx`', '同 `create_in_tx`', '同 `create_in_tx`', '`src/storage/er_storage.mbt:5180`：在自开事务里转调'),
    'ERStorage::create_batch': (
        '同 `create_batch_in_tx`', '同 `create_batch_in_tx`', '同 `create_batch_in_tx`', '`src/storage/er_storage.mbt:5203`：在自开事务里转调'),
    'ERStorage::create_batch_in_tx': (
        '调用方给的实体里的若干新行（带 `Entity.identity` 的实体逐行走 `create_in_tx`）',
        'K4 各行字段里的外键属性建出外键放在该实体上的关系的连接；' + _K5 + '；' + _K6,
        'K4 由调用方字段决定' + _K4_NOTE + '；K5 列由声明，载荷由调用方；K6 内核',
        '`src/storage/er_storage.mbt:978` 起；identity 分流 `:1042`–`:1044`；K4 `:1071`–`:1072`、`:1210`–`:1211`；K5 `:1106`；K6 `:1062`、`:1312`；DML `:1274`'),
    'ERStorage::create_in_tx': (
        '调用方给的实体里的一行新行（合并实体写物理表并由内核设判别列）',
        'K4 字段里的外键属性建出外键放在该实体上的关系的连接；' + _K5 + '；' + _K6,
        'K4 由调用方字段决定' + _K4_NOTE + '。已执行：设计 F-17 的 E3；K5 列由声明，载荷由调用方；K6 内核',
        '`src/storage/er_storage.mbt:642`、`:661` 起；K4 `:812`–`:841`；K5 `:724`；K6 `:745`、`:880`、`:941`；DML `:868`、`:929`'),
    'ERStorage::create_relation': (
        '同 `create_relation_in_tx`', '同 `create_relation_in_tx`', '同 `create_relation_in_tx`', '`src/storage/er_storage.mbt:5280`：在自开事务里转调'),
    'ERStorage::create_relation_in_tx': (
        '调用方给的关系里一条新连接：连接表布局插入一行；内联外键布局改写宿主行的外键列（不接受附带属性）',
        'K7 内联外键布局下，宿主在该关系里原有的连接被替换；连接表布局下 ' + _K5 + '；' + _K6 + '（连接 id）',
        'K7 生命周期后果：由关系的基数与布局决定，仍在该关系之内；K5 列由声明，载荷由调用方；K6 内核',
        '`src/storage/er_storage.mbt:4149`、`:4172` 起；K7 `:4254`–`:4281`（经 `update_in_tx_with_ledger`）；K5 `:4317`；K6 `:4384`；DML `:4461`'),
    'ERStorage::create_with_relations': (
        '同 `create_with_relations_in_tx`', '同 `create_with_relations_in_tx`', '同 `create_with_relations_in_tx`',
        '`src/storage/relation_writes.mbt:1561`：在自开事务里转调'),
    'ERStorage::create_with_relations_in_tx': (
        '调用方给的实体里的一行新行（根）',
        'K8 输入点名的关系另一端实体里的新行（任意深度）；K9 输入点名的关系的连接；K10 独占一侧已有的冲突连接被解除（外键置空或连接删除）；'
        '以及每个新行、新连接各自的 K4、K5、K6、K7（同 `create_in_tx`、`create_relation_in_tx`）',
        'K8、K9 由调用方的输入结构决定（关系名、嵌套记录与字段）；K10 由关系的基数决定，因调用方选定的新连接而触发',
        '`src/storage/relation_writes.mbt:1527` 起；K8 `:1316`–`:1401`、`:1434`–`:1480`；K9 `:1510`；K10 `:1092`–`:1170`、`:1359`、`:1501`'),
    'ERStorage::delete': (
        '同 `delete_in_tx`', '同 `delete_in_tx`', '同 `delete_in_tx`', '`src/storage/er_storage.mbt:5258`：在自开事务里转调'),
    'ERStorage::delete_beyond_cap_window_in_tx': (
        '调用方给的实体里按分区与排序超出保留数的行（删除）',
        '带条件：实体做内联外键的宿主时，K13 被删行自身外键列上存放的连接随行删除；实体做连接表端点或被别的行的外键引用时，数据库外键（不带动作、不可延迟，SQLite 打开外键检查）拒绝这条 `DELETE`，不写（读码，未执行）；合并表上只删本实体视图里的行（子查询带视图条件），不碰同表别的实体的行；不级联（K1–K3 都没有）。方法本身不排除前两种实体',
        'K13 由关系的基数与布局决定（生命周期后果）。唯一的非测试调用方 `Controller::delete_beyond_cap`（`src/runtime/retention.mbt:244`）只在实体没有判别列、不做任何关系端点、没有指向它的外键时才走这一路（`:121`–`:142`），所以对这一调用方 K13 为空、也不会被拒',
        '`src/storage/rich_queries.mbt:1760` 起；DML `:1784`；视图条件 `:1768`、`:1718`–`:1723`；外键 DDL `src/storage/sql_compiler.mbt:243`、`:281`、`:405`；SQLite 外键检查 `src/driver/sqlite_stub.c:217`、`src/driver/sqlite_js.mbt:23`；外键列登记 `src/storage/table_map.mbt:2484`'),
    'ERStorage::delete_dispatch_idempotency_entries_in_tx': (
        '框架表 `_DispatchIdempotency_` 中调用方给的若干键的行', '无', '—', '`src/storage/idempotency.mbt:494` 起；DML `:532`'),
    'ERStorage::delete_in_tx': (
        '调用方给的实体里 `match_exp` 选中的行（删除；根行）',
        _DEL_OBJ, _DEL_BY + '。已执行：设计 F-17 的 E2；编译器不对级联建模，OOS-06',
        '`src/storage/er_storage.mbt:3214`、`:3231` 起；' + _DEL_SRC),
    'ERStorage::delete_relation': (
        '同 `delete_relation_in_tx`', '同 `delete_relation_in_tx`', '同 `delete_relation_in_tx`', '`src/storage/er_storage.mbt:5311`：在自开事务里转调'),
    'ERStorage::delete_relation_in_tx': (
        '调用方给的关系里两个端点之间的连接：连接表布局删除连接行；内联外键布局把宿主行的外键置空',
        '无（不级联；置空的补丁由内核构造，只含 `NULL`）', '—',
        '`src/storage/er_storage.mbt:4497`、`:4516` 起；内联外键 `:4527`–`:4556`；DML `:4695`'),
    'ERStorage::ensure_record_by_key_in_tx': (
        '调用方给的实体里按自然键的一行：不存在时插入，存在时不改',
        'K4 新行字段里的外键属性建出外键放在该实体上的关系的连接；' + _K5 + '；' + _K6,
        'K4 由调用方字段决定' + _K4_NOTE + '；K5 列由声明，载荷由调用方；K6 内核',
        '`src/storage/concurrency_primitives.mbt:1177`、`:1193` 起；K4 `:1365`–`:1372`；K5 `:1258`；K6 `:1284`、`:1417`；DML `:1405`'),
    'ERStorage::finish_dispatch_idempotency_in_tx': (
        '框架表 `_DispatchIdempotency_` 中调用方给的键的一行', '无', '—', '`src/storage/idempotency.mbt:335` 起；DML `:386`'),
    'ERStorage::lock_global_key_in_tx': (
        '`_RealDictionary_` 中调用方给的键的一行（PostgreSQL 上不存在时插入占位行再加锁）', '无', '—',
        '`src/storage/global_state.mbt:277` 起；DML `:286`'),
    'ERStorage::set_global_value': (
        '`_RealDictionary_` 中调用方给的键的一行', '无', '—', '`src/storage/global_state.mbt:358` 起；DML `:366`'),
    'ERStorage::set_global_value_in_tx': (
        '`_RealDictionary_` 中调用方给的键的一行', '无', '—', '`src/storage/global_state.mbt:343` 起；DML `:351`'),
    'ERStorage::update': (
        '同 `update_in_tx`', '同 `update_in_tx`', '同 `update_in_tx`', '`src/storage/er_storage.mbt:5226`：在自开事务里转调'),
    'ERStorage::update_in_tx': (
        '调用方给的实体里 `match_exp` 选中的行，列取自补丁',
        'K4 补丁里的外键属性改写外键放在该实体上的关系的连接（新建、改连或解除）；' + _K5,
        'K4 由调用方补丁决定' + _K4_NOTE + '；K5 列由声明，载荷由调用方',
        '`src/storage/er_storage.mbt:2765`、`:2788` 起；K4 `:2992`（`collect_inline_fk_transition_checks_in_tx`，`src/storage/filtered_views.mbt:1962` 起）、`:3174`；K5 `:2845`；DML `:2900`、`:3084`、`:3117`'),
    'ERStorage::update_relation': (
        '同 `update_relation_in_tx`', '同 `update_relation_in_tx`', '同 `update_relation_in_tx`', '`src/storage/relation_writes.mbt:692`：在自开事务里转调'),
    'ERStorage::update_relation_by_id': (
        '同 `update_relation_by_id_in_tx`', '同 `update_relation_by_id_in_tx`', '同 `update_relation_by_id_in_tx`',
        '`src/storage/relation_writes.mbt:783`：在自开事务里转调'),
    'ERStorage::update_relation_by_id_in_tx': (
        '调用方给的关系里按连接 id 的一条连接，只改附带属性', '同 `update_relation_in_tx`', '同 `update_relation_in_tx`',
        '`src/storage/relation_writes.mbt:718`、`:739` 起，转调 `update_relation_in_tx_with_ledger`（`:767`）'),
    'ERStorage::update_relation_in_tx': (
        '调用方给的关系里 `match_exp` 选中的连接，只改附带属性（`id`、`source_id`、`target_id` 被拒）',
        _K5, 'K5 列由声明，载荷由调用方',
        '`src/storage/relation_writes.mbt:407`、`:428` 起；属性校验 `:24` 起（保留列 `:34`）；K5 `:542`；DML `:649`'),
    'ERStorage::update_with_relations': (
        '同 `update_with_relations_in_tx`', '同 `update_with_relations_in_tx`', '同 `update_with_relations_in_tx`',
        '`src/storage/relation_writes.mbt:1848`：在自开事务里转调'),
    'ERStorage::update_with_relations_in_tx': (
        '调用方给的实体里 `match_exp` 选中的行（根），列取自输入的标量字段',
        'K8 输入点名的关系另一端实体里的新行；K9 输入点名的关系的连接（新建，或更新保留连接的附带属性）；K10 独占一侧已有的冲突连接被解除；'
        'K11 根在该关系上不在保留集里的已有连接被解除（替换语义）；以及根行与每个新行、新连接各自的 K4、K5、K6、K7（同 `update_in_tx`、`create_in_tx`、`create_relation_in_tx`）',
        'K8、K9、K11 由调用方的输入结构决定；K10 由关系的基数决定，因调用方选定的新连接而触发',
        '`src/storage/relation_writes.mbt:1587`、`:1603` 起；根行 `:1715`；K8 `:1694`、`:1748`；K9 `:1796`、`:1819`；K10 `:1680`；K11 `:1178`–`:1310`、`:1785`'),
    'ERStorage::upsert_by_key': (
        '同 `upsert_by_key_in_tx`', '同 `upsert_by_key_in_tx`', '同 `upsert_by_key_in_tx`', '`src/storage/concurrency_primitives.mbt:1470`：在自开事务里转调'),
    'ERStorage::upsert_by_key_in_tx': (
        '调用方给的实体里按自然键的一行：不存在时插入（`ON CONFLICT DO NOTHING`），存在时按字段更新',
        'K4 字段里的外键属性在新建或更新时写外键放在该实体上的关系的连接；' + _K5 + '；' + _K6,
        'K4 由调用方字段决定' + _K4_NOTE + '；K5 列由声明，载荷由调用方；K6 内核',
        '`src/storage/concurrency_primitives.mbt:797`、`:833` 起；K4 `:1018`–`:1030`（新建）、`:1153`（更新，经 `update_in_tx_with_ledger`）；K5 `:903`、`:914`；K6 `:937`、`:1072`；DML `:1060`'),
    'insert_entity_row_in_tx': (
        '同 `ERStorage::create_in_tx`（`src/runtime/row_insert.mbt:41` 起，转调于 `:50`）',
        'K12 声明的新行列：时钟默认列（`DefaultValueSpec::NowMs`）与状态机的初始状态、初始版本列；以及 `ERStorage::create_in_tx` 一行的全部对象',
        'K12 由声明决定（列默认值与 `RecordStateMachine` 绑定），只用于新行；其余同 `ERStorage::create_in_tx`',
        '`src/runtime/row_insert.mbt:167`–`:190`（`resolve_insert_row`）、`:216`（`resolve_clock_defaults`）、`src/runtime/rsm_init.mbt:689`'),
    'insert_entity_rows_in_tx': (
        '同 `ERStorage::create_batch_in_tx`（`src/runtime/row_insert.mbt:59` 起，转调于 `:68`）',
        'K12 同上，逐行；以及 `ERStorage::create_batch_in_tx` 一行的全部对象',
        'K12 由声明决定；其余同 `ERStorage::create_batch_in_tx`', '`src/runtime/row_insert.mbt:195` 起（`resolve_insert_rows`）'),
    'insert_relation_link_in_tx': (
        '同 `ERStorage::create_relation_in_tx`（`src/runtime/row_insert.mbt:78` 起，转调于 `:98`）',
        'K12 同上，以端点为求值输入；以及 `ERStorage::create_relation_in_tx` 一行的全部对象',
        'K12 由声明决定；其余同 `ERStorage::create_relation_in_tx`', '`src/runtime/row_insert.mbt:89`–`:97`'),
    'upsert_entity_row_by_key_in_tx': (
        '同 `ERStorage::upsert_by_key_in_tx`（`src/runtime/row_insert.mbt:114` 起，转调于 `:131`）',
        'K12 同上，只作新建时的插入专用列，不进入已有行的更新；以及 `ERStorage::upsert_by_key_in_tx` 一行的全部对象',
        'K12 由声明决定；其余同 `ERStorage::upsert_by_key_in_tx`', '`src/runtime/row_insert.mbt:123`–`:130`'),
    'ensure_entity_row_by_key_in_tx': (
        '同 `ERStorage::ensure_record_by_key_in_tx`（`src/runtime/row_insert.mbt:147` 起，转调于 `:157`）',
        'K12 同上；以及 `ERStorage::ensure_record_by_key_in_tx` 一行的全部对象',
        'K12 由声明决定；其余同 `ERStorage::ensure_record_by_key_in_tx`', '`src/runtime/row_insert.mbt:156`'),
}

S2 = [('src/runtime/row_insert.mbt:41', 'insert_entity_row_in_tx'), ('src/runtime/row_insert.mbt:59', 'insert_entity_rows_in_tx'),
      ('src/runtime/row_insert.mbt:78', 'insert_relation_link_in_tx'), ('src/runtime/row_insert.mbt:114', 'upsert_entity_row_by_key_in_tx'),
      ('src/runtime/row_insert.mbt:147', 'ensure_entity_row_by_key_in_tx')]
# The storage method each S2 helper calls (its reach is the reach of that method).
S2_CALLS = {'insert_entity_row_in_tx': 'ERStorage::create_in_tx', 'insert_entity_rows_in_tx': 'ERStorage::create_batch_in_tx',
            'insert_relation_link_in_tx': 'ERStorage::create_relation_in_tx', 'upsert_entity_row_by_key_in_tx': 'ERStorage::upsert_by_key_in_tx',
            'ensure_entity_row_by_key_in_tx': 'ERStorage::ensure_record_by_key_in_tx'}

# Reverse check of source (B) (contract 1 C, M-02 step 7 second rework): every DML or sequence call site of
# appendix A.2 that a row of appendix F reaches is attributed to the named record ('点名') or to object kinds.
# '不经' marks a site of a reached declaration that the row's fixed arguments never take (written with the reason).
_E, _C, _A, _G, _I, _R, _Q = ('src/storage/er_storage.mbt', 'src/storage/concurrency_primitives.mbt', 'src/storage/atomic.mbt',
                              'src/storage/global_state.mbt', 'src/storage/idempotency.mbt', 'src/storage/relation_writes.mbt',
                              'src/storage/rich_queries.mbt')
SITE = {
    f'{_A}:228': '点名', f'{_A}:272': '点名', f'{_A}:303': '点名', f'{_A}:343': '点名', f'{_A}:383': '点名',
    f'{_A}:506': '点名 K4', f'{_A}:555': '点名 K4', f'{_A}:620': '点名', f'{_A}:667': '点名',
    f'{_C}:247': '点名 K4', f'{_C}:387': '点名 K4', f'{_C}:698': '点名', f'{_C}:1060': '点名 K4', f'{_C}:1405': '点名 K4',
    f'{_C}:1725': '点名', f'{_C}:1840': '点名',
    f'{_E}:868': '点名 K4', f'{_E}:929': '点名 K4', f'{_E}:1274': '点名 K4',
    f'{_E}:2900': '点名 K4', f'{_E}:3084': '点名 K4', f'{_E}:3117': '点名 K4',
    f'{_E}:3720': 'K2', f'{_E}:3884': 'K3', f'{_E}:3966': '点名 K13', f'{_E}:4005': 'K1 K13', f'{_E}:4026': 'K1 K13',
    f'{_E}:4461': '点名', f'{_E}:4695': '点名',
    f'{_E}:269': 'K6', f'{_E}:320': 'K6', f'{_E}:378': 'K6', f'{_E}:621': 'K6',
    f'{_G}:286': '点名', f'{_G}:351': '点名', f'{_G}:366': '点名',
    f'{_I}:263': '点名', f'{_I}:386': '点名', f'{_I}:532': '点名',
    f'{_R}:649': '点名', f'{_Q}:1784': '点名 K13',
}
_UPD = (f'{_E}:2900', f'{_E}:3084', f'{_E}:3117')
_GLOBAL_ONLY = '不经（目标固定为 `AtomicTarget::GlobalKey`）'
_CTX_RAW = {
    # update_in_tx_with_ledger reached from another write declaration
    ('ERStorage::delete_in_tx', _UPD): 'K3',
    ('ERStorage::create_relation_in_tx', _UPD): '点名 K7',
    ('ERStorage::delete_relation_in_tx', _UPD): '点名',
    ('ERStorage::create_with_relations_in_tx', _UPD): 'K9 K7 K10',
    ('ERStorage::update_with_relations_in_tx', _UPD): '点名 K4 K9 K7 K10 K11',
    ('ERStorage::create_with_relations_in_tx', (f'{_E}:868', f'{_E}:929')): '点名 K4 K8',
    ('ERStorage::update_with_relations_in_tx', (f'{_E}:868', f'{_E}:929')): 'K8 K4',
    ('ERStorage::create_with_relations_in_tx', (f'{_E}:4461',)): 'K9',
    ('ERStorage::update_with_relations_in_tx', (f'{_E}:4461',)): 'K9',
    ('ERStorage::create_with_relations_in_tx', (f'{_E}:4695',)): 'K10',
    ('ERStorage::update_with_relations_in_tx', (f'{_E}:4695',)): 'K10 K11',
    ('ERStorage::update_with_relations_in_tx', (f'{_R}:649',)): 'K9',
    ('ERStorage::atomic_increment_global_in_tx', (f'{_A}:228',)): _GLOBAL_ONLY,
    ('ERStorage::atomic_compare_and_set_global_in_tx', (f'{_A}:506', f'{_A}:555')): _GLOBAL_ONLY,
}
# wrappers that only forward (same reach and same arguments) use the context of the method they forward to
FORWARD = {'ERStorage::delete': 'ERStorage::delete_in_tx', 'ERStorage::create_relation': 'ERStorage::create_relation_in_tx',
           'ERStorage::delete_relation': 'ERStorage::delete_relation_in_tx', 'ERStorage::create_with_relations': 'ERStorage::create_with_relations_in_tx',
           'ERStorage::update_with_relations': 'ERStorage::update_with_relations_in_tx', 'ERStorage::atomic_increment_global': 'ERStorage::atomic_increment_global_in_tx',
           'ERStorage::atomic_compare_and_set_global': 'ERStorage::atomic_compare_and_set_global_in_tx'}
CTX = {(k, site): v for (k, sites), v in _CTX_RAW.items() for site in sites}

def attribute(sym, site):
    sym = FORWARD.get(sym, sym)
    return CTX.get((sym, site), SITE[site])
