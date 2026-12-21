# 第 41 圈 B 路：M-04 第 (2a) 步第二批的事实表

本文件是 M-04 第 (2a) 步第二批（19 行）的事实表与 P1 的比对，供验收者在步提交上读。

- **读的代码。** `src/` 与 `5031a92` 相同。P1 与探针都在第一个步提交 `f7cf945` 上重跑过：`p1/p1-run.txt` 首行 `git diff --quiet f7cf945 -- src` 退出码 0；`probes/probes-output-native.txt` 首行 `git diff --quiet 5031a92 f7cf945 -- src` 退出码 0。下文 `文件:行` 都指这份 `src/`。
- **路径简写。** 不带路径的文件名指本目录 `docs/write-surface-closure/evidence/cycle-41/lane-b/` 下的文件；`evidence/…` 指 `docs/write-surface-closure/evidence/…`。
- **与首批的关系。** 首批的事实表是 `evidence/cycle-40/lane-b/facts.md`（下称「首批」），栏的含义与那里第 2 节相同；本批不重复首批已写的行。
- **探针。** 都是读码之后执行的：
  - 源文件 `probes/probes.mbt.txt`，入口 `probes/run.sh`，输出 `probes/probes-output-native.txt`；
  - 探针：N5、N6、N7、E3u/E3k、N4r；
  - `--target native`；N5 在 SQLite 与隔离的 PostgreSQL（`127.0.0.1:55439`，`with_isolated_pg_db`）上各跑一次，其余只跑 SQLite；
  - 放在仓库外的副本里跑，不改 `src/`。

## 1. 门禁

- **P1 的两张输入表在本提交上重新派生。** 命令 `TMPDIR=<暂存> bash evidence/cycle-40/lane-b/chain/chain.sh 5031a92 evidence/cycle-41/lane-b/out/chain-step HEAD`，退出码 0，墙钟 3 分 10 秒。表在 `out/chain-step/tables/`，日志 `out/chain-step/log.txt` 末行 `chain completed`。
  - 162 段：138 段 `exit=0`、24 段 `exit=1`，与第 40 圈两棵树的逐段结果的计数相同（`out/chain-step/log.txt` 末段）。只比了计数，没有逐段比较。
  - 读历史提交的段：`exit=128` 0 段，`invalid object name|bad revision|bad object|fatal:` 0 行（`out/chain-step/historic-reads.txt`；`rerun.log` 被 `.gitignore` 忽略，不在提交里）。
- **`stale_check.py` 三次退出码都是 0**（`out/chain-step/stale-check.txt`；在本仓库根目录重跑的结果在 `p1/p1-run.txt` 开头）：
  - `--at 0 sink-encl.tsv`：140/140；
  - `--at 0 all-edges2.tsv`：203/203；
  - `--at 2 all-edges2.tsv`：230/230。
- **行数与第 40 圈不同（210、239）的原因。** `8fa5caf` 到 `5031a92` 之间 `src/` 的非测试改动只有 `src/facade.mbt`、`src/runtime/controller.mbt`（删去 468 行，即第 40 圈 A 路删掉的 `Controller` 直写方法）、`src/runtime/test_writer.mbt` 与两个 `.mbti`；本批读的 `protocol.mbt`、`scheduler.mbt`、`row_insert.mbt`、`src/async_computations`、`src/storage`、`src/computations` 两提交之间没有改动（`git diff --quiet 8fa5caf 5031a92 -- <这些路径>` 退出码 0）。
- **P1 的写声明清单不变。** 不带排除表时，并集的 `REPORT` 与 `GUARDED` 去掉行号之后与首批的 `evidence/cycle-40/lane-b/p1/step8-list.tsv`（44 个）相同（`p1/p1-run.txt` 中 `same-44`，`diff` 退出码 0）。

## 2. 事实表

