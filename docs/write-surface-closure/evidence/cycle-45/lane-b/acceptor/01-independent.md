# 第 45 圈 B 路验收者的独立表：M-04 第 (2a) 步第四批（末批）

## 0. 所用提交号与读法（设计契约 1 C 类「验收者的读入步骤」）

- 提案提交 `P` = `e0209e0`；`P^` = `42d6a42`；起点（派发提交）`6ccb8df`；步提交 `22d75ab`、`42d6a42`（非裁定步，路径限定为本路证据目录）；第一个步提交的父提交 = `6ccb8df`。
- `git diff --name-only 42d6a42 e0209e0` 恰为 `evidence/cycle-45/lane-b/proposal.md` 与 `retro-entry.md`。`git diff 6ccb8df 42d6a42 -- src` 为空，`src/` 与第 44 圈的 `61d7a87` 相同。
- 判据：第 44 圈 B 路验收「下一步要达成的结果」与两条预期（派发提交上的验收记录）；账本 N-62 (4)(5)(9)；设计 D-19（P1、排除表、「内部状态键、定时器与围栏」）、第 6 节 M-04 第 (2a) 步与判断上限。
- 事实：源码读 `42d6a42` 的干净克隆（`/private/tmp/claude-501/s/189661908435/scratchpad/c45b-acceptor/clone`）。P1 的输入表用 `evidence/cycle-40/lane-b/chain/chain.sh 42d6a42 <out> 6ccb8df` 重新派生（docs 取派发提交，不用工作者的脚本），再用第 44 圈验收者的 `acceptor/tools/traits.py`、`dispatch_fix.py`、`p1-after.sh` 加 trait 派发边（不动点 87、6、0 个新种子，同第 44 圈，`02-fixpoint-log.txt`）。`stale_check.py` 对链的两张表与加边后的表都是 0 stale（`02-chain-stale-check.txt`、`02-p1-runlog.txt`）。
- 独立提交之前没有打开：`proposal.md`、`retro-entry.md`、工作者的 `facts.md`、`p1t/`、`out/`。看到过的是提交标题、`git diff --stat 6ccb8df e0209e0` 的文件名与统计。没有读第 44 圈验收者 `01-independent.md` 第 3 节（N-62 (9)）；读了它的第 0–2 节与 `tools/`，用来复用加边办法。
- 另有一处要写明：为看四个故障注入实现在人口里的编号，本角色 `grep` 了 `population.md`，读到 TR-088–TR-091 在 3.1 节的四行（只有位置与汇点，归类栏是「未归类」）与附录 H 的四行（暂定类别）。按读入步骤第 3 步，附录 H 是许读的；3.1 节这四行与链生成的 `view.md` 内容相同。本表的事实不取自附录 H 的暂定类别。

## 1. P1 在 `42d6a42` 上（带 trait 派发边）

- 输出 `02-p1-after.txt`，与第 44 圈验收者在 `61d7a87` 上的 `04-p1-after.txt` 逐字节相同（`diff` 退出码 0）。停止点 12 个，报出 44 个，并集 56 个。
- 本批 10 行全部是报出（REPORT），没有一个是停止点：`set_backfill.mbt:847`、`:1760`、`:2004`、`:2719`，`state_machine_migration.mbt:44`、`:420`，`fault_injector.mbt:490`、`:502`、`:550`、`:565`。
- 名单：第 44 圈验收（第 2 节与结论第 3、7 条）给出 56 = 首批 6 + 第二批 18（属 P1 的）+ 第三批 22 + 余下 10。P1 并集没有变化，所以余下的正是本批 10 行；本批接受后，不在任何一批里的报出与停止点为 0。作为旁证，本角色把 56 个名字逐个在第 40、41、44 圈 B 路的 `facts.md` 里检索：除四个故障注入实现之外都被提到（本批 6 个迁移行在第 44 圈的表里以候选名单的形式出现）；这只是名字检索，不代替上面的名单算术。

## 2. 第四批的事实表

记法：「请求部分」指写请求里由调用方或 handle 选定的部分（实体或关系、列、宿主建行的键列、全局键）。迁移重算一路的 `target` 取 `h.target()`（`recompute_executor.mbt:3692`–`:3695`；`keyset_batch.mbt:793`–`:795`），`resolved_handles()` 里需要声明的 handle 都包成 `PinnedHandle`：目标在解析时对照 schema 绑定读一次（`protocol.mbt:1335`–`:1364` 工厂一路、`:1596`–`:1617` 声明的异步 handle 一路），不需要声明的只能经加闸的 `register_handle`（`protocol.mbt:1219`–`:1226`）；`id` 是 handle 自报、解析时读一次（`:1364`、`:1616`），不对照 schema。spec 取 `find_schema_computation_spec(controller.schema, target)`（`recompute_executor.mbt:1516`、`:3700`），即同一目标上的 schema 绑定。以下简称「钉住的目标」「schema spec」。

