# 第 20 圈验收者：独立裁定（读工作者材料之前写下并单独提交）

## 0. 读了什么、没读什么

- 读了：任务文件、设计第 5 节契约 1 C 类（「对象一栏怎样算穷尽」「引用的写法」）、复评 c18 核验记录、`B_acc` = `63da1c7` 上的 `population.md`（第 1 节 (xiii)、(xiv) 与附录 F，均为本步之前已有的内容）、`63da1c7` 上生成的不含「归类」「依据」两栏的视图，以及下列源码。
- **偏离（与第 18 圈同类）**：派发后我先打开了当前工作树的验收记录全文，读到了末尾的工作者提案。提案只列了改动的行号、计数与文件，没有写任何一行的归类或依据；它写了「整行有变化的是 TR-154、TR-164」与「附录 F 改动 SW-021、SW-025、SW-027」，与复评规定的改动面相同，不透露内容。下面的决策表与两行写集都从源码独立派生。
- 没读：工作者在 `f3c90a0`、`d15ff32` 上写的 (xiii)-5–7、附录 F 新文字、附录 G、TR-154、TR-164 的新依据。

## 1. 决策表（操作 × 本行的角色），从源码派生

列：E = 连接表端点；H = 内联外键的宿主；T = 内联外键的目标；R = reliance 的源端。布局规则：多对多或带属性的关系用连接表，其余 1:1、n:1 把外键放在 source、1:n 把外键放在 target（`src/storage/table_map.mbt:2419`–`:2446`），外键列登记在宿主实体表上（`:2484`）。数据库外键一律不带 `ON DELETE` 动作（`src/storage/sql_compiler.mbt:274`–`:290`、`:402`–`:409`；延后建的外键 `:227`–`:248` 也不带），SQLite 两个驱动都开 `PRAGMA foreign_keys = ON`（`src/driver/sqlite_stub.c:217`、`src/driver/sqlite_js.mbt:23`）：数据库只会拒绝，不会另写。

| 操作 | E | H | T | R |
|---|---|---|---|---|
| 建行（`create_in_tx_with_ledger` `er_storage.mbt:661`、批量 `:1005`、upsert/ensure 的插入分支） | 无：建实体行不建连接表行（插入只有 `:868`/`:929` 一条 `INSERT`） | K4：字段里的外键属性随行写入，建出连接（`:812`–`:833` 只采集视图检查；1:1 唯一索引冲突是拒绝） | 无 | 无：建行不查 reliance |
| 改行（`update_in_tx_with_ledger` `:2788`） | 无 | K4：补丁里的外键属性新建、改连或解除连接（`:2900`、`:3084`、`:3117`） | 无：`id` 不可改（`:2807`–`:2810`） | 无 |
| 原子写 | 无 | `atomic_compare_and_set_in_tx` 的 `RecordField`：K4（列校验 `atomic.mbt:107`–`:138` 只排除 `id`、判别列、identity 列）；`atomic_increment_in_tx`：无（只收数值列）；`atomic_delta_in_tx`：无（拒绝外键，`concurrency_primitives.mbt:1672`） | 无 | 无 |
| 删行（`delete_in_tx_with_ledger` `:3231`） | K2：被删行（含级联进来的每一行）为端点的连接表连接删除（`:3608`–`:3740`） | **随宿主行物理删除，该行外键列上存放的连接消失**（`:3966`、`:4005`、`:4026` 的 `DELETE`；`:3855`–`:3884` 只在目标也将死时先静默置空）；对级联进来的每一行同样成立 | K3：存活宿主行外键置空（`:3742`–`:3807` 经 `update_in_tx_with_ledger`），将死宿主行静默置空（`:3884`） | K1：沿 `is_target_reliance` 多跳找出依赖方并删除（`:3261`–`:3420`），内联外键与连接表两种布局都走；每个依赖方行再各自落进本行的 E、H、T 三格 |
| 窗口删（`delete_beyond_cap_window_in_tx` `rich_queries.mbt:1760`，一条 `DELETE`） | 无：连接表的两端列 `REFERENCES` 实体表（`table_map.mbt:607`–`:629`），数据库拒绝 | **方法本身不排除**：被删行外键列上的连接随行消失；唯一调用方 `Controller::delete_beyond_cap`（`retention.mbt:231`，调用点 `:244`）只在 `can_use_direct_window_cap_delete` 为真时走这一路，它要求实体不是任何关系的端点（`:121`–`:142`），所以对现有调用方为无 | 无：存活宿主行的外键 `REFERENCES` 被删行，数据库拒绝 | 无：不级联；依赖方经外键或连接表引用它时数据库拒绝；外键放在源端的 1:1 reliance 属 H 格 |
| 连接操作（`create_relation_in_tx_with_ledger` `:4172`、`delete_relation_in_tx_with_ledger` `:4516`、`update_relation*`、`compare_and_set_relation*`） | 点名的连接行；建时 K5（`:4317`）、K6（`:4384`）；改属性时 K5 | 建：改写宿主行外键列（`:4268`–`:4280`），宿主在该关系里原有的连接被替换（K7）；删：宿主行外键置空（`:4545`），点名的连接 | 无：1:1 的唯一索引冲突是拒绝，不解除别的宿主 | 无：删连接不级联（`:4516`–`:4720` 没有 reliance 查找） |
| 嵌套写（`relation_writes.mbt` 的 `create_with_relations*`、`update_with_relations*`） | K8–K11，另加每个新行、新连接落进建行、连接操作两行的格 | 同左 | 同左（K10 解除独占一侧的冲突连接） | 无：没有到达 `delete_in_tx`（复评 c18 核验记录第 3 节，未复核方法体） |

