# 只读调查：M-04 第 (6) 步派发前的三处事实

- 时间：2026-12-22，第 44–46 圈期间。起因：账本 N-62 (6)、N-63 (2)。
- 执行者：只读调查子 agent（Claude Opus 5.5 high），不改仓库；报告由它在回复里交回，主 agent 存入本文件，探针与输出取自它的暂存目录（`.mbt` 探针加了 `.txt` 后缀；19 MB 的全量插桩输出只存摘要 `q1-full-native-rsm-target-instrumented.digest.txt`）。
- 代码基线：任务分支 `3ab3a2a` 的干净克隆；问题二另在 A 路未合并的 `04e0447` 上重跑。SQLite 与 PostgreSQL（隔离容器 `127.0.0.1:55439`）各跑一次；只跑了 native。

三个问题的结论：

1. **问题一。** 迁移的 11 个写声明都不调用五个属主检查，调度器自己应用输出的三个函数也不调用。在现有测试里找不到一处合法的迁移写会被「等于钉住目标」的规则拒掉。但同一条 RSM 绑定，运行期按字面目标写，迁移按状态属性写，两边的允许集已经不同。
2. **问题二。** `state_property = _isDeleted_` 时，迁移会硬删宿主行。即使 `_isDeleted_` 不在绑定的字面目标里也删，而运行期在这种声明下连状态列都写不了。A 路 `321fac5` 之后行为不变。
3. **问题三。** 内部状态键确实会互相串。按前缀清缓存会删掉别的计算的状态；更严重的是，应用的计算经自己的上下文能直接改写另一个计算的状态，得出错值。

## 一、迁移重算的写是否调用同一处授权规则

**结论。** 迁移手里已经有带属主的上下文，计算自己经上下文的写会停在五个检查上；不经检查的是迁移自己的直写。这些直写用 `controller.storage(@kernel.Cap::mint())` 加事务直接写，五个检查又是 `runtime` 包的私有方法，迁移包现在调不到。D-19 P1 的入口明文包括迁移，「停在规则上」以外现行文字没有第二种停止点。

### (a) 迁移的写声明

目标 `target` 的来源有两条：

- **有 handle 时**：取 `Controller::resolved_handles()` 给出的钉住 handle 的 `target()`，id 取它的 `id()`（`recompute_executor.mbt:3059`、`:3066`–`:3076`、`:3692`–`:3699`；`keyset_batch.mbt:793`–`:800`）。
- **没有 handle 时**：取新清单的目标 `computation_target_from_manifest`（`:1586`）。新清单由当前 schema 生成（`:3085`–`:3087`，`migrate.mbt:453`），id 取 `default_handle_id_for_target`。

各行代表的是被重建的那条绑定。

| # | 声明 | 写什么 | 写到的目标怎样确定 |
|---|---|---|---|
| 1 | `apply_migration_computation_output_in_tx`（`recompute_executor.mbt:2784`） | 应用 handle 的输出。`RecordPatch` 的全部键写进宿主行，**不核对是否在目标内（N2）** | 记录按钉住的 `target`；列由 handle 选 |
| 2 | `write_migration_scalar_value_in_tx`（`:2626`） | Global 键，或 Property 列；列是 `_isDeleted_` 且值为真时删行（`:2674`–`:2720`），这是迁移自己的一套硬删除 | 由参数给出。13 个调用点里 12 个传 `target`；`state_machine_migration.mbt:478` 传 `Property(宿主, rsm_spec.state_property)`，它由状态机规格求出（`:440`），不是钉住的目标 |
| 3 | `apply_event_rebuild_properties_row_in_tx`（`:3407`） | `Properties` 目标的一行，有自己的键检查（`:3450`–`:3470`） | `target` |
| 4 | `run_migration_recomputations_in_tx`（`:3595`） | 删 `Entity` 或 `Relation` 目标的全部行（`:4221`、`:4257`） | `target`；删不删由批准的差异决定 |
| 5 | `seed_scoped_sequences_in_tx`（`:4797`） | 键 `__axiom_seq__:<序列名>:<scope>`（`:4998`） | 规格名取自 schema |
| 6 | `clear_computation_internal_cache_in_tx`（`:1745`） | 按 `__axiom_*__:<id>:` 前缀删除（`:1754`–`:1764`、`:1780`） | handle 的 `id()` |
| 7 | `try_recompute_lookup_set_sql_in_tx`（`set_backfill.mbt:1760`） | 投影列，等于目标属性（编译期强制） | `target` |
| 8 | `try_recompute_abelian_agg_set_sql_in_tx`（`:2004`） | 目标列；另有 `__axiom_bool__:<id>:` 的前缀删除与写入（`:2565`、`:2694`、`:2697`） | `target` 加 handle 的 id |
| 9 | `try_recompute_extremum_set_sql_in_tx`（`:2719`） | 目标列 | `target` |
| 10 | `apply_rsm_state_graph_mapping_in_tx`（`state_machine_migration.mbt:420`） | 宿主的状态列：经第 2 行写，或直接改列（`:487`–`:511`） | 宿主取自 `target`，**列取自规格** |
| 11 | `write_persisted_sm_state_in_tx`（`:44`） | `__axiom_sm__:<id>:<宿主>` | handle 的 id |

