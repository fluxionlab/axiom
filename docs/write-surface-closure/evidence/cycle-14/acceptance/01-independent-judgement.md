# 第 14 圈验收者的独立裁定（M-02 第 6 步）

在本分支 HEAD `9f41e66` 的干净克隆上，从源码与 `.mbti` 写成；`git diff --stat 4bdf13c HEAD -- src` 为空。

**写本文件之前读过的材料：**
- 任务文件、设计全文（含 D-03、D-16、D-17、D-18）；
- 验收记录全文，**包括末尾工作者提案第 1–6 条**（见第 5 节「锚定」）；
- 第 13 圈验收的 `01-independent-judgement.md` 与 `03-verification.md`；
- `evidence/cycle-11/review-c10/verification.txt` 第 1–5 节；
- 无归类视图（`gen_population.py --view`）中本步 51 行的前五栏；
- `storage-nondml-seeds.tsv` 与 `storage-nondml-edges.tsv` 前 3 行（派生数据，不带判定栏）。

**没有读：** `population.md` 的「归类」「依据」两栏、第 1 节 (viii)-7 与 (viii)-8 的文字、第 6 节、`classified.py` 与两个模板的差异、工作者的重跑日志、工作者在 `retro.md` 的条目；没有运行 `01-rerun.sh`。

**本步的行集**（复评 c10 的编号差集命令，`4bdf13c` → HEAD）：SW-001–SW-044、SN-001–SN-007，共 51 行；反向差集为空。本步不涉及 TR-100、TR-101，HX-085、HX-086 的条件锁定不动。

## 1. 源码事实（非测试代码；命令在克隆根目录运行）

- **完备性。** `src/storage/pkg.generated.mbti` 中 `ERStorage` 的公开方法 75 个，其中 44 个是 3.6 的行。其余 31 个：
  - 3.7 的 7 个：`find`、`find_in_tx`、`find_one`、`find_one_in_tx`、`find_page`、`find_page_in_tx`、`setup`；
  - 已在别的节成行的 5 个：`new`（HX-080）、`with_blob_store`（HX-081）、`blob_store`（HX-118）、`ensure_blob_store`（HX-119）、`set_blob_store`（HX-126）；
  - 不到达汇点的读 19 个：`aggregate`、`aggregate_in_tx`、`compile_find_sql`、`count`、`count_in_tx`、`entity_creation_order`、`eval_local_match_exp_bool`、`find_beyond_cap_ids_in_tx`、`find_dispatch_idempotency_candidates_in_tx`、`find_first_relation_by_fields_in_tx`、`find_relation_by_id`、`find_relation_by_id_in_tx`、`find_relations`、`find_relations_in_tx`、`get_global_value`、`get_global_value_in_tx`、`hydrate_equi_joins`、`hydrate_equi_joins_in_tx`、`load_dispatch_idempotency_in_tx`。抽查 `load_dispatch_idempotency_in_tx`、`find_dispatch_idempotency_candidates_in_tx`（`idempotency.mbt:158`、`:403`，只有 `SELECT`，前者在 PG 上可带 `FOR UPDATE`）与 `get_global_value_in_tx`（`global_state.mbt:305`）。
