# 第 41 圈 B 路验收者的独立表（读提案与工作者材料之前）

M-04 第 (2a) 步第二批：19 个写声明的事实表。本文件只依据判据与源码写成，单独提交之后才打开工作者的材料。

## 0. 读入步骤所用的提交号（契约 1 C 类「验收者的读入步骤」，路内改写为本路证据目录）

1. **取提交号**（`--format=%h`）：
   - 提案提交 `P` = `b767073`；`git diff --name-only P^ P` 恰为本路 `proposal.md` 与 `retro-entry.md`。
   - 起点 `Q` = `5031a92`（派发提交，本步之前最后一次改验收记录的提交）。
   - 步提交（限定本路证据目录）：`f7cf945`、`dc19472`；第一个步提交的父提交是 `5031a92`。
   - `git diff --name-only 5031a92 b767073 -- src` 为空；`5031a92..b767073` 改动的文件全部在 `evidence/cycle-41/lane-b/` 之内。
2. **判据**：验收记录（`5031a92`）第 40 圈 B 路一节「下一步要达成的结果」与两条预期；设计 D-04「所写对象与写集」、D-11 (ii)(iv)、D-13 (i)(iv)、D-19（含「内部状态键、定时器与围栏」与排除表），契约 1 C 类，第 6 节 M-02 一段「M-04 第 (2a) 步」与复评 c23、c36 的补充。
3. **事实**：源码读 `P^` = `dc19472` 的 `src/`（本角色暂存子目录的普通克隆；`src/` 与 `5031a92` 相同）。
4. 本文件提交之前没有打开本路的 `proposal.md`、`retro-entry.md`、`facts.md`、`p1/`、`probes/`、`out/`。

**如实记录的偏离。**
- 开始定位时运行过 `git log --oneline -8`，看到本步三个提交的标题：两个步提交都是「M-04 第 (2a) 步第二批，行见 `evidence/cycle-41/lane-b/`」，提案提交是「第 41 圈 B 路 M-04 第 (2a) 步第二批的工作者提案与运行记录，见 …/proposal.md」。还列过本路目录的文件名（`facts.md`、`out`、`p1`、`probes`、`proposal.md`、`retro-entry.md`）。没有人口编号，也没有任何一行的内容。
- 人口编号是用 `grep` 在 `dc19472` 的 `population.md` 里取的 TR-145–TR-168 几行，没有经无归类视图。看到的归类栏是 M-02 已锁定的内容（TR-150–TR-162 带前提的「由声明驱动的框架写」，其余「未归类」），不是本步工作者写的；`population.md` 在 `Q..P` 之间未改。没有打开附录 H 的分项计数。

## 1. P1 的输入表与本批名单

用第 40 圈 B 路已接受的 `chain/chain.sh`（卡片 1 已补）在普通克隆里，以 `5031a92` 的文档、`dc19472` 的 `src/` 重新派生两张表（墙钟 2 分 51 秒，链退出码 0）。`stale_check.py` 三次退出码 0：`sink-encl` 140/140，`all-edges2 --at 0` 203/203，`--at 2` 230/230（`01-stale-and-p1-at-Pparent.txt`）。边比第 40 圈少 7/9 条，因为 A 路第 40 圈删去了 `Controller` 的直写方法。

P1 在这两张表上的输出（`02-p1-output-full.txt`）与第 40 圈验收者在 `6bf8fc6` 上的输出逐字节相同（含行号）。并集是停止点 12 个、报出 32 个。本批名单如下：
- 停止点：除 `create_owned_entity`（首批）之外的 11 个；
- 非迁移的报出：除首批 5 个之外的 7 个；
- 不在清单里的 TR-145：`schedule_timer` 经 trait 派发，不是调用边上的节点。

合计 19 行，与第 40 圈「下一步要达成的结果」所列相同。

## 2. 独立事实表

