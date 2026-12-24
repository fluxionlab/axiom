# Axiom v2 四大核心架构决策与理论实践指南

> [!IMPORTANT]
> **决策准则**：本文档确立 `fluxionlab/axiom` v2 的四大核心架构拍板，所有决策均以 `interaqt` / `axiom` 的三条根本设计意图为标尺：
> 1. **业务规格严谨化**：用与编程语言无关的“数据概念与不变量定义”替代程序员对产品需求的机械命令式翻译；
> 2. **确定性增量与编译优化兜底性能**：让编译器与运行时凭借数学可证明的增量算法、反向静态推导与集合 SQL 下推自动获得生产级高性能；
> 3. **非数据变化走声明式 IoC**：外部异构能力只声明端口契约与需求，不写命令式主动调用胶水，同时保持内核概念正交极简。

---

## 先修知识地图：四条历史脉络与两条正交数学轴

计算机科学史上曾有四条独立脉络试图终结“人工翻译业务逻辑”：

| 历史脉络与代表系统 | 核心思路 | 未能成为通用业务后端主流的原因 | 对 `Axiom` v2 的启示 |
|---|---|---|---|
| **1. 第四代语言与模型驱动架构**<br/>（4GL、UML/MDA、BPEL 工作流） | 用流程图/状态图直接生成业务代码 | 错把“操作流程（How）”当核心，流程图比代码更难演进；无增量运行时。 | 坚持**“把操作变化的流程改写为数据本身的定义”**，果断退役残缺的 BPMN `Activity` 子系统。 |
| **2. 企业级声明式逻辑数据库**<br/>（Datalog、LogicBlox、RelationalAI、Datomic） | 一切业务概念与派生规则皆为关系逻辑断言 | 擅长静态关系推导，缺乏一等公民的**交互准入、历史状态机折叠与外部分布式副作用协同**。 | “严谨业务概念 = 关系/逻辑定义”完全可行，但必须与交互准入和外部 IoC 端口结合。 |
| **3. 增量视图维护（IVM）与流式代数**<br/>（DBToaster、Materialize、**DBSP / Feldera**） | 把关系代数编译为确定性增量算子，源表变化 $\Delta A$ 时只算 $\Delta B$ | 纯读侧流计算引擎，不负责写侧 OLTP 事务原子准入、行锁守卫与状态折叠。 | **DBSP 定理证明**：整个正关系代数在带符号重数集合（Z-Set）上均存在精确的确定性增量导数算子。 |
| **4. 事件溯源与企业本体引擎**<br/>（EventStore、Axon、Palantir Ontology `Object/Link/Action`） | 所有写操作走严谨的 `Action` 事件，状态由事件折叠产生 | 纯事件溯源在跨实体派生时迫使程序员手写数百个脆弱的事件投影器，极易漏订与乱序。 | 这正是 `Mesh` 退化出 397 个单状态 `StateMachine` 的理论根源——把本该由 IVM 自动维护的数据不变量退化成了手写事件投影器！ |

### 业务系统的两条正交数学轴

1. **状态派生轴（State-Derived Invariants，$B = Q(A_1, \dots, A_k)$，关系代数 / IVM）**：
   - **本质**：概念 $B$ 的值**只取决于当前时刻概念 $A$ 的快照**，与历史事件路径无关（无记忆性）。例如：`工作区已用容量 = 当前存活文件大小之和`、`网盘节点展示时长 = 当前指向版本的时长`。
   - **铁律**：绝不让开发者去枚举监听哪些交互事件！编译器必须根据 $Q$ 的白盒代数 AST，在 $A$ 发生 $\Delta A$ 时自动增量计算并下推 $\Delta B$。
2. **历史折叠轴（History-Sensitive State，$S_{t+1} = \delta(S_t, E)$，余代数 Coalgebra / Mealy 状态机）**：
   - **本质**：概念 $S$ 的当前值**取决于历史事件序列**，无法从其他表当前快照静态推导。例如：`订单状态流转`、`账本扣费流水`、`版本修订提交`。
   - **铁律**：折叠的最小原子单位必须是**整条记录元组（Record/Tuple）**而非被拆碎的单个属性列，且自带数据库级期望状态乐观锁（CAS）。

---

## 决策总览

