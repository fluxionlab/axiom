# 运行期复评 c51 · 取数与试跑

读的是任务分支顶端 `5728649`（产品代码与 `c91a715` 相同）。运行都在评审自己暂存子目录里这个提交的克隆上做，PostgreSQL 用隔离容器 `127.0.0.1:55439`。
提速研究占用隔离库期间，只跑单个测试文件，没有跑全量与 `ci.sh`。

## 1. (A) 有序序列的计数键

### 读码

- 键：`"__axiom_seq__:" + 序列名 + ":" + 作用域 JSON`，两处拼接：`src/computations/scoped_sequence.mbt:1817`、`src/migration/recompute_executor.mbt:4989`。
- 写入来源六处：
  1. 内建 handle 在自己的上下文里分配（`allocate_steps_in_tx_for_spec`，`scoped_sequence.mbt:2101`）；
  2. TR-070 `ScopedSequenceHandle::reserve_sequence_range_in_tx`，用调用方给的上下文；
  3. TR-071 `ScopedSequenceHandle::reserve_sequence_range`，用调用方给的 `ERStorage` 与 driver，自建不带属主的上下文；
  4. TR-072 `reserve_sequence_range`，规格整个由调用方给，自建不带属主的上下文；
  5. 迁移的播种 `seed_scoped_sequences_in_tx`；
  6. 任一计算经上下文的 `atomic_*_internal_state`（只核对 `__axiom_` 前缀）。
- 名字：`Schema` 校验时按标识符核对（`src/core/schema.mbt:2534`），所以声明过的名字里没有冒号，键对声明过的名字没有歧义；第 4 处的规格不经这项核对，名字可以是任意字符串。
- 唯一性：没有任何检查。`enforce_theorem_1_unique_owners` 只查绑定 id 与目标。
- 作用域为空的规格编译拒绝（`schema.mbt:2535` 起），handle 的工厂也拒绝；只有第 4 处能用它。
- 参考实现（`interaqt`，只读）的用法文档允许有意共用名字。axiom 的文档、README 与测试里都没有这种用法。

### 基线上的探针（`01-a-base-output.txt`，两库相同；探针在 `probes/`）

| 探针 | 结果 |
|---|---|
| 两条声明同名、规格相同 | 编译接受；1、2、3 交替 |
| 两条声明同名、各自从自己的旧行播种；`InvB` 已有 2 | 编译接受；`InvA` 得 1，`InvB` **又得 2** |
| 上一行的对照，名字不同 | `InvB` 得 3 |
| 同名、步长 1 与 10 | 编译接受；1、11、12 |
| 同名、作用域分别取 `tenant` 与 `region` | 编译接受；两个不相干的作用域共用一个计数器 |
| 应用的计算经 `atomic_increment_internal_state` 加 500 | 接受；声明的序列下一个号 502 |
| TR-072 步长 1000、初值 900；TR-071 步长 50；TR-070 在别的计算里步长 7000 | 都接受（第 42 圈 N8 重跑，结果相同） |

### 试改（`01-a-trial.diff`，只作参考）

1. 编译拒绝同名的第二条声明（`DuplicateName`）。
2. 计数键经一个编码函数：`__axiom_state__:<键族>:<属主长度>:<属主>:<子键>`。
3. 上下文的四个内部状态方法与 `get_global_value`：计数器键只许属主绑定声明的那个名字。
4. TR-071、TR-072 要求规格等于声明的那一条，上下文以那条声明的目标为属主。
5. 分配与播种在新键不存在时查旧键，存在即失败关闭。

逐处来源的结果（`01-a-trial-output.txt`，两库，native 与 js）：