**共同事实。**
- 本提交上属主取 handle 自报的 `target()`，未钉住（D-11 (ii) 在第 (3) 步）。下表按设计的口径，把属主当作已钉住、等于绑定声明的目标来比对。
- 「由谁选定」：H 是 handle 或调用方（经参数或输出）；K 是内核从别处取得（schema 声明、内核遍历）；T 是属主目标，因而等于目标。
- **行**（哪条记录、哪个 id）不在 D-19 的四种请求里。属主目标覆盖该记录的全部行，下表写出行由谁选定，但行不算越出。
- **可达的调用方。**
  - 本批的 `ComputationContext` 方法都是公开的。除内建 handle 外，凡拿到上下文的代码都能调用：应用的 `ComputationHandle`；以及经 `Controller::register_hook`（`src/runtime/controller.mbt:1293`，不带能力参数）注册的应用 `RuntimeHook`，它收到上下文的位置有三处：`after_propagation_before_finalize`、`on_async_scheduled`、`on_schedule_timer`（`src/runtime/protocol.mbt:1520`–`:1543`）。
  - 第一阶段钩子收到的上下文由 `for_runtime_hook` 构造（`controller.mbt:1673`、`:3006`）。它没有属主（`active_owner: None`），并且允许推进围栏（`protocol.mbt:183`–`:202`）。
- **N4 一类（第 40 圈「不阻塞的记录」第 2 条，口径待定）。** 实体属主的写只要求实体名相同（`require_entity_owner`，`protocol.mbt:454`–`:466`），不看列。所以本实体上由另一条绑定声明的列（属性计算的目标、状态机拥有的列）照写。下表对这一情形标「待定」，只写事实。

