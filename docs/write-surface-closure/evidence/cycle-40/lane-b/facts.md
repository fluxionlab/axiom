# 第 40 圈 B 路：M-04 第 (2a) 步首批的事实表

本文件是 M-04 第 (2a) 步首批的事实表与 P1 试跑的比对，供验收者在步提交上读。

- **读的代码。** `src/` 与 `8fa5caf` 相同（`out/environment.txt` 末段，`git diff --quiet 8fa5caf 25f63cc -- src` 退出码 0；`p1/p1-run.txt`、`probes/probes-output-native.txt` 首行在各自运行的提交上再核一次）。下文 `文件:行` 都指这份 `src/`。
- **路径简写。** 不带路径的文件名指本目录 `docs/write-surface-closure/evidence/cycle-40/lane-b/` 下的文件。
- **探针。** 都是读码之后执行过的：
  - 源文件 `probes/probes.mbt.txt`，入口 `probes/run.sh`，输出 `probes/probes-output-native.txt`；
  - SQLite，`--target native`，放在仓库外的副本里跑，不改 `src/`。

## 1. 门禁与卡片 1

- **P1 的两张输入表在本提交上重新派生。** 派生由 `run-chain.sh` 调 `chain/chain.sh`，表在 `out/chain-step/tables/`。
- **`stale_check.py` 三次退出码都是 0。** 结果在 `out/chain-step/stale-check.txt`，在本仓库根目录以本提交重跑的结果在 `p1/p1-run.txt` 开头：
  - `--at 0 sink-encl.tsv`：140/140；
  - `--at 0 all-edges2.tsv`：210/210；
  - `--at 2 all-edges2.tsv`：239/239。
- **第 38 圈在 `7e20c0a` 上派生的旧表，在本提交上也是 0 过期**（`out/stale-prev.txt`）。
  - 原因：`7e20c0a` 以来 `src/` 的非测试改动只在 `moon.pkg`、`src/internal/test_support/` 与新文件 `src/runtime/test_writer.mbt`。
  - 所以这一条不是负对照。负对照仍是第 38 圈的 `evidence/cycle-6/derive/` 旧表（75/87/76）。
- **卡片 1 的补救。** `chain/chain.sh` 是第 38 圈 `chain.sh` 的副本，只改第 48 行，把 alternates 写成绝对路径（`chain/README.txt`）。
- **在普通克隆里跑。** 克隆用 `git clone --no-hardlinks`，只有一个工作树，`git-common-dir` 是 `.git`（`out/environment.txt`）。结果：
  - **读历史提交的段。** 两棵树上各 8 段，`invalid object name|bad revision|bad object|fatal:` 都是 0 行，`exit=128` 都是 0 段（`out/chain-*/historic-reads.txt`）。
  - **`0a81e35` 上的正对照照常成立。**
    - 26 张表逐字节相同（`out/chain-0a81e35/control.txt`）。
    - `population.md` 与视图都相同。
    - P1 输出与 `evidence/cycle-22/p1-output.txt` 相同（`out/chain-0a81e35/log.txt` 末段）。
  - **逐段退出码。** 两棵树的 162 段与第 38 圈验收者的同一结果逐段相同（`evidence/cycle-38/lane-b/acceptor/03-segments-clean-clone-absolute-alternates.txt`）。
    - 那份结果是验收者在干净克隆上手工把 alternates 改成绝对路径后跑出的。
    - 两列 `diff` 的退出码都是 0。本次的逐段表在 `out/segments.txt`，`rerun.log` 被仓库的 `.gitignore` 忽略，不在提交里。

## 2. 事实表

