# 只读调查：两个声明得出同一个物理名

- 时间：2026-12-22，第 44 圈期间。起因：账本 N-60 (3)（第 43 圈 A 路工作者的问题 2）。
- 执行者：只读调查子 agent（Claude Opus 5.5 high），不改仓库；报告由它在回复里交回，主 agent 存入本文件，探针与输出取自它的暂存目录。
- 代码基线：任务分支 `5977419`；(e) 与 (a)–(d) 另在 A 路未合并的提交 `40ff5e7` 上各跑一次。只跑了 native。每例在 SQLite（内存库）与 PostgreSQL（隔离容器 `127.0.0.1:55439`）各跑一次。
- 本目录的文件：五个探针源码（`zz_probe_reserved_names*_wbtest.mbt.txt`，放进 `src/migration/` 作为 wbtest 运行：`moon test --target native src/migration -f 'PROBE*' --no-parallelize`）；输出 `clean_out_base.txt`、`clean_out_base3.txt`、`clean_out_d5.txt`、`clean_out_f.txt`（任务分支）与 `clean_out_fix.txt`（`40ff5e7`）；检索脚本 `scan_names.py`。

## 一、结论

1. **物理名怎么来，有没有统一检查。**
   - 物理名在 storage、async_computations、migration 三个包里各自拼出，全仓没有一处统一的「物理名两两不同」检查。
   - `Schema::compile` 只检查实体名重复、关系名与实体或关系同名，按原文比较、区分大小写；另外检查标识符语法。
   - 建表、建索引、建序列一律用 `CREATE … IF NOT EXISTS`，迁移遇到目录里已有的表也跳过不建。名字一旦撞上，多数情况是被静默吸收，而不是报错。
   - 修复提交 `40ff5e7` 只加了一个方向：任务表名对实体表、连接表、框架表和影子前缀，不区分大小写，只查新 schema。
2. **实测结论。**
   - (a)–(d) 在任务分支与 `40ff5e7` 上结果逐块相同，唯一差别是 (b)：修复后会拒绝。
   - (e) 两处结果相同。旧清单里记着的任务表名如果是现存实体的表，`migrate` 会删掉该实体 `status` 为 `pending`/`success` 的行；修复没有挡住。
   - 另外读码找到并跑实的还有三处：SQLite 迁移重建表时会 `DROP` 掉名为 `__axiom_shadow_<表>` 的实体整张表；PostgreSQL 上实体名等于别人的唯一索引名时，唯一约束被静默丢掉；超过 63 字节的长名截断后，可与另一个实体共用同一张表。
3. **哪些属于「代表别人写不该写的表」。** (b)、(e2)、(c) 列名吻合的形状、`_RealDictionary_` 列名吻合的形状（仅 SQLite）、(d2) 影子表。下表行首用 ★ 标出。另有三类是两个声明共用一张表：大小写只差、长名截断、(e1)。其余是启动或后续报错、行为因库而异，没有丢数据。
4. **权威检查放哪里。**
   - 名字规则分散在 core 的下游包，依赖方向是 core ← storage ← runtime ← async_computations ← migration。纯包 core 看得到全部声明，但看不到命名规则。
   - 还有两类名字编译期拿不到：运行期引擎定义自带的任务表名、旧清单与库里现存的表。所以「一处」至少要分成编译期和迁移期两段。
   - 在现有测试里检索估算：字面量声明撞名为 0 处。只有 12 处有意把实体声明为 `_InteractionEvent_`（5 个文件），若把它当保留名会失败。

## 二、逐例运行结果

「拒绝」分三档：专门检查拒绝 / SQL 报错并留下半建好的库 / 静默通过。半建好的库上后续步骤的现象，只作附带说明。★ 表示框架或计算写了别人的表。

