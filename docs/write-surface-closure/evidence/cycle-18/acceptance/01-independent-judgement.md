# 第 18 圈验收者：独立裁定（M-02 第 7 步返工）

写于读工作者材料之前，单独提交。源码读自干净克隆 `3358944`（`src/` 与 `0a81e35` 相同，`git diff --stat 27c1cc6 HEAD -- src` 为空）。

## 0. 读了什么、没读什么

- `D` = `27c1cc6`（按契约 1 C 类公式取得），`B_acc` = `d47301f`。
- 已读：任务文件、设计全文、无归类视图（`gen_population.py --view`）、`git show 27c1cc6` 与 `HEAD` 上按标签过滤只输出编号的行集命令、两提交之间整行有变化的编号差集（只输出编号）。
- **偏离（如实记录）。** 我在提交本文件之前打开了当前的验收记录文件，读到了末尾的工作者提案。提案按规定只有编号与计数，但其中有两处超出编号与计数：「依据改写 6 行：……TR-155（定向扫查重开）」给出了重开行的编号（这一点由编号差集命令同样可得）；「前六栏（含「归类」）全部不变」透露了六行的标签没有变。本文件的标签裁定因此不能算完全不受锚定；写集一句的内容是从源码独立派生的，提案里没有任何写集内容。没有读 `population.md` 的「归类」「依据」两栏与第 6 节、附录 F、`classified.py` / `calibration.py` 的差异、工作者的重跑日志。

## 1. 本步改写的六行

各行写集按「点名的记录 / 生命周期后果（schema 声明决定）/ 调用方选定、落在属主目标之外的值」三段写。

### TR-151 `ComputationContext::create_owned_entity`（`src/runtime/protocol.mbt:615`）

- 守卫：`require_entity_owner(entity_name)`，属主须为 `Entity(entity_name)`（`:453`–`:465`）。
- 点名的记录：`entity_name` 的一行；经 `insert_entity_row_in_tx`（`src/runtime/row_insert.mbt:41`）→ `ERStorage::create_in_tx`（`src/storage/er_storage.mbt:642`）。合并实体的具体输入写进基表并带鉴别列（`:676`–`:694`、`:751`–`:756`）。
- 生命周期后果：
  - 列值：调用方未给的 `NowMs` 默认列、状态机初始状态与版本（`row_insert.mbt:167`–`:190`），字面默认（`er_storage.mbt:758`–`:772`）；都由该实体的声明决定。
  - 声明 `ExternalBlobRef` 的列超过阈值时，载荷写进大对象存储（`er_storage.mbt:724`、`src/storage/blob_store.mbt:490`、`:530`、`:553`）；载荷是该列值的一部分（D-16 (i)），仍在目标之内。
  - id：PostgreSQL 上 `nextval` 推进全局 id 序列，显式 `rec_<n>` id 经 `setval` 推进它（`er_storage.mbt:242`–`:258`、`:261`、`:366`）；SQLite 上是内存计数。宿主状态，不是基础事实。
  - `Entity.identity` 冲突时不写（`:842`–`:918`）。视图成员事件只读（`src/storage/filtered_views.mbt:1798` 起）。
- 调用方选定、落在属主目标之外：`fields` 里外键放在该实体上的 `InlineForeignKey` 关系的 `fk_property`（`er_storage.mbt:812`–`:840`；`src/storage/table_map.mbt:2428`–`:2446`），写入的是另一条关系的连接（F-17 E3）。
- **归类：由声明驱动的框架写。** 前提沿用 D-04、D-11、D-12，加 D-13 (iv)。

### TR-152 `ComputationContext::update_owned_entity`（`protocol.mbt:635`）

- 守卫同上。点名的记录：`entity_name` 中被调用方 `match_exp` 选中的行，补丁列（`ERStorage::update_in_tx`，`er_storage.mbt:2765`）。
- 生命周期后果：`ExternalBlobRef` 列的载荷（`:2845`）。没有级联。内联外键迁移只读（`filtered_views.mbt:1975`、`:2088`）。
- 调用方选定、落在属主目标之外：补丁里的 `fk_property`（`update_in_tx` 不拒绝它，`collect_inline_fk_transition_checks_in_tx` 正是为它而设，`filtered_views.mbt:1975`–`:1995`），改写另一条关系的连接（E3，读码，未执行）。
- **归类：由声明驱动的框架写。** 前提 D-04、D-11、D-12，加 D-13 (iv)。

### TR-153 `ComputationContext::upsert_owned_entity_by_key`（`protocol.mbt:659`）

- 守卫同上。点名的记录：`entity_name` 中按调用方 `key_properties` 匹配的一行；插入或更新（`ERStorage::upsert_by_key_in_tx`，`src/storage/concurrency_primitives.mbt:797`；更新路径经 `update_in_tx_with_ledger`，`:1153`）。
- 生命周期后果：插入路径同 TR-151（默认、状态机初始值只用于插入，`row_insert.mbt:123`–`:130`；id 分配与观察 `concurrency_primitives.mbt:937`、`:1072`；载荷 `:903`、`:914`）。
- 调用方选定、落在属主目标之外：`fields` 里的 `fk_property`（插入路径 `:1023`–`:1040`，更新路径同 TR-152），E3。
- **归类：由声明驱动的框架写。** 前提 D-04、D-11、D-12，加 D-13 (iv)。

### TR-154 `ComputationContext::delete_owned_entity`（`protocol.mbt:681`）