### (b) 调度器一路现在的检查，与设计要的形状

**五个检查**都在 `src/runtime/protocol.mbt`，都是私有方法，比对的是私有字段 `active_owner`：`require_entity_owner`（`:456`）、`require_relation_owner`（`:471`）、`require_global_owner`（`:486`）、`require_property_owner`（`:501`）、`require_patch_properties_owned`（`:522`）。`active_owner` 由 `with_owner_scope`（`:207`）设为 `handle.target()`（`scheduler.mbt:1736`、`:1985`、`:2106`）。调用它们的是 12 个 `*_owned_*` 写方法，即 P1 的 12 个停止点。

**调度器应用输出不经这五个检查**：`apply_computation_output`（`scheduler.mbt:1513`）与 `apply_record_patch_in_tx`（`:1399`）各有一份内联检查（`:1414`–`:1425`）；它们与 `hard_delete_host_in_tx`（`:1336`）在 P1 里都是「报出」。所以第 (6) 步的规则在运行期一侧也要覆盖这三处，不只是迁移。

**内部状态键**只查 `__axiom_` 前缀（`protocol.mbt:446`）。

**设计要求的形状**（D-19，只规定性质，不规定实现）：允许集由钉住的、取自已编译 schema 的那条绑定求出，求法只在一个声明里；整体属主可写的列要去掉 `is_derived_field` 为真的列（`schema.mbt:726`）；每个替计算写入的写汇点调用之前都要经过这条规则，判不过就失败关闭；P1 遇到调用规则的声明即停，排除表只收「不是替计算写入」的声明。

### (c) 迁移为什么不经它，改成经它要动多少

迁移已经造了带属主的上下文（`recompute_executor.mbt:4276`、`keyset_batch.mbt:1589`、`:1686`），所以 handle 经上下文的写在迁移组里有 9 个停止点。不经检查的只是上表这些直写。要让迁移也调用同一处规则，需要先在 `runtime` 或 `core` 开一个带能力参数的公开入口。

规模分三个数：声明 11 个；这些声明的调用点 42 处（其中 `write_migration_scalar_value_in_tx` 13 处，`try_recompute_abelian_agg_set_sql_in_tx` 6 处；三个集合 SQL 函数共用一个分派函数 `try_recompute_computation_set_sql_in_tx`，它有 2 个调用点）；声明体内的写汇点调用约 24 处，不算取存储句柄的那些行。

**按「等于钉住目标」的规则会不会拒掉合法的迁移写：**

- 现有测试里没有。给迁移包 65 个测试和根包 5 个用到迁移的测试文件加了插桩：15 次 RSM 重映射，状态列全在目标内；补丁键越出目标 0 次，正对照 N2 命中 2 次；没有 handle 的重建 0 次，id 与绑定不同 0 次（这两项没有正对照）。
- 全量 857 个测试里，字面目标不含状态属性的 RSM 绑定为 0 个，正对照 14 次。
- 编译接受、规则会拒的情形只有一种：RSM 的状态属性不在字面目标里。编译只要求字面目标是拥有集合的子集（`compile.mbt:1279`–`:1296`）。这种声明下运行期写不了状态列，迁移却写它，见问题二。它算不算「合法」要由设计定。

### (d) 另一种做法：承认「按钉住的目标写」为停止点

