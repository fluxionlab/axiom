# 第 40 圈 B 路验收者的独立表（读提案与工作者材料之前）

M-04 第 (2a) 步首批：6 个写声明的事实表，加 D-19 P1 试跑。本文件只依据判据与源码写成，单独提交之后才打开工作者的材料。

## 0. 读入步骤所用的提交号（契约 1 C 类「验收者的读入步骤」）

1. **取提交号**（只用 `--format=%h` 的命令）：
   - 提案提交 `P` = `77fb308`；`git diff --name-only P^ P` 恰为本路 `proposal.md` 与 `retro-entry.md`。
   - 起点 `Q` = `8fa5caf`（派发提交，本步之前最后一次改验收记录的提交）。
   - 步提交（限定本路证据目录）：`25f63cc`、`7e0baf0`、`6bf8fc6`。第一个步提交的父提交是 `8fa5caf`。
   - `8fa5caf..77fb308` 改动的文件全部在 `evidence/cycle-40/lane-b/` 之内；`src/`、`README.mbt.md` 在 `8fa5caf`、`6bf8fc6`、`77fb308` 三处相同。
2. **判据**：验收记录（`8fa5caf`）第 38 圈 B 路一节的「下一步要达成的结果」与预期；设计第 3 节 D-04、D-11、D-13、D-19，契约 1 C 类，第 6 节 M-02 一段「M-04 第 (2a) 步」与复评 c23、c36 的补充，「预登记的分支」B1。
3. **事实**：源码读 `P^` = `6bf8fc6` 的 `src/`（在本角色暂存目录的干净克隆里，以 `git worktree` 检出）。人口编号取自本角色在 `6bf8fc6` 上派生的无归类视图 `view.md`，未打开 `population.md`。
4. 本文件提交之前没有打开：本路的 `proposal.md`、`retro-entry.md`、`facts.md`、`p1/`、`probes/`、`out/`、`chain/`、`run-chain.sh`。

**如实记录的偏离。** 开始时为了定位，运行过一次 `git log --oneline -5` 并列出过本路证据目录的文件名。看到的只有四个提交标题（步编号、「行见 `evidence/cycle-40/lane-b/`」、「chain copy with the card-1 fix and its runner」、提案提交的标题）与文件名。其中没有人口编号，也没有任何一行的对象、由谁选定或越出的内容。

## 1. P1 的两张输入表（预期第 1 条）

本角色在 `6bf8fc6` 上用第 38 圈 B 路已接受的 `chain/chain.sh` 重新派生（运行在干净克隆的 worktree 里，不受第 38 圈卡片 1 影响），链的 162 段跑完，链自身各层退出码 0。门禁结果见 `01-stale-at-Pparent.txt` 与 `01-stale-chain-run.txt`：

| 表 | `sink-encl --at 0` | `all-edges2 --at 0` | `all-edges2 --at 2` |
|---|---|---|---|
| 第 38 圈 B 路的表（派生于 `7e20c0a`） | 140/140，退出码 0 | 205/205，退出码 0 | 232/232，退出码 0 |
| 本角色在 `6bf8fc6` 上的表 | 140/140，退出码 0 | 210/210，退出码 0 | 239/239，退出码 0 |
| 存档 `evidence/cycle-6/derive/` | 退出码 1 | 退出码 1 | 退出码 1 |

- 第 38 圈的表在本批提交上**不过期**，但**不完整**：A 路第 39 圈合入的 `src/runtime/test_writer.mbt` 是新的非测试文件，带来 7 条新边（`Controller::create_fact` 等七个直写方法 → `TestWriter` 的同名方法），旧表没有它们（`02-c38-vs-acceptor-tables.txt`）。`sink-encl.tsv` 两边相同。
- `stale_check.py` 只核对已记录的行，看不出漏了新增的边。对本批的 P1 没有影响：这 7 条边都从直写方法向上指向 `TestWriter`，不在计算入口之下。
- 所以预期第 1 条按两种读法都命中：旧表门禁退出码 0；在本批提交上重新派生的表门禁也是 0。