- **44 个写方法的写入对象**（签名取自 `.mbti`；对象由调用方的参数决定）：
  - 实体行（实体名、`MatchExp` 或 id、字段值由调用方给）：`create`、`create_in_tx`、`create_batch`、`create_batch_in_tx`、`update`、`update_in_tx`、`delete`、`delete_in_tx`、`atomic_delta`、`atomic_delta_in_tx`、`compare_and_set_record`、`compare_and_set_record_in_tx`、`upsert_by_key`、`upsert_by_key_in_tx`、`ensure_record_by_key_in_tx`、`delete_beyond_cap_window_in_tx`（调用方选实体、分区、保留数与排序，一条窗口 `DELETE`，`rich_queries.mbt:1760`–`:1790`）；
  - 实体行与关系行一并：`create_with_relations`、`create_with_relations_in_tx`、`update_with_relations`、`update_with_relations_in_tx`；
  - 关系行：`create_relation`、`create_relation_in_tx`、`update_relation`、`update_relation_in_tx`、`update_relation_by_id`、`update_relation_by_id_in_tx`、`delete_relation`、`delete_relation_in_tx`、`compare_and_set_relation`、`compare_and_set_relation_in_tx`；
  - 记录字段或全局键（`AtomicTarget`）：`atomic_increment`、`atomic_increment_in_tx`、`atomic_compare_and_set`、`atomic_compare_and_set_in_tx`；
  - `_RealDictionary_` 的键：`atomic_increment_global`、`atomic_increment_global_in_tx`、`atomic_compare_and_set_global`、`atomic_compare_and_set_global_in_tx`、`set_global_value`、`set_global_value_in_tx`、`lock_global_key_in_tx`（PG 上对不存在的键先插入 `'null'` 占位行再 `FOR UPDATE`，`global_state.mbt:277`–`:299`；SQLite 上只读）；
  - `_DispatchIdempotency_`：`claim_dispatch_idempotency_in_tx`（`INSERT … ON CONFLICT DO NOTHING`，`idempotency.mbt:234`–`:262`）、`finish_dispatch_idempotency_in_tx`（把 `in_flight` 行改为 `succeeded` 并写入调用方给的 `result_json`、`context_json`，`:347`–`:377`）、`delete_dispatch_idempotency_entries_in_tx`（按调用方给的 `(namespace, key_hash)` 删除，`:531`）。后果：持有句柄与事务的代码可以伪造一条成功记录，使带同一幂等键的派发不执行其声明的写而直接返回伪造的结果，或删掉记录使已执行的派发可以重放。
  - 非事务形式的写方法都以调用方给的 `&DatabaseDriver` 执行（签名第二个参数）。
- **调用方**（按方法名的近似检索：`git grep -n -E "\.<m>\(" -- 'src/*.mbt' ':!src/storage/*' ':!*_test.mbt' ':!*_wbtest.mbt'`，同包与测试另检；`.create(`、`.delete(` 会混入别的类型的同名方法）：
  - 有包外非测试调用方的（`runtime`、`computations`、`async_computations`、`migration`）：25 个 `_in_tx` 形式中的 22 个，例如 `update_in_tx` 16、`update_relation_by_id_in_tx` 14、`delete_in_tx` 11、`set_global_value_in_tx` 8、`delete_relation_in_tx` 8、`compare_and_set_record_in_tx` 5、两个幂等写各 3。
  - 非测试代码中只有同包调用方、测试中 0 处的：`create_with_relations_in_tx`、`update_relation_in_tx`、`update_with_relations_in_tx`（各被同名的非事务形式调用）。
  - 非测试代码中包外没有调用方的：非事务形式 19 个（测试中 `create` 409 处、`create_relation` 394 处、`update` 84 处等）。其中 `atomic_increment`、`atomic_compare_and_set` 在同包里只被两个 `_global` 非事务形式调用（`atomic.mbt:721`、`:755`），后者本身没有非测试调用方。