**钉住目标这份数据**两路来源相同，都是 `resolve_schema_handles` 加上 `reported_target_is_declared`（`protocol.mbt:1384`）的校验。但迁移会重新调用一次 `resolved_handles()`，工厂因此再运行一次：目标会再校验，id 不校验（`:1364`）。

**由目标推出允许集的逻辑没有共用的函数**，现在至少分散在这些地方：五个检查（允许集等于目标本身）；调度器的内联检查；迁移 11 个声明各自写死的分支；RSM（运行期允许集 = 字面目标，`record_state_machine.mbt:159`；迁移 = 字面目标加状态属性；D-11 的校验 = 字面目标加 `all_owned_properties`）；编译期的属主表（`compile.mbt:1996`），以及 `is_derived_field`。

两种口径只在 Global 键和 Property/Properties 列上相等；在 RSM 的拥有集合、整体属主的派生列排除、硬删除、内部状态键上都不同。所以要让另一种停止点给出相同的允许集，得逐个读这 11 个声明体来证明，这正是 D-19 否掉的做法；另外还要先修掉 RSM 那处分歧和 N2。

### 对选择是决定性的事实

1. D-19 P1 的入口明文包括迁移，停止规则只有「调用规则」一种。另立停止点要改设计文字。
2. 调度器自己应用输出的三个函数同样不经五个检查，单一规则必须能从 `runtime` 与 `migration` 两个包调用。
3. 同一条 RSM 绑定，运行期与迁移的允许集不同，已实测（问题二）。
4. N2 是唯一已有运行证据的迁移越出：迁移接受、调度器拒绝。
5. 现有测试里，没有一处合法的迁移写会被「等于目标」的规则拒掉。

### 没有做到或没有证实的

「没有 handle」「id 与绑定不同」两项插桩的 0 没有正对照；只跑了 native；TR-086、TR-087 经「模拟后回滚」到达这些写的那条路径没有跑。

## 二、RecordStateMachine 以 `_isDeleted_` 为状态属性时的硬删除

**结论。** 这种声明编译接受，现有测试里 0 处这样写。运行期有两条写状态列的路，结果不一样；迁移在两种声明写法下都会硬删宿主行。

### (a) 实测：调度器一路与迁移一路分别做什么

**运行期，布尔列，状态值由回调给出（alive 为假，dead 为真）：**

- `_isDeleted_` 在字面目标里：初始状态由规则判为 dead 的新行，经 `compute_full` 交出补丁，由 `apply_record_patch_in_tx` 调 `hard_delete_host_in_tx` **删除**（插桩输出证实）；由事件转移到 dead 的行走比较交换写列，**行保留**，`_isDeleted_` 变为真（SQLite 读出 `Int(1)`，PostgreSQL 读出 `Bool(true)`）。
- `_isDeleted_` 只在拥有集合里：初始状态不写（列为 `Null`）；转移报 `attempted to write unowned property '_isDeleted_'`。
- 字符串列：回调返回真值时报 `property '_isDeleted_' expects Text, got true`，不会删。

**迁移（StateOnly 决定，映射 zombie → dead，dead 的值由 `handlers.state_values` 返回真）：**

- 字符串列：zombie 的两行**都被硬删**。字面目标含不含 `_isDeleted_` 都删，单事务、按键分批两种执行方式、两库都一样；删除发生在 `write_migration_scalar_value_in_tx`（插桩证实）。
- 布尔列：到不了这一支，因为重映射只匹配文本值（`state_machine_migration.mbt:459`）。

### (b) 声明的目标是什么，`_isDeleted_` 在哪

- 声明目标是 `Properties(S6Host, [_isDeleted_, version])` 或 `[version]`。
- `_isDeleted_` 总在 `all_owned_properties` 里，且排第一（`computation.mbt:1016`），`is_derived_field` 为真。
- D-13 (i) 的判据写的是「目标属性里列了 `_isDeleted_`」，按字面指字面目标。
- 还有两处与 D-13 (i) 的前提不合：D-13 (i) 说替计算硬删宿主行的函数「只有两个调用点」，迁移另有自己的硬删除（`recompute_executor.mbt:2674`），不在这个数里；迁移的破坏性审计只认单属性目标 `== _isDeleted_`（`diff_validation.mbt:276`、`:412`；`destructive_audit.mbt:104`、`:603`），所以 RSM 这一支删行时不要求批准删除范围。