| # | 声明（`文件:行`） | 替计算写入？ | 写的对象（表、行、列） | 请求部分由谁选定 | 越出标注 | 人口行 |
|---|---|---|---|---|---|---|
| 1 | `try_backfill_fact_property_set_sql_in_tx`（`set_backfill.mbt:847`） | 否 | 新增事实属性所在记录的物理表（实体表；关系为连接表，内联外键关系为宿主实体表加 `fk IS NOT NULL`；合并实体/关系加判别列条件）的该属性列，`UPDATE … SET col = 默认值 WHERE col IS NULL`（`:873`–`:984`）。值是 schema 的 `Literal` 或 `NowMs` 默认值（`:862`–`:869`）。 | 迁移计划：`plan_migration_schema` 由库里上一份清单与当前 schema 生成的清单之差得出，只取非计算、新增、有默认值的属性（`diff.mbt:1972`–`:2031`；`diff_validation.mbt:1475`）；执行时按当前 schema 与 table map 重新解析（`set_backfill.mbt:854`–`:861`）。 | 无（无绑定） | TR-093（`MigrationEngine::migrate`）；静态边上 TR-086、TR-087 也到达（经 `enrich_diff_with_live_db → get_cascade_aware_deletion_scope → simulate_cascade_deletion_scope_inner → run_migration_recomputations_in_tx`）。可进排除表。 |
| 2 | `try_recompute_lookup_set_sql_in_tx`（`set_backfill.mbt:1760`） | 是（迁移重算里 Lookup 的集合式 `compute_full`） | 钉住目标的宿主记录的表，列为 `LookupSpec.projections[].host_property`，一条 `UPDATE … AS h SET …`，宿主为视图时带视图条件（`:1840`–`:1962`）。不建行、不写全局键；`_isDeleted_` 投影直接退回（`:1841`）。 | 宿主记录：钉住的目标（`set_backfill.mbt:3011`–`:3018`）；列：schema spec 的投影，编译期要求与绑定目标的属性集相同（`compile.mbt:1016`–`:1040`）；源表与连接取 schema spec。 | 无 | — |
| 3 | `try_recompute_abelian_agg_set_sql_in_tx`（`set_backfill.mbt:2004`） | 是（Count/Summation/WeightedSummation/Average/Every/Any 的集合式重算） | (a) 宿主表的 `host_property` 列，`UPDATE … SET col = (SELECT agg …)`（`:2678`–`:2692`）；(b) 仅 Every/Any：`_RealDictionary_` 先 `DELETE … WHERE key LIKE '__axiom_bool__:<handle_id>:%'`，再按宿主每行 `INSERT … '__axiom_bool__:<handle_id>:<宿主 id>' … ON CONFLICT (key) DO UPDATE`（`:2554`–`:2657`、`:2693`–`:2700`）。 | (a) 宿主记录与列：钉住的 `Property` 目标（`:3021`–`:3137`）；源与连接：schema spec。(b) 键的命名空间：`handle_id` = `handle.id()`，handle 自报、钉住时不对照 schema。 | (a) 无；(b) 待定：内部状态键以 handle 的 id 为命名空间，同 N3（D-19「内部状态键」）；`LIKE` 前缀在 id 含 `:` 或互为前缀时会删到别的 handle 的键（Q3），交第 (6) 步。 | — |
| 4 | `try_recompute_extremum_set_sql_in_tx`（`set_backfill.mbt:2719`） | 是（Min/Max/LatestBy 的集合式重算） | 宿主表的 `host_property` 列，一条 `UPDATE`（`:2972`–`:2982`）。不写内部状态。 | 宿主记录与列：钉住的 `Property` 目标（`:3150`–`:3221`）；源、排序字段、连接：schema spec。 | 无 | — |
| 5 | `write_persisted_sm_state_in_tx`（`state_machine_migration.mbt:44`） | 是（状态机的持久化状态） | `_RealDictionary_` 的键 `__axiom_sm__:<handle_id>:<宿主 id 或 __global__>`，值为状态名（`:4`–`:9`、`:51`–`:59`，经 `set_global_value_in_tx`）。 | `handle_id`：调用方传入，来自 `handle.id()`（handle 自报）或 `default_handle_id_for_target`（`:12`–`:21`）；宿主 id：目标记录的行；状态名：spec、映射或行值，按 spec 的状态集核对（`recompute_executor.mbt:2281`–`:2290`、`:3352`–`:3373`；`state_machine_migration.mbt:150`–`:160`、`:215`–`:225`、`:260`–`:268`）。 | 待定：内部状态键以 handle 的 id 为命名空间，同 N3（D-19「内部状态键」），交第 (6) 步。 | — |
| 6 | `apply_rsm_state_graph_mapping_in_tx`（`state_machine_migration.mbt:420`） | 是（RecordStateMachine 状态列的映射重写） | 钉住目标的宿主记录上 `rsm_spec.state_property` 一列，只改当前状态在已批准映射里的行（`:450`–`:525`）。`align_output` 时经 `write_migration_scalar_value_in_tx`（另一个写声明，第三批）写同一列，值可来自应用的 `handlers.state_values`；否则直接 `update_relation_by_id_in_tx` 或 `update_in_tx` 写 `{state_property: 新状态}`（`:487`–`:512`）。 | 宿主记录：钉住的目标（`:400`–`:406`、`:432`）；列：schema spec 的 `state_property`，属该绑定自己拥有的列（`computation.mbt:1016`–`:1027`，钉住检查允许的就是这一组，`protocol.mbt:1342`–`:1353`）；行与新状态：迁移差异里批准的状态图映射。 | 无 | — |
| 7 | `FaultInjectingTxConn::query`（`fault_injector.mbt:490`） | 否 | 不自选对象：把调用方的 SQL 与参数原样交给内层事务连接（`:495`–`:498`）。自身只改内存里的计数与触发标记（`DriverFaultState`，`:306`–`:345`），不持久化。 | 调用方（发 SQL 的内核代码或应用）。 | 无（无绑定） | TR-088 本行。可进排除表（N-62 (5)）。 |
| 8 | `FaultInjectingTxConn::execute`（`fault_injector.mbt:502`） | 否 | 同第 7 行（`:507`–`:510`）。 | 同第 7 行。 | 无（无绑定） | TR-089。可进排除表。 |
| 9 | `FaultInjectingDriver::query`（`fault_injector.mbt:550`） | 否 | 同第 7 行；迁移锁表的 SQL 不计数直接转交（`:555`–`:561`）。 | 同第 7 行。`FaultInjectingDriver::wrap` 是公开的，被包的 driver 由调用方给（`:394`）；`Controller::driver()` 已加闸，模块之外只能包自己的 driver（OOS-05 同类）。 | 无（无绑定） | TR-090。可进排除表。 |
| 10 | `FaultInjectingDriver::execute`（`fault_injector.mbt:565`） | 否 | 同第 9 行；另有 `PRAGMA foreign_keys = ON` 直接转交（`:570`–`:577`）。 | 同第 9 行。 | 无（无绑定） | TR-091。可进排除表。 |

