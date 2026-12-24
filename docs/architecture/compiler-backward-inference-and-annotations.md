# Axiom v2 编译器黄金总纲：`反向推导 + 标注`（Backward Inference & Semantic Annotations）

> [!IMPORTANT]
> **核心哲学**：`axiom` 绝不是运行期的被动事件解释器，而是一门**闭合世界业务本体编译器（Closed-World Business Ontology Compiler）**。
> 在业务概念层，所有交互、实体、属性与不变量保持**绝对概念统一**（例如只读 `Get` 与写入 `Create/Update` 同为一等 `Interaction`，不破坏概念对称性）；而在物理执行层，一切与执行代价相关的优化遵循以下黄金分工定律：
> - **凡是能从闭合 `Schema` 依赖图中做静态活跃度证明的 → 一律由编译器 `反向推导`（Backward Inference / Dead-Effect & Index Synthesis）自动消除冗余开销、合成物理索引与事务计划，零人工配置；**
> - **凡是涉及“未来跨期留存需求”或“闭合图之外的合规、隐私、一致性与物理形态意图”的 → 一律用正交声明式 `标注`（Semantic Annotations）表达业务语义（而非底层代码开关），作为反向推导的边界锚点（Anchor / Root）。**

---

## 1. 为什么不能靠“默认全写 + 手工 `@noRecord` 剔除”？

在传统设计中，为了照顾“某些场景下用户是否读取了某数据、读取了几次本身是业务事实（或未来可能审计）”的需求，框架往往让所有 `Get` 交互默认写 `_Interaction_` 表，再考虑让开发者手工加 `@noRecord` 关闭。从编译器理论（LLVM 死存储消除 DSE、GHC 需求分析 Demand Analysis）审视，手工 `@noRecord` 有两个致命隐患：

1. **违反概念正交与增量演进安全**：当业务迭代新增了一个 `Computation`（如“`GetDocument` 时递增阅读计数或刷新 `lastViewedAt`”），若原交互曾被手工打上 `@noRecord`，就会发生**静默漏触发 Bug**，或者迫使开发者回头跨模块修改原交互定义。
2. **默认路径应当免除手工调优**：95% 以上的纯查询列表、轮询状态都没有下游计算消费者。若性能靠手工加 `@noRecord` 兜底，AI Agent 与业务开发者一旦漏标就会重新踩入写放大与全表状态机扫描悬崖。

**`反向推导 + 标注` 的正解**：
- `Interaction` 的事件持久化策略默认为 **`EventPersistence::Auto`**：
  - 当闭合 `Schema` 中**没有任何** `Computation`、`ExternalProcess` 或 `Outbox` 订阅该 `Get` 交互，且未显式标注审计留存时，编译器反向证明该事件活跃度为 **死存储（Dead Event）**，自动将其编译为 **`ReadOnly` 零写库执行计划**（零 `_Interaction_` 插入、零写事务锁、零 `retention` 钩子、零调度器唤醒）；
  - 一旦未来任意模块通过 `ComputationBinding` 新增了对该 `Get` 交互的订阅，下次 `Schema::compile` 时活跃度自动变为 **活跃（Live）**，编译器自动将其升格为事务内事件写入与精确 $O(1)$ 路由——**原交互代码一行不改，既保留了“读也是交互事件”的概念纯粹性，又实现了默认极致性能与零漏触发风险！**
  - 而对于闭合图看不见的“未来半年合规留痕”或“高频网关行为埋点”，开发者只需声明业务语义标注 `@audit(TransactionalAudit(...))` 或 `@audit(TelemetryStream)`，将其注册为活跃度分析的外部根（External Liveness Root）。