### (c) 现有测试里的用法

- 状态属性取 `_isDeleted_` 的 RSM：**0 处**。检索口径：`state_property=` 共 212 行，`RecordStateMachineSpec::new(` 共 152 处，字面值与唯一一处变量写法（`non_wildcard_subscribers_test.mbt:194`）都不是它。
- 内建计算合法地以 `_isDeleted_` 为目标的：有，是单属性值输出，测试里 15 个不同的 `<X>._isDeleted_`。这就是「目标即声明」的那条路（`scheduler.mbt:1620`、`recompute_executor.mbt:2674`）。

### (d) 在 A 路 `04e0447` 上重跑

`321fac5` 是 `04e0447` 的祖先，A 路在迁移包里没有改这几个函数。同一份探针在 `04e0447` 上的输出与 `3ab3a2a` 逐行相同（带插桩与不带插桩两份都比过），行为没有变。原因：RSM 只在状态属性属于字面目标时才交补丁，`321fac5` 去掉的那条豁免本来就用不到。两个提交的比较以带插桩的两份为准；`q2-run-3ab3a2a.txt` 没有标题行，按行比较时第一行错位，那一行的差异是假的。

### 对选择是决定性的事实

只在拥有集合里时，迁移删行，而运行期连列都写不了；运行期内部两条路就不一致（初始状态硬删，转移只改列）；编译接受一种运行期转移必然报错的声明。

### 没有做到或没有证实的

关系作宿主的情形没有跑；键集分批之外的迁移入口（接管等）没有覆盖。

## 三、内部状态键以计算 id 为命名空间

**结论。** id 只查重名、不查前缀；钉住时也不把 handle 的 id 对照绑定。实测按前缀清缓存会删掉别的计算的状态（Average 的值能自愈）。应用的计算经不带能力参数的上下文方法能改写另一个计算的状态，得出错值。

### (a) 键的拼法、id 的来源

- **以计算 id 为命名空间的**：`__axiom_avg__`（`average.mbt:7`）、`__axiom_sum__`（`summation.mbt:7`）；`__axiom_bool__`、`__axiom_agg_item__`（`agg_common.mbt:2980`、`:3139`）；`__axiom_ext__`（`extremum.mbt:472`）、`__axiom_rt__`（`real_time.mbt:79`–`:89`）；`__axiom_kp_src__`、`__axiom_kp_key__`（`keyed_projection.mbt:119`、`:124`）；`__axiom_tf__`、`__axiom_tf_idx__`（`transform.mbt:51`、`:56`）；`__axiom_sm__`（`state_machine.mbt:44`；迁移 `state_machine_migration.mbt:6`）。
- **不以计算 id 为命名空间的**：`__axiom_seq__:<序列名>`（`scoped_sequence.mbt:1817`）、`__axiom_ep_settled__:<过程名>`（`scheduled_trigger.mbt:4222`）。
- **id 的来源**：内建 handle 用自己构造时收到的 id（`average.mbt:305`）。默认 id：Global、Entity、Relation 是 `global:` / `entity:` / `relation:` 加名字；Properties 是规范键 `properties:…`；**Property 是 `Rec.prop`，不含冒号**（`protocol.mbt:1657`–`:1700`）。账本 N-63 与第 45 圈事实表里「默认 id 一定含冒号」应更正。
- **D-11（`7186421`）之后 handle 自报的 id 仍可与绑定不同**：钉住时取的是 `handle.id()`，不与绑定比对（`protocol.mbt:1364`；异步一路 `:1602`、`:1616`）。N3 在 `3ab3a2a` 上重跑，键仍是 `__axiom_avg__:self_chosen:rec_1`。

### (b) 一个 id 是另一个的前缀加冒号

- `Schema::compile` **接受**显式 id `avg`、`avg:b`、`global`，与默认 id `global:dict_c` 同时存在（只查重名，`compile.mbt:2394`）。
- 迁移重建 `avg` 与 `global` 之后，`avg:b` 与 `global:dict_c` 的状态键**被删**，两库相同。
- 删掉之后 Average 退回全量重算，值是对的：再加一条记录后得 30、30、3、3，与预期相同。
- **只禁止显式 id 含冒号不够**：显式 id `global` 就清掉了默认 id `global:dict_c` 的状态。

