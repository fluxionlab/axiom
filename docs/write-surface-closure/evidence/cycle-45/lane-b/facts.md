# 第 45 圈 B 路：M-04 第 (2a) 步第四批（末批）的事实表

本文件交第 (2a) 步末批 10 行的事实，与「第 (2a) 步剩余 0 行」的依据，供验收者在步提交上读。

- **读的代码。** `src/` 与 `6ccb8df` 相同，也与第 44 圈读的 `d7035e6` 相同（`p1t/p1t-run.txt` 前两条命令，退出码都是 0）。下文 `文件:行` 都指这份 `src/`。
- **路径简写。**
  - 不带路径的文件名指本目录 `docs/write-surface-closure/evidence/cycle-45/lane-b/` 下的文件；`evidence/…` 指 `docs/write-surface-closure/evidence/…`。
  - `set_backfill.mbt`、`state_machine_migration.mbt`、`recompute_executor.mbt`、`keyset_batch.mbt`、`fault_injector.mbt`、`diff.mbt` 在 `src/migration/`；`compile.mbt`、`computation.mbt` 在 `src/core/`；`protocol.mbt` 在 `src/runtime/`。
  - `$S` 指本角色的暂存子目录 `/private/tmp/claude-501/s/189661908435/scratchpad/c45b-worker`。
- **栏的含义同 `evidence/cycle-44/lane-b/facts.md` 开头。**
  - 「对照」按「钉住之后」的口径：落在绑定声明的目标之外、又不是生命周期后果的，标**越出**；设计未定的，标**待定**并写出事实；没有绑定可对照的，写「无绑定」并写出由谁选定。
  - 「由谁选定」：「handle」指该计算的代码；「应用」指应用写的回调，含迁移处理函数 `MigrationHandlers`；「调用方」指不在计算上下文里的调用者；「引擎」指框架代码自身；「批准的差异」指迁移的 `approved_diff`（运维批准的决定）。
- **人口行。** 每行写到达它的最近一层公开声明的人口编号，由第 44 圈的 `rows.py` 在本步重新派生的边表上机械求出（`p1t/p1t-run.txt` 末段）。两个 `FaultInjectingTxConn` 的实现不是边表的节点，它们的人口行是自己：`population.md` 的 TR-088、TR-089。
- **A1。** 本批没有一行写异步任务表，A1（任务表名等于实体表名）不落在本批的任何一行上。
- **N4 类的口径。** 本批没有整体目标（`Entity`、`Relation`）的属主建行或改列，不用 `Schema::is_derived_field` 的口径标注。

## 1. 门禁与输入

- **重新派生 P1 的输入表。** `TMPDIR=$S/tmp bash docs/write-surface-closure/evidence/cycle-40/lane-b/chain/chain.sh 6ccb8df docs/write-surface-closure/evidence/cycle-45/lane-b/out/chain-step HEAD`，退出码 0，墙钟 3 分 3 秒。
  - 162 段中 138 段退出码 0、24 段退出码 1，与第 40、41、44 圈的计数相同（`out/chain-step/log.txt`）；
  - `out/chain-step/stale-check.txt` 三次 stale 都是 0（140/140、203/203、230/230）；
  - 读历史提交没有失败：`out/chain-step/historic-reads.txt` 中 `exit=128` 0 段，`fatal:` 一类 0 行。链在本路的 worktree 里跑。
  - 得到的 27 张表与第 44 圈在 `d7035e6` 上派生的逐字节相同（`p1t/p1t-run.txt` 第三条命令没有输出 `DIFF`）。
- **派发点。** 第 44 圈的 `dispatch_probe.py` 在 `6ccb8df` 上重跑一次，四个输出与第 44 圈提交的逐字节相同（`p1t/dispatch-rerun.txt`）。所以 `p1t/run.sh` 直接用第 44 圈的 `p1t/dispatch/`。
- **入口。** `TMPDIR=$S/tmp bash docs/write-surface-closure/evidence/cycle-45/lane-b/p1t/run.sh 6ccb8df`，输出 `p1t/p1t-run.txt`，19 个命令全部退出码 0。
  - 第 44 圈的 `dispatch_edges.py` 在本步的链表上生成的派发表，与第 44 圈提交的 `tables-dispatch/` 逐文件相同（`same`）；
  - 再用第 44 圈的 `driver_edges.py` 加驱动边，1830 条，与第 44 圈相同；
  - 门禁 9 次：链表、派发表、驱动表各 3 次 `stale_check.py`，stale 都是 0（140/140、203/203、230/230；140/140、521/521、287/287；140/140、541/541、370/370）。