```mermaid
flowchart TD
    subgraph Concepts["业务概念层（纯粹统一）"]
        I["所有动作统一为 Interaction (Get / Create / Update / Custom)"]
        A["正交业务语义标注 (Annotations)<br/>@audit | @sensitivity | @storageMode | @index | @readConsistency"]
    end

    subgraph Compiler["Schema::compile 闭合图反向推导层 (CompiledSchemaPlan)"]
        P1["Pass 1: 事件活跃度推导与读请求零写库/自动升格"]
        P2["Pass 2: 调度器死监听剪枝与多维 O(1) 路由表构建"]
        P3["Pass 3: 更新前 oldRecord 字段级活跃度分析"]
        P4["Pass 4: 载荷 FactFace 裁剪、@secret 脱敏与大载荷卸载"]
        P5["Pass 5: 从查询/连接/极值/淘汰 AST 自动反向合成二级索引"]
        P6["Pass 6: 可达计算图静态事务隔离级别与读写分流推导"]
    end

    subgraph Physical["物理执行平面 (SQLite & PostgreSQL)"]
        RO["纯只读快照/副本路径 (零写事务、零 _Interaction_ 落库)"]
        TX["精确隔离级短事务 + 盲集合 UPDATE + 同事务 Outbox"]
        DDL["可读物理表列名 + 自动/显式 B-Tree / Partial / GIN / HNSW 索引"]
    end

    I --> Compiler
    A -->|"作为活跃度与物理边界锚点"| Compiler
    Compiler --> P1 & P2 & P3 & P4 & P5 & P6
    P1 & P6 --> RO
    P2 & P3 & P4 & P6 --> TX
    P5 --> DDL
```

---

## 2. 六大静态 `反向推导` 编译 Pass 规范（`src/core` → `CompiledSchemaPlan`）

`Schema::compile` 在纯无 FFI 的 `src/core`（同时兼容 `native`、`js`、`wasm-gc`）中产出不可变且可自省的 **`CompiledSchemaPlan`**，供 `storage`、`runtime`、`computations`、`async_computations` 与 `migration` 直接消费：

### Pass 1：交互事件活跃度与读请求零写库分流（Interaction Event Liveness）
- **反向扫描源**：所有 `Computation` 的事件依赖（`StateMachine`、`RecordStateMachine`、事件轨道 `Transform`、`ScopedSequence`）、`ExternalProcess` 触发器、持久化 `_Outbox_` 交互订阅，以及交互自身的 `EventPersistence` 标注。
- **推导规则**：
  - 对 `ActionKind::Get`（编译期与运行期均严格禁止挂载写动作处理器）且 `persistence == Auto`：
    - 若活跃消费者集合为空、未声明 `IdempotencySpec` 且准入条件未请求 `AdmissionSnapshot` 行锁 → 推导 `execution_mode = ReadOnlyQuery`（直接通过无事务只读查询通道执行 `interaction.data` 并将脱敏结果填入 `DispatchResult.data`），`persist_interaction_event = false`，`run_retention_hook = false`；
    - 若携带 `AdmissionSnapshot`（`FOR UPDATE` 行锁）或 `IdempotencySpec`：若同时标注了 `ReadConsistency::Replica`，编译期直接抛出 `SchemaError::ConflictingReadConsistencyAnnotation`；否则在主库 `ReadCommitted` 事务内执行行锁/幂等检查，但当无下游事件消费者且非 `TransactionalAudit` 时仍保持 `persist_interaction_event = false`（省去 `_Interaction_` 写入与调度器唤醒）；
    - 若存在至少 1 个同步计算或 `_Outbox_` 消费者 → 自动升格 `persist_interaction_event = true` 并进入事务执行路径。
  - 对写交互（或独立 `EventSource`）且 `persistence == Auto`：
    - 若存在跨事务审计、幂等重放或事件消费者则落 `_Interaction_`；若显式标注 `Ephemeral` 且静态证明无任何事件消费者（如纯高频流式分片刷新），则允许仅更新目标业务表并跳过 `_Interaction_` 行插入（若有事件消费者却标了 `Ephemeral`，编译期直接报错 `SchemaError::ConflictingPersistenceAnnotation` 防止语义自相矛盾！）。