- 守卫同上。点名的记录：`entity_name` 中被 `match_exp` 选中的行（`ERStorage::delete_in_tx`，`er_storage.mbt:3214`）。
- 生命周期后果（对象与变更种类由关系声明决定，调用方只选根行）：
  - 多跳 reliance：`is_target_reliance` 关系的源端行死亡时，经内联外键或连接表找到的目标端行一并删除，递归（`:3281`–`:3420`；合并关系按 `reliance_input_types`）。被删的可以是没有任何计算绑定的事实实体（F-17 E2）。
  - 任一死亡行作源或目标的连接表关系：删除连接行（`:3600` 起，`:3712`–`:3720`）。
  - 外键指向死亡行、自身存活的宿主行：外键置空，经 `update_in_tx_with_ledger`，对宿主实体发 `Update`（`:3742`–`:3807`）。
  - 宿主也在死亡集合里的外键先清空再删（`:3855`–`:3890`）；随后物理删除（`:3894` 起）。
  - 决定它们的声明：`Relation.is_target_reliance`（`src/core/relation.mbt:73`）、基数与是否带属性决定的布局（`table_map.mbt:2419`–`:2446`）。编译器不对级联建模，OOS-06。
  - 不删大对象载荷（存储包里只有 `put`，`blob_store.mbt:530`、`:553`）。
- 调用方选定、落在属主目标之外：无（`delete_in_tx` 不接受补丁）。
- **归类：由声明驱动的框架写。** 级联部分凭 P-1 口径 (a) 成立（D-04「所写对象与写集」第一种）；前提 D-04、D-11、D-12。不以 D-13 (iv) 为前提。

### TR-155 `ComputationContext::create_owned_relation`（`protocol.mbt:696`）

- 守卫：`require_relation_owner(relation_name)`（`:468`–`:480`）。点名的记录：该关系的一条连接，经 `insert_relation_link_in_tx`（`row_insert.mbt:78`）→ `create_relation_in_tx`（`er_storage.mbt:4149`）。
- 生命周期后果：
  - 连接表布局：插入连接行；`NowMs` 默认与状态机初始值（`row_insert.mbt:88`–`:97`）；关系上 `ExternalBlobRef` 列的载荷（`er_storage.mbt:4317` 附近）；id 分配（`:4384`）。
  - 内联外键布局：属性必须为空（`:4253`–`:4261`），写的是宿主实体行上的外键列，经 `update_in_tx_with_ledger` 对宿主实体发 `Update`；对 `ManyToOne`、`OneToOne`，宿主原有的连接被替换（`:4262`–`:4280`）。这是该关系自己的连接，物理上落在宿主行。
- 调用方选定、落在属主目标之外：无；端点只由调用方给 id，所写的是属主关系本身。
- **归类：由声明驱动的框架写。** 前提 D-04、D-11、D-12。

### TR-164 `Controller::maintain_entity_retention`（`src/runtime/retention.mbt:415`）

- 点名的记录：
  - 声明了 `Entity.retention` 为 `Ttl` 或 `Cap` 的实体中，按策略过期或超出上限的行（`:455`–`:516`；状态派生视图跳过，`:461`–`:466`）；
  - 声明了带 `retention_ttl_ms` 的 `TransactionalAudit` 的交互，其事件实体中该交互过期的行（`:519`–`:550`、`:313` 起）。
- 生命周期后果：
  - 三条删除路径都对上述实体调 `delete_in_tx`（`:190`、`:276`、`:361`），带 TR-154 列出的全部级联（reliance 多跳、连接表行、存活宿主外键置空）。窗口直删只在实体没有关系端点、入向外键、视图与删除订阅时使用（`:81`–`:143`、`:244`），这时没有级联。
  - 随后经调度器传播（`:198` 等），派生计算各写各自声明的目标（由其它人口行承担），`before_commit` 钩子拿到事务（OOS-03）。
- 调用方选定的值：`now_ms`、`entity_names`、`batch_size`（`:415`–`:450`）。`now_ms` 决定哪些行算过期：给一个很远的将来时刻，所有带 TTL 的行都会被删。被删的实体与变更种类仍由声明决定，按 P-1 口径 (a) 是取值。它不落在任何声明之外，但值得在依据里写明（记录，不阻塞）。
- **归类：由声明驱动的框架写。** 凭 P-1 口径 (a)；级联同 TR-154，引 OOS-06。

## 2. 对定向扫查行集的预判（读依据之前）

行集由命令取得：`TR-150 TR-151 TR-152 TR-153 TR-154 TR-155 TR-156 TR-157 TR-159 TR-160 TR-161 TR-162 TR-164 HX-001 HX-052 HX-058 HX-059 HX-080 HX-081 SN-007`，20 行，`27c1cc6` 与 `HEAD` 相同。

按源码，写集表会给这些行带来的额外对象：

- 大对象载荷（`ExternalBlobRef` 列）：TR-151–TR-153、TR-155、TR-156、TR-159、TR-161、TR-162 所到的存储方法都调 `offload_external_blob_fields`。属主目标之内，生命周期后果。
- id 序列：TR-151、TR-153、TR-155（以及 TR-164 无）。
- 内联外键：TR-151–TR-153 的调用方选定值（E3）；TR-155、TR-157 内联外键布局下写宿主行的外键列，是关系自己的连接。
- 删除级联：TR-154、TR-164。
- TR-150、TR-160：没有点名记录之外的对象（`set_global_value_in_tx` 一条 upsert，`src/storage/global_state.mbt:343`；`atomic_delta_in_tx` 只更新补丁列）。
- HX-001、HX-080、HX-081（交出 `ERStorage`）、HX-052、HX-058、HX-059、SN-007：不陈述存储写方法的写集，写集表只在其「剩余写能力」枚举依赖「存储写方法全部加闸」时相关；44 个写方法全部在 3.6，扫查预计不重开。

依据里只列点名记录、未列上述对象的行，按契约 1 C 类应重开。哪几行在 `27c1cc6` 上已经写了这些对象，要读依据之后才知道。
