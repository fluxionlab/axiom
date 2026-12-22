# 工作者提案（第 51 圈 A 路，M-04 第 (6a) 步的后半：替计算写入的单一授权规则与运行期的汇点）

本文件只是改动与验证的索引。判据：设计 D-19（不含「内部状态键的命名空间」）、D-11 (iii)(iv)、D-13 (iv)、R-11，第 6 节 M-04 (6) 与 (6a)，契约 1 A 类第 (8) 段；任务文件 P-22 补充结论 4、5；账本 N-66 (1)(2)(5)、N-84、N-85、N-86。前半（卡片 4）的提案在 `../lane-a/`，那里的代码、测试与记录没有改。`E/` 指本目录。

| 提交 | 内容 |
|---|---|
| `aeec576` | 红测试，只有 `src/computation_write_authorization_test.mbt` |
| `cc6e9c7` | 修复与其余新测试；产品代码在此定稿（台账的 `fix-commit`） |
| `bbcd3ee` | 只加一个测试块（交回的补丁，见第 1 节）；`src/` 在此定稿 |
| 其后 | 证据、台账、登记、本文件与 `retro-entry.md` |

## 1. 规则

`src/runtime/write_authorization.mbt` 的 `authorize_computation_write(cap, schema, table_map, owner, request)`：对声明的纯判定，不读库，不收存储句柄。`owner` 是钉住的目标，`request` 是调用方选定的部分（六种）。放行无返回值；拒绝报 `DerivedFieldWriteForbidden(entity, field)`，整行一级 `field = "*"`；记录没有的列报 `UnknownProperty`。

| 请求 | 放行的条件 |
|---|---|
| `EntityRows(entity, columns)` | 目标是这个实体；每一列是它的列，不是内联外键，不归别的声明；手工序列列（`allow_manual_value`）除外 |
| `RelationLinks(relation, columns)` | 目标是这个关系；每一列是它的列，不归别的声明 |
| `RecordColumns(record, columns)` | 列不为空，都在单列或多列目标里。删宿主行就是写 `_isDeleted_` |
| `GroupHost(entity, key_columns, columns)` | 目标是这个实体上的一列；它的绑定声明 `auto_create_host`；键列与列都恰是声明的 `KeyEquiJoin` 宿主列；这些列不归别的声明，外键所属的关系没有计算声明它 |
| `GlobalValue(key)` | 目标是这个字典键 |
| `ProcessFence(process, entity, columns)` | 没有计算在运行；过程已声明，宿主是它的宿主，列恰是它的围栏列 |

**在哪里查**（N-53 (2)）：

- 上下文的 13 个写方法各在方法开头查，在写入与记账之前。传入的 map 与数组先复制，判定与写入用的是同一份。
- 调度器应用计算交回的输出之前查一次：补丁（`Properties` 与 `Property` 目标的补丁和值）、全局值。补丁不复制：`apply_record_patch_in_tx` 开头取一次列名，授权的与写入的都是这一份，读旧行之后加进补丁的列写不到（变体 E5、E6）。`Property` 目标的值改走补丁那一路，少了两处写汇点；写入的结果不变，只有越出时那句错误的文字随之不同（第 3 节 `outsider43`）。
- `hard_delete_host_in_tx` 与 `ensure_entity_row_by_key_in_tx` 各只有一个调用方，由调用方查。

**(6c) 怎样接**：规则与请求类型公开、带能力参数，`src/migration` 传 `controller.storage(cap)` 的 `schema`、`table_map` 与 handle 的 `target()`，在应用输出的位置把拒绝转成 `ComputationFailed`。入口的形状不需要再改。

## 2. 修改的文件

- **产品**：`src/runtime/write_authorization.mbt`（新）、`protocol.mbt`、`scheduler.mbt`；`src/core/schema.mbt`、`compile.mbt`（`Schema::accepts_manual_value`）；能力实参三处：`src/computations/agg_common.mbt` 两处，`src/async_computations/external_process.mbt` 一处；`src/runtime/moon.pkg` 给白盒测试加一个导入。五个旧检查与 `reported_target_is_declared` 删去。
- **公开接口**（`population-additions.md` HX-151–HX-155，`E/signature.diff`）：新增规则、请求类型、`Schema::accepts_manual_value`；`ensure_group_host_by_key` 与 `advance_external_process_fence` 加能力参数。
- **既有测试**：只补能力实参，三处（`test-changes.md`「M-04 第 (6a) 步」）。`src/runtime/v2_properties_and_routing_test.mbt` 没有改。
- **新增测试**：六个文件（同一节与「新增测试文件」）。
- **台账**：`docs/escaped-defects/2026-12-22-computation-writes-columns-and-hosts-it-does-not-own.md`。