| 来源 | 按声明写 | 越出 |
|---|---|---|
| 1 内建分配 | 照旧（序列的既有测试通过） | — |
| 2 TR-070 | 以声明的序列为属主的上下文：照旧（`v2_sequence_range…` 改写后的 E 段） | 在别的计算里：`DerivedFieldWriteForbidden` |
| 3 TR-071 | 得 4，接着的创建得 5 | 步长 50：`ComputationFailed` |
| 4 TR-072 | 得 3 | 步长 1000、初值 900：`ComputationFailed` |
| 5 迁移播种 | `Max`、`Replace` 两种照旧（`execution_contract_wbtest.mbt`） | — |
| 6 应用的计算 | — | `DerivedFieldWriteForbidden`，下一个号 2 |

同名声明的四种写法都在编译期被拒，`Schema::new` 里内联声明的同样（`zz_c51_schemanew_test`）。

### 旧格式的计数

- 旧键存 41，只换编码不查旧键：下一个号 **1**，两库相同。
- 迁移 `Max` 播种同样：`execution_contract_wbtest.mbt` 先存旧键 50，期望 52，得 28。
- 加上第 5 条：两处都失败关闭。换一个从未调用 `setup` 的控制器再跑，照样失败关闭（探针现在的写法）。
- 复评 c46 的原文「内部状态的读取遇到不带标记的键，失败关闭」照字面实现不会触发：读取按新格式的完整键找一行，不会返回旧键的行。设计已改写。

### 既有测试（native，逐个文件，`01-a-trial-files-native.txt`）

- 涉及序列的文件里，不改就失败的有三个（第一次提交写成两个，漏跑了 `src/core`）：
  - `src/core/accepts_manual_value_test.mbt`：三条声明同用 `seq` 一个名字，两个测试块报 `DuplicateName`。各取不同的名字之后通过。
  - `execution_contract_wbtest.mbt`：一处旧键字面。改用编码函数之后通过。
  - `v2_sequence_range_and_realtime_timer_test.mbt`：区间预留一块用了 11 个没有声明的规格。改写（`01-a-trial-tests.diff`）之后通过：能声明的声明在宿主上，两处自建的上下文补属主，作用域为空的一段删去。这份改写只为试跑，正式的由第 (6b) 步按第二类裁定。
- 换编码之后静默变空、照样通过的断言三处：`kill_resume_contract_wbtest.mbt` 两处按 `LIKE '__axiom_seq__:kitem_seq:%'` 查库与更新，`scoped_sequence_host_boundary_test.mbt` 一处按 `LIKE '__axiom_seq_%'` 查库。读码加上试改上照样通过得出。
- SQLite 的 `LIKE` 默认不分 ASCII 大小写，按前缀清缓存会删到只有大小写不同的 id。两个 SQLite 驱动都打开了 `case_sensitive_like`（`src/driver/sqlite_stub.c:218`、`sqlite_js.mbt:24`），所以不成立。

### 没有跑的

全量测试；别的键族上「没有绑定在运行的上下文，允许集为空」；同名声明各带 `Replace` 播种的迁移（同名被拒之后到不了）。

# 第 2–8 节怎样读

- 试改依次叠在 (A) 的试改上：(G)、(E)、(C)、(F)、(H)。每份 `*-trial.diff` 只含那一项的产品代码，都只作参考。
- `*-output.txt` 里 `base` 是 `5728649`，`trial` 是该项试改之后。都是 native，SQLite 与 PostgreSQL。js 在最后的试改上又跑一遍，在 `10-js-on-trial.txt`；基线没有在 js 上跑。
- 探针在 `probes/`。

## 2. (B) 两个裁定批并行

`02-b-lanes-trial.txt`、`02-b-trial3.sh.txt`。

- 用现有输入重新生成 `population.md`，与仓库里的逐字节相同，所以生成器可以作裁判。
- 两批都往 `classified.py` 追加：冲突。
- 每批一个输入文件，合并后重新生成：两种合并次序都与串行逐字节相同，违例 0。
- 不重新生成、直接用 git 合并的结果：没有冲突，但「已归类」「未归类」的计数行是错的。
- 复评另加的一种：一路在 `classified.py` 里原地重裁 14 行并新裁 20 行，另一路新裁 20 行。结果同上。
- `population-additions.md` 没有试跑：它是手写的，行相邻（HX-131、HX-140 起），按读文件的结果归同一批。