结论：相对 `63da1c7` 的 (xiii)-3（K1–K12），按 (A) 多出一类对象——**删行 × H**：外键放在被删行自身上、被引用一端存活的关系的连接，随宿主行删除消失，由关系的基数与布局声明决定（生命周期后果）。窗口删 × H 同一类，但只在方法层面存在，现有唯一调用方排除。其余格都落在 K1–K12 或「无」。

## 2. 附录 F 应有的改动（按第 1 节）

- SW-027 `delete_in_tx`：对象一栏加上「删行 × H」一类，由谁决定写声明（基数与布局，`table_map.mbt:2419`–`:2446`），归生命周期后果。还要覆盖级联进来的行（K1 的依赖方行自身的外键列）。SW-024 经「同」继承。
- SW-025：对象一栏「无」改为带条件：方法本身对做内联外键宿主的实体会带走其外键列上的连接；唯一调用方以 `retention.mbt:121`–`:142` 排除。连接表端点与被引用的情形由数据库外键拒绝（我读码得出，未执行）。
- SW-021：补「K5」编号。
- 其余 46 行：按决策表核对，建行、改行、原子写、连接操作、嵌套写各格与 `63da1c7` 附录 F 的对象一栏一致（写实体行的方法都列 K4，SW-010 只收数值列，SW-006 拒绝外键，连接写方法列 K5/K7，全局值表与幂等表的行不含外键列）。

## 3. TR-154、TR-164 的独立裁定

**TR-154 `ComputationContext::delete_owned_entity`（`src/runtime/protocol.mbt:681`）。**
- 方法体：先 `require_entity_owner(entity_name)`（`:452`–`:463`，只放行 `active_owner == Some(Entity(entity_name))`），再 `delete_in_tx(self.tx, entity_name, match_exp, emitted)`（`:690`）。
- 写集：点名的对象是属主实体里 `match_exp` 选中的行（删除），由计算选；`match_exp` 只在该实体内选行。生命周期后果 = 附录 F SW-027「由声明决定」的全部对象（K1、K2、K3，以及本步补上的宿主行外键列上的连接），由 schema 的 reliance 声明与关系的基数、布局决定。没有调用方选定、落在属主目标之外的对象。
- 归类：由声明驱动的框架写，前提同 TR-150–TR-155 的属主来源加闸或钉住（D-04、D-11、D-12）。标签不变。

**TR-164 `Controller::maintain_entity_retention`（`src/runtime/retention.mbt:415`）。**
- 删除的根行由声明选：只处理声明了 `Entity.retention` 为 `Ttl` 或 `Cap` 的实体（`:461`–`:519`，状态派生的实体跳过），以及声明了 `TransactionalAudit(retention_ttl_ms=Some)` 的交互的事件行（`:521` 起）。调用方给的 `entity_names` 只缩小范围且须是声明的实体（`:441`–`:451`），`now_ms`、`batch_size` 只影响截止时刻与批量，不改变写到哪个实体、哪种变更。
- 三条 `delete_in_tx` 路（`:190`、`:276`、`:361`）：生命周期后果 = 附录 F SW-027「由声明决定」的全部对象。
- 窗口删一路（`:244`）：按附录 F SW-025 的条件形式，前提由本方法的 `can_use_direct_window_cap_delete` 满足（`:81`–`:143`），对象为点名的行，别无其它。
- 另经 `Scheduler::propagate_with_async_hooks` 驱动同步计算的写，与 `RuntimeHook::before_commit`（(c) 类，不在本项）；这些写归各自的行，不在本行写集一句里新增对象。
- 没有调用方选定、落在声明之外的对象。归类：由声明驱动的框架写。标签不变。