## 3. 验证命令与结果

PATH 按 AGENTS.md；PostgreSQL 只用 `127.0.0.1:55439` 的隔离库；在仓库根目录运行。`<暂存>` 是仓库外的一个目录。

| 检查 | 命令 | 结果 | 输出 |
|---|---|---|---|
| 先红 | `TMPDIR=<暂存> RED=aeec576 bash E/red.sh` | 49 块失败 26 块，都是断言失败，native 与 js 相同；两个最近的既有测试 green | `E/red/` |
| 后绿 | `TMPDIR=<暂存> RED=aeec576 STEP=bbcd3ee bash E/green.sh` | 六个新文件全部通过，native 与 js（`src/core` 另跑 wasm-gc）；红测试文件与红提交相同 | `E/green/` |
| 变体 | `python3 -I E/mutations.py "$PWD" bbcd3ee <暂存>` | 85 个变体，82 个被抓到；3 个等价，理由在输出里；不改的一份通过 | `E/mutations.txt` |
| `ci.sh` | `bash scripts/ci.sh` | 退出码 0；`bbcd3ee` 上 wasm-gc 87、native 1049、js 1016（前半 85、984、951，差数就是新增的测试块） | `E/ci.txt` |
| P1 | `TMPDIR=<暂存> bash E/p1/run.sh cc6e9c7` | (6a) 范围内报出 0；其余 19 个见第 6 节第 11 条；三张输入表 `stale=0` | `E/p1/p1.txt` |
| 模块之外 | `python3 -I E/outsider51.py <提交> <native\|js> <暂存>/o51` | E1、N7 编译不过；E3 两种情形与 E4 被拒，没有新连接、没有新宿主行；声明了的对照 C4 照旧；native 与 js 相同 | `E/outsider/` |
| 普查 | `bash E/census.sh cc6e9c7` | 第 5 节 | `E/census.txt` |
| 编译事实 | `TMPDIR=<暂存> bash E/probes/facts.sh` | 第 6 节引用 | `E/probes/compile_facts.txt` |
| 不得退化 | `bash E/run-gates.sh cc6e9c7 <暂存>` | 没有退化；与前半在 `36d36f6` 上的输出逐份对照，差别见表下 | `E/gates/compare.txt` |

P1、模块之外、普查、编译事实与「不得退化」取自 `cc6e9c7`；`bbcd3ee` 与它只差一个测试块（`git diff cc6e9c7 bbcd3ee -- src`）。

**契约 3 B 类**（`E/rev-compare.txt`，命令是 `evidence/cycle-40/lane-a/rev_compare.py`）：本步前后都是与基线相同 125 个、范围外差异块 51，本步没有带来新的差异块。

「不得退化」里与前半不同的各份：

- `m04-initial`：17 个符号未加闸的从 1 降为 0（TR-158）。
- `new-pub-lines`：多出的五个符号都对到 HX-151–HX-155，没有报缺。
- `outsider43`：只差一句错误的文字，「RecordPatch attempted …」变为「output attempted …」，因为值与补丁现在走同一条路。类型、计算 id、列与记录不变。
- `b7`（铸造点）：多两处铸造，经它们上溯到的公开函数从 105 个变为 113 个，多出的是内建聚合各 handle 的 `resolve_target_ids` 与外部过程引擎的钩子；裁定在第 (8) 步重跑时做。
- `gates38`：逐行看过全部差别，只有四类：diffstat、行号与暂存路径；`.mbti` 里 HX-151–HX-155 的几行；其中带 `@kernel.Cap` 的行从 68 变为 71；六个新测试文件（「规则 1–3 与 1–5 结果不同的文件」因此从 111 变为 112）。反向比对的「不同」照旧 109 个。
- `closure`：残差 0，配对不符 0。提交时未取走的事件从 6 条变为 7 条，多的一条是本步白盒测试直接经上下文写的（`properties:Doc.[a]`），不经调度器。
- `mut50.py` 只跑了涉及写方法与输出应用的 25 个变体（`gates/mut50-part-cc6e9c7.txt`）：22 个被抓到；3 个没有，与第 50 圈相同（围栏方法不记账、`compute_full` 自己返回 `FullRecomputeFallback`、自动建出的宿主事件不复制）。第 50 圈没有被抓到的三个迁移窗口变体（`Value`、`RecordPatch`、次序）现在被补充测试抓到。整套由验收者跑（N-84 (6)）。