- **栏的含义同首批第 2 节。** 「属主」指上下文里的 `active_owner`，取自 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1522`）。「对照」按「钉住之后」的口径：落在绑定声明的目标之外、又不是生命周期后果的，标**越出**；设计未定的，标**待定**并写出事实。
- **「由谁选定」的写法。** 「handle」指调用该方法的 handle 的代码，内建的或应用的；「调用方」用于不在计算上下文里的调用者。
- **请求种类。** D-19 的四种：实体或关系、列（含内联外键与 `_isDeleted_`）、宿主建行的键列、全局键。本批另有「行」（哪几行），沿用首批的写法。TR-145、TR-146、TR-148、TR-149、TR-163 写的对象不在四种里，按 D-19「内部状态键、定时器与围栏」一条单列「写的对象」与「由谁选定」（第 2.4 节）。
- 判断数与孪生的分组在第 5 节。

### 2.1 十一个停止点

守卫（`src/runtime/protocol.mbt`）：

- `require_entity_owner`（`:454`）：属主须是 `Entity(name)`，只比实体名。
- `require_relation_owner`（`:469`）：属主须是 `Relation(name)`，只比关系名。
- `require_global_owner`（`:484`）：属主须是 `Global(key)`，比全局键。
- `require_property_owner`（`:499`）：属主须是同一记录上的 `Property(entity, property)`，或包含该属性的 `Properties(record, properties)`。
- `require_patch_properties_owned`（`:520`）：补丁非空，且每个键都过 `require_property_owner`。

下表每行一个停止点。「查」与「不查」两栏回答「守卫查了哪些请求部分」。

| 声明 | 守卫 | 查 | 不查（由谁选定） |
|---|---|---|---|
| `set_owned_global_value` `:609` | `require_global_owner` `:614` | 全局键 | 值（handle） |
| `update_owned_entity` `:643` | `require_entity_owner` `:651` | 实体 | 行：`match_exp`（handle）；列：补丁的键（handle） |
| `upsert_owned_entity_by_key` `:668` | `require_entity_owner` `:675` | 实体 | 行：`key_properties`（handle）；列：`fields` 的键（handle） |
| `delete_owned_entity` `:690` | `require_entity_owner` `:696` | 实体 | 行：`match_exp`（handle） |
| `create_owned_relation` `:711` | `require_relation_owner` `:719` | 关系 | 端点 `source_id`、`target_id`（handle）；列：`properties` 的键（handle） |
| `update_owned_relation_by_id` `:735` | `require_relation_owner` `:742` | 关系 | 行：`link_id`（handle）；列：补丁的键（handle） |
| `delete_owned_relation` `:758` | `require_relation_owner` `:765` | 关系 | 行：端点对（handle） |
| `update_owned_property` `:826` | `require_property_owner` `:834` | 记录与列 | 行：`record_id`（handle） |
| `atomic_delta_owned` `:865` | `require_patch_properties_owned` `:873` | 实体与每一列 | 行：`record_id`（handle） |
| `compare_and_set_owned` `:890` | `require_patch_properties_owned` `:901` | 实体与每一列 | 行：`record_id`（handle）；`expected_state`、`expected_version`、`expected_fence` 的列名与值（handle） |
| `compare_and_set_relation_owned` `:921` | `require_patch_properties_owned` `:931` | 关系与每一列 | 行：`link_id`（handle）；三个 `expected_*`（handle） |

逐行的请求部分与对照：

- **`set_owned_global_value`（`:609`）。**

  | 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
  |---|---|---|---|---|
  | 全局键 | handle，须等于属主的 `Global` 键 | `protocol.mbt:611`、`:614` | 在目标之内 | — |
  | 值 | handle | `:612`、`:615` | — | — |
  | 实体、列、宿主建行的键列 | 无 | — | — | — |

- **`update_owned_entity`（`:643`）。** 经 `ERStorage::update_in_tx`（`src/storage/er_storage.mbt:2753`），它拒绝补丁里的 `id`（`:2796`）与鉴别列（`:2801`）；`_isDeleted_` 在这里不特殊。

  | 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
  |---|---|---|---|---|
  | 实体 | handle，须等于属主实体 | `protocol.mbt:645`、`:651` | 在目标之内 | — |
  | 行 | handle（`match_exp`），本实体的任意行 | `:646`、`:656` | 在目标之内 | — |
  | 列 | handle（补丁的键），本实体除 `id`、鉴别列外的任意列 | `:647`、`:657` | 本实体的列在 `Entity` 目标之内，但见下面两行 | — |
  | 列：内联外键 | handle | 同上；`src/storage/table_map.mbt:2484` | **越出**：写入不在目标里的关系的连接（D-13 (iv) 点名的更新） | **新：探针 E3u** |
  | 列：另一条绑定的目标属性 | handle | 同上 | **待定**：同首批 2.2 的 N4（`Entity` 目标的允许集是否包含本实体上由另一条 `Property` 绑定声明的列）。本批未对更新单独执行 | 首批 N4（创建） |
  | 列：`_isDeleted_` | handle；实体声明了该属性时才是列 | 同上 | 在 `Entity` 目标之内（属主拥有整张实体的行） | — |
  | 宿主建行的键列、全局键 | 无 | — | — | — |

- **`upsert_owned_entity_by_key`（`:668`）。** 经 `upsert_entity_row_by_key_in_tx`（`src/runtime/row_insert.mbt:121`）调 `ERStorage::upsert_by_key_in_tx`（`src/storage/concurrency_primitives.mbt:811`）。`fields` 可带显式 `id`（`concurrency_primitives.mbt:938`）。

  | 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
  |---|---|---|---|---|
  | 实体 | handle，须等于属主实体 | `protocol.mbt:670`、`:675` | 在目标之内 | — |
  | 行（按键找或建） | handle（`key_properties`），须非空（`concurrency_primitives.mbt:857`） | `protocol.mbt:671`；`row_insert.mbt:142` | 在目标之内：建的是本实体的行，不是 D-19 的「宿主建行」（那一种只出现在 `Property` 目标替宿主建行时） | — |
  | 列 | handle（`fields`），本实体的任意可写列，含 `id` | `protocol.mbt:672`；`row_insert.mbt:130`–`:143` | 本实体的列在目标之内，但见下面两行 | — |
  | 列：内联外键 | handle | 同上；`table_map.mbt:2484` | **越出**（D-13 (iv) 点名的按键 upsert） | **新：探针 E3k** |
  | 列：另一条绑定的目标属性 | handle | 同上 | **待定**（同上一行的 N4 类），未单独执行 | 首批 N4 |
  | 全局键 | 无 | — | — | — |

- **`delete_owned_entity`（`:690`）。** 经 `ERStorage::delete_in_tx`（`er_storage.mbt:3203`）。

  | 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
  |---|---|---|---|---|
  | 实体 | handle，须等于属主实体 | `protocol.mbt:692`、`:696` | 在目标之内 | — |
  | 行 | handle（`match_exp`） | `:693`、`:701` | 在目标之内 | — |
  | 列、宿主建行的键列、全局键 | 无 | — | — | — |

  删行引起的级联、连接删除与外键置空是生命周期后果，由 schema 决定（D-04 引附录 F），不在请求里。

- **`create_owned_relation`（`:711`）。** 经 `insert_relation_link_in_tx`（`row_insert.mbt:84`）调 `ERStorage::create_relation_in_tx`（`er_storage.mbt:4139`）。

  | 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
  |---|---|---|---|---|
  | 关系 | handle，须等于属主关系 | `protocol.mbt:713`、`:719` | 在目标之内 | — |
  | 端点（建哪一条连接） | handle（`source_id`、`target_id`） | `:714`–`:715`；`row_insert.mbt:100`–`:109` | 在目标之内；关系是内联外键时，写的是源或目标实体行上的外键列，即关系本身 | — |
  | 列 | handle（`properties`），关系上的属性 | `protocol.mbt:717`；`row_insert.mbt:94`–`:111` | 关系自身的属性在 `Relation` 目标之内，但见下一行 | — |
  | 列：另一条绑定的目标属性 | handle | 同上 | **待定**：N4 类问题在关系上的对应（`Relation` 目标的允许集是否包含另一条 `Property` 绑定声明的关系属性） | **新：探针 N4r** |
  | 宿主建行的键列、全局键 | 无 | — | — | — |

- **`update_owned_relation_by_id`（`:735`）。** 经 `ERStorage::update_relation_by_id_in_tx`（`src/storage/relation_writes.mbt:729`），补丁经 `validate_relation_property_map`（`relation_writes.mbt:764`），拒绝 `id`、`source_id`、`target_id`（`:33`–`:39`）与鉴别列（`:41`）。

  | 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
  |---|---|---|---|---|
  | 关系 | handle，须等于属主关系 | `protocol.mbt:737`、`:742` | 在目标之内 | — |
  | 行 | handle（`link_id`） | `:738`、`:747` | 在目标之内 | — |
  | 列 | handle（补丁的键），端点列被拒 | `:739`、`:748`；`relation_writes.mbt:33` | 关系自身的属性在目标之内；另一条绑定的目标属性**待定**（同上），本批未对更新单独执行 | N4r（创建） |
  | 宿主建行的键列、全局键 | 无 | — | — | — |

- **`delete_owned_relation`（`:758`）。** 经 `ERStorage::delete_relation_in_tx`（`er_storage.mbt:4488`），按端点对删除。

  | 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
  |---|---|---|---|---|
  | 关系 | handle，须等于属主关系 | `protocol.mbt:760`、`:765` | 在目标之内 | — |
  | 行 | handle（端点对） | `:761`–`:762`、`:770`–`:771` | 在目标之内 | — |
  | 列、宿主建行的键列、全局键 | 无 | — | — | — |

- **`update_owned_property`（`:826`）。** 关系走 `update_relation_by_id_in_tx`（`:838`），实体走 `update_in_tx`（`:849`，`match` 为 `id = record_id`）。

  | 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
  |---|---|---|---|---|
  | 实体或关系 | handle，须等于属主的记录 | `protocol.mbt:828`、`:834` | 在目标之内 | — |
  | 行 | handle（`record_id`） | `:829`、`:842`、`:853` | 在目标之内（属性目标覆盖该记录的每一行） | — |
  | 列 | handle（`property`），须是属主的属性 | `:830`、`:834`–`:836` | 在目标之内 | — |
  | 列：`_isDeleted_` | 同「列」；只有属主就是该属性时才能写 | 同上 | 在目标之内；写的是值，不转硬删除（与 `apply_computation_output` 的 `scheduler.mbt:1620`–`:1622` 不同） | — |
  | 宿主建行的键列、全局键 | 无 | — | — | — |

- **`atomic_delta_owned`（`:865`）、`compare_and_set_owned`（`:890`）、`compare_and_set_relation_owned`（`:921`）。**
  - SET 只由补丁构成（CAS 一路：`src/storage/concurrency_primitives.mbt:211`–`:242`）。
  - 两个 CAS 的 `expected_state`、`expected_version`、`expected_fence` 只进 WHERE：`require_column` 查列存在（`:175`–`:191`），`build_cas_match_exp` 拼条件（`:204`）。它们不写。

  | 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
  |---|---|---|---|---|
  | 实体或关系 | handle，须等于属主的记录 | `protocol.mbt:867`、`:873`；`:892`、`:901`；`:923`、`:931` | 在目标之内 | — |
  | 行 | handle（`record_id` 或 `link_id`） | `:868`、`:878`；`:893`、`:906`；`:924`、`:936` | 在目标之内 | — |
  | 列 | handle（`deltas` 或补丁的键），每一列须是属主的属性 | `:869`、`:873`；`:894`、`:901`；`:925`、`:931` | 在目标之内 | — |
  | 宿主建行的键列、全局键 | 无 | — | — | — |

- **探针 N4r 的结果**（`N4r` 行）。
  - 设置：`Relation(RLink)` 与 `Property(RLink.weight)` 两条绑定同时存在（`RLink` 是 `RA`–`RB` 的多对多关系，有属性 `weight`），`Schema::compile` 接受，`setup` 成功。
  - 对照：关系属主建连接时不给 `weight`，该连接 `weight=Null`。
  - 结果：关系属主建的连接带着它给的 `weight` 值写入（`weight=Some(Text("set-by-relation-owner"))`）。是否算越出由设计定（第 7 节 Q2）。
- **探针 E3u、E3k 的结果**（`probes/probes-output-native.txt` 的 `E3uk` 行）。
  - 设置：同第 17 圈的 E3，`Entity(Own)` 上的自定义计算；`OwnW` 是 `Own` 上的内联外键关系（`ManyToOne`），没有任何绑定。
  - 对照：`update-none` 与 `upsert-none` 不给外键，`OwnW` 连接数不变（0、1）。
  - 结果：`update-fk` 把已有行的外键写上，连接数 0→1；`upsert-fk` 建出一行并带外键，连接数 1→2。两次都 `accepted`。

### 2.2 七个非迁移的报出

#### `ComputationContext::lock_internal_state`（`src/runtime/protocol.mbt:541`）、`atomic_compare_and_set_internal_state`（`:568`）、`atomic_increment_internal_state`（`:590`）

- **守卫。** 三者都只调 `require_internal_state_key`（`:545`、`:575`、`:595`），只查前缀 `__axiom_`（`:444`–`:451`）；都不带能力参数（首批 2.5 的 `set_internal_state` 带，`:556`）。
- **写的对象。** `_RealDictionary_` 表里键为 `key` 的一行（`src/storage/global_state.mbt:4`）。
  - `lock_internal_state` 只在 PostgreSQL 上写：键不存在时插入值为 `null` 的占位行（`ON CONFLICT DO NOTHING`），再 `SELECT … FOR UPDATE`（`global_state.mbt:285`–`:298`）；SQLite 上只读（`:299`–`:300`）。
  - `atomic_compare_and_set_internal_state`：经 `ERStorage::atomic_compare_and_set_global_in_tx`（`src/storage/atomic.mbt:743`），比较后写 `next`，键不存在时按 `default_value` 比较并插入。
  - `atomic_increment_internal_state`：经 `ERStorage::atomic_increment_global_in_tx`（`atomic.mbt:709`），在现值上加 `delta`。
- **内核调用方。**
  - `lock_internal_state`：`lock_internal_state_for_update_if_pg`（`src/computations/agg_common.mbt:784`、`:791`），被 `average.mbt:313`、`:389` 与 `bool_agg.mbt:101`、`:448`、`:716` 调用；键是内建 handle 拼的 `state_key`，如 `__axiom_bool__:<handle_id>:<host_key>`（`bool_agg.mbt:4`、`:27`）。
  - 另两个：`scoped_sequence.mbt:2150`（CAS，种子）、`:2163`（递增）；键 `__axiom_seq__:<序列名>:<作用域>`（`scoped_sequence.mbt:1817`–`:1818`）。
  - 三者都是公开方法，应用的 handle 也能调（P1 的 app 组到达它们）。

| 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|
| 写的对象：内部状态键 | handle（`key`），只限前缀 `__axiom_` | `protocol.mbt:543`、`:570`、`:592` | 不由钉住的绑定求出：内建 handle 的键用自己的 `handle_id` 字段（首批 N3：工厂一路由工厂选定）；应用的 handle 可给任意 `__axiom_` 键，包括另一条计算的内部状态键 | **新：探针 N5** |
| 值 | `lock`：固定为 `null` 占位；CAS：handle（`expected`、`next`、`default_value`）；递增：handle（`delta`） | `global_state.mbt:286`；`protocol.mbt:571`–`:573`、`:593` | — | 同上 |
| 实体、列、宿主建行的键列、全局键 | 无 | — | — | — |

- **探针 N5 的结果。**
  - 设置：应用的自定义计算声明在 `Entity(NLog)` 上，由创建 `NTrig` 触发；schema 另声明内建 `Average`（id `decl_avg`，目标 `AHost.avg_decl`）。先建 `ASrc` v=2。
  - 对照（`N5-control sqlite`、`N5-control postgres`）：不做应用的调用，再建 `ASrc` v=4，`avg_decl=Float(3)`。
  - 结果（两种库相同）：
    - `atomic_increment_internal_state("__axiom_app_counter_probe", 5)` 被接受，字典里出现该键（`value_type int`）；
    - `lock_internal_state("__axiom_app_lock_probe")` 被接受；PostgreSQL 上字典里出现该键（`value_type null`），SQLite 上没有；
    - 应用读到 `__axiom_avg__:decl_avg:rec_1` 的值 `{"sum":2,"count":1}`，以 CAS 改成 `{"sum":1000.0,"count":1}`，返回 `true`；
    - 再建 `ASrc` v=4 之后 `avg_decl=Float(502)`，对照为 3。
- **加闸（D-19「内部状态键、定时器与围栏」）。** 对象由 handle 选定、不由钉住的绑定求出 → 第 (6) 步加闸。三个声明都是这一结论。

#### `ComputationContext::advance_external_process_fence`（`src/runtime/protocol.mbt:951`）

- **守卫。**
  - `allow_external_process_fence` 为假即以 `DerivedFieldWriteForbidden` 拒绝（`:958`–`:962`）。它只在 `ComputationContext::for_runtime_hook`（`:183`，`:199`）里为真；该上下文在 `controller.mbt:1673`、`:3006` 构造，交给每个已登记 `RuntimeHook` 的 `after_propagation_before_finalize`（`controller.mbt:1681`、`:3017`）。计算 handle 的上下文都为假（`:154`、`:177`、`:217`）。
  - `Controller::register_hook`（`controller.mbt:1293`）是公开方法，不带能力参数，所以应用登记的钩子也拿到这个上下文。
  - `process_name` 须是 `schema.external_processes` 里声明的名字（`:964`–`:977`）。
- **写的对象。** `proc.host_entity` 上 id 为 `record_id` 的一行的 `proc.attempt_fence_property` 列，值 `next_fence`（`:979`–`:984`）。
- **内核调用方。** `ExternalProcessEngine` 的 `after_propagation_before_finalize`（`src/async_computations/external_process.mbt:1057`，TR-016）在 `:1215`–`:1220` 读现值并加 1。

| 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|
| 写的对象：实体与列 | `ExternalProcessSpec` 声明（`host_entity`、`attempt_fence_property`），调用方只选进程名 | `protocol.mbt:965`–`:984` | 由 schema 声明求出，但不是计算绑定：没有钉住的计算绑定可对照 | — |
| 写的对象：行 | 调用方（`record_id`） | `:954`、`:983` | 不由声明求出 | **新：探针 N7** |
| 写的对象：值 | 调用方（`next_fence`），任意 `Int64` | `:955`、`:984` | 不由声明求出；内核一路是现值加 1 | 同上 |
| 宿主建行的键列、全局键 | 无 | — | — | — |

- **探针 N7 的结果。**
  - 设置：schema 声明 `ExternalProcessSpec` `job_ep`（宿主 `Job`，围栏列 `attempt_fence`）。应用的 `RuntimeHook` 以 `register_hook` 登记，在 `after_propagation_before_finalize` 里对 `NTrig` 的创建事件调本方法，`next_fence=999`。
  - 对照：应用的计算 handle（`Entity(NLog)`）调同一方法被拒，`DerivedFieldWriteForbidden(entity="job_ep", field="attempt_fence")`，围栏列仍为 `Null`。
  - 结果：应用钩子的调用被接受，`Job.attempt_fence` 由 `Null` 变为 `Int(999)`。
- **加闸。** 行与值由调用方选定、不由钉住的绑定求出 → 按该条在第 (6) 步加闸。是否替计算写入见第 3 节。

#### `ensure_entity_row_by_key_in_tx`（`src/runtime/row_insert.mbt:155`）

- 私有函数，唯一调用方是 `ComputationContext::ensure_group_host_by_key`（`protocol.mbt:802`，首批 2.1，TR-158）。
- 它调 `resolve_insert_row`（`row_insert.mbt:164`）再调 `ERStorage::ensure_record_by_key_in_tx`（`:165`–`:171`）；自身不查任何东西，属主检查在调用方（`protocol.mbt:790`–`:800`）。

| 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|
| 实体 | 调用方传入，即首批 2.1 的 `host_entity`（handle，限于属主的实体） | `row_insert.mbt:158`；`protocol.mbt:805` | 同首批 2.1 | — |
| 宿主建行的键列 | 同上（`key_properties`） | `row_insert.mbt:159`；`protocol.mbt:806` | **越出**，同首批 2.1 | 首批 E1、E4 |
| 列（含内联外键、`_isDeleted_`） | 同上（`fields`） | `row_insert.mbt:160`；`protocol.mbt:807` | **越出**，同首批 2.1 | 首批 E1、N1 |
| 全局键 | 无 | — | — | — |

- 这一行的越出与首批 2.1 是同一处请求，落点不同：规则放在哪一处，见第 4 节 (d)。

#### `apply_computation_output`（`src/runtime/scheduler.mbt:1513`）

- **目标。** `handle.target()`（`:1522`）。各分支：
  - `Skip`、`FullRecomputeFallback`：不写（`:1524`–`:1525`）。
  - `AsyncScheduled`：把 `handle.id()`、目标、`host_id` 与 handle 的载荷交给各钩子的 `on_async_scheduled`（`:1526`–`:1531`）。写的是异步引擎的任务行，属第 (2b) 步。
  - `Mutations`：不经核对推入（`:1534`–`:1539`），属第 (2b) 步与 R-10。
  - `RecordPatch`：交 `apply_record_patch_in_tx`（`:1548`、`:1552`），首批 2.3。
  - `Value` 且目标为 `Properties` 单列：交 `apply_record_patch_in_tx`（`:1685`），首批 2.3。
  - `Value` 且目标为 `Entity` 或 `Relation`：不写（`:1694`）。
  - `Mutations`、`RecordPatch`、`Value` 三个分支在写之前，先把 `handle.id()`、目标与 `host_id` 交给各 `AsyncTaskLifecycleHook` 的 `on_sync_output_produced`（`:1535`–`:1537`、`:1543`–`:1545`、`:1572`–`:1574`）。
    - `AsyncComputationEngine` 的实现（`src/async_computations/engine.mbt:371`）按 `computation_id` 找异步定义（`:378`）；找到就调 `invalidate_unapplied_in_tx`（`:393`，函数在 `:114`），删去该定义任务表里状态为 `pending`、`success` 的行：`Property`/`Properties` 目标只删 `host_record_id = host_id` 的行（`:130`–`:139`），其余目标删全部。
    - 写的对象是异步引擎的任务表：哪张表由 `handle.id()` 选定（钉住之前是自报的，F-10；D-11 (ii) 钉住之后等于绑定的 id），行由调度器的 `host_id` 选定。它与 `AsyncScheduled` 同属异步引擎的写入对象，交第 (2b) 步。
- 本批只写下表的两个分支。

| 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|
| 全局键（`Value`，`Global` 目标） | 属主（目标的键） | `scheduler.mbt:1576`、`:1581`–`:1585` | 在目标之内（钉住之后） | — |
| 值 | handle | 同上 | — | — |
| 实体或关系（`Value`，`Property` 目标） | 属主（目标的记录） | `:1617` | 在目标之内（钉住之后） | — |
| 行 | 调度器（`host_id`） | `:1618`–`:1619` | — | — |
| 列 | 属主（目标属性） | `:1639`–`:1645`、`:1665`–`:1671` | 在目标之内 | — |
| 列：`_isDeleted_` | 声明（目标属性本身是 `_isDeleted_`），真值转 `hard_delete_host_in_tx` | `:1620`–`:1622` | 在目标之内（首批 2.4 的 `:1622` 一路） | — |
| 宿主建行的键列 | 无 | — | — | — |

- 这两个分支里，除上面交第 (2b) 步的 `on_sync_output_produced` 之外，没有由 handle 选定的对象；越出只在交给首批 2.3 的分支与第 (2b) 步的分支里。

#### `mark_task_status_in_tx`（`src/async_computations/engine.mbt:586`）

- 私有函数，执行 `UPDATE <task_table_name> SET status = ? WHERE id = ?`（`:593`–`:605`）。
- 调用方都在 `AsyncComputationEngine::handle_async_return`（`:625`，TR-013）里：`:727`、`:761`、`:805`、`:858`。

| 写的对象 | 由谁选定 | 位置 |
|---|---|---|
| 表 | 异步定义：`resolve_task_table_name`（`src/async_computations/ddl.mbt:5`–`:20`）取 `AsyncConfig.task_record_name`，为空时由定义的目标派生；登记时同名表的第二个定义被拒（`engine.mbt:45`–`:58`）。异步定义与 schema 绑定的一致由 D-12 在第 (4) 步处理，表名冲突属 R-07 | `engine.mbt:45`、`:588` |
| 行 | `handle_async_return` 的调用方（公开方法的参数 `task_id`） | `engine.mbt:629`、`:589` |
| 列 | 固定为 `status` | `:596` |
| 值 | 引擎代码（`AsyncTaskStatus`） | `:590`、`:604` |

- 是否替计算写入见第 3 节。

### 2.3 `ComputationContext::schedule_timer`（`src/runtime/protocol.mbt:306`，TR-145）

- **方法体。** 不带能力参数，把 `TimerScheduleRequest` 原样交给每个已登记钩子的 `on_schedule_timer`（`:310`–`:312`）；自身不写。
- **写在钩子里。** `ScheduledTriggerEngine::on_schedule_timer`（`src/async_computations/scheduled_trigger.mbt:1006`，TR-036）：
  - `cancel` 为真：按 `trigger_key` 把 `_ScheduledTrigger_` 里那一行的 `status` 改为已取消（`cancel_scheduled_trigger_by_key_in_tx`，`:1013`–`:1019`、`:524`），不看它是哪一种触发器、属于谁；
  - 否则：以 `trigger_key` upsert 一行 `RealTime` 种类的触发器，宿主、行、围栏、到期时间、载荷都取自请求（`:1021`–`:1034`）。
- **内核调用方。** 内建 `RealTime` handle（`src/computations/real_time.mbt:234`、`:248`），键为 `"realtime:" + handle_id + ":" + host_key`（`:229`）；`handle_id` 同首批 N3，工厂一路由工厂选定。声明的 `ScheduledTriggerSpec` 的触发器键是 `"spec:" + 规格名 + ":" + record_id`（`scheduled_trigger.mbt:220`）。

| 请求部分 | 由谁选定 | 位置 | 对照 | 回测 / 探针 |
|---|---|---|---|---|
| 写的对象：触发器行（键） | handle（`trigger_key`），任意字符串 | `protocol.mbt:308`；`scheduled_trigger.mbt:1016`、`:1025` | 不由钉住的绑定求出；可取消或覆盖别的计算或声明的触发器 | **新：探针 N6** |
| 写的对象：宿主与行 | handle（`record_name`、`record_id`），任意 | `scheduled_trigger.mbt:1028`–`:1029` | 不由钉住的绑定求出 | 同上 |
| 写的对象：到期、围栏、载荷 | handle | `:1030`–`:1032` | — | — |
| 实体、列、宿主建行的键列、全局键 | 无 | — | — | — |

- **探针 N6 的结果。**
  - 设置：schema 声明 `ScheduledTriggerSpec` `due_spec`（宿主 `TTask`）；挂上 `ScheduledTriggerEngine`；应用的自定义计算声明在 `Entity(NLog)` 上。
  - 对照：建 `TTask` 之后有 1 行触发器，`spec:due_spec:rec_1`，`kind=spec`、`status=pending`。
  - 结果：应用以 `cancel=true` 与该键调用之后，这一行 `status=cancelled`；应用另造的 `app:forged:rec_1` 出现，`kind=realtime`、`status=pending`、宿主 `TTask`、行是那个任务。两次都 `accepted`。
- **加闸。** 对象由 handle 选定、不由钉住的绑定求出 → 第 (6) 步加闸。

### 2.4 TR-145、TR-146、TR-148、TR-149、TR-163 的「由谁选定」与加闸清单

按 D-19「内部状态键、定时器与围栏」一条机械得出：对象由 handle 或调用方选定、又不由钉住的绑定求出的，第 (6) 步加闸；由绑定求出的，保持公开。

| 行 | 声明 | 写的对象 | 由谁选定 | 由钉住的绑定求出 | 结论 |
|---|---|---|---|---|---|
| TR-145 | `ComputationContext::schedule_timer` `protocol.mbt:306` | `_ScheduledTrigger_` 的一行（经钩子）：键、宿主、行、到期、围栏、载荷、取消 | handle | 否 | 第 (6) 步加闸 |
| TR-146 | `ComputationContext::lock_internal_state` `:541` | `_RealDictionary_` 的一行（PostgreSQL 上插入占位） | handle（键） | 否 | 第 (6) 步加闸 |
| TR-148 | `ComputationContext::atomic_compare_and_set_internal_state` `:568` | `_RealDictionary_` 的一行与值 | handle（键、值） | 否 | 第 (6) 步加闸 |
| TR-149 | `ComputationContext::atomic_increment_internal_state` `:590` | `_RealDictionary_` 的一行与值 | handle（键、增量） | 否 | 第 (6) 步加闸 |
| TR-163 | `ComputationContext::advance_external_process_fence` `:951` | 声明的宿主实体一行的声明的围栏列 | 实体与列：`ExternalProcessSpec` 声明；行与值：调用方（任一已登记的 `RuntimeHook`） | 否（行与值） | 第 (6) 步加闸 |

加闸清单：TR-145、TR-146、TR-148、TR-149、TR-163，共 5 行；保持公开的 0 行。

## 3. 是否替计算写入（排除表的输入）

| 声明 | 是否替计算写入 | 写的对象 | 由谁选定 | 人口行 |
|---|---|---|---|---|
| 十一个停止点 | 是：当前属主对应的计算（内建或应用的 handle） | 2.1 | 2.1 | — |
| `lock_internal_state`、`atomic_compare_and_set_internal_state`、`atomic_increment_internal_state` | 是：写自己内部状态的内建计算（键以 handle 的 id 或序列名为命名空间）；应用的 handle 也能调 | 2.2 | 2.2 | — |
| `ensure_entity_row_by_key_in_tx` | 是：同首批 2.1 | 2.2 | 2.2 | — |
| `apply_computation_output` | 是：输出被应用的那个 handle | 2.2 | 2.2 | — |
| `schedule_timer` | 是：内建 `RealTime` handle 为自己的宿主排定时器；应用的 handle 也能调 | 2.3 | 2.3 | — |
| `mark_task_status_in_tx` | **否**：异步引擎自己的任务簿记，写任务表的状态列，不是任何计算目标里的数据 | 任务表、`id = task_id` 的行、`status` 列 | 表：异步定义（`ddl.mbt:5`）；行：`handle_async_return` 的调用方；列与值：引擎代码 | TR-013 `AsyncComputationEngine::handle_async_return` 的写 |
| `advance_external_process_fence` | **否**：计算 handle 的上下文被拒（`protocol.mbt:958`；N7 对照），写者是外部过程端口的钩子 | 声明的宿主实体一行的围栏列 | 见 2.4 | TR-163 本身；内核经 TR-016 到达 |

- **排除表 `p1/exclusion.tsv` 只有 `mark_task_status_in_tx` 一行。**
- **`advance_external_process_fence` 未写进排除表，留给主 agent（问题 Q1）。** 依据两处设计文字，结论相反：
  - D-19 的排除表一条：不是替计算写入的报出进排除表。按第 3 节的事实，它不是替计算写入。
  - D-19「内部状态键、定时器与围栏」一条点名 TR-163，按 2.4 的结论在第 (6) 步加闸，「它的请求种类并入本条的请求种类」。加闸之后它调用规则，在 P1 里成为停止点，不再需要排除。
  - 两者只能取一：排除，则 P1 不再看它；加闸并入，则它的围栏请求成为 D-19 的第五种请求。P1 本身也把 fence 组列为入口（`p1/p1-run.txt` 的 `== group fence`）。

## 4. P1 与本批事实的比对

- **命令。** `bash p1/run.sh <rev>`，输出 `p1/p1-run.txt`，8 个命令的退出码都是 0。
  - `p1x.py` 用首批的 `evidence/cycle-40/lane-b/p1/p1x.py`，未改；不带选项时与 `evidence/cycle-22/p1.py` 的输出逐字节相同（`identical`）。
  - 排除表 `p1/exclusion.tsv`，焦点 `p1/nineteen.txt`（19 个名字）。
- **并集。** `entries 80 reached 171 guarded-stops 12 unguarded write declarations 31 excluded 1`；被排除的是 `mark_task_status_in_tx`，理由的位置是本文件第 3 节。

**本批 19 行在 P1 里的状态**（`p1-run.txt` 的 `FOCUS` 行）与事实表标出的越出：

| 声明 | P1（并集） | 事实表 |
|---|---|---|
| `set_owned_global_value` | 停止点 | 无越出 |
| `update_owned_entity` | 停止点 | 越出：E3u；另有 N4 类待定 |
| `upsert_owned_entity_by_key` | 停止点 | 越出：E3k；另有 N4 类待定 |
| `delete_owned_entity` | 停止点 | 无越出 |
| `create_owned_relation` | 停止点 | 无越出；N4 类（关系属性）待定（N4r） |
| `update_owned_relation_by_id` | 停止点 | 无越出；N4 类（关系属性）待定 |
| `delete_owned_relation` | 停止点 | 无越出 |
| `update_owned_property` | 停止点 | 无越出 |
| `atomic_delta_owned` | 停止点 | 无越出 |
| `compare_and_set_owned` | 停止点 | 无越出 |
| `compare_and_set_relation_owned` | 停止点 | 无越出 |
| `lock_internal_state` | 报出（base、app） | 不在四种请求里；按 2.4 加闸（N5） |
| `atomic_compare_and_set_internal_state` | 报出（base、app） | 同上（N5） |
| `atomic_increment_internal_state` | 报出（base、app） | 同上（N5） |
| `advance_external_process_fence` | 报出（fence、app） | 不在四种请求里；按 2.4 加闸（N7）；排除与否待定（Q1） |
| `ensure_entity_row_by_key_in_tx` | 报出（base、app） | 越出：同首批 2.1（E1、E4、N1） |
| `apply_computation_output` | 报出（base、async） | 本批的两个分支无越出；越出在首批 2.3 与第 (2b) 步的分支 |
| `mark_task_status_in_tx` | 已排除（async） | 不是替计算写入 |
| `schedule_timer` | 到达、不是汇点（base、app） | 不在四种请求里；按 2.4 加闸（N6） |

**两个集合不相等。** 差异如下，都是第 (3)–(6) 步的设计输入：

- **(a) `update_owned_entity`、`upsert_owned_entity_by_key`：有越出，P1 不报。** 原因同首批第 4 节 (a)：`require_entity_owner` 只比实体名，不看列。判定须落到「列」这一种请求上，P1 才会在这里停得对。
- **(b) N4 类在本批扩到四个声明。** 两个实体方法的列、两个关系方法的关系属性。设计只问了 `Entity` 目标（N-53 (1)），没有问 `Relation` 目标上由另一条 `Property` 绑定声明的关系属性（问题 Q2）。N4r 表明 `Schema::compile` 接受这样一对绑定，关系属主能写那一列。
- **(c) `schedule_timer`：有越出，P1 不报。**
  - P1 在它这里到达但不报，因为它自身不含写汇点，写在 `on_schedule_timer` 的实现里。P1 的边表没有从 trait 调用到实现的派发边：`all-edges2.tsv` 里没有以 `protocol.mbt:306` 为调用方的行（`p1-run.txt` 末段）。
  - 被写的实现 `ScheduledTriggerEngine::on_schedule_timer`（TR-036）在图里是节点，但 P1 的五组入口都到不了它。
  - 这是 P1 在派发上的盲区。规则若放在 `schedule_timer` 一处，P1 要另有办法看到这一处。
  - 同一盲区也在 `apply_computation_output` 里：经 `AsyncTaskLifecycleHook` 的 `on_sync_output_produced` 与 `on_async_scheduled` 写任务表（2.2），P1 的边表看不到。这两处交第 (2b) 步。
- **(d) `ensure_entity_row_by_key_in_tx` 与首批的 `ensure_group_host_by_key`：同一处请求，两个声明。**
  - P1 报出两者：前者不含五个检查之一；后者的检查是手写的 `match`（`protocol.mbt:790`–`:800`），也不是五个检查之一。
  - 规则只要放在其中一处：放在私有的 `ensure_entity_row_by_key_in_tx`，就要把属主传进去。
- **(e) `apply_computation_output`：报出，但本批的分支无越出。** 报出是因为方法体里没有五个检查之一。它的越出都在交出去的分支里：`RecordPatch` 交首批 2.3；`Mutations`、`AsyncScheduled` 与经钩子的任务表作废属第 (2b) 步。
- **(f) 四个由 2.4 加闸的报出（TR-146、TR-148、TR-149、TR-163）。** P1 报出它们，只因为方法体里没有五个检查之一；它们写的对象不在四种请求里。两边在这些行是否相等，取决于第 (6) 步把它们的请求种类并入之后，它们调用的是不是同一处规则。

其余停止点两边一致：都不报，事实表也没有越出。

## 5. 孪生与判断数

按设计第 6 节：一个写声明计 1 个判断；孪生行（请求部分的种类与「由谁选定」都相同）合计 1 个。

| 组 | 声明 | 相同之处 | 判断数 |
|---|---|---|---|
| T1 | `update_owned_property`、`atomic_delta_owned`、`compare_and_set_owned`、`compare_and_set_relation_owned` | 记录、行、列三种，都由 handle 选定；记录与每一列都对照属主的 `Property`/`Properties` 目标；CAS 的 `expected_*` 只进 WHERE，不是写的请求部分 | 1 |
| T2 | `atomic_compare_and_set_internal_state`、`atomic_increment_internal_state` | 写的对象是 `_RealDictionary_` 的一行与值，键与值都由 handle 选定，只查前缀 | 1 |
| T3 | `ensure_entity_row_by_key_in_tx` 与首批的 `ensure_group_host_by_key` | 实体、宿主建行的键列、列三种，值都是 `ensure_group_host_by_key` 从 handle 收到后原样传入（`protocol.mbt:805`–`:807`）；首批已为后者计 1 个判断 | 0 |
| 其余 | 12 个声明，各自的请求种类或「由谁选定」两两不同 | 例如：`lock_internal_state` 的值固定、只在 PostgreSQL 上写；`update_owned_entity` 与 `delete_owned_entity` 差「列」一种；`create_owned_relation` 与 `delete_owned_relation` 差「列」一种 | 12 |

合计 19 行，14 个判断。

## 6. B1 重算

- **比例。** 首批 6 行 6 个判断，本批 19 行 14 个判断，合计 25 行 20 个判断。
- **第 (2a) 步的剩余行数：20。**
  - 首批 B1 的 39 行减去本批 19 行。
  - 剩下的 20 行都是 P1 迁移组的报出：迁移组报出 21 个，减去首批的 `apply_migration_computation_output_in_tx`（`p1-run.txt` 的 `== group migration`）。
  - 结果：⌈20 × 20 ÷ 25 ÷ 20⌉ = ⌈0.8⌉ = **1 步**。
- **第 (2b) 步的剩余行数：14**（同首批第 6 节）。结果：**1 步**。
- **与首批 B1 的比较。** 首批之后估 (2a) 2 步、(2b) 1 步，本批之后剩 (2a) 1 步、(2b) 1 步，与估计相符。

## 7. 给主 agent 的问题

- **Q1。** `advance_external_process_fence`（TR-163）进排除表，还是按 D-19「内部状态键、定时器与围栏」加闸并入请求种类？事实与两处设计文字见第 3 节。本批的排除表没有写它。
- **Q2。** N4 类（N-53 (1)）是否也包括 `Relation` 目标：由另一条 `Property` 绑定声明的关系属性，是否在 `Relation` 目标的允许集里？涉及 `create_owned_relation` 与 `update_owned_relation_by_id`（第 4 节 (b)）；`Schema::compile` 接受这样一对绑定（N4r）。
