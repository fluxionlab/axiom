# An asynchronous task table could be named like an entity's, a relation's or a framework table, and the engine's statements then acted on that table

```escaped-defect
issue: #23
tier: full
mechanism: ddl-generation
module: async_computations, migration
lanes: contract, wbtest, pg
status: closed
fix-commit: e86b4baeba86337a799680306f9b8038e7d0bbe7
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应评审账本 N-57 (1)（第 42 圈 B 路验收者的探针 A1），在该任务 M-04 第 (5a) 步修复。修复分三个提交：异步引擎一侧在 `321fac523bc74d6005c8425e006525c4a43b13ca`；迁移引擎一侧与共用的规则在 `8815f7055336345b062d74f923474cfcc0917284`；按全树 `CREATE` 检索补上 PostgreSQL 的 id 序列与迁移的临时重建表，在 `40ff5e7be4d27eda0454daa6ca853f34f3740f61`。第 43 圈验收不接受（卡片 1：`attach` 之后注册、其后不经 `on_setup` 的定义经生命周期钩子到达任务表），第 45 圈返工把异步引擎一侧逐个入口的检查换成引擎唯一的准入规则，在 `e86b4baeba86337a799680306f9b8038e7d0bbe7`（元数据的 `fix-commit`）。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

## Escaped defect

- 症状：异步计算的任务表名取自 `AsyncConfig.task_record_name`（为空时由目标推出），引擎与迁移引擎按这个名字建表、建索引，并执行 `DELETE ... WHERE status IN ('pending', 'success')`、`UPDATE` 等语句。名字等于同库里另一张表的物理名时，这些语句作用在那张表上：
  1. 异步引擎（SQLite）：任务表名为 `Tk`（一个带 `status` 列的事实实体的表），`attach` 与 `setup` 正常结束，`invalidate_unapplied_tasks` 把 `Tk` 里 `status` 为 `pending`、`success` 的 2 行删掉，`cleanup_async_tasks`、`handle_async_return` 也照常运行。
  2. 异步引擎（PostgreSQL）：同一场景下 `setup` 报驱动错误，`invalidate_unapplied_tasks` 却成功并同样删掉 2 行。两个方言结果不同。
  3. 迁移引擎：从不含异步计算的 schema 迁到 `Shadow.tag` 的任务表名为 `Tk` 的 schema，SQLite 上 `migrate` 正常结束，`Tk` 的 `pending`、`success` 两行被删；PostgreSQL 上在建索引时报 `column "freshness_key" does not exist`。`setup(install)` 在 SQLite 上正常结束。
  4. 第 43 圈验收者的探针（卡片 1）：在 `40ff5e7` 上，定义在 `attach` 之后注册、其后没有经过 `on_setup` 时不受检查——`setup` 已经跑过（引擎经 `attach` 登记，或只经 `Controller::register_async_hook` 登记），或这次 `setup` 跳过初始化（`setup_with_mode(Attach)`；`SetupAcceptanceHook` 答 `SkipInit` 或 `Handled`）。删除宿主行时钩子 `on_mutations_propagated` 对 `Tk` 执行 `DELETE` 与 `UPDATE`，`Tk` 三行剩一行；定义的 id 等于控制器里一个同步计算的 id 时，钩子 `on_sync_output_produced` 以 `All` 范围对 `Tk` 执行失效 `DELETE`，结果相同；id 等于一个异步计算的 id 时，钩子 `on_async_scheduled` 对 `Tk` 执行 `INSERT`（SQLite 上插入后因取不到整数 id 报错回滚，PostgreSQL 上违反 `id` 非空）。只取 driver 的 `list_tasks`、`find_task`、`complete_task_as_worker` 对这样的定义照样对 `Tk` 执行 `SELECT` 与 `UPDATE`。两库相同。
  5. 关系的连接表名、框架表名（`_InteractionEvent_`、`_RealDictionary_`、`_DispatchIdempotency_`、`_Outbox_`、`_ScheduledTrigger_`、迁移的四张表）、PostgreSQL 的 id 序列名 `_axiom_id_seq`（PostgreSQL 上序列与表共用命名空间）、迁移在 SQLite 上重建列时先 `DROP TABLE IF EXISTS` 的临时表名 `__axiom_shadow_<表>`，以及大小写不同的实体表名，同样被接受。
- 证据（测试输出）：`src/async_computations/async_task_table_collision_test.mbt` 的前四个测试在修复前的提交 `ea8c3ce` 上 4 个失败 3 个（SQLite：`("accepted", "accepted", "accepted", "accepted", [("t2", "done")])`；PostgreSQL 见上；各名字都是 `accepted`），正对照通过；第五个测试（`attach` 之后注册的定义）后加，在 `ea8c3ce` 上单独运行失败：`setup` 没有被拒，建出了任务表 `_AsyncTask_entity_Shadow`。`src/migration/async_task_table_migration_names_wbtest.mbt` 1 个失败。`src/migration/async_task_table_collision_migration_wbtest.mbt` 在只有引擎一侧修复的 `321fac5` 上 4 个失败 2 个（`migrate`：SQLite `("accepted", [("t2", "done")])`、PostgreSQL 驱动错误；`setup(install)` 为 `accepted` 并建出全部表）。输出：`docs/write-surface-closure/evidence/cycle-43/lane-a/01-red-a1-*.txt`（取值见 `01-red-a1-native-values.txt`）、`01-red-a1-migration-route-native-values.txt`。第 42 圈 B 路的探针：`docs/write-surface-closure/evidence/cycle-42/lane-b/acceptor/02-acc-probes-output.txt`。
- 层：async_computations（`src/async_computations/engine.mbt`、`ddl.mbt`；第 45 圈返工的测试在根包 `src/async_task_table_late_registration_test.mbt`，因为同步 `Count` 计算要用 `@computations` 的内建注册表，异步包的测试不导入它）与 migration（`src/migration/ddl_executor.mbt`、`migrate.mbt`、`setup_acceptance.mbt`；`column_promotion.mbt` 只把临时表前缀提成常量）。
- 根因（机制，而不是看得见的失败）：任务表名与同库其它表的物理名共用一个命名空间，但没有任何地方把两者对照。`resolve_task_table_name` 原样采用声明的名字，`AsyncComputationEngine::register` 只检查同一引擎内两个定义不共用一张表，迁移引擎从 schema 的绑定取同一个名字直接生成 DDL 与失效语句。第 43 圈的修复按入口逐个补检查（手工注册表遗漏）：清单从「谁取 `require_entry`」出发，漏了不取它的三个生命周期钩子方法与只取 driver 的三个方法，`on_setup` 的检查又假定注册总在一次完整 `setup` 之前。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/async_computations/async_lifecycle_test.mbt` 的 `entity-scope and relation-scope async lifecycle*`：用自定义的长任务表名，名字不与别的表相同。
  - `src/async_computations/async_hygiene_compat_test.mbt` 的 `parallel worktree hygiene*`：多个引擎实例并存，任务表名各不相同。
  - `src/migration/execution_contract_wbtest.mbt` 的 `online default backfill, … & async task invalidation on SQLite and real PostgreSQL`：迁移中任务表的新建、改名与失效，名字都是 `_AsyncTask_` 开头。
  - 应负责的 lane：contract（async_computations 包黑盒）、wbtest（迁移包）、pg（两库）。