## 4. P2：每种请求的红测试与正对照

场景文件是 `src/computation_write_authorization_test.mbt`（两库；下表引块名里的字）。「穷举」指 `src/runtime/write_authorization_wbtest.mbt` 第一块，「规则用例」指它的第四块。

标「修复前已拒」的一行，旧检查在 `9174d67` 上已经拒绝，红测试写不出来；它的判别由变体给出（去掉这个条件，测试变红）。

| 事实表的一行 | 越出 | 合法写入 |
|---|---|---|
| 实体：建、改、按键、删（c40 2.2；c41 2.1） | 「creating / updating / upserting / deleting … does not own」；修复前已拒，变体 A4、A33 | 「creating an owned row with its own columns」「updating …」「upserting …」「deleting an owned row is accepted」 |
| 实体的列：内联外键，关系没有计算声明 / 由另一条计算声明（E3、E3u、E3k） | 红：建、改、按键各两块；「an empty foreign key」；异步同步返回、送达各一块 | 同上；拥有该关系的计算写它的连接：「the computation that owns a relation whose foreign key is on another entity」 |
| 实体的列：另一条绑定拥有（N4）、围栏列、定时触发器的列 | 红：建、改、按键、异步 | 同上，含手工序列列 |
| 关系：建、改、删 | 「writing links … does not own」；修复前已拒，变体 A7、A34 | 「writing links of an owned relation with its own columns」 |
| 关系的列：另一条绑定拥有（N4r） | 红：建、改 | 同上 |
| 单列与多列目标的列（TR-159–TR-162；含内联外键、`_isDeleted_`） | 「a computation of one column writes no other column」；修复前已拒，变体 A8–A11 | 「the computation of one column writes it on an entity and on a relation」 |
| 调度器应用的补丁：别的列、外键、`_isDeleted_`（F-16） | 「a record patch …」三块；修复前已拒，断言钉住错误的归属与文字；变体 E1、E3、E4 | 「outputs within the declared target are written」 |
| 全局键：上下文写入、`Value` 输出 | 「a computation of one dictionary entry writes no other entry」；修复前已拒，变体 A28、A35 | 同一块里写自己的键 |
| 宿主建行：没有声明 `auto_create_host`（E4） | 红：「when its declaration does not allow it」 | 「creates the host row its declaration allows」 |
| 宿主建行的键列：与声明不同（E1、E4） | 红：「by a key its declaration does not name」 | 同上；「keys by id」「keys by the foreign key of a relation no computation owns」 |
| 宿主建行的键列：归别的声明 | 红：另一条绑定的列、围栏列、别的计算的关系的外键（N1） | 同上 |
| 宿主建行：声明之外的列（E1 的 `note`） | 经公开入口到不了：两处内建调用只给键列，应用直接调用编译不过。规则用例五例、变体 A20–A23；模块之外的 E1 | 同上 |
| 围栏（TR-163，N7） | 应用直接调用编译不过（模块之外的 N7）；规则用例六例，变体 A29–A32、A36 | 规则用例一例；既有的外部过程测试 |
| 行由 handle 选定（`match_exp`、`id`、端点、`link_id`） | 不越出目标的记录，穷举按「变化的对象属于哪个记录与列」核对，与选哪一行无关 | — |
| 定时器（TR-145，N6） | 归 (6b)，见第 6 节第 1 条 | — |
| 内部状态键（TR-146–TR-149）、迁移 | 归 (6b)、(6c) | — |