- **非通配订阅者与处理器闭合检查**（issue #19）：Pass 1 在收集 `direct_subscriber_ids` 的同一处判定里，另外记录「消费该交互事件行、且按名字订阅」的订阅者，经 `Schema::non_wildcard_subscribers_for_interaction(name)` 读取。
  - 计入：计算的事件触发（`RecordStateMachine` / `StateMachine` 转移的 `trigger_match`、`Transform` `EventTrack` 与 `Custom` `event_deps` 的 `interaction_names` 等）约束了 `interaction_name`；以交互事件实体为 `source_record`（且匹配 `Create`）的 `OutboxSpec`、以交互事件实体为 `host_entity` 的 `ExternalProcessSpec`，显式列出或用 `match_exp` 约束到该交互。交互声明了专用 `event_entity_name` 时，消费该实体事件行的订阅者都计入。
  - 不计入：默认事件实体 `_InteractionEvent_` 上不约束交互名的订阅（含 `RecordMutationSideEffect`）是通配；挂在业务记录上的 `OutboxSpec`（如业务实体的 `Update` outbox 列出 `interaction_names`）与 `ExternalProcessSpec`（`host_entity` 是业务实体）只在交互改动了这些记录时才触发，不消费事件行，所以也不计入。它们仍在 `direct_subscriber_ids` 里，持久化推断不受影响。
  - 已知近似：`interaction_name == X OR <其它条件>`、`NOT(...)` 这类表达式不约束交互名，按通配处理（可能多报，用 `ignore` 豁免）；多个交互共用同一个专用事件实体时，该实体上不带约束的订阅对它们都算计入（可能少报）。
  - 运行期 `Controller::handler_closure_violations(ignore~)` 据此返回违规清单（按交互名、种类排序）：
    - `MissingHandler`：`ActionKind::Custom` 写交互没有 `register_action` 处理器、没有以其名字注册的 `register_post_commit` / `register_after_dispatch` 钩子、没有上面的非通配订阅者、也没有 `auto_erase_subject`，派发只会写一行交互事件。
    - `UnmatchedHandler`：`register_action` 的名字不对应任何已编译交互；或 `register_post_commit` / `register_after_dispatch` 的名字既不是已编译交互也不是 `EventSource`。
    - 范围：只对 `Custom` 检查 `MissingHandler`。`ActionKind::Get` 不在范围内；`Create` / `Update` / `Delete` 没有处理器时同样只写事件行，但目前不检查。
  - `Controller::verify_handler_closure(ignore~)` 在清单非空时抛 `RuntimeError::Unsupported`。两者都只读编译计划与处理器注册表、不执行 SQL，且**不会被隐式调用**：`setup` 与 `dispatch` 的行为不变，应用在注册完全部处理器与钩子之后显式调用（建议放在启动流程和测试里）。`ignore` 用于由通配消费者处理的纯事件交互。不同于 `ManagedWorkerConfig.require_topic_closure` 的默认开启：对 `Controller` 默认开启会让现有应用升级后启动失败，所以这里只提供显式调用。

### Pass 2：调度器死监听剪枝与多维 $O(1)$ 事件路由（Multi-Dimensional Event Routing）
- **根治痛点**：旧版 `ComputationSourceMap` 只按 `(record_name, mutation_kind)` 二维建表，且 `StateMachine` 丢弃了触发交互名，导致单次交互唤醒全仓数百个状态机做 $O(M)$ 线性扫描。
- **推导规则**：
  - 将事件订阅键精细化为四维精确路由索引：
    1. 交互事件通道：`(_Interaction_, Create, interaction_name)` → **严格 $O(1)$ 仅命中显式订阅该 `interaction_name` 的状态机/归约器/转换器**；
    2. 实体/关系变更通道：`(record_name, mutation_kind, touched_field_mask)` → 若一次 `UPDATE` 仅修改了 `last_seen_at`，而某 `Lookup` 或 `Summation` 仅依赖 `size_bytes`，则在调度器入口 $O(1)$ 位掩码/字段集交集判定直接跳过，零无效句柄调用；
    3. 若某交互及其可能触达的实体在全图中静态证明 `downstream_subscribers == 0`，直接标记 `skip_scheduler_wakeup = true`。