| 例 | SQLite | PostgreSQL | 落在谁的表、数据后果 |
|---|---|---|---|
| (a) 实体名 `_Outbox_` `_ScheduledTrigger_` `_DispatchIdempotency_` `_MigrationLock_` `_MigrationRunState_` `_MigrationOpLog_` `_ClockTick_`，属性随意 | 编译、`Controller.setup`、`MigrationEngine.setup(install)` 都静默通过 | 同左 | 实体占了这个名字，框架表因 IF NOT EXISTS 从此不建。实体行完好。框架本身的语句只驱动了三张迁移表，见下行。 |
| 同上三张迁移表，install 后再 `migrate` | 三张都报错（缺 `lock_key` / `target_model_hash` / `migration_id`） | `_MigrationLock_` 能迁移成功（PostgreSQL 用 advisory lock，不用这张表）；另两张报错 | 实体行不动 |
| (a) `_Outbox_` 加 OutboxSpec，install | 静默通过 | 报错：缺 `topic` 列，库半建 | SQLite 通过，是因为索引里引用的列不存在时，被当成字符串字面量建了索引（f4 已从 `sqlite_master` 证实） |
| (a) `_MigrationManifest_` | setup 通过，install 报错（缺 `key` 列） | 同左 | 不丢数据 |
| (a) `_RealDictionary_` 属性随意 | setup 报错，半建 | setup 报错，半建 | 之后对 `Plain` 的写入也全部失败（字典维护失败） |
| ★(a2) `_RealDictionary_` 列名吻合（key 唯一 + value_* 列） | 静默通过 | setup 报错（id NOT NULL） | **SQLite：框架的字典行写进实体表**，作为实体记录读出：`{id=NULL key=plain_count value_int=2 …}`，随 `Plain` 写入更新。两库不一致。 |
| (a) `_axiom_id_seq` | 正常 | setup「通过」，但建序列被跳过，**所有实体插入失败**（cannot open relation） | 不丢数据，两库不一致 |
| (a) `_InteractionEvent_` | 正常 | 正常 | 受支持的覆盖用法，会被补上 `result_ids_json` 列 |
| ★(b) 实体名 = 默认任务表名 `_AsyncTask_Shadow_tag`，任务分支 | attach+setup 静默通过 | 只有属性随意的形状 setup 报错（缺 `freshness_key`）；列名吻合的形状静默通过 | **两库都由引擎 `invalidate_unapplied_tasks` 删掉实体的 pending、success 两行**。PostgreSQL 上即使 setup 失败，删除仍照样执行。 |
| (b) 同上，`40ff5e7` | 专门检查拒绝（attach 报 InvalidConfiguration，install 报 Unsupported） | 同左 | 行都在 |
| (c) 实体 `rel_OI` 属性随意 | setup 通过，建立或删除关联时报错 | setup 报错，半建 | 不丢数据 |
| ★(c) 实体 `rel_OI` 列名吻合（`source_id`/`target_id`） | 静默通过 | 静默通过 | **关联行写进实体表**，`find(rel_OI)` 读到关联行；解除关联在实体表上执行 DELETE（只删到了匹配的那行）。两库一致，修复前后相同。 |
| (c′) 实体 `REL_oi`（只差大小写） | 与实体表共用 | 两张表 | 两库不一致 |
| (d1) 实体 `Tk` 与 `tk` | 全部静默通过，**共用一张表**，彼此读到对方的行 | 两张表，各自独立 | 两库不一致 |
| ★(d2) 实体 `__axiom_shadow_Foo`，迁移给 `Foo` 加 CHECK | migrate 报告成功，**该实体整张表连同行一起被 DROP** | 不受影响（PostgreSQL 用 ALTER，不建影子表） | 修复前后相同，`40ff5e7` 只对任务表名查前缀 |
| (d3) 实体名 = `Foo` 唯一约束的物理名 `uniq_b78794fd3960e559` | setup / install 报「already a table named …」，半建 | 静默通过，**唯一索引被跳过**，重复的 `Foo(code=x)` 被接受 | 对照组（只有 `Foo`）两库都拒绝重复。PostgreSQL 上是完整性保护静默失效。 |
| (d4) `Property(A_b,c)` 与 `Property(A,b_c)` 都拼成 `_AsyncTask_A_b_c` | 编译与 install 接受；`engine.register` 拒第二个（already claimed） | 同左 | 跨定义互删没有证实：第二个定义注册被拒，测到的删除对象是手工插入的行 |
| (d5) 实体 `Foo` 与 `Foo_pkey` | 正常 | setup 报错，`Foo_pkey` 不可用 | 两库不一致 |
| (d5) 实体名 `sqlite_probe` | setup 报错（保留前缀） | 正常 | 两库不一致 |
| (f2) 70 字符实体 A，与名字等于 A 截断后物理名的实体 B | 静默**共用一张表** | 同左 | 两库一致，都共用 |
| (e1) 旧清单里有默认任务表 T（行状态 pending/success/failed）；v2 去掉异步定义、新增实体 T | migrate 成功，`invalidated=2` | 同左 | 删的是旧任务行（这本来就是任务）。但新实体 T 的建表被跳过，**实体绑到了旧任务表上**：实体有 `label` 列的形状读写都报错；实体只有 status、args 的形状，SQLite 把旧的 failed 任务行读成实体记录、写入报 datatype mismatch，PostgreSQL 读写都报错。修复前后相同。 |
| ★(e2) v1 实体 `Tk`(status,label) + 异步定义 `task_record_name="Tk"`；v2 只去掉异步定义 | migrate 成功，`invalidated=2` | 同左 | **`Tk` 的 pending、success 两行被删，只剩 done**。修复前后相同。 |