补充：
- 第 2–6 行的写都不经 `ComputationContext`，不调用五个属主检查之一，所以是 P1 的报出而不是停止点（账本 N-62 (6)，Q2 的范围）。按本表，第 2、3(a)、4、6 行写的对象都落在钉住的目标或其 spec 自己拥有的列之内。
- 第 6 行 `align_output` 一路的值可以来自应用的迁移处理器（P-1 结论：迁移处理器判为不透明、范围外另立任务）；写集仍由 schema 静态确定。
- 第 1 行的记录与属性来自库里上一份清单与当前 schema 之差，但执行时按当前 schema 重新解析，写的是当前 schema 声明的非计算属性与其默认值；不涉及第 44 圈记的 A1 的表名问题。
- 本批没有新的越出，不需要新探针。两行「待定」是已登记的 N3 同类（第 44 圈验收「下一步要达成的结果」的第 (6) 步结转已点名 `try_recompute_abelian_agg_set_sql_in_tx` 的 `__axiom_bool__` 缓存与 `write_persisted_sm_state_in_tx`）。

## 3. 判断数

- 6 个迁移行各 1 个判断：请求形态都不同（多列投影；单列加内部状态键；单列；只写内部状态键；状态列映射；事实默认值回填）。
- 4 个故障注入实现：事实都是「原样转交调用方的 SQL」，只在操作名与 driver 一侧的两条直通分支上不同，本角色计为 1 组孪生，1 个判断。
- 合计 7 个判断；不计孪生也只有 10 个，在 20 之内，行数 10 在 30 之内。

## 4. 第 (2a) 步剩余

本批 10 行之后，(2a) 剩余 0 行：加边后 P1 的 56 个报出与停止点都落在首批、第二批、第三批或本批（第 1 节）。