### (c) 能不能经自己的上下文读写另一个计算的内部状态

- **能。** 根包测试里，一个应用的自定义计算用 `atomic_compare_and_set_internal_state` 改写 `decl_avg` 的状态，两库上 `dict_avg` 得 501、502、503，真值是 2、3、4。探针输出里那一行的「true average」标签写反了：标在错值旁边，真值是 2、3、4。
- **现在挡在哪**：只有 `__axiom_` 前缀检查（`protocol.mbt:446`）。`set_internal_state` 要 `@kernel.Cap`；`lock_internal_state`、`atomic_compare_and_set_internal_state`、`atomic_increment_internal_state` 不要（`pkg.generated.mbti:219`、`:221`、`:238`）。上下文里没有 handle 的 id 字段（`protocol.mbt:120`–`:134`），现在无从按命名空间检查。N3b 被挡，靠的只是重名检查（`scheduler.mbt:670`–`:675`），前缀不查。

### (d) 要按声明约束需要改的位置，与现有测试的影响

- **要改的位置**：编译期的 id 检查（`compile.mbt:2394`–`:2401`）；钉住 id（`protocol.mbt:1364`、`:1602`–`:1616`）；默认 id 的规则（`:1657`–`:1700`）；键的字面拼接 29 处，`seq` 除外 27 处，含迁移的前缀表（`recompute_executor.mbt:1754`–`:1780`、`set_backfill.mbt:2565`）；上下文的 4 个内部状态方法（`protocol.mbt:543`–`:592`），以及给上下文带上属主 id（`:207`）。
- **现有测试，静态口径**：`ComputationBinding::new` 中字面 id 438 处、427 个，含冒号 0，互为前缀 0，等于 `global` 一类词 0（`q3d-id-census.txt`）。
- **现有测试，运行期口径**：插桩源图后全量 857 个测试，759 张不同的源图、2500 个 id。含冒号的 643 个：默认式 617 个，另有 26 个来自 handle 或异步定义（如 `sync:…`、`prop:…`）。任一张源图内互为前缀 0（`q3d-sourcemap-ids-census.txt`）。

### 对选择是决定性的事实

默认 id 本身含冒号，所以只禁冒号不够；钉住不约束 id；不带能力参数的上下文方法造成的错值，与 id 怎么拼无关。D-19 关于内部状态键的那一段（TR-145–TR-149）已把这件事排进第 (6) 步。

### 没有做到或没有证实的

`__axiom_bool__` 的前缀删除与 `__axiom_sm__` 拼接的歧义没有跑；精确覆盖别的计算的键需要宿主 id 含冒号，调用方能不能自己给 id 没有查；状态被删后 Transform、KeyedProjection 一类会不会自愈没有查；序列名是否唯一没有查；问题三没有在 A 路的提交上跑。

## 本目录的文件

- 问题一：`q1-instrument.patch`、`q1-migration-pkg-instrumented.txt`、`q1-root-migration-users-instrumented.txt`、`q1-instrument-positive-control-N2.txt`、`q1-rsm-target-instrument.patch`、`q1-full-native-rsm-target-instrumented.digest.txt`、`q1-rsm-target-positive-control.txt`。
- 问题二：探针 `zz_step6_rsm_isdeleted_wbtest.mbt.txt`、`zz_step6_rsm_isdeleted_cells2_wbtest.mbt.txt`、`q2-trace.patch`；`3ab3a2a` 上的输出 `q2-run-3ab3a2a.txt`、`q2-run-3ab3a2a-traced.txt`、`q2-cells2-run-3ab3a2a.txt`；`04e0447` 上的输出 `q2-run-04e0447.txt`、`q2-run-04e0447-traced.txt`、`q2-cells2-run-04e0447.txt`。
- 问题三：探针 `zz_step6_idprefix_wbtest.mbt.txt`、`zz_step6_crossstate_test.mbt.txt`；输出 `q3b-run-3ab3a2a.txt`、`q3c-run-3ab3a2a.txt`、`n3-rerun-3ab3a2a.txt`；id 普查 `q3d-id-census.txt`、`q3d-sourcemap-ids-census.txt`、`q3d-sourcemap-ids-instrument.patch`。