## 3. (G) 一列两个属主，与点名写却写不进的列

`03-g-output.txt`、`03-g-trial.diff`，探针 `zz_c51_owners_test`、`zz_c51_keys_wbtest`。

同一组事实依次加 5、3、9，一条绑定取 `Max`，另一条取 `Min`：

| 声明 | 基线 | 试改 |
|---|---|---|
| 合并实体与输入（两种次序）、多层合并与输入、视图与基表、两个重叠的视图 | 接受；列依次为 5、3、9，即后写的值 | `DuplicateDerivedOwner` |
| 谓词互斥的两个视图 | 接受；两边各自正确；行离开两个视图之后旧值留着 | `DuplicateDerivedOwner` |
| 对照：一个属主；一个属主在视图上；两个输入各一个属主 | 接受，值正确 | 不变 |

16 种键的声明：基线全部编译通过，其中 9 种此后每次写都被拒；试改上这 9 种在编译期被拒，其余 7 种不变。

编译接受 ⇒ 运行期写得进去（探针 `zz_c51_viewkeys_wbtest`，用到 `zz_c51_keys_wbtest` 里的一个函数）：键列是关系的外键，计算与关系分别挂在基表、视图、合并实体、合并的输入上，16 种组合。试改上没有一种是「编译接受而写被拒」。运行期那段核对里放标记跑 8 个既有文件，进入 0 次。

## 4. (E) 手工给的序号

`04-e-output.txt`、`04-e-trial.diff`，探针 `zz_c51_manual_test`。

- 建行：手工值照旧接受，`NaN` 被序列拒绝（两边相同）。
- 改行、按键 upsert 到已有的行：基线把 1 改成 900、901、空、`NaN` 都接受；`NaN` 在 SQLite 上存成空，在 PostgreSQL 上存成 `NaN`。试改上都拒绝，行不变。
- 交来相同的号、不带号、改别的列：两边都接受。
- 内建 `Transform`，实体与关系：来源的编号由 41 改 42、由无改 7，基线覆盖，试改拒绝。两种写在同一个事务里时先被拒的是实体，看不到关系一侧，所以另跑了一次只由关系的 `Transform` 传编号的（输出里 `ML` 开头的行）：关系一侧自己也被拒。这一次在全部试改之后跑，错误因此是 `ComputationFailed`。
- 按 id 改关系行（`MR` 开头的行，两库）：基线把 1 改成 900、改成空都接受，试改拒绝；相同的号连同别的列一起交来，两边都接受。

## 5. (C) 全局值的事件

`05-c-output.txt`、`05-c-trial.diff`，探针 `zz_c51_global_test`、`zz_c51_global_migration_wbtest`。

`g2` 由 `g1` 推出。一次运行里 `g1` 被写成 5：

| 来源 | 基线 | 试改 |
|---|---|---|
| 同步：写后返回 `Skip`、`Mutations`、相同的 `Value`；同值写两次后 `Skip` | `g1` 有值，`g2` 为空，事件 0 个 | `g2` 为 50，事件 1 个 |
| 同步与送达：写 5 后返回 `Value` 6 | `g2` 为 60，事件 1 个 | `g2` 为 60，事件 2 个，按次序 |
| 异步：当场计算后 `Skip`；`Resolved` 后 `NoOp`；送达后 `NoOp` | `g2` 为空，事件 0 个 | `g2` 为 50，事件 1 个 |
| 对照：只返回 `Value`（同步、送达） | 事件 1 个 | 不变 |
| 迁移重算应用输出：写后 `Skip`、相同的 `Value` | 事件 0 个 | 事件 1 个 |

迁移一侧是直接调用应用输出的函数，不是跑一次完整的迁移。试改没有把迁移自己那一份事件的构造并进来。

## 6. (F) 拒绝归属到谁

`06-f-output.txt`、`06-f-trial.diff`，探针 `zz_c51_outputs_test`。计算交回的行里多带一列，这一列归另一条计算拥有。