关于 (e2) 的前置状态：v1 库是用不挂引擎的 `Controller.setup` 加 `save_migration_manifest` 造出来的。在 `40ff5e7` 上用 `MigrationEngine.setup(install)` 造 v1 会被拒（已跑）；`create_migration_baseline` 从 diff 看也加了同样的检查，但没跑。所以 (e2) 打的是修复前已经建好的库，或者手写清单的情形。

## 三、名字来源与现有检查（任务分支，文件:行）

**名字从哪来**

- **实体表**：`src/storage/table_map.mbt:370`，即 `readable_physical_identifier("", entity.name)`。合并实体在 1381。截断规则在 `src/storage/schema_dialect.mbt:205-231`：超过 63 字节时截断并加 12 位哈希，SQLite 也按 63 算。
- **连接表**：`table_map.mbt:2419-2423`、`2451`，名字是 `rel_<关系名>`，只在多对多或关系带属性时才有。合并关系在 1978。默认关系名规则在 `src/core/relation.mbt:86-93`。
- **框架表**：`_InteractionEvent_`（`core/interaction.mbt:3`；`table_map.mbt:1765-1790` 在用户没声明时补上默认表，声明了就补一列）；`_RealDictionary_`（`storage/global_state.mbt:4`）；`_DispatchIdempotency_`（`storage/idempotency.mbt:4`）；`_Outbox_` / `_ScheduledTrigger_`（`async_computations/managed_effects_ddl.mbt:3,7`）；`_MigrationManifest_`（`migration/manifest.mbt:4`）；`_MigrationLock_`（`lock.mbt:3`）；`_MigrationRunState_` / `_MigrationOpLog_`（`run_state.mbt:3,7`）。
- **序列**：`storage/er_storage.mbt:3`（`_axiom_id_seq`），建序列在 594。PostgreSQL 还会隐式生成 `<表>_pkey`（d5 已证）；`BIGSERIAL` 生成的 `<表>_id_seq` 没跑。
- **任务表**：命名规则在 `async_computations/ddl.mbt:5-21`，自定义名原样使用，默认名是 `_AsyncTask_` 拼上目标，有拼接歧义，例如 `Global("entity_X")` 与 `Entity("X")` 撞名（读码所见，没跑）。迁移从 schema 绑定取名：`migration/ddl_executor.mbt:714-730`。引擎从运行期定义的 config 取名：`engine.mbt:49`。两处取名没找到一致性检查。旧清单里记录的任务表名：`manifest.mbt:1574-1590`，读回在 `recompute_executor.mbt:1610`。
- **迁移影子表**：`column_promotion.mbt:893`（`"__axiom_shadow_" + table_name`），1405 处先执行 `DROP TABLE IF EXISTS`。
- **托管约束与索引名**：`storage/managed_constraints.mbt:59`（`uniq_<哈希>`）、`managed_indexes.mbt:60`。

**现有检查**

- **`Schema::compile`**（`core/compile.mbt:3674`）。查了：实体名重复（`core/schema.mbt:3486-3488`）；关系名与实体或关系同名（3754-3755），两者都按原文比较；标识符语法（`errors.mbt:97-108`）；`task_record_name` 的语法（`schema.mbt:1887-1891`）。漏了其余各项。
- **引擎**：`engine.mbt:46-58`，同一引擎内任务表名不能重复，按原文比较。
- **setup**：没有名字检查。`ERStorage::setup` 先建实体表，再建框架表（`er_storage.mbt:590-591`）。
- **migrate**：没有名字检查。`ddl_executor.mbt:1185-1203` 对同名实体表静默 `continue`，表已存在就跳过建表。废弃任务表的删除（`recompute_executor.mbt:1688-1725`）发生在 DDL 之后（`keyset_batch.mbt:555`、`recompute_executor.mbt:3614`），删之前不核对这张表现在归谁。
- **`40ff5e7` 新增的检查**：`ddl.mbt:31` 列出框架表名；`45` 是 `task_table_collision`（不区分大小写）；`81` 是影子前缀。调用点：引擎 attach（`engine.mbt:88`）、`on_setup`（419）、invalidate / 应用结果 / cleanup（154、129）；迁移的 `migrate.mbt:403`、`setup_acceptance.mbt:1063,1160`。只查「新 schema 的任务表名」对其它表这一个方向。