| 方向 | 架构拍板（Axiom v2 权威规范） |
|---|---|
| **1. 数据衍生代数边界** | **闭合“关系增量算子集 + 记录级多列归约器 + 层级闭包与定点数约束”**：解耦物理 `Relation` 与逻辑等值连接键，补齐 **`Keyed GroupBy`（含 `Min/Max/LatestBy`）**、**`Lookup`（跨实体指针解引用多列投影）**、**`KeyedProjection`（自然键身份多源合流视图）**、**`RecordStateMachine`（多列原子演化 + 内置状态/版本 CAS）**、**自关联传递闭包谓词（`WITH RECURSIVE`）** 以及 **`CheckConstraint` + `Decimal(precision, scale)`**。 |
| **2. Open Schema 与模块化** | **纯不可变概念声明 + 模块包 `SchemaModule` + 外部规则绑定（`ComputationBinding` / `PolicyBinding`） + `Schema::compile` 全图闭合编译**：内联写法保留为自动脱糖语法糖；`Schema::compile` 编译期强制执行**派生目标全局唯一写者**、**计算依赖分层无环**与**`Protected` 交互准入单调 `AND` 合取 + 默认 Fail-Closed**。 |
| **3. IoC 异步与时间接缝** | **内核级同事务 `_Outbox_` & 持久化定时触发队列 `_ScheduledTrigger_` + 概念层声明式 `ExternalProcess` 端口宏，零内置网络/LLM Worker 执行器，正式退役 BPMN `Activity`**：由编译器将 `ExternalProcess` 自动展开为单调代际围栏 `attempt_fence`、Outbox 发射、超时注册与带围栏校验的原子回流结算接口 `settle_external_process`。 |
| **4. 物理下推、反向推导与大文档边界** | **对内升级为“白盒表达式 AST + `反向推导 + 标注` 六大编译 Pass → 集合级 SQL 下推 + 自动二级索引合成 + 按活跃度零写库只读分流”；对外将 50MB 高频协同文档与动态列电子表格划为“伴生命令归约数据面”**，通过框架内置 **`ExternalBlobRef` 载荷卸载 + `ScopedSequence` + SQL 窗口级 `Retention::Cap` 回执封套**标准对接。 |

---

## 方向一：闭合关系型数据衍生代数与完整性底座

### 1.1 新增与升级原语规范