**规则放行 ⇒ 实际写入在允许集内**（N-84 (5)）。穷举一块对 schema 里每条绑定的目标与没有目标（17 个）、12 个写方法的 13 种写法、每个记录、列的各种取法逐个执行：19,652 个请求，放行 193 个；第 13 个写方法 `set_owned_global_value` 在第二块。允许集是一张手写的表，不经规则与 `is_derived_field`。断言两件事：放行当且仅当表允许；放行之后，库里前后快照的差异都在表内。存储按 schema 连带写入的（级联、视图成员、列默认值、状态机初始值）不属于请求，在表里按来源单列。

## 5. 普查（`E/census.txt`）

- **谁问规则**：上下文的 13 个写方法与调度器的两处输出应用，没有别处。`src/runtime` 的写汇点逐个标了所在函数（第 7 节），不经规则的只有 `hard_delete_host_in_tx`、`ensure_entity_row_by_key_in_tx`（见第 1 节）与不替计算写的入口。
- **属主从哪里来**：

  | 位置 | 值 | 来源 |
  |---|---|---|
  | `scheduler.mbt` 三处 `with_owner_scope(Some(target))` | `handle.target()` | 钉住的声明值；状态机报告别的列集时是核对过、去重的列表 |
  | `migration/keyset_batch.mbt` 两处、`recompute_executor.mbt` 一处 | 同一份已解析 handle 的 `target()` | 同上 |
  | `async_computations/engine.mbt` `handle_async_return` | 引擎登记时复制的定义目标 | 每次使用前由 `pin_refusal` 核对：键与一条声明的异步绑定相同，即记录相同、列集相同。列序或重复可以不同，规则对两者不敏感 |
  | `for_runtime_hook`、`computations/scoped_sequence.mbt` 两处 | 没有属主 | 规则只放行围栏请求；围栏方法自己还要求上下文属于钩子，`scoped_sequence` 的两处过不了这一句 |

- **宿主建行**（N-80 (4)）：`ensure_entity_row_by_key_in_tx` 只由 `ensure_group_host_by_key` 调用，后者只由 `agg_common.mbt` 两处调用。没有别的到达路径；两处建出的宿主照旧进入传播。
- **内建 handle 从绑定取用的授权参数**（第 6 节重新派生）：`auto_create_host` 与 `join_key`（`Min`、`Max`、`LatestBy` 先取规格里的）。规则都从已编译 schema 的绑定重新取，不用 handle 手里的。`target` 与 `id`：前者已钉住，后者的命名空间归 (6b)。
- **「目标相同」只有一种定义**（复评 c46 (A4)）：非测试代码里比较目标都经 `source_key` / `canonical_key`（第 8 节），两者是同一处编码；前半的 `census.sh` 在本步提交上重跑：去掉 `ComputationTarget` 的 `Eq` 之后，报错的只有三处测试断言，其中一处是本步白盒测试新增的；三处都去掉后整个模块通过检查（`E/census-keys.txt` 第 5、6 节）。

## 6. 偏离、设计没有写明的取舍与请主 agent 知悉的事