**栏的含义。**
- **「由谁选定」：**
  - 「handle」指交给调度器或迁移的那个 handle 的代码，内建的或应用的；
  - 「调度器」「迁移」指内核在 handle 之外给出的值；
  - 「属主」指上下文里的 `active_owner`，它取自 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1522`、`:1735`–`:1736`、`:2105`–`:2106`；迁移 `src/migration/recompute_executor.mbt:3692`–`:3695`、`src/migration/keyset_batch.mbt:793`–`:796`）。
- **「对照」**：对照钉住的绑定所声明的目标。本提交上 D-11 尚未落地，钉住的值即 `target()` 的自报值，F-10 照旧。下表按「钉住之后」的口径标越出：落在绑定声明的目标之外、又不是生命周期后果的，标「越出」。
- 每个写声明一行事实，计 1 个判断。六行没有孪生：请求部分的种类或「由谁选定」两两不同。

### 2.1 `ComputationContext::ensure_group_host_by_key`（`src/runtime/protocol.mbt:784`）

- **守卫。** 只查属主是宿主实体上的 `Property` 目标（`:790`–`:800`），然后经 `ensure_entity_row_by_key_in_tx`（`src/runtime/row_insert.mbt:155`、`:165`）调 `ERStorage::ensure_record_by_key_in_tx`（`src/storage/concurrency_primitives.mbt:1192`）。
- **调用方。** 内建分组聚合（`src/computations/agg_common.mbt:2271`、`:2330`）；方法公开，应用的 handle 也能调（P1 的 app 组到达它）。
- **建行开关。** 内建一路建不建行，看 `can_auto_create`（`agg_common.mbt:2352`），它取自 handle 自带的 `AggRelationBinding.auto_create_host`（`:2233`）。这个值来自构造 handle 时传入的绑定（`src/computations/computations.mbt:206`、`:267`、`:330`），不取自 schema；方法本身不看任何开关。

| 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|
| 实体 | handle（`host_entity`），限于属主的实体 | `protocol.mbt:786`、`:791` | 在目标的实体上；但建行不在 `Property` 目标之内 | — |
| 宿主建行的键列 | handle（`key_properties`），每个须是映射里的列 | `protocol.mbt:787`；`concurrency_primitives.mbt:1268`–`:1272` | **越出**：只有钉住的绑定声明了 `auto_create_host`、且键列等于其 `KeyEquiJoin` 的宿主列时才在目标之内（D-11 (iv)） | E1（绑定没有 `auto_create_host`）；E4（`auto_create_host` 取自工厂自造的绑定） |
| 列 | handle（`fields`），映射里的任意列，含显式 `id` | `protocol.mbt:788`；`concurrency_primitives.mbt:1266`、`:1286` | **越出**：目标属性之外的非键列 | E1（写入 `note`） |
| 列：内联外键 | handle（`fields` 里的外键属性名）；宿主表的映射登记了内联外键列 | `src/storage/table_map.mbt:2484` | **越出**：建出一条不在目标里的关系的连接 | **新：探针 N1** |
| 列：`_isDeleted_` | 同「列」；实体声明了该属性时才是映射里的列 | 同上 | 同「列」，未单独执行 | — |
| 全局键 | 无 | — | — | — |

- **探针 N1 的结果。**
  - 设置：`Property(PHost.tag)` 上的自定义计算，绑定没有 `auto_create_host`；它在 `fields` 里给出外键属性 `w`，指向关系 `PHostW` 的另一端。`PHostW` 没有任何绑定。
  - 结果：建出宿主行 `rogue-fk`，同时建出一条 `PHostW` 连接，指向给定的 `PW` 行。
  - 对照：不给外键时不建连接（`N1 PHostW links after control=0`、`after attack=1`）。

### 2.2 `ComputationContext::create_owned_entity`（`src/runtime/protocol.mbt:623`）

- **守卫。** `require_entity_owner`（`:629`，属主须是 `Entity(entity_name)`），然后 `insert_entity_row_in_tx`（`src/runtime/row_insert.mbt:41`，`create_in_tx` 在 `:50`）。
- **调用方。** `transform.mbt:449`、`:457`、`:1278`；`async_computations/handle.mbt:134`；应用的 handle。

| 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|
| 实体 | handle，须等于属主实体 | `protocol.mbt:625`、`:629` | 在目标之内 | — |
| 列 | handle（`fields`），实体的任意列 | `protocol.mbt:626`；`row_insert.mbt:41`–`:50` | 本实体的列在 `Entity` 目标之内，但见下面两行 | — |
| 列：内联外键 | handle | 同上；`table_map.mbt:2484` | **越出**：写入未绑定的关系或另一条计算的目标关系的连接（D-13 (iv)） | E3（本提交执行：`OwnW=1 OwnW2=1`） |
| 列：另一条绑定的目标属性 | handle | 同上 | **未定**：设计没有说 `Entity` 目标的允许集是否包含本实体上由另一条 `Property` 绑定声明的列 | **新：探针 N4** |
| 宿主建行的键列、全局键 | 无 | — | — | — |

- **E3 只执行了创建**，与第 17 圈相同。更新、按键 upsert 与 `SyncEntityRecords` 是 D-13 (iv) 点名的同类，不在本批的六个声明里。
- **探针 N4 的结果。**
  - 设置：`Entity(Der)` 与 `Property(Der.score)` 两条绑定同时存在，`Schema::compile` 接受。
  - 结果：实体属主创建的行带着它给的 `score` 值写入（`N4 Der code=… score=Some(Text("set-by-entity-owner"))`）。
  - 是否算越出由设计定，写在第 4 节 (b)。

### 2.3 `apply_record_patch_in_tx`（`src/runtime/scheduler.mbt:1399`）

- **调用方。** 只有 `apply_computation_output`：
  - `Properties` 目标在 `:1548`；
  - `Property` 目标在 `:1552`，允许集是 `[property]`；
  - 单列 `Properties` 的值输出在 `:1685`。
- **允许集。** `allowed_properties` 取自 `handle.target()`（`:1522`）。

| 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|
| 实体或关系 | 属主（`record_name` 取自目标） | `scheduler.mbt:1548`、`:1552` | 在目标之内（钉住之后） | — |
| 行 | 调度器（`host_id`） | `scheduler.mbt:1408`–`:1411` | — | — |
| 列 | handle（补丁的键），逐个对照 `allowed_properties` | `scheduler.mbt:1414`–`:1425` | 在目标之内 | 对照：探针 N2 的运行时一侧被拒 |
| 列：内联外键 | 同「列」，只有目标属性本身是外键时才能写 | 同上 | 在目标之内 | — |
| 列：`_isDeleted_` | handle；豁免于对照（`:1415`），真值时转 `hard_delete_host_in_tx`（`:1426`–`:1430`），不在允许集里的假值跳过（`:1449`、`:1485`） | 同左 | **越出**：单属性绑定硬删除宿主行（D-13 (i)） | F-16（本提交执行：探针 B-F16，行数 1→0） |
| 宿主建行的键列、全局键 | 无 | — | — | — |

### 2.4 `hard_delete_host_in_tx`（`src/runtime/scheduler.mbt:1336`）

- **方法体不查任何东西。** 关系删 `delete_relation_in_tx`（`:1359`），实体删 `delete_in_tx`（`:1384`）。
- **调用点有两个：**
  - `:1428`：记录补丁里的 `_isDeleted_`，即 2.3 的豁免；
  - `:1622`：`Property` 目标本身是 `_isDeleted_` 的值输出，目标即声明。

| 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|
| 实体或关系 | 调用方传入，取自属主的目标 | `scheduler.mbt:1428`、`:1622` | 在目标的记录上 | — |
| 行 | 调度器（`host_id`） | 同上 | — | — |
| 删行（等于写 `_isDeleted_`） | 经 `:1428` 时由 handle 的补丁决定；经 `:1622` 时由声明决定 | `scheduler.mbt:1428`；`:1619`–`:1622` | 经 `:1428` **越出**（F-16）；经 `:1622` 在目标之内 | F-16（同 2.3） |
| 列、宿主建行的键列、全局键 | 无 | — | — | — |

- 删行的级联、连接删除与外键置空是生命周期后果，由 schema 决定，按 D-04 引附录 F，不在请求里。

### 2.5 `ComputationContext::set_internal_state`（`src/runtime/protocol.mbt:554`）

- **守卫。** 已带能力参数（`:556`）；`require_internal_state_key` 只查前缀 `__axiom_`（`:444`–`:451`），然后 `set_global_value_in_tx`（`src/storage/global_state.mbt:344`）。
- **写的对象。** `_RealDictionary_` 表里键为 `key` 的一行。它不在 D-19 的四种请求里。
- **唯一调用方。** `set_internal_state_in_tx`（`src/computations/agg_common.mbt:2927`），它又被内建计算调用（`agg_common.mbt:3028`、`:3130`、`:3166`、`:3188`；`extremum.mbt:576`；`keyed_projection.mbt:359`、`:395`；`real_time.mbt:115`、`:214`、`:223`；`state_machine.mbt:68`；`transform.mbt:209`、`:260`、`:287`）。

| 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|
| 内部状态键 | 内建 handle 的代码：命名空间常量 + handle 自己的 `handle_id` 字段 + 宿主或源记录的 id | `average.mbt:7`、`:305`；`agg_common.mbt:2980`、`:3139`；`extremum.mbt:472`；`keyed_projection.mbt:119`、`:124`；`real_time.mbt:79`、`:84`、`:89`；`scoped_sequence.mbt:1817`（序列名 + 作用域） | 不由钉住的绑定求出：`handle_id` 是构造 handle 时传入的第一个实参（`computations.mbt:185`）；在工厂一路由工厂选定 | **新：探针 N3** |
| 值 | 内建 handle 的代码 | 同上 | — | — |
| 实体、列、宿主建行的键列、全局键 | 无（全局键这一种不经本方法） | — | — | — |

- **探针 N3 的结果。**
  - 设置：工厂为一条 id 为 `decl_id` 的自定义绑定交回自己构造的内建 `Average` handle，id 取 `self_chosen`。
  - 结果：内部状态写在 `__axiom_avg__:self_chosen:rec_1` 下。
  - 对照：schema 里声明的同种计算（id `decl_avg`）写在 `__axiom_avg__:decl_avg:rec_1` 下。
- **N3b。** 工厂取另一条已注册绑定的 id `decl_avg` 时，`setup` 以 `DuplicateComputation("decl_avg")` 拒绝。在这条路上没有看到两条计算共用一个命名空间。
- **钉住之后。** 内建 handle 拼键用的是自己的字段，不读调度器的 `id()`（`average.mbt:305`），所以 D-11 (ii) 钉住 `id()` 不改变这个键；这是读码推断，未执行。

### 2.6 `apply_migration_computation_output_in_tx`（`src/migration/recompute_executor.mbt:2784`）

- **调用方。** `keyset_batch.mbt:1600`、`:1702`；`recompute_executor.mbt:4291`、`:4342`。
- **上下文。** 由 `ComputationContext::new(..., active_owner=…)` 构造（`keyset_batch.mbt:1589`、`:1686`；`recompute_executor.mbt:4276`）。
- **目标。** 取自控制器注册的 handle 的 `target()`（`recompute_executor.mbt:3692`–`:3695`），没有 handle 时取自清单（`:3694`）。

| 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|
| 实体或关系 | 属主（目标） | `recompute_executor.mbt:2861`–`:2864` | 在目标的记录上 | — |
| 行 | 迁移（`host_id`） | 同上 | — | — |
| 列（`RecordPatch`） | handle（补丁的键），**不对照目标属性**，整份补丁交给 `update_relation_by_id_in_tx` / `update_in_tx` | `recompute_executor.mbt:2858`–`:2889` | **越出**：目标之外的任意列；与运行时 `scheduler.mbt:1414`–`:1425` 的对照不一致 | **新：探针 N2** |
| 列：内联外键、`_isDeleted_` | 同上，作为普通列写入 | 同上 | 同上，未单独执行 | — |
| 列（`Skip` 且 `skip_as_null`） | 目标属性 | `recompute_executor.mbt:2796`–`:2842` | 在目标之内 | — |
| 值输出 | 目标：全局键 `:2635`–`:2640`；`Property` 是 `_isDeleted_` 且真值时删行 `:2674`–`:2720`；否则写目标属性 `:2731`–`:2770`；其余目标忽略 `:2777`–`:2779` | 同左 | 在目标之内 | — |
| 全局键 | 属主（`Global(key)` 目标） | `recompute_executor.mbt:2635` | 在目标之内 | — |

- **探针 N2 的结果。**
  - 设置：迁移给 `MHost` 加属性 `tag` 与其上的自定义计算，`compute_full` 返回 `RecordPatch{tag, note}`；`note` 是没有任何绑定的事实列。
  - 结果：迁移重建把两行的 `note` 都写成 `rogue-note`。
  - 对照：同一 schema、同一回调走运行时，调度器以 `RecordPatch attempted to write unowned property 'note' on 'MHost'` 拒绝。
- **不在本批。** `Mutations` 不经核对推入（`:2854`–`:2857`），属第 (2b) 步与 R-10。`FullRecomputeFallback` 不写（`:2843`），`AsyncScheduled` 报错（`:2844` 起）。

## 3. 是否替计算写入（排除表的输入）

六个都是替计算写入，排除表 `p1/exclusion.tsv` 没有行。

| 声明 | 替哪条计算写 | 依据 |
|---|---|---|
| `ensure_group_host_by_key` | 当前属主对应的计算（内建分组聚合或应用的 handle） | 2.1：属主检查之后写宿主实体 |
| `create_owned_entity` | 当前属主对应的计算 | 2.2 |
| `apply_record_patch_in_tx` | 输出被应用的那个 handle | 2.3：调用方 `apply_computation_output` |
| `hard_delete_host_in_tx` | 同上 | 2.4：两个调用点都在 `apply_record_patch_in_tx` 与 `apply_computation_output` 里 |
| `set_internal_state` | 写自己内部状态的内建计算 | 2.5：键以 handle 的 id 为命名空间 |
| `apply_migration_computation_output_in_tx` | 迁移重建的那条计算 | 2.6：输出来自该计算的 `compute_full` |

## 4. P1 试跑与比对

- **命令。** `bash p1/run.sh <rev>`，输出 `p1/p1-run.txt`，退出码 0。
- **`p1/p1x.py` 是 `evidence/cycle-22/p1.py` 的副本，加了两个选项：**
  - `--exclude`：排除表，按声明名列出，每个名字须恰好对应并集里报出的一个声明，否则退出码 3；
  - `--focus`：列出指定声明在各组与并集里的状态。
- **`p1x.py` 的三项对照**（都在 `p1/p1-run.txt`）：
  - 不带选项时，与 `p1.py` 的输出逐字节相同；
  - 排除一个报出一次的声明，它从 `REPORT` 移到 `EXCLUDED`，并给出理由的位置；
  - 排除一个停止点、或一个路径形式的名字，两者都被拒，退出码 3。
- **P1 本身的输出**（五个属主检查，组 `all`）去掉行号之后与第 38 圈在 `7e20c0a` 上的输出相同：
  - 并集报出 32 个，停止点 12 个；
  - 两者合起来是第 8 步的写声明清单，共 44 个，见 `p1/step8-list.tsv`。

**本批六个声明在并集里的状态**（`p1-run.txt` 的 `FOCUS` 行）：

| 声明 | P1 | 事实表标出的越出 |
|---|---|---|
| `ensure_group_host_by_key` | 报出（base、app） | 有：E1、E4、N1 |
| `create_owned_entity` | 停止点（`require_entity_owner`；base、async、app） | 有：E3；另有 N4 待定 |
| `apply_record_patch_in_tx` | 报出（base、async） | 有：F-16 |
| `hard_delete_host_in_tx` | 报出（base、async） | 有：F-16，经 `:1428` |
| `set_internal_state` | 报出（base、app） | 不在四种请求里，见下文 (c) |
| `apply_migration_computation_output_in_tx` | 报出（migration） | 有：N2 |

**两个集合不相等**，差异有三处，以及一处相等但原因不同。这些是第 (3)–(6) 步的设计输入。

- **(a) `create_owned_entity`：有越出，P1 不报。**
  - P1 遇到调用属主检查的声明即停；`require_entity_owner` 只比实体名，不看补丁里的列。
  - 与 F-18 对 E3 的说明相同：检查存在，只是不看内联外键列。
  - 规则落地时，判定须落到「列」这一种请求部分上，P1 才会在这里停得对。这一种由 P2 的「列」一条覆盖。
- **(b) N4 是否算越出，设计没有定。**
  - 若 `Entity` 目标的允许集包含本实体全部列，N4 不越出，但同一列有两个写者。
  - 若不包含，`create_owned_entity` 的「列」一种还要排除另一条绑定声明的列。
  - 这影响第 (6) 步允许集的求法（R-11）。
- **(c) `set_internal_state`：P1 报出，但它写的对象不在 D-19 的四种请求里。**
  - P1 报出它，只因为方法体里没有五个属主检查之一，不因为它越出。
  - 它是否加闸由 D-19「内部状态键、定时器与围栏」一条按「由谁选定」一栏得出。事实是：键由内建 handle 的代码选定，其中的 id 在工厂一路由工厂选定，不由钉住的绑定求出（N3）。
  - 该条点名的是 TR-145、TR-146、TR-148、TR-149、TR-163，这一行不在其中。本方法已带能力参数（2.5），所以这里只给事实。
  - 两个集合在这一行是否相等，取决于这一栏的结论。
- **(d) `apply_record_patch_in_tx` 与 `hard_delete_host_in_tx`：两边都有，但原因不同。**
  - P1 报出它们，是因为方法体里没有五个检查之一。`apply_record_patch_in_tx` 其实有自己的键对照（`:1414`–`:1425`），只是不是五个检查之一。
  - 越出（F-16）的成因在 `apply_record_patch_in_tx` 的豁免；落点在 `hard_delete_host_in_tx`，它不知道调用方的目标里有没有 `_isDeleted_`。
  - 规则若放在 `hard_delete_host_in_tx` 一处，就要把调用方的目标传进去。若放在 `apply_record_patch_in_tx` 一处，`:1622` 一路要另有一处判定。这是规则放置位置的设计输入。

`ensure_group_host_by_key` 与 `apply_migration_computation_output_in_tx` 两边一致：都报出，都有越出。

## 5. 回测

| 已知 | 落在哪个声明 | 本提交上的执行 |
|---|---|---|
| E1 | `ensure_group_host_by_key`（2.1：键列、列） | 是：`E1 attack ensure_group_host_by_key: accepted`，宿主行 0→2 |
| E4 | `ensure_group_host_by_key`（2.1：建行开关取自 handle 自带的绑定） | 是：`E4 PHost4 rows=1`；对照 `E4-control PHost4 rows=0` |
| E3 | `create_owned_entity`（2.2：内联外键） | 是：`E3 after: Own=3 OwnW=1 OwnW2=1` |
| F-16 | `apply_record_patch_in_tx`（豁免）→ `hard_delete_host_in_tx`（落点） | 是：探针 B-F16，`armed update: accepted rows=0`；未武装时 `rows=1` |

- **E1、E3、E4 的执行方式。** 用的是第 17 圈的探针 `evidence/cycle-17/review-c16/probes.mbt`：去掉 E2（生命周期后果，不在请求里），两种种子调用机械换成测试写入器（`probes/run.sh` 里的 `sed`）。
- **与第 17 圈的比较。** 输出的 `E1`、`E3`、`E4` 行与第 17 圈的 `probes-output-native.txt` 逐行相同（`diff` 退出码 0）。

## 6. B1 重算

- **算式。** 首批 6 行、6 个判断，算式为 ⌈(剩余行数 × 6 ÷ 6) ÷ 20⌉。
- **第 (2a) 步的剩余行数：39。**
  - 第 8 步清单 44 个，去掉本批 6 个，余 38 个。
  - 再加 `ComputationContext::schedule_timer`（TR-145）：D-19 要求它写进 (2a) 的事实表。它是 app 组的入口、在图里，但自身不是汇点、也不是停止点，不在 44 个里（`p1/p1-run.txt` 的 `ENTRY` 行）。
  - TR-146、TR-148、TR-149、TR-163 的声明已在 44 个里。
  - 结果：⌈39 ÷ 20⌉ = **2 步**。
- **第 (2b) 步的剩余行数：14。**
  - TR-007–TR-014 共 8 行，OV-003、OV-010、OV-017 共 3 行，TR-070–TR-072 共 3 行。
  - 结果：⌈14 ÷ 20⌉ = **1 步**。
- **与设计估计的比较。** 合计 3 步。设计估 (2a) 3 步、(2b) 2 步，首批之后剩 4 步。孪生行只会让判断数更少。