1. **`Keyed GroupBy` 分组增量聚合（含 `Min` / `Max` / `LatestBy`）**：
   - 解除“属性级聚合必须依赖物理 `Relation`”的限制：支持通过 `JoinKeySpec::RelationPath(name~, direction~)` 或 **`JoinKeySpec::KeyEquiJoin(pairs~)`**（单键或多键属性等值元组）对齐宿主记录与源记录。
   - **阿贝尔群算子**（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`）：拥有代数逆元，插入、删除及分组键从 $g_1 \to g_2$ 迁移均走严格 $O(1)$ 增量更新（支持单条参数化 SQL `SET col = col + $delta` 下推；对需读写的复合状态如 `Average`/`Every`/`Any` 在 `ReadCommitted` 下先对宿主行加 `FOR UPDATE` 行锁防并发覆盖）。
   - **半格极值算子**（`Min`、`Max`、`LatestBy(order_key~, value_key~)`）：插入或刷新更优极值时走 $O(1)$ 比较更新；当且仅当当前极值源记录被删除或向劣向修改时，先对宿主记录加 `FOR UPDATE` 行锁，再自动退化为基于编译器自动合成复合索引 `(group_key, order_key DESC/ASC)` 的单次 `LIMIT 1` 点查（$O(\log N)$），确保 `ReadCommitted` 并发下的串行化正确性。
2. **`Lookup`（跨实体指针/外键解引用多列投影）**：
   - 以专属多列目标 `ComputationTarget::Properties(record~, properties~)` 挂载于宿主，声明宿主通过本行指针字段（或 `n:1` / `1:1` 关系）指向目标实体键，并将目标实体的 1 至 $K$ 个字段响应式投影到宿主派生属性上（支持未命中/空指针时的显式默认值或 `Null`，不会锁死宿主其余普通事实列）。
   - 自动实现双边连接增量导数 $\Delta(A \bowtie B) = (\Delta A \bowtie B) \oplus (A_{\text{after}} \bowtie \Delta B)$ 与 `ReadCommitted` 并发安全协议：
     - 正向腿（宿主指针切换或置空）：在支持行锁的驱动上对目标行加 `FOR SHARE` 读取（与反向腿排他更新严格串行化）、对宿主行加 `FOR UPDATE` 原子刷新全部投影列（目标不存在或对应列为空时精确置空，杜绝旧版本残留）；
     - 反向腿（目标记录字段更新或删除）：经编译器自动合成的宿主反向外键索引 `host(ptr_key)` 仅锁定并精准刷新当前指向该目标的宿主行（历史非当前版本更新自动零副作用）。
3. **`KeyedProjection`（自然键身份多源合流数据投影视图，统一升级数据轨道 `Transform`）**：
   - 彻底废弃位置下标 `(sourceRecordId, transformIndex)` 追踪机制；派生实体/关系显式声明确定性自然输出键 `key_properties: Array[String]`（`EntityToTableMap` 自动为其建立物理唯一索引），完整支持**一个或多个驱动源（`sources`）**的 `1:1`、`1:N`、`N:1` 多对一合流展开及伴随 `Lookup` 关联读取。
   - **重数安全（DBSP Z-Set Multiplicity）与 `ReadCommitted` 原子对齐**：新增键或既有键内容变更走原子 Upsert / 目标键行锁更新（保持派生行主键 `id` 稳定不断链！）；当某条源记录被删除或不再产出自然键 `k` 时，精确检查是否仍有其它存活源记录贡献键 `k`（重数 $> 0$ 则保留/刷新，仅当重数归零时才执行 `DELETE`），彻底杜绝多对一合流误删与无谓的 `RequireSerializableRetry`。
4. **`RecordStateMachine`（记录级多列原子状态机 / `EntityReducer`）**：
   - 以 `ComputationTarget::Properties` 挂载在 `Entity` 或 `Relation` 上，显式声明受其管辖的 `state_property`、`owned_properties: Array[String]` 以及可选的乐观基线版本/租约围栏校验（`version_property` / `expected_version_path`、`fence_property` / `expected_fence_path`），管辖列全部纳入 `DerivedFieldGuard` 与编译期唯一写者校验。
   - 每次匹配转移事件时：仅执行 **1 次**目标记录定位，生成带数据库级 **`WHERE <state_col> = $expected_state`**（及可选版本/围栏条件）的原子多列 `UPDATE`；若 CAS 未命中则精确区分并抛出类型化并发冲突错误 `RuntimeError::ConcurrencyConflict`（细分 `StateCasMismatch` / `VersionConflict` / `FenceLost`，严格区别于业务准入拒绝 `AdmissionDenied`），成功后仅发出 **1 条**包含完整新旧行快照的 `RecordMutationEvent`，从根源上消灭半更新中间态（Torn Row）与属性数组顺序依赖。单属性 `StateMachine` 保留为其单列特化形态。
5. **层级自关联传递闭包（Transitive Hierarchy Predicate & Subtree Lock）**：
   - 在 `BoolExp` / `MatchExp` 中提供原生层级祖先/后代传递闭包谓词（如 `HierarchyMatch(parent_field_or_relation~, root_id~, include_self~, max_depth~)`），由 `SQLBuilder` 在 SQLite 与 PostgreSQL 上统一编译为参数化 `WITH RECURSIVE` CTE 子查询（内置防环深度上限），并支持在交互 `AdmissionSnapshot` 中对匹配子树加 `FOR UPDATE` 行锁，彻底免除手写不动点递归查库循环。
6. **`CheckConstraint` 与原生高精度定点数 `Decimal(precision, scale)`**：
   - 在 `src/core`（基于纯无 FFI `@bigint.BigInt` 中间态精确算术与十进制字符串规范化构造，零 `Int64` 乘法溢出、零 JSON `Double` 字面量污染）与 `@driver.SqlValue` 中引入一等公民 `Decimal`：PostgreSQL 物理映射为 `NUMERIC(p, s)`；SQLite 对 `1 <= p <= 18` 物理映射为按 $10^s$ 缩放的 64 位定点 `INTEGER`（使 SQLite 原生 `< / > / ORDER BY / MIN / MAX / SUM / SET col = col + $delta / CHECK` 100% 走精确整数指令，与 PostgreSQL 完全等价），彻底根除计费与配额账本中的 IEEE-754 浮点漂移。
   - 在 `Entity` / `Relation` 上提供纯代数表达式 AST `CheckConstraint`（如 `available + reserved <= quota`、`balance >= 0`），同时在写入前校验与数据库物理 `CHECK (...)` DDL 双层强制守护。

---

## 方向二：Open Schema 模块化绑定与闭合编译

1. **概念结构（Vocabulary）与规则绑定（Rules）彻底解耦**：
   - 引入 `SchemaModule`（可组合模块单元）、`ComputationBinding(target~, spec~)` 与 `PolicyBinding(interaction_name~, conditions~)`。
   - 基础模块（如 `drive`、`account`）只需导出纯净无依赖的 `Entity`、`Relation`、`Interaction` 值；上层特性模块（如 `project`、`billing`、`agent-permissions`）各自导出 `ComputationBinding` 与 `PolicyBinding`，由应用入口调用 `Schema::compile(modules)` 一次性闭合组装。单模块内联 `Property(computation=...)` 与 `Interaction(conditions=...)` 在编译入口自动脱糖为等价绑定。
2. **`Schema::compile` 三大编译期安全不变量**：
   - **派生目标唯一写者定理（含受控状态协同特例）**：若同一 `(entity, property)`（含 `Lookup` 与 `RecordStateMachine.owned_properties`）或派生实体/关系被超过一个计算声明管辖，编译期立即抛出 `SchemaError::DuplicateDerivedOwner`；合法的受控协同特例是：同一宿主实体的 `ExternalProcessSpec`（独占 `attempt_fence_property`）可与该宿主的 `RecordStateMachine` 协同驱动同一个 `state_property`（编译期强制验证 `ExternalProcessSpec` 的触发态与各终态均属于该状态机声明的合法状态节点）；`ScheduledTriggerSpec.on_due_patches` 与该状态机同样可以共管，写状态列时受同样的验证；外部过程与定时触发器之间可以共管围栏以外的列。同一规则按存储列判定：一个存储列只有一个声明的属主，合并实体与其输入、视图与其基表、同一基表的各个视图所指的同一列算一列，关系存成外键时，外键列的属主是这条关系。两条都不由计算产出的关系，或这样的关系与一个没有声明管辖的属性，可以共用一列。
   - **分层无环依赖图（Stratified Acyclic DAG）**：跨模块汇聚全部数据依赖与同步事件触发边做拓扑分层，存在环路则在编译期直接报出精确环路路径。
   - **准入策略单调合取与默认 Fail-Closed**：`Interaction` 显式携带 `visibility: Public | Protected`（默认 `Protected`）。在 `Schema::compile` 中，多个模块对同一交互声明的 `PolicyBinding` 自动按 **`AND`（逻辑合取）** 组合（任何模块只能收紧权限，绝不能覆盖放宽前序模块权限）；任何 `Protected` 交互若有效准入条件为空，编译期直接抛出 `SchemaError::UnprotectedInteraction` 拒绝构建（保留 `Schema::new` 低层兼容入口可通过显式编译选项控制）。

---

## 方向三：同事务 Outbox、持久化定时触发器与声明式 `ExternalProcess` 端口

1. **同事务持久化信箱（`_Outbox_`）**：
   - 与业务事实写入和同步派生计算处于**同一个 SQL 事务**内落库，持久化完整事件载荷与脱敏后的 `(record, old_record)` 变更快照。
   - 提供多副本并发安全的租约认领与结算 API（PostgreSQL 基于 `FOR UPDATE SKIP LOCKED`，SQLite 基于原子 CAS 租约时间戳），内置重试计数、指数退避 `available_at`、租约超时回收与死信（`DeadLetter`）状态，彻底解决内存 `postCommit` 崩溃丢失与 `update/delete` 无法重放的架构隐患（同时保留轻量内存 `post_commit` 供纯进程内无状态通知兼容使用）。
2. **持久化定时触发队列（`_ScheduledTrigger_` / 真 `RealTime`）**：
   - 当实体声明截止期状态转移或 `RealTime` 计算出下一个时间跨越点 `next_recompute_time` 时，通过运行时定时器钩子在同一业务事务内向 `_ScheduledTrigger_` 注册带 `due_at_ms` 与代际号 `generation_fence` 的持久触发行（若实体提前结单或更新截止期则同事务作废/刷新旧触发行）。
   - 提供幂等并发安全的 `drain_due_triggers(controller, now_ms?, limit?)`（定义于 `src/async_computations` 并由顶层 `@axiom` 门面统一重导出），到期自动在独立可重试事务内校验租约与 `generation_fence` 并精准驱动目标状态转移或局部 `RealTime` 重算及衍生聚合（如超时自动释放冻结配额）。触发器派发的每个目标（交互、事件源）在自己的事务里先锁宿主行、再锁触发器行，核对后执行，并在同一事务里记下已完成，所以每次到期每个目标最多提交一次；`cancel_trigger` 返回 `true` 之后不再有写提交。
3. **声明式外部异步过程端口（`ExternalProcess`）与 `Activity` 退役**：
   - 在宿主实体上声明 `ExternalProcessSpec`（触发状态/事件、独占 `attempt_fence_property`、Outbox 输入投影、可选 `timeout_ms`、以及基于纯表达式补丁 AST 的 `on_started` / `on_completed` / `on_failed` / `on_cancelled` / `on_expired` 终态归约规则）。
   - 运行时在同步计算 `Scheduler::propagate` 收敛之后、`after_dispatch` 与幂等结果封存之前自增宿主 `attempt_fence`（单向传播下游计算且绝不递归重入），并在事务提交前原子刷入 `_Outbox_` 与超时 `_ScheduledTrigger_`；暴露统一回流结算入口 `settle_external_process(controller, process_name, record_id, attempt_fence, outcome) -> SettleOutcome`（由顶层 `@axiom` 重导出）：框架在事务内强制校验 `attempt_fence == current_fence`——过期僵尸 Worker 的迟到写回或重复结算以正常幂等枚举 `SettleOutcome::StaleAttemptIgnored` / `SettleOutcome::AlreadySettled` 零副作用返回（不抛异常打入死信），命中当前代际则原子提交多列状态归约并联动下游账本/配额增量计算。
   - 正式退役旧版半成品 BPMN `Activity` 子系统，复杂外部编排执行面（LLM 流、渲染重试、沙箱进程）保持在外部 IoC 组件中消费 `_Outbox_` 并调用 `settle_external_process`。

---

## 方向四：物理层集合 SQL 下推、`反向推导 + 标注` 与大文档伴生边界

1. **受《[`反向推导 + 标注` 编译器黄金总纲](file:///Users/camus/Work/fluxionlab/axiom/docs/architecture/compiler-backward-inference-and-annotations.md)》驱动的物理执行平面**：
   - **读请求按活跃度零写库分流**：默认 `Auto` 模式下，无下游消费者的 `Get` 交互自动编译为 `ReadOnly` 查询计划（零 `_Interaction_` 写入、零写事务锁、零 `retention` 触发、零调度器唤醒，且在标注 `@readConsistency(Replica)` 时可路由至只读副本驱动）；一旦新增计算或 Outbox 订阅该 `Get` 事件，编译器自动将其升格为事务内持久化事件，无需人工改代码；确需合规留痕或高频埋点则通过 `@audit(TransactionalAudit | TelemetryStream | Ephemeral)` 显式标注。
   - **可读物理命名与二级索引体系**：废除无差别哈希混淆列名，优先保留语义可读表名与列名（仅在超出 PostgreSQL 63 字节标识符上限时做可读前缀截断 + 确定性短哈希后缀）；支持显式声明与编译器反向自动合成 B-Tree、Partial（`WHERE`）、Unique 及 PostgreSQL 自定义索引（`GIN` / `pgvector` `HNSW`）。
   - **消除全部 N+1 与全表拉内存悬崖**：
     - 依据编译期 `oldRecord` 字段活跃度分析，对无需旧值的更新直接生成单条集合级 `UPDATE ... WHERE`；
     - `n:n` 与自对称关系水合改为批量 `IN (...)` 查询；
     - 彻底移除 `QueryExecutor` 剥离 `LIMIT/OFFSET` 拉全表内存去重切片的危险路径，统一编译为 SQL `EXISTS` 半连接、`COUNT(*) OVER()` 或 Keyset 游标分页；
     - `EntityRetention::Cap` 全面下推为单条 SQL 窗口函数删除 `DELETE FROM ... WHERE id IN (SELECT id FROM (SELECT id, ROW_NUMBER() OVER (PARTITION BY ... ORDER BY ...) AS rn FROM ...) WHERE rn > $cap)`；
     - 补齐一等查询接口：`count`、`aggregate`（`GROUP BY` + `COUNT/SUM/MIN/MAX/AVG`）、`find_page` 及参数化距离/排序表达式（支持 `pgvector` `<=>` KNN 与全文检索排序）。
2. **大文档与动态列电子表格的伴生边界（Companion Command-Reducer Envelope）**：
   - 50MB 协同画布/时间线的内部高频操作归约 `(DocState, Op[]) => DocState` 与运行期用户动态建列的 10 万行电子表格继续驻留于专用伴生组件，绝不拆碎塞入 OLTP 实体表。
   - `axiom` 内核提供标准化伴生封套原语：`@storageMode(ExternalBlobRef)` 大载荷引用卸载、有界哈希幂等键（永不触发 PG B-Tree 2.7KB 索引限制）、`ScopedSequence` 版本号分配、SQL 窗口级 `Retention::Cap` 操作回执保留，以及基于 `@pii(subjectKey)` 与 `@secret` 的全链路脱敏与跨内部表主体级擦除。