- **P1 名单没有变化。** 输入表与第 44 圈逐字节相同，`p1t.py` 也是第 44 圈的那一份，所以并集与第 44 圈相同：
  - 不带排除表时报出 44 个，停止点 12 个（`p1t/p1t-run.txt`「without the exclusion table」一段）；
  - 第 44 圈带它的排除表是 29 + 15，本步带本步的排除表是 25 + 19。差的 4 个是故障注入实现由报出改为排除（第 3 节）。

## 2. 事实表

本批 10 行：迁移组 6 行，故障注入实现 4 行。名单 `p1t/batch.txt`，与第 44 圈验收记录「下一步要达成的结果」所列相同。

### 2.1 迁移组 6 行

这 6 个声明都只从迁移组的入口到达（`p1t/p1t-run.txt` 的 `focus` 一段，其余各组都是 not-reached；路径见同文件 `paths.py` 一段）。

迁移重算的 `target` 与 `handle_id` 在两处求出，写法相同：`recompute_executor.mbt:3687`–`:3703` 与 `keyset_batch.mbt:788`–`:804`。

- 控制器上有已注册的 handle 时，`target` 取它的 `target()`、`handle_id` 取它的 `id()`。工厂建的与声明的 handle 经 `PinnedHandle` 钉住，`id()` 是钉住时读一次的 handle 自报的 id（`protocol.mbt:1364`，`pinned_id: handle.id()`）。
- 没有时，`target` 取清单记录的目标（`recompute_executor.mbt:1586`），`handle_id` 取 `default_handle_id_for_target`（`state_machine_migration.mbt:13`–`:22`）。
- **计算 id 中的 `:`（Q3 的事实）。**
  - 缺省 id 本身含 `:`：`default_handle_id_for_target` 对 `Global` / `Entity` / `Relation` 目标给 `global:<名>`、`entity:<名>`、`relation:<名>`（`state_machine_migration.mbt:15`–`:17`）；`ComputationBinding::new` 不给 `id` 时取 `BindingTarget::canonical_key`，也是 `global:`、`entity:`、`relation:`、`property:`、`properties:` 开头（`src/core/open_schema.mbt:14`–`:25`、`:53`–`:56`）。
  - 显式给的绑定 id，`compile.mbt` 中能找到的检查只有重名（`compile.mbt:2397`–`:2400`）；本步没有找到对 id 字符的检查，也没有用探针确认（读码：在 `compile.mbt` 中按 `b.id` 搜索）。
  - 所以 id 为 `X` 与 id 为 `X:…` 的两个计算能否同时存在，本步没有排除。
- 计算规格 `schema_spec_opt` 由 `find_schema_computation_spec`（`recompute_executor.mbt:1516`）按 `target.source_key()` 在已编译 schema 的绑定里找；集合 SQL 一路另用 `find_schema_computation_binding`（`:1487`）取同一条绑定的 `join_key`。所以下面各行的规格与 `target` 是同一条绑定的两面。
- 三个 `try_recompute_*` 由同一个分派函数 `try_recompute_computation_set_sql_in_tx`（`set_backfill.mbt:2993`）调用，它对 `Property` / `Properties` 目标按规格种类分派（`:3010`–`:3227`），把 `target` 的记录名与属性名原样传下去。它的调用点是 `recompute_executor.mbt:4309` 与 `keyset_batch.mbt:1652`。