`Transform` 的数据与事件两种轨道、`KeyedProjection`、异步当场应用、异步送达后应用，实体与关系各一次，共 10 种。基线都报 `DerivedFieldWriteForbidden`，试改都报 `ComputationFailed` 并带计算 id；两边行数都是 0。

完整的迁移（`Y` 开头的行，探针 `zz_c51_migration_owner_wbtest`，两库）：第二版的计算交回的输出多带 `tagged` 一列。

| 重算的计算 | 基线 | 试改 |
|---|---|---|
| `Transform` | `DerivedFieldWriteForbidden`，行不变 | `ComputationFailed`，行不变 |
| `Property` 目标，返回 `RecordPatch` | **接受，`tagged` 被写成 `forged`** | 同左（试改没有动迁移的写） |
| `KeyedProjection` | `UnrebuildableComputation` | 同左 |

## 7. (H) 任务与触发器的写

读码（`5728649`）：
- `insert_pending_task_in_tx` 的唯一调用方是 `on_async_scheduled`，`invalidate_unapplied_in_tx` 的调用方是 `on_sync_output_produced` 与公开的 `invalidate_unapplied_tasks`。三处在调用之前都核对准入，表名取自放行的定义。
- 宿主 id 来自调度器解析宿主的结果，而异步定义的 `resolve_target_ids` 由应用给，所以它不只由声明和事件决定。
- 定时触发的键是 `spec:<声明名>:<记录 id>`，外部过程超时的键是 `extproc:<过程名>:<记录 id>:<围栏>`。两种声明名都经 `assert_valid_identifier` 与重名核对。外部过程暂存的命令由它自己的钩子从已编译的过程与事件得出。

作废的范围（`07-h-output.txt`、`07-h-trial.diff`，探针 `zz_c51_invalidate_test`）：`a`、`b` 两行各有一个未送达的任务，随后 `a` 当场算出结果。

| 目标 | 基线余下的任务 | 试改 |
|---|---|---|
| `Property`（对照） | `b` | `b` |
| `Properties` | **没有** | `b` |
| `Global`，经公开方法给出一行的范围（只跑 SQLite） | 删掉 1 个，余 0 | 报错，余 1 |

同一个探针的第一版没有给 `Properties` 的定义解析宿主的回调。那时改动依赖列之后，计算一次也没有再运行，也没有任何报错（账本 OOS-28）。那一版的输出没有存档。

## 8. (D) 聚合回调改坏收到的记录

`08-d-output.txt`，探针 `zz_c51_predicates_test`；native 在基线上跑，js 在试改上跑，结果相同。六种聚合各带一个回调，前后各有一条按事件的计算记下收到的事件；对 `Src` 建三行、改一行、删一行。回调改坏记录与不改坏，各运行 36 次；别的计算收到的与被传播的事件，15 行逐字相同。

## 9. 既有测试在试改上

- `09-view-and-merged-files-on-trial-g.txt`：(G) 之后，涉及视图或合并实体的 57 个文件，native，逐个文件。
- `09-existing-files-on-trial.txt`：全部试改之后，涉及授权、`KeyedProjection`、`Transform`、异步行、全局值与作废的 70 个文件，native，逐个文件。68 个通过。没有通过的两个文件共 9 个测试块（文件末尾是重跑得到的全部条目，前面两行被截短了）：
  - `computation_write_authorization_test.mbt`：1 块因 (E)，3 块因 (F)，3 块因 (G)；
  - `write_authorization_wbtest.mbt`：1 块因 (E)，1 块因 (G)。
- (C)、(H) 没有使任何一块失败。
- 另跑过一次 `src/async_computations` 整个包（74 块，通过），超出了「只跑单个测试文件」的限制，时长几十秒。

## 10. 没有跑的

全量测试与 `ci.sh`（没有等到可以跑全量的通知）；既有测试在试改上的 js；基线上的 js；迁移的写声明调用规则之后的行为（试改没有做这一条）。