1. **TR-145 归 (6b)**（N-85 (1)）。`schedule_timer` 要核对的不只是 `trigger_key` 的命名空间，还有请求里由调用方选定的宿主记录 `record_name` 与 `record_id`：计算今天可以为不属于它的记录排定或取消触发器。
2. **宿主键列归别的声明时失败关闭**（N-85 (3)）。编译接受这样的声明（`E/probes/compile_facts.txt`：键列归另一条绑定、归围栏都 accepted），所以拒绝发生在第一次建宿主时，不在编译时。全树被拒的合法写是 0，R-11 走「全树通过」一支。
3. **手工序列列放行建行、改行、按键三种**（N-85 (6)）。事实：`ScopedSequence` 只在宿主的 Create 事件上校验并登记手工值；整体属主改行时带的序号没有校验。这是现状，不是本步造成的。
4. **错误的归属**（N-86）。计算自己调用上下文方法越出，原样抛 `DerivedFieldWriteForbidden`；计算交回输出、由框架应用时越出，转成 `ComputationFailed`，带计算 id，文字含 `unowned property`、列与记录。只转规则自己这一次判定的拒绝。按字面读，异步计算交回的行（`SyncEntityRecords`、送达结果）与 `Transform` 回调交回的行由框架经上下文方法写，错误照原样抛出，不带计算 id；不阻塞，若要同样归属，在那几处加同一个转换即可。
5. **合并记录的输入按它自己的列判断。** 几个输入共用一张表，表里有别的输入的列；规则与存储一样把它们当作不存在的列。
6. **围栏方法保留原有的前置检查。** `advance_external_process_fence` 先看上下文是不是钩子的、按过程名找声明，再问规则。规则只知道「没有计算在运行」，分不出钩子的上下文与别的没有属主的上下文（`scoped_sequence` 的两处），分开它们的是方法的第一句。所以去掉这个方法里对规则的调用，行为不变（变体记作等价）；规则在这里的作用是让 P1 停在它上面，并让 (6c) 与别的调用方走同一处判定。
7. **补充测试块之二不可达**（N-84 (4)「异步回写全局值的次序」）。属主是 `Global` 时，唯一获准的写方法 `set_owned_global_value` 不报事件，别的写方法都被拒（穷举），所以回写全局值时窗口恒为空，「窗口先于全局值事件」没有能区分的输入。没有造测试；`mut50.py` 里对应的变体是等价变体。之一与之三各有一个文件（变体 G1–G4）。
8. **附带发现，不属本步**：一个物理列可以有两个属主。`Property(Both.p)` 与 `Property(In1.p)`（合并实体与它的输入）、`Property(View.p)` 与 `Property(Base.p)`（视图声明了同名列时）同时绑定，编译都接受；同样，`Entity(In1)` 与 `Property(Both.p)` 接受。规则对后者按「归别的声明」拒绝整体属主写 `p`，对前两者两个计算都能写。要不要在编译期拒绝，请主 agent 定。
9. **附带发现，不属本步**：`src/async_computations/engine.mbt` 的 `declared_target` 与本步的 `ComputationTarget::of_binding_target` 内容相同。
10. **残余**：编译之后 `Schema` 的公开数组与 `table_map` 仍可由模块内代码改动（OOS-09、OOS-11），规则依赖它们不变。
11. **P1 里仍被报出、不属 (6a) 的声明**（`E/p1/p1.txt`，全部入口 19 个）：迁移 11 个归 (6c)；内部状态键 4 个（TR-146–TR-149）归 (6b)；`upsert_scheduled_trigger_in_tx` 与 `cancel_scheduled_trigger_by_key_in_tx` 替计算写入的一路是 `schedule_timer`，归 (6b)；两个引擎的 `before_commit` 也调用它们（不替计算写入），所以 (6b) 之后仍会被报出。余下两个没有步认领：`insert_pending_task_in_tx`、`invalidate_unapplied_in_tx`，是引擎为异步计算排定、作废它自己的任务，写的是声明推出的任务表（D-12 A1 已核对），不是计算目标里的对象。N-62 (4) 写明加检查之后仍被报出时按实际输出再定，请在 (6c) 派发之前定它们的去向。运行期入口一组 `p1t.py` 退出码 3，原因只是排除表里 10 个迁移声明从运行期入口到不了。
12. **`schema_declares_async_computation_on`（HX-142）不再有调用方。** `resolve_schema_handles` 改为取回声明的目标。没有删：它是已登记的公开符号，去留按 HX-142 一行由第 (8) 步裁定。
13. **第三个补能力实参的测试文件。** `src/runtime/computation_recorded_events_wbtest.mbt` 是第 50 圈锁定的 52 块所在的文件之一，N-85 (4) 点名的两个文件里没有它。`advance_external_process_fence` 加能力参数后它编译不过，只补了这一个实参，断言没有改（`E/restore.txt`）。
14. **带入各项的位置。** N-53 (2)：第 1 节「在哪里查」。N-54：第 1 节的表第一、二行，第 4 节 N4、N4r 两行。N-55 (2)：第 4 节围栏一行。N-56（`ComputationContext::new` 的属主副本）：`src/runtime/write_authorization_wbtest.mbt` 第三块，变体 D6。N-80 (4)，即第 50 圈带入的第一项：第 5 节「宿主建行」。带入的第二项（被拒的写不产生事件、不留在账里）：场景的断言都含被传播的事件，另有「a computation continues after a refused write …」一块，计算吞下拒绝后继续写，只有被接受的写被传播。复评 c46 (A4)：第 5 节末条，与 `computation_declared_target_pinning_test.mbt`。