- **一个计算收听什么，只推导一次**：`RecordShapes::sources`（`src/core/computation_sources.mbt`）由绑定推出全部来源（`ComputationSource`：哪种记录的行来去、哪些列、哪几个交互、哪个字典），路由、计算图与运行时的来源键都由它而来。聚合、`Lookup`、状态机、序列的运行时键跟着存法走，由各自给出。建调度器时核对每个计算实际收听的都在绑定的声明里，连交互的名字一起比，多了报 `RuntimeError::UndeclaredComputationSource`：计划看不到的来源，级别、只读与次序都会定错。

### Pass 3：更新前 `oldRecord` 字段级活跃度推导（Pre-Update `oldRecord` Field Liveness）
- **根治痛点**：旧版 `UpdateExecutor` 每次 `update` 都无脑先跑一遍 `SELECT *` 构造完整 `oldRecord`，再逐行 `UPDATE`。
- **推导规则**：
  - 针对每个 `Entity` 与 `Relation`，从所有下游增量算子反向汇总真正需要读取 `old_record.<col>` 的最小列集合 `live_old_columns(entity)`：
    - 阿贝尔群聚合（`Summation(col)`、`Keyed GroupBy(key, col)`）仅需 `{id, key, col}` 的旧值；
    - `Lookup` 源侧仅需 `{id, ptr_col}` 旧值，目标侧仅需被投影列旧值；
    - `FilteredEntity` 仅需过滤谓词 `BoolExp` 引用到的本行列；
    - 订阅了该实体 `Update/Delete` 的 `_Outbox_` 或 `RecordMutationSideEffect` 需要非 `@secret` 业务快照列。
  - **物理收益**：当一次更新的待改列与 `live_old_columns` 无交集且无 `Update` 外部订阅时，`UpdateExecutor` 直接下推单条盲集合 `UPDATE <table> SET ... WHERE ...`（PostgreSQL 可选 `RETURNING id`），**彻底省去写前 `SELECT` 往返**；即便需要旧值，也只 `SELECT` 最小活跃列集而非 `SELECT *` 大字段！

### Pass 4：载荷 `FactFace` 裁剪、`@secret` 脱敏与 `@externalBlob` 卸载（Payload Pruning & Redaction）
- **根治痛点**：26KB–50MB 编辑器载荷直接序列化进 `_Interaction_` 导致 1GB+ OOM；`DispatchResult` 默认裸露哈希密码/API 密钥等物理列；超长幂等键撑爆 PostgreSQL 2.7KB B-Tree 索引页。
- **推导规则**：
  - 静态识别每个 `Interaction` 载荷中哪些 `PayloadItem` 在事务提交后仍需保留在 `_Interaction_`（审计或异步消费），对纯瞬态大字段结合 `@storageMode(ExternalBlobRef)` 自动只持久化外部 URI/SHA-256 摘要描述符；
  - 静态收集所有标注 `@sensitivity(Secret)` 的属性与载荷项生成 `redacted_fields_plan`：在构造对外返回的 `DispatchResult.mutations`、幂等缓存 JSON、错误上下文与默认 `_Outbox_` 载荷时由框架底层**强制剥离脱敏**，从根源上杜绝人为漏过滤泄密；
  - 对 `_DispatchIdempotency_` 的 `(scope_namespace, idempotency_key)` 统一采用定长 SHA-256 摘要索引键 + 原文/前缀校验列，彻底免疫任意长度业务键的 PostgreSQL B-Tree 页限制。

