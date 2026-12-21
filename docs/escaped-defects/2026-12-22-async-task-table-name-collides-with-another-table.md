# An asynchronous task table could be named like an entity's, a relation's or a framework table, and the engine's statements then acted on that table

```escaped-defect
issue: #23
tier: full
mechanism: ddl-generation
module: async_computations, migration
lanes: contract, wbtest, pg
status: closed
fix-commit: 40ff5e7be4d27eda0454daa6ca853f34f3740f61
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应评审账本 N-57 (1)（第 42 圈 B 路验收者的探针 A1），在该任务 M-04 第 (5a) 步修复。修复分三个提交：异步引擎一侧在 `321fac523bc74d6005c8425e006525c4a43b13ca`；迁移引擎一侧与共用的规则在 `8815f7055336345b062d74f923474cfcc0917284`；按全树 `CREATE` 检索补上 PostgreSQL 的 id 序列与迁移的临时重建表，在 `40ff5e7be4d27eda0454daa6ca853f34f3740f61`（元数据的 `fix-commit`）。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

## Escaped defect

- 症状：异步计算的任务表名取自 `AsyncConfig.task_record_name`（为空时由目标推出），引擎与迁移引擎按这个名字建表、建索引，并执行 `DELETE ... WHERE status IN ('pending', 'success')`、`UPDATE` 等语句。名字等于同库里另一张表的物理名时，这些语句作用在那张表上：
  1. 异步引擎（SQLite）：任务表名为 `Tk`（一个带 `status` 列的事实实体的表），`attach` 与 `setup` 正常结束，`invalidate_unapplied_tasks` 把 `Tk` 里 `status` 为 `pending`、`success` 的 2 行删掉，`cleanup_async_tasks`、`handle_async_return` 也照常运行。
  2. 异步引擎（PostgreSQL）：同一场景下 `setup` 报驱动错误，`invalidate_unapplied_tasks` 却成功并同样删掉 2 行。两个方言结果不同。
  3. 迁移引擎：从不含异步计算的 schema 迁到 `Shadow.tag` 的任务表名为 `Tk` 的 schema，SQLite 上 `migrate` 正常结束，`Tk` 的 `pending`、`success` 两行被删；PostgreSQL 上在建索引时报 `column "freshness_key" does not exist`。`setup(install)` 在 SQLite 上正常结束。
  4. 关系的连接表名、框架表名（`_InteractionEvent_`、`_RealDictionary_`、`_DispatchIdempotency_`、`_Outbox_`、`_ScheduledTrigger_`、迁移的四张表）、PostgreSQL 的 id 序列名 `_axiom_id_seq`（PostgreSQL 上序列与表共用命名空间）、迁移在 SQLite 上重建列时先 `DROP TABLE IF EXISTS` 的临时表名 `__axiom_shadow_<表>`，以及大小写不同的实体表名，同样被接受。
- 证据（测试输出）：`src/async_computations/async_task_table_collision_test.mbt` 的前四个测试在修复前的提交 `ea8c3ce` 上 4 个失败 3 个（SQLite：`("accepted", "accepted", "accepted", "accepted", [("t2", "done")])`；PostgreSQL 见上；各名字都是 `accepted`），正对照通过；第五个测试（`attach` 之后注册的定义）后加，在 `ea8c3ce` 上单独运行失败：`setup` 没有被拒，建出了任务表 `_AsyncTask_entity_Shadow`。`src/migration/async_task_table_migration_names_wbtest.mbt` 1 个失败。`src/migration/async_task_table_collision_migration_wbtest.mbt` 在只有引擎一侧修复的 `321fac5` 上 4 个失败 2 个（`migrate`：SQLite `("accepted", [("t2", "done")])`、PostgreSQL 驱动错误；`setup(install)` 为 `accepted` 并建出全部表）。输出：`docs/write-surface-closure/evidence/cycle-43/lane-a/01-red-a1-*.txt`（取值见 `01-red-a1-native-values.txt`）、`01-red-a1-migration-route-native-values.txt`。第 42 圈 B 路的探针：`docs/write-surface-closure/evidence/cycle-42/lane-b/acceptor/02-acc-probes-output.txt`。
- 层：async_computations（`src/async_computations/engine.mbt`、`ddl.mbt`）与 migration（`src/migration/ddl_executor.mbt`、`migrate.mbt`、`setup_acceptance.mbt`；`column_promotion.mbt` 只把临时表前缀提成常量）。
- 根因（机制，而不是看得见的失败）：任务表名与同库其它表的物理名共用一个命名空间，但没有任何地方把两者对照。`resolve_task_table_name` 原样采用声明的名字，`AsyncComputationEngine::register` 只检查同一引擎内两个定义不共用一张表，迁移引擎从 schema 的绑定取同一个名字直接生成 DDL 与失效语句。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/async_computations/async_lifecycle_test.mbt` 的 `entity-scope and relation-scope async lifecycle*`：用自定义的长任务表名，名字不与别的表相同。
  - `src/async_computations/async_hygiene_compat_test.mbt` 的 `parallel worktree hygiene*`：多个引擎实例并存，任务表名各不相同。
  - `src/migration/execution_contract_wbtest.mbt` 的 `online default backfill, … & async task invalidation on SQLite and real PostgreSQL`：迁移中任务表的新建、改名与失效，名字都是 `_AsyncTask_` 开头。
  - 应负责的 lane：contract（async_computations 包黑盒）、wbtest（迁移包）、pg（两库）。