- **会话设置**（SN-001–SN-006）：`find_in_tx` 与 `find_page_in_tx` 在 PG 上、调用方传了 `iterative_scan` 时，查询前执行 `hnsw_iterative_scan_sql(mode)`（`er_storage.mbt:2531`–`:2538`、`rich_queries.mbt:1618`–`:1624`）。该函数只返回三个固定字面量 `SET LOCAL hnsw.iterative_scan = 'off' | 'relaxed_order' | 'strict_order'`（`sql_compiler.mbt:3076`–`:3084`），`HnswIterativeScan` 只有这三个变体（`storage/pkg.generated.mbti:414`–`:418`）。非事务形式 `find`、`find_page` 在 PG 上带 `iterative_scan` 时先 `@driver.with_transaction` 再调事务形式（`er_storage.mbt:5118`–`:5132`、`rich_queries.mbt` 中 `find_page` 同形），`find_one`、`find_one_in_tx` 分别转调 `find`、`find_in_tx`。其余路径只经 `query` 读，可带 `FOR UPDATE` / `FOR SHARE` 行锁。没有 DML。
- **`setup`**（SN-007，`er_storage.mbt:541`–`:633`）发出的语句全部列出：
  - 按 `self.table_map`（构造时的 schema 编译出的映射）建表：`CREATE TABLE IF NOT EXISTS`（`sql_compiler.mbt:304`、`:444`）、`CREATE [UNIQUE] INDEX IF NOT EXISTS`（`:335`、`:348`、`:484`–`:550`）；PG 上延后的外键为 `DO $$ … IF NOT EXISTS … ALTER TABLE … ADD CONSTRAINT … $$`（`:227`–`:249`）；
  - 两张框架表 `_RealDictionary_`、`_DispatchIdempotency_` 的 `CREATE TABLE IF NOT EXISTS`（`global_state.mbt:8`–`:41`、`idempotency.mbt:47`–`:84`），表结构是常量；
  - PG：`CREATE SEQUENCE IF NOT EXISTS` 编号序列；扫描全部表的最大自动编号后，经 `driver.query` 执行 `SELECT CASE WHEN NOT is_called OR last_value < $1 THEN setval(…) ELSE last_value END`（`er_storage.mbt:242`–`:257`），只把序列往上推；
  - SQLite：内存中的 `next_id` 只在小于「最大编号 + 1」时上调（`:230`–`:239`）；两种方言都置 `id_synced = true`。
  - 没有 `DROP`、没有删列改列、没有 `INSERT`/`UPDATE`/`DELETE`。调用方能影响的只有 driver 与 `ignore_unsupported_index_methods`（后者只决定是否跳过方言不支持的索引方法）。
  - 非测试调用方：`Controller::setup` 的两处（`controller.mbt:2065`、`:2102`），经 `ManagedRuntime::setup`（`facade.mbt:705`）。
  - `setval` / `nextval` 的其余出现（`git grep -n -E 'setval|nextval|advance_pg_sequence_if_needed'`）都在私有的编号分配函数里，它们的调用方是 `create_in_tx_with_ledger`、`create_batch_in_tx_with_ledger`、`create_relation_in_tx_with_ledger`、`upsert_by_key_in_tx_inner`、`ensure_record_by_key_in_tx_inner`，即 3.6 的写方法之内，没有落在人口之外的公开符号。

## 2. 3.6 的 44 行（SW-001–SW-044）

**每一行：本项关闭，处置加闸。** 依据 D-03：`ERStorage` 的每个写方法增加 `@kernel.Cap` 参数；名单由 M-02 机械派生（P-4 (a) 及补充结论三）。各行只在写入对象与调用方上不同（第 1 节）：