**读码所见、没跑的一处**：`runtime/audit.mbt:361-368` 按名字把 `_Outbox_` 等记录排除出事务审计。实体若取这些名字，它的变更会从审计里消失。名单里没有 `_MigrationOpLog_`。

## 四、权威检查的位置与影响面

**放在哪里的事实**

- core 是纯包（也跑 wasm-gc），只有声明，没有命名规则。
- 命名规则分散在三处：storage（实体表名、截断、连接表布局、约束与索引名、两张框架表、序列）；async_computations（任务表名、`_Outbox_` / `_ScheduledTrigger_`）；migration（四张迁移表、影子前缀）。
- `40ff5e7` 因为依赖方向的缘故，在 async_computations 里按值复制了迁移表名，另用 wbtest 盯住一致性。

**完整的检查需要哪些名字来源**

- 编译期能求出的：实体表（含合并实体与截断规则）、连接表、`_InteractionEvent_`（区分「覆盖」和「撞名」）、框架表全集、schema 绑定里的任务表名（含默认名）、托管约束与索引名、影子前缀。
- 方言规则。SQLite：表名不区分大小写；`sqlite_` 前缀保留；表和索引在同一命名空间。PostgreSQL：带引号的名字区分大小写；表、索引、序列，以及隐式的 `<表>_pkey`、`<表>_id_seq` 都在同一命名空间。
- 编译期拿不到的：引擎运行期定义自带的任务表名，只能在 attach 时查；旧清单里的任务表名与库里现有的表，只能在迁移期查，(e1)(e2) 需要这一段。

**测试影响面**

- 命令：`python3 scan_names.py <仓库根>`，另配合 `git grep -nE 'Entity::new\(\s*[^"[:space:])]' -- 'src/**/*.mbt'`。
- 口径：以文件为单位，取出全部字面量实体名（1841 处，含跨行写法）和 `name=Some("…")` 的关系名（513 处）。检查五类：实体名等于框架名、实体名等于 `rel_<关系名>`、同一文件内只差大小写的实体名、`task_record_name` 撞实体 / 连接表 / 框架表、实体名带 `_AsyncTask_` / `__axiom_shadow_` / `_pkey` / `_id_seq` / `sqlite_` / `uniq_` / `idx_` / `uq_` 前后缀，以及超过 63 字节的名字。一个文件里通常有多个 schema，所以这是上界。
- 结果：字面量命中 0 处。唯一会受影响的是 `Entity::new(interaction_event_entity_name)`：12 处、5 个文件（`filtered_views_cascade_test.mbt`、`interaction_event_row_erasure_effects_test.mbt`、`pg_full_stack_transactions_e2e_test.mbt`、`runtime/pg_business_tx_and_post_commit_test.mbt`、`runtime/v2_runtime_contracts_test.mbt`），检查若把覆盖用法当撞名，这些都会失败。同一文件内重复出现的 `task_record_name` 有 5 处，都是「绑定加同名定义」，或者本来就在测「名字已被占用」的拒绝，不是撞名。约 10 处实体名由变量生成（几个 fuzz 生成器、`pg_storage_test`、`v21_schema_perf…`），检索判定不了，需要实跑。默认任务表名之间的拼接歧义没做静态扫描。

## 五、没做到或没证实的部分

- 只跑了 native，没跑 js。
- `_Outbox_` / `_ScheduledTrigger_` / `_DispatchIdempotency_` 作为实体名时，框架真正的写或删语句没有被驱动过：没挂 outbox 或触发器引擎，没做带幂等键的 dispatch。只读码知道语句位置：`outbox.mbt:2576/3772`、`scheduled_trigger.mbt:5061`、`idempotency.mbt:534`。
- (d4) 跨定义互删没有证实。(c) 中解除关联误删实体行的情形没有构造：要实体行的 `source_id`/`target_id` 恰好与关联吻合。
- 第一版 e1 是空跑：`MigrationEngine.setup(install)` 不建任务表，种子行插入失败。(e) 的字面例以 e1b、f1 为准。
- `BIGSERIAL` 隐式生成的 `<表>_id_seq` 撞名、`Global("entity_X")` 对 `Entity("X")` 的撞名，都只是读码，没跑。
- d5、f 系列补测只在任务分支 `5977419` 上跑过，没在 `40ff5e7` 上跑。