| # | 声明（人口行），位置 | 替计算写入？ | 实体或关系 | 列（含内联外键与 `_isDeleted_`） | 宿主建行的键列 | 全局键 | 行 | 守卫核对了什么 / 没核对什么 | 越出（对照钉住的绑定） |
|---|---|---|---|---|---|---|---|---|---|
| 1 | `ComputationContext::set_owned_global_value`（TR-150），`src/runtime/protocol.mbt:609` | 是 | 无 | 写 `_RealDictionary_` 一行的值 | 无 | H 给出，守卫 `require_global_owner`（`:484`–`:496`）要求等于属主 `Global(key)`，即 T | 无 | 核对了全局键；值来自调用方（P-1 (a) 允许） | 无 |
| 2 | `ComputationContext::update_owned_entity`（TR-152），`:643` | 是 | H 给出，`require_entity_owner` 要求等于属主 `Entity(name)` | H：`patch` 的键不经守卫核对，存储层只拒绝 `id` 与鉴别列，并要求是本实体映射里的列（`src/storage/er_storage.mbt:2795`–`:2831`）。内联外键列在映射之内（`src/storage/table_map.mbt:2471`–`:2484`），可以写入，即改动外键放在本实体上的关系的连接。`_isDeleted_` 若声明为列，按普通列写，不删行 | 无 | 无 | H：`match_exp`，在本实体之内 | 只核对实体名；没核对补丁的列 | **越出**：补丁里的内联外键列写的是另一种目标（关系）的连接（D-13 (iv)，E3 同类）。另一条绑定声明的本实体列：**待定**（N4） |
| 3 | `ComputationContext::upsert_owned_entity_by_key`（TR-153），`:668` | 是 | 同上 | H：`fields` 同第 2 行，内联外键列可写；已有行按 `fields` 的键更新，新行另加时钟默认值与状态机初值（K，`src/runtime/row_insert.mbt:121`–`:149`、`:180`–`:203`） | H：`key_properties`（本实体的列；在实体目标之内建行，不是宿主建行） | 无 | 由键匹配，H | 只核对实体名；没核对 `fields` 与键列 | **越出**：同第 2 行（D-13 (iv) 点名「按键 upsert」）。另一条绑定的列：**待定**（N4） |
| 4 | `ComputationContext::delete_owned_entity`（TR-154），`:690` | 是 | 同上 | 整行删除。存储层另改的对象（reliance 级联、连接删除、引用方内联外键置空、本行外键列上存放的连接）是生命周期后果，由 schema 决定（D-04「所写对象与写集」） | 无 | 无 | H：`match_exp` | 核对了实体名 | 无（生命周期后果不经规则） |
| 5 | `ComputationContext::create_owned_relation`（TR-155），`:711` | 是 | H 给出，`require_relation_owner`（`:469`–`:481`）要求等于属主 `Relation(name)` | H：`properties`。内联外键布局下不接受任何属性，只改宿主行的外键列，即本关系的存放（`er_storage.mbt:4245`–`:4271`）；连接表布局下只接受本关系的列，拒绝 `id`、`source_id`、`target_id` 与鉴别列（`:4272`–`:4300`）。另加状态机初值（K） | 无 | 无 | H：两个端点 | 核对了关系名；列由存储层限在本关系之内 | 无 |
| 6 | `ComputationContext::update_owned_relation_by_id`（TR-156），`:735` | 是 | 同第 5 行 | H：`patch`，存储层 `validate_relation_property_map` 只接受本关系的属性，拒绝 `id`、`source_id`、`target_id`、鉴别列（`src/storage/relation_writes.mbt:24`–`:69`、`:764`–`:770`） | 无 | 无 | H：`link_id` | 核对了关系名；列由存储层限在本关系之内 | 无 |
| 7 | `ComputationContext::delete_owned_relation`（TR-157），`:758` | 是 | 同第 5 行 | 删连接，按端点对删除，可能多条（首批第 4 行同一函数） | 无 | 无 | H：两个端点 | 核对了关系名 | 无 |
| 8 | `ComputationContext::update_owned_property`（TR-159），`:826` | 是 | H：`record_name` | H：`property`。守卫 `require_property_owner`（`:499`–`:517`）要求 `(record_name, property)` 等于属主 `Property`，或属于属主 `Properties` 的列 | 无 | 无 | H：`record_id` | 核对了记录与列 | 无 |
| 9 | `ComputationContext::atomic_delta_owned`（TR-160），`:865` | 是 | H：`entity_name` | H：`deltas` 的每个键经 `require_patch_properties_owned`（`:520`–`:534`）核对，空补丁被拒；存储层只写这些列（`src/storage/concurrency_primitives.mbt:1645` 起） | 无 | 无 | H：`record_id` | 核对了记录与每一列 | 无 |
| 10 | `ComputationContext::compare_and_set_owned`（TR-161），`:890` | 是 | 同第 9 行 | H：`patch` 各键同第 9 行。`expected_state`、`expected_version`、`expected_fence` 的列只进 `WHERE` 比较，不写（`concurrency_primitives.mbt:175`–`:192`、`:204`–`:206`，`build_cas_match_exp` 在 `:49`） | 无 | 无 | H：`record_id` | 核对了记录与补丁各列；比较用的列未核对，但不写 | 无 |
| 11 | `ComputationContext::compare_and_set_relation_owned`（TR-162），`:921` | 是 | H：`relation_name`，经属性属主核对 | 同第 10 行，对象是连接表行 | 无 | 无 | H：`link_id` | 同第 10 行 | 无 |
| 12 | `ComputationContext::lock_internal_state`（TR-146），`:541` | 是（计算的内部状态） | 无 | `_RealDictionary_` 中键为 `key` 的一行：不存在时以 `ON CONFLICT DO NOTHING` 插入占位行，再加行锁（`src/storage/global_state.mbt:277`） | 无 | **H**：`key` 只校验前缀 `__axiom_`（`require_internal_state_key`，`:444`–`:451`），不对照属主。没有属主的上下文也能调用，例如第一阶段钩子。内建调用方的键由 handle 自带的 id 字段与行号拼成，如 `avg_state_key(self.handle_id, host_id)`（`src/computations/average.mbt:305`、`agg_common.mbt:785`–`:793`、`bool_agg.mbt:101`） | 无 | 只核对前缀 | **越出**（种类是内部状态）：键由 H 选定，不由钉住的绑定求出。按 D-19「内部状态键、定时器与围栏」，**加闸**（第 (6) 步） |
| 13 | `ComputationContext::atomic_compare_and_set_internal_state`（TR-148），`:568` | 是 | 无 | 同第 12 行：比较后写值，可带默认值插入（`src/storage/atomic.mbt:743`） | 无 | **H**：同第 12 行。内建调用方是 `scoped_sequence.mbt:2150`，键 `seq_counter_key(spec.name, scope)` = `__axiom_seq__:<序列名>:<作用域>`（`:1816`–`:1818`）；序列规格由 handle 持有，`ScopedSequenceHandle::new` 是公开的（TR-070 一行，属 (2b)） | 无 | 只核对前缀 | **越出**，同第 12 行：**加闸** |
| 14 | `ComputationContext::atomic_increment_internal_state`（TR-149），`:590` | 是 | 无 | 同第 12 行：原子加（`atomic.mbt:709`） | 无 | **H**：同第 13 行（`scoped_sequence.mbt:2163`） | 无 | 只核对前缀 | **越出**，同第 12 行：**加闸** |
| 15 | `ComputationContext::advance_external_process_fence`（TR-163），`:951` | 否（不替计算写入）：只在 `allow_external_process_fence` 为真的上下文里可用，即第一阶段钩子（`:958`–`:963`）；计算的上下文经 `with_owner_scope` 置为假（`:217`） | K：所选外部过程声明的 `host_entity`（`:964`–`:984`），由 H 给的 `process_name` 选中，须是 schema 里声明过的过程名 | K：同一声明的 `attempt_fence_property` 一列；值 `next_fence` 由 H 给出，不检查单调 | 无 | 无 | H：`record_id` | 核对了过程名已声明；没核对调用方是不是外部过程引擎，也没核对围栏值单调 | 对象（实体、列）由 H 用 `process_name` 在声明过的过程中选定，不由钉住的绑定求出：上下文不带任何绑定，任何注册的钩子都能选任何声明过的过程。内建调用方是 `ExternalProcessEngine` 的第一阶段钩子（`src/async_computations/external_process.mbt:1213`–`:1225`，`next_fence` = 当前值 + 1）。按 D-19 那一栏，**加闸**（第 (6) 步）。所达对象限于各过程声明的围栏列 |
| 16 | `ensure_entity_row_by_key_in_tx`（私有，非人口行），`src/runtime/row_insert.mbt:155` | 是：非测试代码里唯一的调用方是 `ensure_group_host_by_key`（`protocol.mbt:802`） | H：`entity_name`，本函数不核对 | H：`fields`，另加时钟默认值与状态机初值（K）；存储层 `ensure_record_by_key_in_tx` 只要求是本实体的列（首批第 1 行），所以内联外键列可写 | H：`key_properties` | 无 | 按键匹配 | 本函数不核对；调用方只核对属主是该实体上的某个 `Property` | **越出**：与首批第 1 行（TR-158）相同（E1、E4、N1），落点在本函数调用的存储写。它只经 TR-158 到达，处置随 TR-158（D-11 (iv)） |
| 17 | `apply_computation_output`（私有，非人口行），`src/runtime/scheduler.mbt:1513` | 是（调度器应用 handle 的输出） | T：`handle.target()`（`:1522`） | `Value`：`Global` 写目标键（`:1576`–`:1615`）；`Property` 写目标属性（`:1617`–`:1680`），属性为 `_isDeleted_` 且为真时删行（`:1620`–`:1622`，D-13 (i) 有声明）；单列 `Properties` 转首批第 3 行。`RecordPatch` 转首批第 3 行（`:1542`–`:1567`）。`Entity`、`Relation` 目标的 `Value` 不写。`Mutations` 只把事件并入传播（`:1534`–`:1541`），本处不写；`AsyncScheduled` 交给钩子（`:1526`–`:1533`），写在钩子一侧 | 无 | T | `host_id` 由调度器给出，取自 handle 的 `resolve_target_ids`（首批第 3 行的「行」） | 本函数不核对补丁；`Value` 一路只写目标 | 本函数自己的写：无。经它到达的 F-16 记在首批第 3、4 行。`Mutations` 的事件与 `AsyncScheduled` / `on_sync_output_produced` 引起的任务表写，用的是 `handle.id()` 与 `target()`，属第 (2b) 步（R-10、TR-008、TR-009），本行不判 |
| 18 | `mark_task_status_in_tx`（私有，非人口行），`src/async_computations/engine.mbt:586` | **否**：异步引擎自己的簿记 | 异步任务表，表名 `entry.task_table_name`，由引擎登记的异步定义求出（`engine.mbt:45`，`resolve_task_table_name(def.target, def.config)`）；登记项由 `handle_async_return` 的调用方按 `computation_id` 选中 | `status` 一列，值由内核给出（`Skipped` / `Applied`，K） | 无 | 无 | `task_id`，由 `handle_async_return` 的调用方给出 | — | 不是替计算写入。所属人口行：TR-013 `AsyncComputationEngine::handle_async_return`。四个调用点 `:727`、`:761`、`:805`、`:858` 都在该函数内。本提交上异步定义的目标与表名是定义自选的（D-12 在第 (4) 步钉住）。排除表的输入 |
| 19 | `ComputationContext::schedule_timer`（TR-145），`:306` | 是（计算的定时器） | 写在钩子一侧：`ScheduledTriggerEngine::on_schedule_timer`（`src/async_computations/scheduled_trigger.mbt:1006`–`:1034`）写 `_ScheduledTrigger_`；应用注册的钩子收到同一请求 | `_ScheduledTrigger_` 一行的全部列。`cancel` 为假时按 `trigger_key` upsert（`:376` 起，`ON CONFLICT (trigger_key) DO UPDATE` 覆盖种类、规格名、宿主、记录、围栏、到期时间与载荷）；为真时把该键的 `pending` 行置为 `cancelled`（`:524`–`:563`），不看种类 | 无 | **H**：`trigger_key`、`record_name`、`record_id`、`due_at_ms`、`generation_fence`、`payload_json`、`cancel` 全部来自请求（`protocol.mbt:85`–`:114`）。规格名取载荷里的 `computation_id` 或 `spec_name`，没有时取 `trigger_key`（`scheduled_trigger.mbt:924`–`:943`）。`schedule_timer` 与 `on_schedule_timer` 都不对照属主。内建调用方 `RealTime` 用 handle 自带的 `handle_id` 拼键（`realtime:<handle_id>:<host>`）、用自带的 `target_scope` 定记录名（`src/computations/real_time.mbt:229`–`:258`） | H：`record_id` | 不核对 | **越出**（种类是定时器）：对象（触发键、宿主、规格名）由 H 选定，不由钉住的绑定求出。按 D-19 那一栏，**加闸**（第 (6) 步）。读码所见，未运行：同一个键可以覆盖或取消声明式定时触发规格的行（键形如 `spec:<规格名>:<记录>`，`:220`–`:222`） |