| 行 | 符号 | 写入对象 | 包外非测试调用方 |
|---|---|---|---|
| SW-001 | `atomic_compare_and_set` | 记录字段或全局键 | 无 |
| SW-002 | `atomic_compare_and_set_global` | `_RealDictionary_` | 无 |
| SW-003 | `atomic_compare_and_set_global_in_tx` | `_RealDictionary_` | 有 |
| SW-004 | `atomic_compare_and_set_in_tx` | 记录字段或全局键 | 有 |
| SW-005 | `atomic_delta` | 实体行 | 无 |
| SW-006 | `atomic_delta_in_tx` | 实体行 | 有 |
| SW-007 | `atomic_increment` | 记录字段或全局键 | 无 |
| SW-008 | `atomic_increment_global` | `_RealDictionary_` | 无 |
| SW-009 | `atomic_increment_global_in_tx` | `_RealDictionary_` | 有 |
| SW-010 | `atomic_increment_in_tx` | 记录字段或全局键 | 有 |
| SW-011 | `claim_dispatch_idempotency_in_tx` | `_DispatchIdempotency_` | 有 |
| SW-012 | `compare_and_set_record` | 实体行 | 无 |
| SW-013 | `compare_and_set_record_in_tx` | 实体行 | 有 |
| SW-014 | `compare_and_set_relation` | 关系行 | 无 |
| SW-015 | `compare_and_set_relation_in_tx` | 关系行 | 有 |
| SW-016 | `create` | 实体行 | 无 |
| SW-017 | `create_batch` | 实体行 | 无 |
| SW-018 | `create_batch_in_tx` | 实体行 | 有 |
| SW-019 | `create_in_tx` | 实体行 | 有 |
| SW-020 | `create_relation` | 关系行 | 无 |
| SW-021 | `create_relation_in_tx` | 关系行 | 有 |
| SW-022 | `create_with_relations` | 实体行与关系行 | 无 |
| SW-023 | `create_with_relations_in_tx` | 实体行与关系行 | 无（同包 1） |
| SW-024 | `delete` | 实体行 | 无 |
| SW-025 | `delete_beyond_cap_window_in_tx` | 实体行 | 有 |
| SW-026 | `delete_dispatch_idempotency_entries_in_tx` | `_DispatchIdempotency_` | 有 |
| SW-027 | `delete_in_tx` | 实体行 | 有 |
| SW-028 | `delete_relation` | 关系行 | 无 |
| SW-029 | `delete_relation_in_tx` | 关系行 | 有 |
| SW-030 | `ensure_record_by_key_in_tx` | 实体行 | 有 |
| SW-031 | `finish_dispatch_idempotency_in_tx` | `_DispatchIdempotency_` | 有 |
| SW-032 | `lock_global_key_in_tx` | `_RealDictionary_`（PG 占位行） | 有 |
| SW-033 | `set_global_value` | `_RealDictionary_` | 无 |
| SW-034 | `set_global_value_in_tx` | `_RealDictionary_` | 有 |
| SW-035 | `update` | 实体行 | 无 |
| SW-036 | `update_in_tx` | 实体行 | 有 |
| SW-037 | `update_relation` | 关系行 | 无 |
| SW-038 | `update_relation_by_id` | 关系行 | 无 |
| SW-039 | `update_relation_by_id_in_tx` | 关系行 | 有 |
| SW-040 | `update_relation_in_tx` | 关系行 | 无（同包 1） |
| SW-041 | `update_with_relations` | 实体行与关系行 | 无 |
| SW-042 | `update_with_relations_in_tx` | 实体行与关系行 | 无（同包 1） |
| SW-043 | `upsert_by_key` | 实体行 | 无 |
| SW-044 | `upsert_by_key_in_tx` | 实体行 | 有 |

- 三个幂等写（SW-011、SW-026、SW-031）写的是框架表而不是基础事实表。归类不变：D-03 按「到达写汇点」而不按表的性质划名单；它们控制的是派发是否执行声明的写（第 1 节），属任务文件 P-4 补充结论八同一口径的框架表写。`Controller` 一侧的同名管道（`claim_idempotency_in_tx`、`finish_idempotency_in_tx`）是 D-04 的成员，与本组不同行。
- SW-032 在 SQLite 上只读，在 PG 上插占位行；按 D-03 的机械名单，处置同组。
- SW-001、SW-004、SW-007、SW-010 是 F-9 所说原子写不过派生字段守卫的存储层落点；加闸之后模块之外不可调用。
- 处置的取舍（不影响归类，见第 4 节）：SW-023、SW-040、SW-042 非测试代码中只被同包调用，改为私有同样满足「模块之外不可调用」；19 个非事务形式在非测试代码中没有可达的调用方。D-03 已登记整组加闸，按 D-03 写加闸。

## 3. 3.7 的 7 行

