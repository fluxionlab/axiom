# 从大规模实践审视 `interaqt`：概念完备性、范式边界与架构演进报告

> [!IMPORTANT]
> **审计基线与范围**：本报告同时对照框架源码仓（`interaqt` v4.13.0，本机只读参考路径 `/Users/camus/Work/interqat/interaqt`）与大规模生产应用 `Mesh`（`/Users/camus/Work/medeo/mesh-wt/main`，锁定 `interaqt@4.11.2`，覆盖 40+ 业务模块、1,424 个生产源码文件、多副本无状态进程拓扑 `main` / `agent` / `lro` / `recommendation`）。所有结论均建立在静态调用点与运行时实例化图双向核验之上，作为 `fluxionlab/axiom` v2 架构重构的权威问题基线。

---

## 0. 核心领悟：底层洞察是对的，但实践暴露了关键的“范式坍缩”现象

创建 `interaqt` 的出发点触及了现代业务软件工程最核心的症结：
1. **需求即严谨的数据定义**：绝大多数命令式的“修改步骤”，本质上都是“概念 B 由概念 A 派生”的数据不变量（Invariant）；
2. **用内置确定性增量算法跨越性能鸿沟**：历史上声明式业务语言（从 4GL、Datalog 到早期 ORM 派生视图）之所以总是退回手写命令式代码，是因为天真重算（Naive Recomputation）不可用，程序员被迫介入物理存取与局部更新路径。把常用映射与聚合做成确定性增量算子，理论上就能同时获得**规格严谨性**与**生产级性能**。

在 `Mesh` 这样复杂度的真实 SaaS（多模态 AI Agent、多编辑器云盘、模型计费账本、组织权限、多副本弹性伸缩）中，这一理念**成功验证了一半，却在另一半发生了意料之外的“范式坍缩”**：

- **成功验证的一半**：`Mesh` 确实消灭了传统后端散乱的 Service 层多处写库隐患，确立了“一个事实一个写者，其余全是计算”的工程纪律，并由自动化守卫测试 `global-storage-write-allowlist.test.ts` 强力维持。此外，`interaqt` 从 4.7 到 4.13 的演进（准入锁 `Condition.locks`、区间序列 `reserveSequenceRange`、声明式淘汰 `Entity.retention`、自然键集合语义 `Entity.identity`、阶段 P 重放 `rerunCreateMutationSideEffects`）每一次都在真实收编业务层的临时绕路。
- **发生“范式坍缩”的另一半**：查看 `Mesh` 生产环境全量 **609 个 Computation 实例** 的真实分布时，会看到一组极具冲击力的数据——**“数据到数据的确定性增量算子”（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`、`FilteredEntity`、`MergedEntity`、数据驱动 `Transform`）在生产中的总使用率只有 `0.49%`（609 个中仅 3 个）！**

相反，**`99.18%` 的计算退化成了“穿了声明式外衣的事件处理器”**：
- `126` 个事件驱动 `Transform`（只监听 `_Interaction_` 事件做 `INSERT`，无法跟随源数据更新或删除）；
- `478` 个 `StateMachine`——其中高达 **`397` 个（`83.1%`）根本不是状态机，而是只有 1 个 `StateNode` 的自环字段更新器（`singleNode -> singleNode`）**！

```mermaid
flowchart LR
    subgraph Vision["interaqt 设计初衷：数据定义驱动 (Data B = f(Data A))"]
        A1["基础事实 Entity A"] -->|"确定性增量映射/过滤/聚合"| B1["派生概念 Entity/Property B"]
    end

    subgraph Reality["Mesh 生产现实：609 个计算的实际退化路径"]
        E["InteractionEvent (_Interaction_)"] -->|"126 个 Event-Transform (仅 Insert)"| T["创建实体初始行"]
        E -->|"397 个单状态自环 StateMachine"| SM["逐字段拆碎的 onEvent 更新器"]
        E -->|"25 个 Interaction.resolve"| R["事务内命令式多列直写"]
        E -->|"80 个多状态 StateMachine"| FSM["真正的业务生命周期状态机"]
    end