- 逃逸证明（escape-proof 命令与结果）：三条最近的现有测试在修复前都是 green：`bash scripts/escape-proof.sh --target native src/async_computations ea8c3ce 'entity-scope and relation-scope async lifecycle*'`（1/1）、`… src/async_computations ea8c3ce 'parallel worktree hygiene*'`（1/1）、`… src/migration ea8c3ce 'online default backfill*'`（1/1），各 `ESCAPE-PROOF: green`（`docs/write-surface-closure/evidence/cycle-43/lane-a/08-escape-proof-nearest-tests.txt`）。
- 逃逸类别与子类：B1 缺维度（第 43 圈的修复本身又漏了一个维度：注册相对 `setup` 的时序、`setup` 的模式、定义 id 是否等于控制器计算的 id、引擎的登记方式；卡片 1）。
- 类别依据：异步与迁移测试的机制正常，也覆盖两个方言。缺的是「任务表名与同库其它表的关系」这一维度：已有测试的名字都是默认名或 `_AsyncTask_` 前缀的名字，没有枚举「名字等于实体表、连接表、框架表」「只差大小写」。
- 要补的覆盖（层、推导方法、目标文件）：维度从「谁产生任务表名、谁对它执行语句」的检索推出（下表）。
  - async_computations 包黑盒 `src/async_computations/async_task_table_collision_test.mbt`：SQLite 与 PostgreSQL 各一个撞实体表名的测试（`attach`+`setup`、`invalidate_unapplied_tasks`、`cleanup_async_tasks`、`handle_async_return` 四步都被拒，`Tk` 三行不动），撞连接表、框架表、id 序列、迁移临时表、大小写变体各名的测试，`attach` 之后注册的定义由 `setup` 拒绝且没有建出任务表（这条路上 `setup` 在调用钩子之前已建出实体表与框架表，所以在这条路上成立的是「在任何任务表 DDL 之前」；这样的定义也不会作为 handle 交给控制器，因为 `attach` 只注册它当时有的定义），默认名的正对照（两库）。
  - migration 白盒 `src/migration/async_task_table_collision_migration_wbtest.mbt`：`migrate` 两库被拒、`Tk` 三行不动；`setup(install)` 与 `create_migration_baseline` 被拒且没有建出任何表；默认名的正对照（两库）。`src/migration/async_task_table_migration_names_wbtest.mbt`：迁移包的四个表名常量与临时表前缀都被拒（异步包按值列出这些名字，迁移包依赖异步包、反过来不行，这个测试防止两处漂移）。
  - 根包黑盒 `src/async_task_table_late_registration_test.mbt`（第 45 圈，卡片 1）：八条路径——`setup` 之后注册（经 `attach`；只经 `register_async_hook`；`setup` 之前只经 `register_async_hook`）、在 `attach` 与跳过初始化的 `setup` 之间注册（`setup_with_mode(Attach)`、钩子答 `SkipInit`、钩子答 `Handled`）、`setup` 之后注册且 id 等于同步计算 `hst_count`、等于异步计算 `prop:Hst.summary`——在 SQLite 与 PostgreSQL 上撞 `Tk` 时都被拒、`Tk` 三行不动；正对照用预先建好的任务表 `TkTasks`，引擎的语句作用在 `TkTasks` 上（宿主的待办任务被删、或新增任务行），`Tk` 不动；只取 driver 的三个方法撞名时都被拒（两库），不撞名时照常；引擎为第二个 schema 执行 `invalidate_unapplied_tasks`、`handle_async_return`、`cleanup_async_tasks` 时按新知道的表重新准入。
  - 判别：本条的 14 个变体（大小写、连接表、框架表、迁移表名、id 序列、临时表前缀、各检查点逐个去掉）各被至少一个测试抓到（`docs/write-surface-closure/evidence/cycle-43/lane-a/07-mutations.txt`，该文件另有 D-13 的两个）。
  - 名单的完整性：全树 `CREATE (TABLE|VIEW|SEQUENCE)` 检索与逐处对账在 `docs/write-surface-closure/evidence/cycle-43/lane-a/15-physical-names-reconciliation.txt`；id 序列与临时表前缀是这次对账补上的。