## 3. TR-145、TR-146、TR-148、TR-149、TR-163 的「由谁选定」与加闸名单

| 人口行 | 写的对象 | 由谁选定 | 由钉住的绑定求出？ | 按 D-19 |
|---|---|---|---|---|
| TR-145 `schedule_timer` | `_ScheduledTrigger_` 行（钩子一侧） | H（请求的全部字段） | 否 | 加闸 |
| TR-146 `lock_internal_state` | `_RealDictionary_` 内部状态键（占位行与行锁） | H（键，只验前缀） | 否 | 加闸 |
| TR-148 `atomic_compare_and_set_internal_state` | 同上，比较后写值 | H | 否 | 加闸 |
| TR-149 `atomic_increment_internal_state` | 同上，原子加 | H | 否 | 加闸 |
| TR-163 `advance_external_process_fence` | 所选外部过程声明的宿主实体的围栏列 | H 选过程名与记录；实体与列由该过程声明求出 | 否：上下文不带绑定 | 加闸 |

加闸名单：五行全部。第 40 圈已加闸的 TR-147（`set_internal_state`）是同一类。

## 4. 回测与新越出

- 本批不含 E1、E3、E4、F-16 的落点（首批已报出）。第 16 行是 E1、E4 落点的下一层；第 17 行把 F-16 交给首批第 3 行。
- 本角色读出的越出：
  - 第 2、3 行的内联外键列，属 D-13 (iv) 已点名的 E3 一类，不是新种类；
  - 第 12–14、19 行与第 15 行，是 D-19「内部状态键、定时器与围栏」那一类。
- 本角色读码看到、设计没有点名的事实有两条。都未运行，是否算新越出、要不要探针，在读工作者材料之后再核对：
  - 第 19 行：定时器请求能覆盖或取消声明式定时触发规格的行；
  - 第 15 行：围栏值不检查单调，任何注册的钩子都能推进围栏。

## 5. 判断数

- 19 行。孪生按第 6 节的条件（请求部分的种类与「由谁选定」相同，只在符号名、`文件:行` 与命令给出的事实上不同）：
  - 第 12、13、14 行：全局键，H，只验前缀；
  - 第 9、10 行：实体与列都经属性属主核对，行 H。
- 第 11 行的对象是关系，与第 9、10 行种类不同，不并。
- 计 16 个判断：19 − 2 − 1。不超过 20 个判断、30 行。