## 2. 独立事实表

**共同事实（6 行都适用）。** 本提交上计算上下文的属主来自 handle 自报的 `target()`，未钉住：调度器 `scheduler.mbt:1736`、`:1985`、`:2106` 的 `with_owner_scope(Some(target))`；迁移 `recompute_executor.mbt:3692`–`:3695` 与 `keyset_batch.mbt:793`–`:796` 取 `h.target()`，再以 `active_owner=Some(target)` 构造上下文（`recompute_executor.mbt:4276`–`:4282`）。D-11 (ii) 的钉住在 M-04 第 (3) 步。下表的「对照钉住的绑定」按设计的口径，把属主当作已钉住、等于绑定声明的目标来比对；属主本身可被 handle 自选这一条是 F-10 的已知缺陷，不重复列为各行的越出。

下表的「由谁选定」：H = handle 或调用方（经参数或输出）；K = 内核从别处取得（schema 声明、内核遍历）；T = 来自属主目标（因此等于目标）。

| # | 声明（人口行） | 是否替计算写入 | 实体或关系 | 列（含内联外键与 `_isDeleted_`） | 宿主建行的键列 | 全局键 | 越出（对照钉住的绑定） | P1 |
|---|---|---|---|---|---|---|---|---|
| 1 | `ComputationContext::ensure_group_host_by_key`（TR-158），`src/runtime/protocol.mbt:784` | 是（上下文写方法；内建调用方 `src/computations/agg_common.mbt:2271`、`:2330`；应用 handle 经公开方法） | H：`host_entity`；守卫 `:790`–`:800` 只要求属主是 `Property(entity=host_entity, ..)`，不比对属性；`Properties` 属主被拒 | H：`fields` 的键不受限，只须是该实体的列（`row_insert.mbt:155`–`:175` → `src/storage/concurrency_primitives.mbt:1249`–`:1267`），可含内联外键列（其行存放的连接随之建立）、`_isDeleted_`、`id`；K：内核另加时钟默认值与状态机初值（`row_insert.mbt:180`–`:203`，由 schema 决定） | H：`key_properties` 只要求非空且是列（`concurrency_primitives.mbt:1217`–`:1222`、`:1268`–`:1272`） | 无 | **越出。** 属主目标是单个属性，在宿主实体里建一行（新记录、键列的选择、非键列的取值、`fields` 里内联外键列带出的连接）都不在其内；只有 schema 绑定声明了 `auto_create_host` 且键列等于其 `KeyEquiJoin` 宿主列时才有依据（D-11 (iv)），本声明不对照 schema 绑定。内建调用方传入的实体、键列、列名取自 handle 自带的 `AggRelationBinding::KeyEquiJoin`（`agg_common.mbt:2227`–`:2233`、`:2253`–`:2275`、`:2308`–`:2332`），是否建行也由它自带的 `auto_create_host` 决定。E1、E4 都落在这里 | REPORT |
| 2 | `ComputationContext::create_owned_entity`（TR-151），`src/runtime/protocol.mbt:623` | 是（内建 `src/computations/transform.mbt` 3 处、异步结果 `src/async_computations/handle.mbt` 1 处、应用 handle） | H：`entity_name`；守卫 `require_entity_owner`（`:629`，`:454`–`:466`）要求等于属主 `Entity(name)`，即等于目标 | H：`fields` 的键不受限：本实体的任意列，含内联外键列——建行即建出外键放在本实体上的关系的连接（`src/storage/er_storage.mbt:805`–`:807`；列登记于 `src/storage/table_map.mbt:2483`–`:2484`）；`_isDeleted_`、`id` 是本实体的列；K：时钟默认值与状态机初值 | 无 | 无 | **越出。** 内联外键列写的是另一种目标（关系）的连接，被写的关系可以没有绑定，也可以是另一条计算的声明目标；本实体的其余列在 `Entity` 目标之内。这是 E3 | GUARDED（停止点，不报） |
| 3 | `apply_record_patch_in_tx`（私有，非人口行；调用方 `apply_computation_output`，`src/runtime/scheduler.mbt:1548`–`:1560`、`:1685`） | 是（调度器应用 handle 的 `RecordPatch` 输出，及单属性 `Properties` 目标的 `Value`） | T：`record_name` 取 `handle.target()` 的记录（`:1522`）；行 `host_id` 由 handle 的 `resolve_target_ids` 给出（`:1304`–`:1323`），在目标记录之内 | H：补丁的键；`:1414`–`:1425` 要求属于 `allowed_properties`（目标属性），**`_isDeleted_` 豁免**（`:1415`）；其值为真时转去 `hard_delete_host_in_tx` 删除整行（`:1426`–`:1430`）；为假且未声明时被丢弃，不写（`:1449`–`:1452`、`:1485`–`:1488`）。内联外键列只能经目标属性写入 | 无 | 无 | **越出**：`_isDeleted_` 不在目标属性里时，经豁免删除宿主整行。这是 F-16 | REPORT |
| 4 | `hard_delete_host_in_tx`（私有，非人口行），`src/runtime/scheduler.mbt:1336` | 是（调用方：第 3 行 `:1428`；`Value` 输出、`Property` 目标的属性就是 `_isDeleted_` 时 `:1620`–`:1622`） | H/T：`record_name` 与 `rid` 由调用方给出，函数内不核对 | 整行：实体走 `delete_in_tx`（`:1384`–`:1392`），删除该行存放的全部对象（记录与外键在本实体上的连接）并带出附录 F 的生命周期后果；关系走 `delete_relation_in_tx(source, target)`（`:1359`–`:1366`），按端点对删除（`er_storage.mbt:4549`–`:4596`，对称关系两个方向） | 无 | 无 | **越出**：经第 3 行的豁免到达时（目标未声明 `_isDeleted_`），删除宿主行不在目标之内，这是 F-16 的落点。经 `Value` 分支到达时目标属性就是 `_isDeleted_`，有声明（D-13 (i)） | REPORT |
| 5 | `ComputationContext::set_internal_state`（TR-147），`src/runtime/protocol.mbt:554` | 是（计算的内部状态；本提交上签名已带 `@kernel.Cap`，唯一的非测试调用方是 `src/computations/agg_common.mbt:2927`，被各聚合的状态写函数调用） | 无（写 `_RealDictionary_`） | 写 `_RealDictionary_` 中键为 `key` 的一行（`set_global_value_in_tx`，`src/storage/global_state.mbt:344`） | 无 | H：`key` 由调用方给出，只校验前缀 `__axiom_`（`:444`–`:451`、`:560`）；内建调用方的键由 handle 自带的 id 与行号拼成，如 `__axiom_agg_item__:<handle_id>:<host_id>:<link_id>`（`agg_common.mbt:3134`–`:3139`），不由钉住的绑定求出，内核也不核对 | **越出**（种类是内部状态，不是基础事实）：所写的键不是绑定目标，也不由钉住的绑定求出，同前缀下可以写到别的计算的内部状态。按 D-19「内部状态键、定时器与围栏」一条，「由谁选定」一栏为 H，归加闸；本提交上已加闸（D-04 的列举） | REPORT |
| 6 | `apply_migration_computation_output_in_tx`（私有，非人口行），`src/migration/recompute_executor.mbt:2784` | 是（迁移应用计算 `compute_full` 的输出；调用方 `recompute_executor.mbt:4291`、`:4342`，`keyset_batch.mbt:1600`、`:1702`） | T：记录与全局键来自参数 `target`（即 `h.target()`，无 handle 时由清单求出）；行由迁移遍历给出（K，`recompute_executor.mbt:4322`–`:4352`） | `RecordPatch`（`:2858`–`:2889`）：H，补丁的键**完全不核对**——没有 `scheduler.mbt:1414`–`:1425` 那样的允许集，目标记录的任意列都写，含内联外键列（别的关系的连接）与 `_isDeleted_`（这里按普通列写入，不删行）；`Value`（`:2890`–`:2893` → `:2626`–`:2781`）：T，`Global` 写目标键，`Property` 写目标属性，目标属性是 `_isDeleted_` 且为真时删行（`:2674`–`:2725`，有声明），`Properties`、`Entity`、`Relation` 不写（`:2777`–`:2779`）；`Skip` 且 `skip_as_null`（`:2796`–`:2842`）：T，目标属性置空；`Mutations`（`:2854`–`:2857`）只追加事件，本处不写（R-10） | 无 | T | **越出（新）**：迁移路径应用 `RecordPatch` 时，补丁里目标属性之外的列照写，含内联外键列与 `_isDeleted_`。运行期的同一输出会被 `apply_record_patch_in_tx` 拒绝。它不在 E1、E3、E4、F-16 之内。本角色只读码，未运行探针 | REPORT |