- 类别普查（修复后；B）：第 45 圈从「谁对任务表执行语句」出发重做，检索脚本 `docs/write-surface-closure/evidence/cycle-45/lane-a/census.sh`（第 (1) 节：异步引擎两个文件里每一处 `.execute(` / `.query(` 及所在函数；第 (2) 节：这些函数的调用处；第 (3) 节：读引擎条目与调用准入的每一处），输出 `03-census.txt`（在 `e86b4ba` 上）。第 43 圈的普查（`evidence/cycle-43/lane-a/09-a1-same-class-census.txt`）从「谁取 `require_entry`」出发，漏了下表标 † 的行。

  异步引擎一侧只有一处规则：`AsyncComputationEngine::admission_refusal`（`engine.mbt:159` 起）。引擎记下它服务的每个 schema 的表（`serve`：`attach`、`on_setup`、三个按控制器的方法），对每个定义在它的任务表上的第一条语句之前准入，引擎知道了更多表之后重新准入；引擎还没有服务任何 schema 时拒绝（它无从判断）。下表每一行的语句都只经 `admit` / `admitted_entry` / `admit_all` / `admit_for_hook` 取得条目之后执行。

  | 执行语句的函数（`03-census.txt` 第 (1) 节） | 语句 | 到达它的入口（第 (2) 节） | 怎样被覆盖（第 (3) 节） | 状态 |
  |---|---|---|---|---|
  | `setup_async_task_table`（`ddl.mbt:228` 起） | 建表、建索引 | 钩子 `on_setup` | `serve(storage.table_map)`，再对全部定义 `admit_for_hook`，之后才建任何任务表（`engine.mbt:497`–`:499`） | covered |
  | `invalidate_unapplied_in_tx`（`engine.mbt:263` 起） | `DELETE` | 钩子 `on_sync_output_produced`†；`invalidate_unapplied_tasks` | 钩子：`admit_for_hook(entry)`（`:535`）；方法：`serve` 传入控制器的 schema，再 `admitted_entry`（`:730`–`:731`） | covered |
  | `insert_pending_task_in_tx`（`:308` 起） | `UPDATE`、`INSERT` | 钩子 `on_async_scheduled`† | `admit_for_hook(entry)`（`:565`） | covered |
  | `detach_host_tasks_on_delete_in_tx`（`:441` 起） | `DELETE`、`UPDATE` | 钩子 `on_mutations_propagated`† | 先对该宿主实体的全部定义 `admit_for_hook`，再执行任何语句（`:596`、`:599`） | covered |
  | `list_tasks`、`find_task`、`complete_task_as_worker`（`:627`、`:656`、`:687` 起）† | `SELECT`；`UPDATE ... SET result, status` | 应用直接调用（只取 driver） | `admitted_entry`（`:632`、`:662`、`:694`）：按引擎服务的 schema 准入；引擎从未挂接、从未 `setup`、也从未为控制器执行方法时拒绝。主 agent 答复（账本 N-60 (2)）：在不变量之内，不列 debt | covered |
  | `handle_async_return` 与 `mark_task_status_in_tx`（`:788`、`:746` 起） | 读、`UPDATE` | `handle_async_return` | `serve` 传入控制器的 schema，再 `admitted_entry`（`:795`–`:796`） | covered |
  | `cleanup_single_task_table_in_tx`（`:1113` 起） | 读、`DELETE` | `cleanup_async_tasks` | `serve` 传入控制器的 schema，再 `admit_all`，在任何语句之前（`:1443`–`:1444`） | covered |
  | （不执行语句）`attach` | — | — | `serve` 控制器的 schema，再 `admit_all`，在注册任何东西之前（`:111`–`:112`） | covered（第 43 圈的拒绝照旧） |
  | （不执行语句）`register`、`should_skip_setup_init`、`task_table_name`、`registered_computation_ids` | — | — | 只登记或读定义的字段，不执行语句 | 不适用 |
  | 包内其它非测试文件 | — | — | 只在报告结构里带任务表名（`types.mbt:150`、`:159`、`:172`，第 (4) 节） | 不适用 |
  | 迁移 `setup`、`migrate`、`create_migration_baseline`（`src/migration/setup_acceptance.mbt:1160`、`migrate.mbt:403`、`setup_acceptance.mbt:1063`） | 建表、建索引（`ddl_executor.mbt:1135`、`:1498`），失效 `DELETE`（`recompute_executor.mbt:1663` 起，`keyset_batch.mbt:1035`、`:1140`、`recompute_executor.mbt:3845`） | 入口第一步 `require_distinct_async_task_tables`，在取锁与任何 DDL 之前（经 `task_table_collision`，同一规则） | covered（第 43 圈，本圈未改） |
  | 迁移：上一份 manifest 记下的旧任务表的失效（`recompute_executor.mbt:1688` 起，`keyset_batch.mbt:555`、`recompute_executor.mbt:3614`） | `DELETE` | 旧名字来自数据库里的 manifest，不来自目标 schema；旧名字等于新 schema 里某个新实体的表名时不被拒 | 反方向的撞名（实体名占用旧任务表或框架表的名字，普查输出 `evidence/cycle-43/lane-a/03-census-entity-framework-names.txt`）。主 agent 答复（账本 N-60 (3)）：不在本次返工之内，另起只读调查后再定 | debt：交主 agent |