- 逃逸证明（escape-proof 命令与结果）：三条最近的现有测试在修复前都是 green：`bash scripts/escape-proof.sh --target native src/async_computations ea8c3ce 'entity-scope and relation-scope async lifecycle*'`（1/1）、`… src/async_computations ea8c3ce 'parallel worktree hygiene*'`（1/1）、`… src/migration ea8c3ce 'online default backfill*'`（1/1），各 `ESCAPE-PROOF: green`（`docs/write-surface-closure/evidence/cycle-43/lane-a/08-escape-proof-nearest-tests.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：异步与迁移测试的机制正常，也覆盖两个方言。缺的是「任务表名与同库其它表的关系」这一维度：已有测试的名字都是默认名或 `_AsyncTask_` 前缀的名字，没有枚举「名字等于实体表、连接表、框架表」「只差大小写」。
- 要补的覆盖（层、推导方法、目标文件）：维度从「谁产生任务表名、谁对它执行语句」的检索推出（下表）。
  - async_computations 包黑盒 `src/async_computations/async_task_table_collision_test.mbt`：SQLite 与 PostgreSQL 各一个撞实体表名的测试（`attach`+`setup`、`invalidate_unapplied_tasks`、`cleanup_async_tasks`、`handle_async_return` 四步都被拒，`Tk` 三行不动），撞连接表、框架表、id 序列、迁移临时表、大小写变体各名的测试，`attach` 之后注册的定义由 `setup` 拒绝且没有建出任务表（这条路上 `setup` 在调用钩子之前已建出实体表与框架表，所以在这条路上成立的是「在任何任务表 DDL 之前」；这样的定义也不会作为 handle 交给控制器，因为 `attach` 只注册它当时有的定义），默认名的正对照（两库）。
  - migration 白盒 `src/migration/async_task_table_collision_migration_wbtest.mbt`：`migrate` 两库被拒、`Tk` 三行不动；`setup(install)` 与 `create_migration_baseline` 被拒且没有建出任何表；默认名的正对照（两库）。`src/migration/async_task_table_migration_names_wbtest.mbt`：迁移包的四个表名常量与临时表前缀都被拒（异步包按值列出这些名字，迁移包依赖异步包、反过来不行，这个测试防止两处漂移）。
  - 判别：本条的 14 个变体（大小写、连接表、框架表、迁移表名、id 序列、临时表前缀、各检查点逐个去掉）各被至少一个测试抓到（`docs/write-surface-closure/evidence/cycle-43/lane-a/07-mutations.txt`，该文件另有 D-13 的两个）。
  - 名单的完整性：全树 `CREATE (TABLE|VIEW|SEQUENCE)` 检索与逐处对账在 `docs/write-surface-closure/evidence/cycle-43/lane-a/15-physical-names-reconciliation.txt`；id 序列与临时表前缀是这次对账补上的。
- 类别普查（修复后；B）：检索命令与输出 `docs/write-surface-closure/evidence/cycle-43/lane-a/09-a1-same-class-census.txt`。

  | 位置 | 对任务表执行的语句 | 之前的检查 | 状态 |
  |---|---|---|---|
  | `AsyncComputationEngine::attach` 与 `setup` 钩子 `on_setup`（`src/async_computations/engine.mbt`） | 建表、建索引 | `attach` 对全部定义检查（`:92`–`:95`）；`on_setup` 在建任何任务表之前再查一次（针对 `attach` 之后注册的定义；此时实体表与框架表已建） | covered（这条路上是「在任何任务表 DDL 之前」） |
  | `invalidate_unapplied_tasks`、`handle_async_return`（`:647`、`:711`） | `DELETE`、读、`UPDATE` | `require_entry_for`：按传入控制器的 schema 检查 | covered |
  | `cleanup_async_tasks`（`:1332` 起） | 读、`DELETE` | 对全部定义检查（`:1357`–`:1360`），在任何语句之前 | covered |
  | `list_tasks`、`find_task`、`complete_task_as_worker`（`:549`、`:579`、`:611`） | 读；`complete_task_as_worker` 执行 `UPDATE ... SET result, status` | 只拿驱动、没有 schema，无法对照；引擎从未挂接时也可调用 | debt：交主 agent 定（提案「向主 agent 的问题」） |
  | 迁移 `setup`、`migrate`、`create_migration_baseline`（`src/migration/setup_acceptance.mbt:1160`、`migrate.mbt:403`、`setup_acceptance.mbt:1063`） | 建表、建索引（`ddl_executor.mbt:1135`、`:1498`），失效 `DELETE`（`recompute_executor.mbt:1663` 起，`keyset_batch.mbt:1035`、`:1140`、`recompute_executor.mbt:3845`） | 入口第一步 `require_distinct_async_task_tables`，在取锁与任何 DDL 之前 | covered |
  | 迁移：上一份 manifest 记下的旧任务表的失效（`recompute_executor.mbt:1688` 起，`keyset_batch.mbt:555`、`recompute_executor.mbt:3614`） | `DELETE` | 旧名字来自数据库里的 manifest，不来自目标 schema；旧名字等于新 schema 里某个新实体的表名时不被拒 | debt：与「实体名可以等于框架表名、任务表名」同一缺口（普查输出 `03-census-entity-framework-names.txt`：实体名等于各框架表名、等于默认任务表名、等于另一关系的连接表名都被 `Schema::compile` 与 `setup` 接受）；交主 agent 定 |

- red-first 证明（修复后；命令与结果）：
  - 引擎一侧：`bash scripts/escape-proof.sh --target native src/async_computations ea8c3ce 'async task table collision*'` → `Total tests: 4, passed: 1, failed: 3`，`ESCAPE-PROOF: red [test-failure]`；`--target js` 同（`01-red-a1-native.txt`、`01-red-a1-js.txt`，工作区在 `321fac5`）。第五个测试（`attach` 之后注册）后加，`… ea8c3ce 'async task table collision: a definition registered*'` → `red [test-failure]`（`01-red-a1-late-registration-native.txt`）。迁移包的名字测试：`… src/migration ea8c3ce 'async task table collision*'` → `red [test-failure]`（`01-red-a1-migration-native.txt`、`-js.txt`，当时迁移包只有这一个匹配的测试）。
  - 迁移一侧：`bash scripts/escape-proof.sh --target native src/migration 321fac5 'async task table collision*'` → `Total tests: 4, passed: 2, failed: 2`，`red [test-failure]`；`--target js` 同（`01-red-a1-migration-route-native.txt`、`-js.txt`）。
  - id 序列与临时表：`bash scripts/escape-proof.sh --target native src/async_computations 52e6566 'async task table collision*'` → `Total tests: 5, passed: 4, failed: 1`，`red [test-failure]`，`_axiom_id_seq` 与 `__axiom_shadow_Tk` 为 `accepted`；`--target js` 同（`13-red-a1-sequence-shadow-*.txt`，工作区在只含新用例的 `553378e`）。
  - green：在步提交上三个包同一过滤各 `ESCAPE-PROOF: green`，native 与 js（`05-green-*.txt`）。
  - 修复：`@async_computations.task_table_collision(table_map, name)` 一处规则，按忽略 ASCII 大小写比较实体表名、关系连接表名、框架表名与 id 序列名，并拒绝迁移临时表的前缀（SQLite 的表名不分大小写，PostgreSQL 上同样拒绝）。`AsyncComputationEngine::attach` 改为 `raise AsyncError`，在注册任何东西之前对全部定义检查，报 `AsyncError::InvalidConfiguration`；`on_setup` 在建任何任务表之前对全部定义检查，报 `RuntimeError::Unsupported`；`invalidate_unapplied_tasks`、`handle_async_return`、`cleanup_async_tasks` 按传入控制器的 schema 检查。迁移引擎的 `setup`、`migrate`、`create_migration_baseline` 第一步检查目标 schema 的全部任务表，报 `MigrationError::Runtime(Unsupported)`。物理名取自 `@storage.EntityToTableMap::from_schema(controller.schema)`，不铸造能力。
- 最小 schema 复现（下游报告时必填）：不适用（验收者探针发现）。最小 schema 在新测试文件：事实实体 `Tk`（`status`、`label`），实体 `Shadow` 上（或 `Shadow.tag` 上）一条异步 Custom 计算绑定，`AsyncConfig::new(task_record_name="Tk")`。
- 依赖缺陷（仅 C2）：不适用。