## 3. 回测（预期第 2 条的判据）

E1、E3、E4、F-16 在首批 6 个声明上的落点：

- E1、E4 → 第 1 行；
- E3 → 第 2 行；
- F-16 → 第 3 行（豁免）与第 4 行（删除的落点）。

四项全部落在首批之内。第 6 行是本角色读出的新越出，按判据须有一条在本批提交上执行过的探针。

## 4. D-19 P1 试跑（预期第 3 条）

- 命令：第 38 圈 `chain.sh` 末段的 `p1.py <表> all` 加 5 个属主检查，用本角色在 `6bf8fc6` 上派生的表；完整输出 `03-p1-output-full.txt`，6 个声明的摘录 `03-p1-six.txt`。去掉行号后与第 22 圈的 `p1-output.txt` 逐行相同。
- 排除表：6 个声明都是替计算写入（第 2 节第 3 栏），排除表为空。
- 并集组里，6 个声明的结果：`create_owned_entity` 为 GUARDED（停止点）；其余 5 个为 REPORT。
- **比较。** P1 报出的集合是 {1, 3, 4, 5, 6}；事实表标出越出的集合是 {1, 2, 3, 4, 5, 6}。**不相等**，差的是第 2 行。
  - 原因：E3 在停止点 `create_owned_entity` 里面。守卫存在，只核对实体名，不看 `fields` 里的内联外键列，P1 遇到守卫即停，看不到它。这与设计 D-19「回测」一段对 E3 的说明相同，这一类由 P2 的「列」一种请求覆盖。
  - 对第 (3)–(6) 步的设计输入：停止点内部只核对了部分请求（这里是实体名而不是列），这一类是 P1 的结构性盲区；P2 对「列」的红测试须覆盖每个停止点的列。