- red-first 证明（修复后；命令与结果）：
  - 引擎一侧：`bash scripts/escape-proof.sh --target native src/async_computations ea8c3ce 'async task table collision*'` → `Total tests: 4, passed: 1, failed: 3`，`ESCAPE-PROOF: red [test-failure]`；`--target js` 同（`01-red-a1-native.txt`、`01-red-a1-js.txt`，工作区在 `321fac5`）。第五个测试（`attach` 之后注册）后加，`… ea8c3ce 'async task table collision: a definition registered*'` → `red [test-failure]`（`01-red-a1-late-registration-native.txt`）。迁移包的名字测试：`… src/migration ea8c3ce 'async task table collision*'` → `red [test-failure]`（`01-red-a1-migration-native.txt`、`-js.txt`，当时迁移包只有这一个匹配的测试）。
  - 迁移一侧：`bash scripts/escape-proof.sh --target native src/migration 321fac5 'async task table collision*'` → `Total tests: 4, passed: 2, failed: 2`，`red [test-failure]`；`--target js` 同（`01-red-a1-migration-route-native.txt`、`-js.txt`）。
  - id 序列与临时表：`bash scripts/escape-proof.sh --target native src/async_computations 52e6566 'async task table collision*'` → `Total tests: 5, passed: 4, failed: 1`，`red [test-failure]`，`_axiom_id_seq` 与 `__axiom_shadow_Tk` 为 `accepted`；`--target js` 同（`13-red-a1-sequence-shadow-*.txt`，工作区在只含新用例的 `553378e`）。
  - green：在步提交上三个包同一过滤各 `ESCAPE-PROOF: green`，native 与 js（`05-green-*.txt`）。
  - 卡片 1（第 45 圈返工）：`bash scripts/escape-proof.sh --target native src 40ff5e7 'async task table late registration*'` → `Total tests: 6, passed: 1, failed: 5`，`ESCAPE-PROOF: red [test-failure]`；`--target js` 同（`docs/write-surface-closure/evidence/cycle-45/lane-a/01-red-native.txt`、`01-red-js.txt`；完整取值 `01-red-native-values.txt`，在 `40ff5e7` 的树上放入本文件运行）。取值：撞 `Tk` 的八条路径中七条在两库都是 `accepted`、`Tk` 只剩 `t2/done`；异步计算 id 一路是 `other error`（`INSERT` 已在 `Tk` 上执行，SQLite 因取不到整数 id、PostgreSQL 因 `id` 非空而回滚，`Tk` 三行在）；只取 driver 的三个方法依次为 `other error`（`SELECT` 在 `Tk` 上执行后解码失败）、`accepted`、`accepted`；第二个 schema 一例只差最后一步（`40ff5e7` 上引擎不记得已经服务过的 schema）；正对照只差「只经 `register_async_hook`、在 `setup` 之后」一路（返工后引擎在没有服务任何 schema 时拒绝，见下文「修复」）；只取 driver 的正对照两边都通过。green：`… src e86b4ba 'async task table late registration*'` 6/6，`… src/async_computations e86b4ba 'async task table collision*'` 5/5，native 与 js 各 `ESCAPE-PROOF: green`（`02-green-*.txt`）。
  - 修复：`@async_computations.task_table_collision(table_map, name)` 一处规则，按忽略 ASCII 大小写比较实体表名、关系连接表名、框架表名与 id 序列名，并拒绝迁移临时表的前缀（SQLite 的表名不分大小写，PostgreSQL 上同样拒绝）。`AsyncComputationEngine::attach` 改为 `raise AsyncError`，在注册任何东西之前对全部定义检查，报 `AsyncError::InvalidConfiguration`；`on_setup` 在建任何任务表之前对全部定义检查，报 `RuntimeError::Unsupported`；`invalidate_unapplied_tasks`、`handle_async_return`、`cleanup_async_tasks` 按传入控制器的 schema 检查。迁移引擎的 `setup`、`migrate`、`create_migration_baseline` 第一步检查目标 schema 的全部任务表，报 `MigrationError::Runtime(Unsupported)`。物理名取自 `@storage.EntityToTableMap::from_schema(controller.schema)`，不铸造能力。第 45 圈返工把异步引擎一侧逐个入口的检查（`attach`、`on_setup`、`require_entry_for`、`cleanup_async_tasks` 各自一处）换成一处准入规则 `admission_refusal`：引擎记下它服务过的每个 schema 的表（`attach`、`on_setup`、三个按控制器的方法调用 `serve`），每个定义在它的任务表上的第一条语句之前按这些表准入，引擎知道了更多表之后重新准入；引擎没有服务过任何 schema 时拒绝（只经 `register_async_hook` 在 `setup` 之后登记、或从未挂接的引擎属于这种情况）。比较规则仍是 `task_table_collision` 那一处（拆成私有的 `other_table_names` 与 `collision_with_tables`，公开函数的签名与结果不变）。公开签名都没有变，`.mbti` 无差异。
- 最小 schema 复现（下游报告时必填）：不适用（验收者探针发现）。最小 schema 在新测试文件：事实实体 `Tk`（`status`、`label`），实体 `Shadow` 上（或 `Shadow.tag` 上）一条异步 Custom 计算绑定，`AsyncConfig::new(task_record_name="Tk")`。
- 依赖缺陷（仅 C2）：不适用。