```

**为什么程序员和 AI 没有写“数据 B 是数据 A 的映射/聚合”，而是把 1 次实体更新拆成 10 个单状态自环 `StateMachine`？**
根因不在于理念错误，而在于 **`interaqt` v4 的数据衍生代数缺少了关系型业务最核心的几个连接算子，且运行时在物理层只是“逐行循环解释器”而非“集合级增量下推编译器”**。

---

## 问题一：在实践中，`interaqt` 设计的概念是否够用？还有哪些常见业务概念缺失？

### 1.1 `Mesh` 生产环境 `interaqt` 原语全量普查

对 `Mesh` 运行时完整 Schema 图与 `1,424` 个生产 `.ts` 文件（剔除 `_reference` / `_template` 与测试）做精确统计，呈现强烈的**两极分化**：

| 原语类别 | `interaqt` 概念 / 特性 | 生产实例数 | 占比 / 现状解读 |
|---|---|---:|---|
| **实体与约束** | `Entity` 总数 | **168** | `40` 个基础事实实体（23.8%），`128` 个 `Transform` 派生实体（76.2%） |
| | `FilteredEntity` / `MergedEntity` | **0 / 0** | **生产 0 使用**（视图与多态合并概念完全未落地） |
| | `UniqueConstraint` / `NonNullConstraint` | **239 / 0** | 含 `1` 处部分唯一索引 `where` |
| | `Entity.identity`（4.10 自然键集合语义） | **4** | 用于一次性令牌与头像资产幂等登记 |
| | `Entity.retention`（4.7 生命周期淘汰） | **8** | `1` 处 `cap`（画布回执保留 500 条），`7` 处 `ttl` |
| | `HardDeletionProperty`（`_isDeleted_`） | **4** | 仅 3 个实体 + 1 个关系使用 |
| **关系** | `Relation` 总数 | **51** | 45 个 `1:n`、4 个 `1:1`、1 个 `n:1`、1 个 `n:n`；仅集中在 7 个模块，**17 个含实体的业务模块为 0 `Relation`**，全仓反而存在 **721 个 `*Id` 字符串属性** |
| | `FilteredRelation` / `MergedRelation` / 对称关系 / `isTargetReliance` 级联 | **0** | **全部 0 使用** |
| **交互与工作流** | `Interaction`（写 / `GetAction` 读） | **391** | `320` 个写交互（其中 **25 个** 挂载了命令式 `.resolve`），`71` 个读交互 |
| | `EventSource`（非 `Interaction`） | **17** | Stripe Webhook、一次性令牌、LRO 生命周期事件、存储释放（全仓唯一 `postCommit`） |
| | **`Activity` / `ActivityGroup` / `Gateway` / `Transfer`** | **0** | **多步工作流概念全仓 0 使用** |
| **计算（共 609）** | `StateMachine` | **478** | **占全部计算的 `78.5%`**；其中 **397 个（83.1%）仅含 1 个 `StateNode`**，真实多状态机仅 ~80 个 |
| | `Transform`（事件驱动 `eventDeps`） | **126** | **占全部计算的 `20.7%`**（仅能 `insert`，无法随源更新/删除） |
| | `Transform`（数据驱动 `record`） | **3** | **仅占 `0.49%`**（仅 `StripeCheckoutSession` 与两张令牌表） |
| | `ScopedSequence` / `Property.computed` | **2 / 2** | 同记录纯计算与局部自增序号极少使用 |
| | **`Count` / `Summation` / `WeightedSummation` / `Average` / `Every` / `Any`** | **0** | **六大内置数据驱动增量聚合算子生产 0 使用** |
| | **`RealTime` / `Custom`（含异步 `asyncReturn`） / `RealDictionary`** | **0** | **时间计算、自定义数据计算、内置异步计算、全局字典生产 0 使用** |

---

### 1.2 数据衍生层（Data Derivation）的四大结构性缺口

1. **缺口一：基于属性键对齐的分组增量聚合（Keyed `GROUP BY` Aggregation，以及 `MIN` / `MAX` / `LatestBy`）**
   - **现状机制**：属性级聚合算子强制要求宿主与源实体之间存在物理 `Relation`；全局聚合只能算整表总和，不支持 `groupBy`；属性级 `Custom` 又显式报错禁止声明跨记录依赖；且完全没有 `Min` / `Max` / `LatestBy` 算子。
   - **业务后果**：在 40+ 模块的大型工程中，跨模块边界（如计费模块、网盘模块、编辑器模块对 `workspaceId` 或 `principalId` 的引用）为了解耦模块依赖与物理合表，大量采用自然作用域键而非跨模块强绑定的物理 `Relation`。这直接导致 `Workspace.usedBytes`、`Workspace.reservedBytes`、`CreditBalance` 等本该最契合 `Summation` 的概念全部无法使用内置聚合，只能手写单状态 `StateMachine` 并人工维护一张“写源交互清单表”（漏填一个写交互就会导致配额永久漂移）。

2. **缺口二：跨实体指针解引用投影（Pointer-Following / `Lookup` Projection：`A.x := Deref(A.currentPtr).x`）**
   - **现状机制**：业务中最普遍的派生关系之一是**“当前生效版本投影”**——例如网盘节点 `DriveNode` 持有可变指针 `currentVersionId` 指向 `DriveVersion`，业务定义上“`DriveNode` 的时长、缩略图、全文文本、向量摘要**就是**其当前选中 `DriveVersion` 的对应字段”，而项目素材索引 `ProjectMaterialIndex` 的展示属性**就是**所指向 `DriveNode` 的属性。但 `Property.computed` 只能读同一行字段，数据驱动 `Transform` 只允许单一 `_source` 依赖，不能跨两张表做响应式 Join。
   - **业务后果**：团队被迫在 25 个写 `Interaction` 上挂载命令式 `.resolve` 钩子（`current-content.ts`），手工加锁并同步改写 `DriveNode` 与 `ProjectMaterialIndex` 的 14 个字段；即便如此，依然在独立架构审计中爆出状态一致性缺陷（回填历史 V1 版本的元数据竟覆盖了当前 V2 节点的展示时长，切换到不支持提取的 V2 版本后旧 V1 全文残留在搜索索引中）。

3. **缺口三：按业务键对齐的多源合并与生命周期同步映射（`KeyedProjection` / Keyed Upsert Materialized View）**
   - **现状机制**：旧版 `Transform` 内部分裂为两套轨道：
     - **事件轨道（`eventDeps`）**：只会产出 `insert`，不支持随后续事件更新或删除派生行，也无法在迁移时全量重算。
     - **数据轨道（`record`）**：用**数组位置下标 `(sourceRecordId, transformIndex)`** 而非业务自然键来追踪派生行！一旦 `1:N` 映射返回的数组 `[A, B]` 因过滤变为 `[B]`，位置 `0` 的原 `A` 行会被覆写为 `B` 的内容（却保留 `A` 的主键 `id`），而原位置 `1` 的 `B` 行反而被 `DELETE`（所有指向 `B.id` 的引用瞬间断裂）；且任何 `update`/`delete` 都会抛 `RequireSerializableRetry` 强制回滚升级到 `SERIALIZABLE` 事务。
   - **业务后果**：凡是需要“多事件/多源汇入同一自然键实体”（如 `(projectId, driveNodeId)` 唯一确定的 `ProjectMaterialIndex`）、“从快照按失效键整批替换派生边集合”或“既能建立也能移除的派生多对多关系”，旧版 `Transform` 均力不从心。

4. **缺口四：实体级多属性协同演化（`RecordStateMachine` / Record-Level Multi-Column Reducer）**
   - **现状机制**：事件驱动 `Transform` 只能创建行，后续修改只能靠属性级 `StateMachine`。如果一次交互需要联动更新某实体的 8 个字段，开发者必须声明 **8 个独立的单状态 `StateMachine`**，每个状态机各自跑一遍 `computeTarget` 查库，并依次发出 **8 次单字段 `update` 事件**。
   - **业务后果**：不仅造成 N 倍查库开销，更在事务内制造了危险的**“半更新中间态（Torn Row Observation）”**——下游监听者在第一个属性更新事件触发时读到的是“一半新字段、一半旧字段”的记录（如 `ProjectFileReference` 切换版本绑定时 `driveVersionId` 与 `versionBinding` 分两次事件更新，或 `mesh-drive` 被迫依赖属性在数组中的先后声明顺序才能算对恢复路径）。

---

### 1.3 业务逻辑中常见、但 `interaqt` v4 尚未真正支持的七类核心概念

| 序号 | 常见业务概念 | 典型业务场景（`Mesh` 实例） | `interaqt` v4 空白或半成品状态 |
|---|---|---|---|
| **1** | **时间/截止期驱动的状态演进（Temporal Transitions）** | 预授权/上传会话超时释放、积分/会员到期、2 分钟分布式租约过期、回收站 30 天自动清理 | `RealTime` 仅在数据依赖变更时被动求值代数不等式，**无持久化定时触发队列**，不能自动触发状态转移或资源释放；`Entity.retention` 仅做静默物理删行。所有超时业务被迫手写 `Expire*` 交互 + 外部轮询器。 |
| **2** | **资源配额、复式账本与定点数不变量（Quota & Reservation Ledger）** | 积分预留/补扣/实结/释放（`mesh-billing`）、工作区容量配额（`used + reserved <= quota`）、并发槽位 | 只有 `UniqueConstraint` / `NonNullConstraint`，无 `CheckConstraint`（如 `balance >= 0`）、无原生定点数 `Decimal(p,s)`（浮点误差迫使业务层手写整数 `toGrains()` 换算）。 |
| **3** | **层级树、传递闭包与继承式权限（Hierarchy & Inherited Authz）** | 网盘无限层级目录移动/删除/恢复（`mesh-drive`）、Agent 多级嵌套子线程归属鉴权、`Org → Workspace → Folder → Project` 权限继承 | `Relation` 与 `MatchExp` 仅支持固定跳数路径，无自关联传递闭包（`WITH RECURSIVE`）谓词与子树级行锁支持（`Mesh` 被迫手写不动点循环 `lockDriveNodeSubtree`）。 |
| **4** | **乐观并发控制（Version CAS）与带围栏租约（Fenced Lease）** | 多端协同编辑基线校验（`expectedBaseVersion`）、跨副本会话/沙箱所有权移交（`ownerFence`，区分 `VersionConflict` 与 `FenceLost`） | `StateMachine` 更新不做数据库级 `WHERE state = $current` CAS，并发冲突与业务准入拒绝混用错误类型，导致沙箱与实时会话被迫脱离框架。 |
| **5** | **可靠外部过程与持久副作用（Managed Effects & `ExternalProcess`）** | 多步 AI 媒体生成路由重试、对象存储校验落库、带超时的外部 Webhook 回调 | 旧版 `Activity` 不支持有效条件分支与循环重试且与实体状态脱节（生产 0 使用）；内存 `postCommit` 崩溃即丢副作用且无法跨副本调度。 |
| **6** | **主体级级联擦除与字段级脱敏（Subject Erasure & Field Redaction）** | GDPR 账号注销抹除与假名化（`mesh-account-erasure`）、保密字段隔离（`RecipeInternal`、`ApiKeySecret`） | 无字段级响应脱敏标记（`DispatchResult` 默认暴露整行所有列）；框架内部表 `_Interaction_` 与 `_DispatchIdempotency_` 无主体归属标注与统一擦除执行器。 |
| **7** | **复合状态命令归约封套与丰富检索排序（Companion Envelope & Rich Query）** | 50MB 画布/时间线操作流回执、全文检索与 `pgvector` 相似度排序、`COUNT(*)` / `GROUP BY` 统计查询 | 查询面仅有基础 `find/findOne`，无 `count`、`aggregate`、游标/带总数分页及向量距离/自定义排序表达式下推，迫使业务直写原生 SQL。 |

---

## 问题二：实践项目中有哪些背离理念的实现？是实现者问题，还是抽象不够？

审计全仓代码与架构演进台账后，结论清晰：**约 35% 属于实现者/历史包袱/AI 复制惯性问题（Type I），约 65% 属于框架模块化、数据衍生代数或“IoC 组件 ↔ 框架回流接缝”的抽象不足（Type II）**。

### 2.1 归因总表：实现者偏离（Type I）vs 框架/接缝抽象不足（Type II）

| 偏离现象与代码证据 | 归因判定 | 机制剖析 |
|---|---|---|
| **1. 77 个实体维护双 ID + 721 个 `*Id` 字符串列 + 声明了 `Relation` 却不填关联** | **Type I：历史遗留 + AI 复制惯性** | 早期 3.x 禁止指定逻辑 `id` 遗留的习惯被后续模块盲目复制，自废了关系查询与关系级聚合。 |
| **2. 用户注册绕过事件流直写 `storage.create('User')`，连带导致下游懒创建个人账本并发竞态** | **Type I：未用好已有 `EventSource` + `Entity.identity`** | 绕过事件流导致无法用派生计算自动创建个人 `Workspace` 与 `CreditBalance`，引发多副本懒修补竞态。 |
| **3. 53 个自定义 HTTP 命名空间共 25,308 行命令式 CRUD 与内存全表 Join** | **Type I 为主 + 查询/返回类型体验诱导** | 缺少丰富聚合分页查询与类型化交互投影，诱导开发者把多步查询与组合写入塞进自定义命令式端点。 |
| **4. 业务模块内私建原生 SQL 队列与手写 Savepoint/CAS 状态面** | **Type I（越界放置）+ Type II（缺少 Outbox/围栏原语）** | 底层对 `SKIP LOCKED` 队列抢占与 `attemptFence` 的诉求在旧版框架中无处安放。 |
| **5. 劫持 25 个写交互 `.resolve` 直写 + 模块加载期跨模块猴子补丁 `.computation =` 与 `.conditions =`** | **Type II：纯粹的框架抽象与模块化缺陷** | ① 缺 `Lookup` 投影；② 旧迁移器阻断 `computation-takeover`；③ **最致命的闭合内嵌缺陷**：框架强制把 `computation` 嵌入目标 `Property`、把 `conditions` 嵌入目标 `Interaction`，而规则属于上层模块。为打破循环 import 只能靠聚合入口做加载期副作用赋值——一旦单独引入交互而漏引权限入口，`conditions` 即退化为无鉴权裸奔！ |
| **6. LRO / Agent 等声明式 IoC 组件在“回写数据模型”接缝处的 320 行样板爆炸、8 表状态镜像与 GET 读触发修补** | **Type II：IoC 组件与状态引擎双向接缝抽象缺失** | 接入 1 个异步媒体任务需手写 2 个实体 + 8 个推进 Interaction + 2 个 `Transform` + 12 个单字段 `StateMachine` + 1 个 `SideEffect` 类；缺少一等公民 `ExternalProcess` 端口契约与同事务 Outbox。 |
| **7. 高频大文档纯函数 Reducer（画布/时间线）与动态列电子表格（`mesh-table`）独立于细粒度实体表** | **合理的范式边界划分（非违规）** | 细粒度拆分编辑器内部节点会导致多跳派发与平方级派生关系行爆炸；只需框架提供标准化大载荷引用卸载与有界回执封套即可优雅协同。 |

---

## 问题三：在架构上，有哪些实现短板导致项目架构拧巴或性能悬崖？

目前旧版 `interaqt`（以及 1:1 复刻其语义的 `axiom` v1）只在“依赖图脏标记”层面做到了逻辑增量，而在“数据库物理执行与编译分析”层面存在 **7 大核心短板**：

1. **逻辑增量，物理却是“事务内串行循环 + N+1 SQL 往返 + 写前全读 + 内存全表切片悬崖”**：
   - 算子发现脏记录后逐行查询并逐行 `UPDATE`，无集合级 SQL 下推（`SET col = col + $delta`）；
   - `UpdateExecutor` 无视下游是否需要 `oldRecord`，每次更新前一律先 `SELECT *` 读取整行；
   - `FilteredEntity` 每次写入前后执行双倍 SQL 快照查询比对；
   - `QueryExecutor` 在带 `x:n` 关联路径过滤且分页超阈值（或带 `offset`）时直接剥离 SQL `LIMIT/OFFSET` 拉全表进内存切片；`Entity.retention` 的 `Cap` 模式同样无条件拉全表进内存分组排序后逐行删除！
2. **纯读请求（`GetAction`）无条件开写事务、插 `_Interaction_` 行，并触发全仓状态机 $O(M)$ 线性扫描**：
   - 即便没有任何下游计算订阅该读事件，每次 `Get` 仍开写事务写 `_Interaction_` 并触发 `retention` 检查；
   - `ComputationSourceMap` 仅按 `(record_name, mutation_kind)` 二维索引而丢失 `interaction_name` 与变更字段维度，导致任何一次交互都唤醒全部 `_Interaction_` 订阅者做线性过滤；
   - 大载荷 JSON 直接落入 `_Interaction_` 导致百万行事件表撑爆 1GB+ 内存，超长幂等键在 PostgreSQL B-Tree 索引上触发 2.7KB 页大小报错。
3. **运行期中途 `READ COMMITTED → RequireSerializableRetry` 整事务回滚重放**：
   - 未在编译期按交互可达计算图静态推导所需事务隔离级别，而是先用 `ReadCommitted` 跑到半途抛错回滚重来，在 `run_in_business_transaction` 中更是直接失败中断。
4. **内存态 At-Most-Once 后置副作用（`postCommit` / `RecordMutationSideEffect`）**：
   - 在 `COMMIT` 之后于进程内存中执行，进程崩溃/滚动发版即永久丢失副作用，且 `update`/`delete` 因 `oldRecord` 消亡无法补偿重放。
5. **全局可变注册表与内嵌规则槽位**（`axiom` v1 已消除全局可变注册表，但尚未开放外部 `ComputationBinding` / `PolicyBinding` 模块化组装）。
6. **物理列名过度哈希混淆 + 零普通二级索引声明与推导能力**：
   - 合表列名无差别哈希混淆增加排障与数仓成本；缺少一等公民二级索引（B-Tree / Partial / GIN / Vector HNSW）声明与从查询/连接 AST 反向自动推导索引的能力，直接引发线上 RDS 全表扫描 CPU 打满。
7. **脆弱迁移签名、非会话级迁移锁与全表拉内存回填**：
   - 依赖源码文本哈希阻碍多模块并行开发；迁移锁使用普通表记录而非 PostgreSQL 会话级 `pg_try_advisory_lock`（容器 OOM 崩溃即永久锁死后续部署）；`computation-takeover` 缺乏安全接管回填路径；回填阶段将整张生产表拉入内存逐行更新。

---

## 4. `Axiom` v2 演进总处方

为了支撑后续用 `axiom` 高质量重写 `Mesh` 且彻底杜绝上述全部问题回归，`axiom` v2 必须完成从“内存态事件触发器解释器”到**“静态闭合编译 + 关系代数增量下推 + 托管外部过程端口引擎”**的完整跃迁（详见同目录《[Axiom v2 四大核心架构决策](file:///Users/camus/Work/fluxionlab/axiom/docs/architecture/axiom-v2-architectural-decisions.md)》与《[`反向推导 + 标注` 编译器黄金总纲](file:///Users/camus/Work/fluxionlab/axiom/docs/architecture/compiler-backward-inference-and-annotations.md)》）：

1. **闭合关系型数据衍生代数与完整性原语**：补齐无强制物理 `Relation` 绑定的 `Keyed GroupBy`（含 `Min/Max/LatestBy`）、跨实体指针解引用 `Lookup`、带业务自然键身份的 `KeyedProjection`、多列原子演化且自带状态 CAS 的 `RecordStateMachine`、自关联层级传递闭包谓词（`WITH RECURSIVE`）、`CheckConstraint` 与高精度定点数 `Decimal(p,s)`。
2. **Open Schema 模块化组装与 Fail-Closed 准入编译**：引入 `SchemaModule`、`ComputationBinding` 与 `PolicyBinding`（单调 `AND` 合取 + `Protected` 交互缺省策略编译期拒绝），彻底消灭跨模块循环依赖与权限裸奔。
3. **落地 `反向推导 + 标注` 编译器六大静态分析 Pass**：由 `Schema::compile` 静态推导读请求零写库分流、死监听剪枝与 $O(1)$ 多维事件路由、`oldRecord` 字段级活跃度、载荷脱敏/大对象卸载、二级索引自动合成及静态事务隔离级别判定。
4. **物理层集合 SQL 下推与丰富查询/隐私平面**：保持可读物理表列名，落地显式与推导索引 DDL，将聚合增量、`Retention::Cap` 窗口淘汰、`EXISTS`/`COUNT(*) OVER()`/Keyset 分页全面下推为集合 SQL，补齐 `count` / `aggregate` / `find_page` / 向量距离排序及 `@pii` 全表（含内部框架表）主体级擦除。
5. **同事务持久化 `_Outbox_`、定时触发器 `_ScheduledTrigger_` 与声明式 `ExternalProcess` 端口**：消灭内存 `postCommit` 丢失窗口与 320 行异步任务样板代码，内置 `attempt_fence` 防僵尸 Worker 串代覆写，并正式退役旧版 `Activity` 子系统。
6. **云原生模块化迁移引擎**：采用显式计算语义版本号 + AST 结构哈希、PostgreSQL 会话级 `pg_try_advisory_lock`、安全 `ALTER COLUMN` 类型升格与受审计 `Computation Takeover`、集合级 SQL 回填与 Keyset 分批游标重算，以及 N-1 滚动升级兼容门禁。