- 第 6 行在 P1 里是 REPORT，原因只是它不调用任何属主检查；P1 不区分「完全不核对补丁的键」与其它写法，第 6 行的新越出是读码得到的，P1 没有单独指出它。

## 5. 判断数与 B1

- 6 行，没有孪生行，计 6 个判断（第 6 节「判断单位」：一个写声明一行，计 1 个判断）。
- B1：(2a) 剩余行 = P1 写声明清单 44 个（停止点 12 + 报出 32，`03-p1-output-full.txt` 并集组）− 6 + 不在清单里的 TR-145（`schedule_timer`，经 trait 派发，不是调用边上的节点）= 39；⌈(39 × 6 ÷ 6) ÷ 20⌉ = 2 步，行数上限 30 也要求 2 步。(2b) 14 行（TR-007–TR-014、OV-003、OV-010、OV-017、TR-070–TR-072），同一写法、同一算式，⌈14 ÷ 20⌉ = 1 步。剩余合计 3 步，第 7 节的估算是 (2a) 余 2、(2b) 2，共 4 步。

## 6. 记录（不作为本批的越出）

- 第 4 行的关系分支按端点对删除，而不是按 `rid`。连接表若允许同一对端点有多条连接，删除会多删别的连接。本角色没有核实连接表是否带唯一约束，也没有运行，只作记录。