## 关键输出原文（摘录）

```
=== b/runtime generic(status,label) [postgres]          # 任务分支
  engine.attach + Controller.setup: ERR Driver(QueryFailed(sqlstate=Some("42703"), message="column \"freshness_key\" does not exist"))
  engine.invalidate_unapplied_tasks(All): ok 2
  find(_AsyncTask_Shadow_tag) after: ok {id=rec_2 label=t2 status=done}
=== b/runtime generic(status,label) [sqlite]            # 40ff5e7
  engine.attach + Controller.setup: ERR InvalidConfiguration("async task table '_AsyncTask_Shadow_tag' of computation 'shadow_tag' is also the physical name of the table of entity '_AsyncTask_Shadow_tag'")
  find(_AsyncTask_Shadow_tag) after: ok {id=rec_1 label=t1 status=pending} {id=rec_2 label=t2 status=done} {id=rec_3 label=t3 status=success}

=== e2: v1 entity Tk + async task table 'Tk'; v2 drops the async [postgres]   # 40ff5e7，SQLite 与任务分支相同
  seed Tk t1: ok {id=rec_1 label=t1 status=pending}
  seed Tk t2: ok {id=rec_2 label=t2 status=done}
  seed Tk t3: ok {id=rec_3 label=t3 status=success}
  v2 migrate (async definition removed): ok invalidated_async_task_count=2 dropped= decisions=0
  find(Tk) after: ok {id=rec_2 label=t2 status=done}

=== d2 shadow-prefix entity [sqlite]                    # 两个提交相同
  before raw(__axiom_shadow_Foo): {id=rec_2 label=keep-me-1} {id=rec_3 label=keep-me-2}
  v2 migrate (adds CheckConstraint on Foo): ok invalidated_async_task_count=0 dropped= decisions=0
  after raw(__axiom_shadow_Foo): raw? QueryFailed(sqlstate=Some("SQLITE_1"), message="no such table: __axiom_shadow_Foo")
=== d2 shadow-prefix entity [postgres]
  after raw(__axiom_shadow_Foo): {id=rec_2 label=keep-me-1} {id=rec_3 label=keep-me-2}

=== c/runtime entity 'rel_OI' crafted(source_id,target_id) [postgres]   # SQLite 相同
  create_relation(OI): ok {id=rec_4 source_id=rec_1 target_id=rec_2}
  find(rel_OI): ok {id=rec_3 label=mine source_id=ent-src target_id=ent-tgt} {id=rec_4 label=NULL source_id=rec_1 target_id=rec_2}
  delete_relation(OI): ok {id=rec_4 source_id=rec_1 target_id=rec_2}

=== a2 crafted _RealDictionary_ runtime [sqlite]
  find(_RealDictionary_) after Plain writes: ok {id=NULL key=plain_count value_int=2 value_text=NULL value_type=int ...} {id=rec_1 key=user-row ... value_text=mine ...}
=== a2 crafted _RealDictionary_ runtime [postgres]
  Controller.setup: ERR Storage(Driver(NotNullViolation(column=Some("id"), message="null value in column \"id\" of relation \"_RealDictionary_\" violates not-null constraint")))

=== d3 entity 'uniq_b78794fd3960e559' runtime [postgres]
  Controller.setup: ok
  create Foo(code=x) #2 (must be refused): ok {id=rec_2 code=x}
=== d3-control Foo alone runtime [postgres]
  create Foo(code=x) #2 (must be refused): ERR Storage(UniqueConstraintViolation(entity="Foo", constraint="uniq_code", ...))

=== d1 entities Tk/tk [sqlite]
  find(Tk): ok {id=rec_1 label=a} {id=rec_2 label=b}
=== d1 entities Tk/tk [postgres]
  find(Tk): ok {id=rec_1 label=a}

=== f2 (70 字符实体 A 与名字等于 A 截断后物理名的实体 B) [postgres]
  find A: ok {id=rec_1 label=from-A} {id=rec_2 label=from-B}

=== a/P1 entity '_axiom_id_seq' [postgres]
  P1 Controller.setup: ok
  P1 create_fact(Plain): ERR Storage(Driver(QueryFailed(sqlstate=Some("42809"), message="cannot open relation \"_axiom_id_seq\"")))
```