### Pass 5：二级索引反向自动合成（Automatic Secondary Index Synthesis）
- **根治痛点**：业务开发者忘记（或因物理列名混淆无法）给高频过滤列、外键连接列与极值回退列建二级索引，导致云端 RDS 全表顺序扫描打满 CPU。
- **推导规则**：编译器遍历全仓所有白盒 AST，自动反向合成并去重逻辑二级索引集合 `inferred_indexes: Array[IndexSpec]`：
  1. **准入与视图谓词**：从 `PolicyBinding` / `Condition` / `FilteredEntity` 的 `BoolExp` 等值与范围前缀列合成单列或复合 B-Tree 索引（含布尔/状态常量过滤对应的 Partial Index 条件提示）；
  2. **关系与无关系逻辑连接**：为所有内联外键列、`LookupSpec` 的宿主 `ptr_key` 与目标查询键、`Keyed GroupBy` 的源表 `group_key` 自动合成 B-Tree 索引；
  3. **半格极值 $O(\log N)$ 回退保障**：对每一个 `Min` / `Max` / `LatestBy` 算子，自动在源表上合成复合索引 **`(group_key..., order_or_value_col)`**，从编译器层面保证极值删除退化点查永远命中索引，绝不触发全表扫描；
  4. **状态机定位与分区淘汰**：为 `StateTransfer` / `RecordStateMachine` 的目标匹配键及 `EntityRetention::Cap / Ttl` 的 `(partition_by..., order_by / timestamp_col)` 自动合成复合索引；
  5. **层级传递闭包**：为 `HierarchyMatch` 自关联父指针列 `parent_key` 自动合成 B-Tree 索引；
  6. **前缀包含去重**：若已有 `UniqueConstraint(a, b)` 或显式 `@index(a, b)` 覆盖了自动推导的单列 `(a)` 左前缀，编译器自动合并消重，绝不生成冗余索引拖慢写入。

### Pass 6：静态事务隔离级别与读写分流推导（Static Isolation & Routing Plan）
- **根治痛点**：旧版默认以 `ReadCommitted` 启动事务，跑到半途才抛 `RequireSerializableRetry` 整事务回滚升格重跑，甚至在 `run_in_business_transaction` 中直接崩溃。
- **推导规则**：
  - 对每个 `Interaction`（及 `EventSource`）沿 `ComputationSourceMap` 求传递闭包可达算子集：
    - 若为 Pass 1 判定的无锁无幂等纯只读 `Get` → 推导为 **`ExecutionIsolation::ReadOnly`**（无写事务；若标注 `ReadConsistency::Replica` 且配置了只读副本驱动则自动分流至副本）；
    - 若可达写路径仅包含主键/唯一键点写、显式 `FOR UPDATE` 准入锁、带数据库级 CAS 的 `RecordStateMachine`、原子 `ScopedSequence`、原子 SQL 增量 `SET col = col + $delta`，或带行级锁同步协议的关系算子（`Lookup` 目标 `FOR SHARE` + 宿主 `FOR UPDATE`、`Min/Max/LatestBy/Average` 宿主 `FOR UPDATE`、`KeyedProjection` 自然键唯一索引原子 Upsert + 重数校验） → 推导为 **`ExecutionIsolation::ReadCommitted`**；
    - 若可达计算显式声明需要可串行化快照保护（如无行锁锚点的跨表范围不变量自定义计算）→ 静态推导为 **`ExecutionIsolation::Serializable`**，在 **`BEGIN` 第一步即按目标隔离级别开启连接**，彻底消灭中途探测式回滚风暴！
  - 登记了动作处理器的非 `Get` 交互，所需级别取推导值与全部计算绑定所需的最严一级；业务事务中的派发不能改变已开事务的级别，低于所需时以 `RuntimeError::InsufficientIsolation` 拒绝。
  - 推导管的是事务从哪一级开始，不是唯一的保证：调度器在运行每个所需级别为 `Serializable` 的计算之前核对事务的级别，不够就整个重跑。异步结果、触发器、`setup`、按期清理等不经派发的入口靠的是这一条。`explain()` 的 `serializable_computations` 与各项的 `raised_by` 点名是哪几个计算。

---

## 3. 四族正交业务语义 `标注`（Semantic Annotations）规范

所有标注均为 `src/core` 中的强类型不可变 ADT（零魔法字符串反射），只表达**闭合依赖图之外的业务与架构意图**：