| 行 | 符号 | 归类 | 处置 | 依据要点 |
|---|---|---|---|---|
| SN-001 | `find` | 范围外并已登记（OOS-14） | — | D-18：PG 上带 `iterative_scan` 时在自开的短事务里发 `SET LOCAL`，文本是三个固定字面量之一；无 DML（第 1 节） |
| SN-002 | `find_in_tx` | 范围外并已登记（OOS-14） | — | D-18：在调用方的事务里发同一语句，事务结束即失效 |
| SN-003 | `find_one` | 范围外并已登记（OOS-14） | — | D-18：转调 `find` |
| SN-004 | `find_one_in_tx` | 范围外并已登记（OOS-14） | — | D-18：转调 `find_in_tx` |
| SN-005 | `find_page` | 范围外并已登记（OOS-14） | — | D-18：同 SN-001 |
| SN-006 | `find_page_in_tx` | 范围外并已登记（OOS-14） | — | D-18：同 SN-002 |
| SN-007 | `setup` | 由声明驱动的框架写 | 保留（不加闸，D-03 明列） | 声明：构造 `ERStorage` 时的 schema 经 `EntityToTableMap` 编译出的表、列、外键、约束与索引，加两张结构固定的框架表与 PG 编号序列。写集：只有 `CREATE … IF NOT EXISTS` 一类的幂等 DDL、条件 `ADD CONSTRAINT`、编号序列与内存 `next_id` 的单调上推；不写任何基础事实行，不删不改既有对象。调用方能选的只有 driver 与是否跳过不支持的索引方法。在内核的库上执行它需要内核的 driver，模块之外只能经 (c) 类钩子参数拿到，属 OOS-03 / OOS-05 |

- SN-007 不在 D-18 之内：它留下持久化的改动（表、索引、约束、序列值），不能套「不是写」的理由；其写集由声明决定，按 P-1 口径 (a) 归由声明驱动。
- SN-007 前五栏的说明写「只到达非 DML 的 execute（DDL 或会话设置）」，但它还经 `driver.query` 发 `setval`（第 1 节）。这是派生的汇点 S2「含 DML 的 `.query(`」不识别序列函数；`setval` / `nextval` 的落点都已在人口行之内（第 1 节末条），不掩盖成员。

## 4. 只记录、不影响本步归类的观察

1. 第 13 圈不阻塞的记录 3 指出 HX-116 的「加闸还是删除」与 D-17 (i) 的理由有张力。3.6 有同一张力：19 个非事务形式在非测试代码中没有可达的调用方，3 个 `_in_tx` 形式只被同包调用。区别在于前者在测试中大量使用（存储层自己的单元测试），F-6 的切片二已对 `create` 走通加闸。交给 M-03 开工前一并定。
2. `find`、`find_page` 在 PG 上调用 `@driver.with_transaction`，D-03 给它加闸之后，存储包内会出现铸造点，`find`、`find_page` 会作为契约 1 B (7) 上溯到的公开函数成行。M-03 重新派生铸造点时会列出。

## 5. 锚定

- **验收者在写本文件之前读到了工作者提案第 1–6 条**，原因与第 12、13 圈相同：提案在验收记录末尾，验收者用读文件工具读该文件时整份返回。
- **读到的内容：**
  - 两组的组名 (viii)-7、(viii)-8，编号、行数 44 与 7、判断数 1 与 8；
  - 修改的文件清单，含「SW-011、SW-026、SW-031 三行的共用尾句、SN-007 的依据」被改过的字样，没有改成什么；
  - 重跑段数与 identical 核对；
  - 向主 agent 的问题与回答：指向 D-18 与 OOS-14（设计与账本，本来就是裁定依据），并有「SN-007 不需要新的范围判定」一句；
  - 投入与下一步。
- **提案中没有任何一行的归类、处置或依据文字。** 「SN-007 不需要新的范围判定」排除了它被新登记为范围外，但没有说它归哪一类；本文件第 3 节对 SN-007 的结论来自第 1 节的语句清单。