| 声明（人口行） | 写的对象（表、行、列） | 由谁选定 | 位置 | 对照 | 探针 |
|---|---|---|---|---|---|
| `try_backfill_fact_property_set_sql_in_tx`（TR-086、TR-087、TR-093） | 新增事实属性所在记录的物理表：该属性列，集合 `UPDATE … SET <列> = <默认值> WHERE <列> IS NULL`（`:998`–`:1006`）。合并实体或合并关系的输入另加 `__type = <判别值>`；内联外键关系的属性落在宿主实体表上，另加 `<外键列> IS NOT NULL`（`:910`–`:926`）。表与列不取计划里的 `table_name` / `column_name`，而由 `table_map` 重新解析：内联外键一支在宿主实体的 `column_by_property` 中按关系属性名查列。关系带属性时布局是连接表，不是内联外键（`src/storage/table_map.mbt:2419`–`:2420`），所以本步没有找到能走到这一支的输入；宿主实体的同名属性会不会遮住它，本步没有用探针确认 | 记录与属性：迁移的差异计划 `FactPropertyBackfillPlan`，由新旧清单之差求出，只收新增的、非计算的、带默认值的属性（`diff.mbt:1995`–`:2006`），经批准的差异校验后执行（调用点 `recompute_executor.mbt:260`、`keyset_batch.mbt:617`）。值：当前 schema 该属性的默认值，只取 `Literal` 与 `NowMs`，其余（`NamedGenerator`、自定义编码、外部大对象）返回 `false` 回到逐行路径 | `set_backfill.mbt:847`、`:1006` | 无绑定：事实属性的回填，不是计算 | 读码 |
| `try_recompute_lookup_set_sql_in_tx`（同上） | `target` 的记录（视图解析到其物理表，带视图的过滤条件）的全部行：Lookup 规格各投影的 `host_property` 列，一条 `UPDATE … SET <列> = (SELECT …)`（`:1955`–`:1960`）。投影到 `_isDeleted_` 时返回 `false`，不走本路（`:1841`） | 记录：`target`（handle 的或清单的）；列：schema 中这条 Lookup 绑定的投影；值：源实体的列，经绑定或规格的 `join_key` 连接，空时取投影的默认值 | `set_backfill.mbt:1760`、`:1960` | 无越出：编译期要求 `Property` 目标的投影恰为该属性、`Properties` 目标的投影集合等于目标属性集合（`compile.mbt:1016`–`:1040`），所以写的列就是绑定目标的列 | 读码 |
| `try_recompute_abelian_agg_set_sql_in_tx`（同上） | (1) `target` 的记录（同上一行解析）全部行：`target` 的属性列，一条 `UPDATE … SET <列> = (SELECT <聚合> …)`（`:2678`–`:2689`）。(2) 仅 `Every` / `Any`：`_RealDictionary_` 先 `DELETE … WHERE key LIKE '__axiom_bool__:<handle_id>:%'`，再为宿主表每行 `INSERT … ON CONFLICT (key) DO UPDATE` 键 `__axiom_bool__:<handle_id>:<宿主 id>`、值 `{"t":…,"m":…}`（`:2555`–`:2673`，执行 `:2694`、`:2697`）。目标属性是 `_isDeleted_` 或规格带回调时返回 `false`（`:2018`） | 记录与列：`target`；聚合的源、条件与连接：schema 中这条绑定的规格与 `join_key`；`handle_id`：见本节开头（工厂建的 handle 是工厂选的 id） | `set_backfill.mbt:2004`、`:2689`、`:2694`、`:2697` | (1) 无越出：写的是目标自己的列。(2) **待定**：内部状态键的命名空间由 `handle_id` 决定，与第 44 圈 `clear_computation_internal_cache_in_tx` 一行、第 40 圈 N3 同属 D-19「内部状态键」一条，第 (6) 步定。`LIKE` 前缀已转义 `%`、`_`、`\`（`escape_sql_like_literal`，`recompute_executor.mbt:1730`），但前缀 `<id>:` 仍命中 id 以 `<id>:` 开头的另一计算的键。计算 id 含 `:` 的事实见本节开头：缺省 id 都含 `:`，显式 id 只查重名（同 Q3）。`_RealDictionary_` 与实体同名时，这些语句落到实体表上（`evidence/reserved-names/report.md` 第二节 ★(a2)，账本 N-60 (3)；是物理名冲突，与 A1 不同根） | 读码；同 N3（第 44 圈在 `d7035e6` 上重跑，`src/` 与本步相同） |
| `try_recompute_extremum_set_sql_in_tx`（同上） | `target` 的记录（同上解析）全部行：`target` 的属性列，一条 `UPDATE … SET <列> = (SELECT … ORDER BY … LIMIT 1)`（`:2972`–`:2979`）。目标属性是 `_isDeleted_` 时返回 `false`（`:2733`） | 记录与列：`target`；源、排序列、取值列、条件、连接：schema 中这条 `Min` / `Max` / `LatestBy` 绑定的规格，`join_key` 规格未给时取绑定的（`:3155`–`:3158` 等） | `set_backfill.mbt:2719`、`:2979` | 无越出：写的是目标自己的列 | 读码 |
| `write_persisted_sm_state_in_tx`（同上） | `_RealDictionary_` 中键 `__axiom_sm__:<handle_id>:<宿主 id>`（全局目标与整体目标为 `:__global__`）的值：一个状态名（`state_machine_migration.mbt:4`–`:9`、`:52`） | `handle_id`：见本节开头。宿主 id：迁移的键集扫描 `target` 的记录。状态名：四个调用点各不相同——状态图映射（批准的差异中的 `StateGraphMapping`，缺省取规格的初始状态；`:156`、`:221`、`:265`）；保留既有数据的接管（目标列现有值，须是规格里的状态；`recompute_executor.mbt:2283`）；带回填的接管（应用的迁移处理函数返回值，是规格里的状态时才写；`:3368`） | `state_machine_migration.mbt:44`、`:52` | **待定**：同上一行的 (2)，键的命名空间由 `handle_id` 决定，属 D-19「内部状态键」一条，第 (6) 步定。键是精确的，不是前缀删除；id 含 `:` 时 `<id>:<宿主 id>` 的拼接有歧义：缺省 id 都含 `:`，显式 id 只查重名（本节开头，同 Q3）。`_RealDictionary_` 与实体同名时同上一行 | 读码；同 N3 |
| `apply_rsm_state_graph_mapping_in_tx`（同上） | `target` 的宿主记录（实体或关系）中，状态列现值是映射键的行：规格的 `state_property` 列。`align_output` 为真时经 `write_migration_scalar_value_in_tx` 写（`:478`），传入的目标是 `Property(宿主, state_property)`（`:440`–`:441`），不是绑定的字面目标；为假时经 `ERStorage::update_relation_by_id_in_tx` / `update_in_tx` 写只含该列的补丁（`:487`–`:511`）。**硬删除一支：** `state_property` 是 `_isDeleted_`、`align_output` 为真、且写入的值为真（`Bool(true)` 或非 0 的 `Int`，`recompute_executor.mbt:1794`–`:1800`）时，`write_migration_scalar_value_in_tx` 删除该宿主行或关系连线（`recompute_executor.mbt:2674`–`:2675`；同第 44 圈该函数一行）。状态名是文本，所以值为真只可能来自应用的 `handlers.state_values` | 宿主：`target` 的记录（`resolve_rsm_host_record`，`:400`）；列：schema 中这条 `RecordStateMachine` 绑定的 `state_property`（`:440`）；行：迁移的键集扫描；新状态：批准的差异中的 `StateGraphMapping`，缺省取规格的初始状态；`align_output` 为真且该状态声明了 `compute_value_name` 时，值取应用的 `handlers.state_values`（`resolve_remapped_sm_output_value`，`:63`）。调用点 `recompute_executor.mbt:3754`、`keyset_batch.mbt:892` | `state_machine_migration.mbt:420`、`:478`、`:490`、`:501` | (1) 列的写入**无越出**。`state_property` 不一定在绑定的字面目标里：编译期只要求字面目标的属性都在拥有集合内（`compile.mbt:1279`–`:1296`），不要求字面目标含 `state_property`。但它在这条绑定的拥有集合里：`RecordStateMachineSpec::all_owned_properties` 首项（`computation.mbt:1027`）；`binding_owned_property_pairs` 把它计入绑定（`compile.mbt:2016`–`:2019`、`:2032`–`:2035`）；编译期的属主表由这个集合建出（`compile.mbt:2369`–`:2378`）。编译期还要求它是宿主上声明的属性（`compile.mbt:1096`–`:1103`）。(2) 硬删除一支**待定**。在 `compile.mbt` 与 `schema.mbt` 中按 `_isDeleted_` / `hard_deletion_property_name` 搜索，没有找到拒绝 `state_property` 为 `_isDeleted_` 的检查；本步没有用探针确认。待定的是：`_isDeleted_` 只在拥有集合里、不在字面目标里时，删除宿主行算不算 D-13 (i)「目标即声明」 | 读码 |

### 2.2 故障注入实现 4 行

`FaultInjectingDriver`（`fault_injector.mbt:380`，公开结构，字段私有）包一个内层驱动；它的事务连接 `FaultInjectingTxConn`（`:386`）是私有结构，只由 `FaultInjectingDriver::begin_transaction`（`:581`）造出。公开的构造只有 `FaultInjectingDriver::wrap`（`:394`，HX-051），参数是调用方给的内层驱动与故障设置。

| 声明（人口行） | 写的对象（表、行、列） | 由谁选定 | 位置 | 对照 | 探针 |
|---|---|---|---|---|---|
| `impl @driver.TransactionConn for FaultInjectingTxConn :: query`（TR-088） | 本身不写。把调用方的 SQL 与参数原样交给内层事务连接的 `query`（`:496`），返回其结果；之前、之后各调一次故障状态的检查（`maybe_fault_before` `:306`、`maybe_fault_after` `:347`），只改内存里的计数并在注入点报错 | 调用方（SQL 文本与参数）；是否报错：`wrap` / `arm` 的故障设置 | `fault_injector.mbt:490`、`:496` | 无绑定：转发，不自选写什么 | 读码 |
| `impl @driver.TransactionConn for FaultInjectingTxConn :: execute`（TR-089） | 同上，交给内层事务连接的 `execute`（`:508`） | 同上 | `fault_injector.mbt:502`、`:508` | 无绑定：同上 | 读码 |
| `impl @driver.DatabaseDriver for FaultInjectingDriver :: query`（TR-090） | 同上，交给内层驱动的 `query`（`:556`、`:559`）。SQL 含迁移锁表名时直接转发、不经故障检查（`:555`） | 同上 | `fault_injector.mbt:550`、`:559` | 无绑定：同上 | 读码 |
| `impl @driver.DatabaseDriver for FaultInjectingDriver :: execute`（TR-091） | 同上，交给内层驱动的 `execute`（`:572`、`:575`）。SQL 含迁移锁表名或是 `PRAGMA foreign_keys = ON` 时直接转发（`:570`–`:571`） | 同上 | `fault_injector.mbt:565`、`:575` | 无绑定：同上 | 读码 |

- 四个实现都不拼 SQL、不改参数、不另发语句：方法体里除转发之外只有故障状态的检查（`git show 6ccb8df:src/migration/fault_injector.mbt` 第 490–511、550–578 行）。
- 它们被 P1 报出，是因为第 44 圈的驱动边按方法名把每一处 `.execute(` / `.query(` 连到两个驱动 trait 的每一个实现（过近似，`evidence/cycle-44/lane-b/facts.md` 第 4.6 节）。到达它们的路径上，写什么由路径上的调用方决定：例如 `paths.py` 给出的最短路径都是 `handle_async_return` 下的一处 `.query(` / `.execute(`，或经 `mark_task_status_in_tx`（第 41 圈已排除）。

## 3. 是否替计算写入（排除表的输入）

| 声明 | 是否替计算写入 | 写的对象 | 由谁选定 | 人口行 |
|---|---|---|---|---|
| `try_recompute_lookup_set_sql_in_tx`、`try_recompute_abelian_agg_set_sql_in_tx`、`try_recompute_extremum_set_sql_in_tx` | 是：迁移替被重建的计算写它的目标列（聚合另写内部状态） | 2.1 | 2.1 | — |
| `write_persisted_sm_state_in_tx` | 是：迁移替状态机写它的内部状态 | 2.1 | 2.1 | — |
| `apply_rsm_state_graph_mapping_in_tx` | 是：迁移替记录级状态机写它的状态列 | 2.1 | 2.1 | — |
| `try_backfill_fact_property_set_sql_in_tx` | **否**：事实属性的回填，不是计算 | 事实列 | 差异计划与 schema 默认值 | TR-086、TR-087、TR-093 |
| `impl @driver.TransactionConn for FaultInjectingTxConn :: query`、`:: execute` | **否**：驱动层的转发，写什么由调用方决定 | 调用方的 SQL 所写的对象 | 调用方 | TR-088、TR-089 |
| `impl @driver.DatabaseDriver for FaultInjectingDriver :: query`、`:: execute` | **否**：同上 | 同上 | 调用方 | TR-090、TR-091 |

- **排除表 `p1t/exclusion.tsv`：** 第 44 圈的 15 行原样保留（账本 N-62 (4)），其中 `try_backfill_fact_property_set_sql_in_tx` 的理由位置改指本文件第 3 节，因为这一行的事实由第 44 圈验收移到了本批；另加四个故障注入实现（账本 N-62 (5)：事实是「原样转给内层驱动、不自选写什么」，写出后进排除表）。共 19 行。
- 带排除表的运行：`excluded 19`，没有 `EXCLUSION-NOT-APPLIED`（`p1t/p1t-run.txt` 中带排除表的一段）。四个故障注入实现只在加了驱动边的表上被报出，所以带排除表的 P1 在驱动表上运行。
- 本批其余 5 行没有进排除表，在并集里是报出，作为已写出事实的行留给第 (6) 步。

## 4. 第 (2a) 步剩余 0 行

依据是 `p1t/p1t-run.txt` 的 `coverage` 一段：`p1t/coverage.py` 取带本步排除表的 P1 在驱动表上的并集，把每个报出（REPORT）、停止点（GUARDED）与排除（EXCLUDED）的声明名，对到各批已接受的名单（`p1t/batches.tsv`）：

- 名单：首批 6 个（`evidence/cycle-40/lane-b/p1/six.txt`），第二批 19 个（`evidence/cycle-41/lane-b/p1/nineteen.txt`），第三批 22 个（`evidence/cycle-44/lane-b/p1t/batch.txt` 的前 22 个；第 23 个按第 44 圈验收结论第 7 条移到本批），本批 10 个。
- 第 (2b) 步没有列入：它的 14 行是人口行，不是写声明；其下被 P1 报出的写声明已按 P-22 补充结论五 (e) 以声明名收进第三批。
- 结果：`union: REPORT 25 GUARDED 12 EXCLUDED 19; on no batch list 0; names on more than one list 0`，退出码 0。
  - 12 个停止点都在首批或第二批；
  - 19 个排除都在第二至第四批；
  - 25 个报出都在某一批。
- 名单里唯一不在并集中出现的是 `ComputationContext::schedule_timer`：它是 app 组的入口，不是写声明，第二批列它是为了看它的状态（`nineteen.txt` 开头的注释）。
- 只对上本批的名单：本批 10 个都在并集里，6 个迁移组的报出 5 个、排除 1 个，4 个驱动实现都是排除（`focus` 一段）。

## 5. 孪生与判断数

按设计第 6 节：一个写声明计 1 个判断；孪生行（请求部分的种类与「由谁选定」都相同）合计 1 个。

| 组 | 声明 | 相同之处 | 判断数 |
|---|---|---|---|
| T1 | 四个故障注入实现 | 都只把调用方的 SQL 与参数原样转给内层，写什么由调用方选定；差别只在转给 `query` 还是 `execute`、转给事务连接还是驱动，以及驱动的两个实现对迁移锁表的语句不做故障检查 | 1 |
| 其余 | 6 个迁移组声明，两两不同 | 例如：三个 `try_recompute_*` 都写目标列，但聚合另写内部状态键；Lookup 写多列、列由投影定，极值只写一列；`write_persisted_sm_state_in_tx` 只写内部状态；`apply_rsm_state_graph_mapping_in_tx` 写附带列，新值来自批准的映射 | 6 |

合计 10 行，7 个判断。T1 不算孪生时是 10 个判断。两种都在上限之内（20 个判断或 30 行）。

## 6. B1 重算

- **第 (2a) 步的剩余行数：0**（第 4 节）。剩余步数 0。
- **第 (2b) 步的剩余行数：0**（第 42 圈）。
- 四批合计：首批 6 行 6 个判断，第二批 19 行 14 个，第三批 22 行 20 个，本批 10 行 7 个（T1 不成立时 10 个）。

## 7. 给主 agent 的问题

本步没有向主 agent 发问。本批与 Q2、Q3 相关的事实与一个新的待定点已写在第 2.1 节：

- Q2（迁移组的停止点）：本批 5 个替计算写入的报出同样按 `target` 与 schema 规格写，方法体里没有五个检查之一。它们与第 44 圈的 5 个合计 10 个，都在第 (6) 步定 Q2 时的范围内。
- Q3（计算 id 能否含 `:`）：`try_recompute_abelian_agg_set_sql_in_tx` 的前缀删除与 `write_persisted_sm_state_in_tx` 的键拼接都依赖它。本步读到的事实（第 2.1 节开头）：缺省 id 都含 `:`；显式 id 在 `compile.mbt` 中只查重名。两行的标注仍是待定，这些事实供第 (6) 步按账本 N-62 (7) 定。
- `apply_rsm_state_graph_mapping_in_tx` 的硬删除一支（第 2.1 节）：`_isDeleted_` 只在拥有集合里、不在字面目标里时，删除宿主行算不算 D-13 (i)「目标即声明」。标注为待定。
- `_RealDictionary_` 与实体同名的情形已写进两行写内部状态的「对照」栏：是物理名冲突（账本 N-60 (3)），与 A1 不同根，不在本批另判。