| 标注族 | 挂载位置 | MoonBit 代数类型契约（语义） | 编译器与运行时行为 |
|---|---|---|---|
| **1. 事件留存与审计**<br/>`EventPersistence` | `Interaction` / `EventSource` | • `Auto`（**默认**）<br/>• `TransactionalAudit(capture_result_ids~ : Bool, retention_ttl_ms~ : Int64?)`<br/>• `TelemetryStream`<br/>• `Ephemeral` | • `Auto`：全权交由 Pass 1 活跃度推导（无消费者 `Get` 零写库，有消费者自动落库）。<br/>• `TransactionalAudit`：强制同事务写入 `_Interaction_`（可选记录读命中的记录 ID 列表与独立 TTL 清理周期），满足金融/医疗合规审计。<br/>• `TelemetryStream`：不阻塞 OLTP 主库写事务，提交/查询完成后向可插拔异步遥测钩子 `TelemetrySink` 投递结构化访问事件（适合阅读热度、推荐埋点、`ApiKey` 访问统计）。<br/>• `Ephemeral`：显式声明无需持久化交互历史（若存在同步事件消费者则编译期报错拦截）。 |
| **2. 数据敏感度与主体归属**<br/>`FieldSensitivity` | `Property` / `PayloadItem` | • `Public`（**默认**）<br/>• `Secret`<br/>• `Pii(subject_kind~ : String, subject_key_path~ : String)` | • `Secret`：数据库正常持久化或参与内部准入比对，但在 `DispatchResult`、幂等缓存、错误详情与默认 Outbox 中强制自动抹除。<br/>• `Pii`：标记个人身份信息及归属主体键路径；驱动内置 `Controller::erase_subject(subject_kind, subject_id, mode)` 在同一事务内对基础事实表执行受控删除/假名化并经 `Scheduler::propagate` 自动级联刷新下游派生列与聚合，同时擦除 `_Interaction_`、`_DispatchIdempotency_` 与 `_Outbox_`！ |
| **3. 载荷与列物理存储形态**<br/>`StorageMode` | `Property` / `PayloadItem` | • `Inline`（**默认**）<br/>• `ExternalBlobRef(max_inline_bytes~ : Int32)` | 超出内联阈值的 50MB 文档快照或巨型提示词经可插拔 `ExternalBlobStore`（默认内置本地/内存内容寻址存储宿）自动卸载，仅将外部对象引用（URI + SHA-256 + 字节大小）写入实体列与 `_Interaction_`，保护 OLTP 缓冲池与事件扫描内存。 |
| **4. 物理索引与读一致性提示**<br/>`IndexSpec` / `ReadConsistency` | `Entity` / `Interaction` | • `IndexSpec(name, columns, unique, where_clause?, method: BTree \| Gin \| Hnsw(metric~, m~, ef_construction~))`<br/>• `ReadConsistency`: `Primary`（**默认**） \| `Replica(max_staleness_ms~ : Int64?)` | • `IndexSpec`：补充编译器无法从等值 AST 猜出的全文 `GIN` 或向量 `pgvector` `HNSW` 近似最近邻索引，与 Pass 5 自动合成索引统一纳管进 `DBSetup` 与 `Migration`。<br/>• `ReadConsistency`：允许高并发容忍轻微延迟的纯只读 `Get` 交互安全路由至只读副本连接池，默认 `Primary` 严格保证写后即读（Read-Your-Writes）。 |

---

## 4. 编译产物可观测性契约（Explainable Compilation）

为了彻底杜绝“编译器黑盒魔法难以调试”，`CompiledSchemaPlan` 必须暴露确定性、纯函数的编译诊断与解释快照 API：
- 每个 `Interaction` 的推导执行模式（`ReadOnlyQuery` / `TransactionalWrite`）、是否落 `_Interaction_`、静态事务隔离级别、精准唤醒的下游计算节点 ID 列表；
- 每个 `Entity` / `Relation` 的 `live_old_columns`、`redacted_secret_columns`、`pii_bindings`、可读物理表列名映射，以及**自动推导索引 vs 显式声明索引清单**（含推导来源说明，如 `"inferred from Lookup DriveNode.currentVersionId -> DriveVersion.id"`）。

这让业务团队与 AI Agent 在测试期即可对整个系统的物理执行计划做快照断言，把性能悬崖与安全漏洞 100% 拦截在上线之前。
