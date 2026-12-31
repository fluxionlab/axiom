# Axiom 项目画像

## 1. 项目定位

`fluxionlab/axiom` 是基于 MoonBit 1.0 构建的**闭合编译型声明式业务本体（Business Ontology）与增量关系状态引擎**。它在完整吸收 TypeScript 框架 `interaqt`（v4.13.0，本机只读参考路径 `/Users/camus/Work/interqat/interaqt`）核心理念与大规模生产应用 `Mesh`（`/Users/camus/Work/medeo/mesh-wt/main`，严格只读）实战检验的基础上，在 **Axiom v2** 中全面演进为集「开放模块化规则绑定（Open Schema）+ 闭合关系增量代数 + `反向推导 + 标注` 静态编译器 + 集合级 SQL 下推 + 同事务 Outbox/定时器与声明式 `ExternalProcess` 端口」于一体的第二代引擎。

- **解决的核心问题与主要使用者**：面向业务后端开发者与 AI 编码智能体（AI Agents）。传统后端将业务不变量分散在命令式服务层、手工 SQL 拼接、缓存失效和跨表更新胶水中，极易在并发事务与多模块演进时产生状态漂移或性能悬崖；`axiom` 让开发者只声明纯粹的数据拓扑（`Entity`、`Property`、`Relation`、`RealDictionary`）、开放式衍生与准入绑定（`ComputationBinding`、`PolicyBinding`）、外部异步过程端口（`ExternalProcess`）与正交业务语义标注（`@audit`、`@sensitivity`、`@storageMode`、`@index`、`@readConsistency`），由 `Schema::compile` 统一完成反向活跃度推导、二级索引自动合成、静态隔离级别判定、集合级参数化 SQL 下推与增量状态收敛。
- **架构基本方向**：
  1. **纯 SQL 编译与双数据库方言执行架构**：所有事实读写、多态视图过滤、增量聚合下推、窗口淘汰与持久化信箱/定时器均编译为参数化 SQL，统一在 **SQLite**（`native` 经系统 `-lsqlite3` C-FFI、`js` 经 Node 26 内置 `node:sqlite`）与 **PostgreSQL**（`native` 经 `libpq` C-FFI、`js` 经 `pg` + `@js_async.Promise::wait`）上运行，跨 `native` 与 `js` 双后端保持完全一致的事务与查询语义。
  2. **纯声明式 Open Schema 与闭合编译模型**：彻底废弃旧版 TypeScript 的 `Klass.instances` 全局可变静态单例注册表与跨模块加载期猴子补丁；支持通过 `SchemaModule`、`ComputationBinding`、`PolicyBinding` 跨模块无环组装并在 `Schema::compile` 期执行派生目标唯一写者证明、准入单调 `AND` 合取 + `Protected` 默认 Fail-Closed 校验，以及六大 `反向推导` 静态优化 Pass（产出可自省的 `CompiledSchemaPlan`）。编译好的 schema 不能改动：内核用的就是交给它的那一份，不是副本；它和声明里的列表都是 `ReadOnlyArray`，JSON 是只读的 `JsonLiteral`，构造函数收下普通数组与 JSON 时取副本。应用按名字登记的函数不在其内：函数读到会变的状态，回答就跟着变。给声明加公开字段时，不要用能原地改的类型（`Array`、`Map`、`Json`）。
  3. **独立零耦合定位与清晰伴生边界**：完全独立于 `fluxionlab/delta` 与 `fluxionlab/facet`，零本地模块依赖；对高频 50MB 协同文档归约与运行期动态列电子表格保持清晰的伴生数据面边界（通过 `ExternalBlobRef` 载荷卸载、`ScopedSequence` 与 SQL 窗口级 `Retention::Cap` 回执封套对接），对外暴露类型安全的 `Controller` 派发与结算接口、丰富的 `ERStorage` 查询/聚合/分页接口及同事务 `_Outbox_` 端口。
- **权威工程规则与架构设计文档位置**：
  - 仓库快速守则：`AGENTS.md`
  - 项目完整架构与工程约束：`docs/agent-project-profile.md`（本文）
  - **Axiom v2 与新内核核心架构基准文档**：
    - 实践问题全量审计：`docs/architecture/interaqt-mesh-practice-review.md`
    - 四大核心架构拍板：`docs/architecture/axiom-v2-architectural-decisions.md`
    - 编译器黄金总纲：`docs/architecture/compiler-backward-inference-and-annotations.md`
    - 编程理念与先例审视：`docs/architecture/programming-philosophy-and-prior-art-review.md`（结合 GitHub Issue `#63` 与 `#78` 共识）
  - 统一门禁脚本：`scripts/ci.sh`（自动调用 `scripts/ensure-deps.sh`、`scripts/ensure-pg.sh`、`scripts/must-not-compile.sh`、`scripts/every-bound-is-needed.py`）
  - 语义参考基线（严格只读）：`/Users/camus/Work/interqat/interaqt`

## 2. 功能目标

### 2.1 长期产品能力与核心业务概念

1. **声明式数据本体、完整性约束与语义标注（Concept Model & Annotations）**：
   - `Entity`：事实实体与派生实体；支持 `UniqueConstraint`（完整性约束，冲突报错回滚）、`NonNullConstraint`、**`CheckConstraint`**（白盒代数/布尔不变量，编译为写入前校验与数据库 `CHECK (...)` DDL）、`Entity.identity`（自然键幂等集合观测语义，并发重复插入经 `ON CONFLICT DO NOTHING` + 回查收敛到同一记录）、`Entity.retention`（`Ttl` 与 SQL 窗口级 `Cap` 淘汰策略）、`FilteredEntity` 与 `MergedEntity`。
   - `Property`、原生高精度 **`Decimal(precision, scale)`** 与自定义 `PropertyType`：支持标量、十进制固定精度定点数（基于 `@bigint.BigInt` 中间态精确算术，PostgreSQL 映射 `NUMERIC(p,s)`，SQLite 对 `1 <= p <= 18` 映射按 $10^s$ 缩放的 64 位定点 `INTEGER`，彻底消除账本浮点漂移与 `TEXT` 排序/算术退化）、JSON 结构化字段、自定义属性类型，以及正交语义标注 `FieldSensitivity`（`Public` / `Secret` 自动响应脱敏 / `Pii` 主体归属标记）与 `StorageMode`（`Inline` / `ExternalBlobRef` 配合可插拔 `ExternalBlobStore` 大对象引用卸载）。
   - `Relation`：支持 `1:1`、`1:n`、`n:1`、`n:n`、自对称关系、从属级联删除（reliance cascade）、关系扩展属性、`FilteredRelation` 与 `MergedRelation`。
   - `RealDictionary`、`EventSource`、`BoolExp`（含自关联层级传递闭包谓词 `HierarchyMatch`）与显式/自动推导二级索引 `IndexSpec`（B-Tree、Unique、Partial `WHERE`、PostgreSQL `GIN` / `HNSW` 向量索引）。
2. **Open Schema 模块化组装与 `反向推导` 编译器（`Schema::compile` & `CompiledSchemaPlan`）**：
   - `SchemaModule`、`ComputationBinding`、`PolicyBinding`：基础名词结构与上层衍生/准入规则解耦组装（保留单模块内联语法糖自动脱糖）；编译期强制校验派生目标单一写者、分层无环 DAG 以及 `Interaction` `visibility: Public | Protected` 下的准入策略单调 `AND` 合取与默认 Fail-Closed。
   - 六大静态 `反向推导` Pass：① 交互事件活跃度分析（默认 `Auto` 下无消费者的 `Get` 交互零 `_Interaction_` 写入、零写事务锁、零调度器唤醒，有消费者时自动升格落库；辅以 `TransactionalAudit` / `TelemetryStream` / `Ephemeral` 标注）；② 调度器死监听剪枝与 `(record, mutation, interaction_name, changed_fields)` 四维 $O(1)$ 事件路由；③ 更新前 `oldRecord` 字段级活跃度分析；④ 载荷裁剪、`@secret` 强制脱敏与定长哈希幂等键；⑤ 从准入、视图、连接、极值与淘汰 AST 自动合成并去重二级索引；⑥ 按可达计算图静态推导 `ReadOnly` / `ReadCommitted` / `Serializable` 隔离级别与读写副本路由计划。
3. **关系型对象存储与集合级 SQL 下推编译器（`ERStorage`）**：
   - `EntityToTableMap` 与可读物理命名：按基数自动内联外键或建连接表，保持语义可读的物理表名与列名（仅超 63 字节标识符上限时截断加确定性短哈希），自动管理主外键约束、`CheckConstraint` 及显式/推导 `IndexSpec` DDL。
   - 高性能集合级读写与丰富查询面（读方法对应用公开；写方法带 `@kernel.Cap` 参数，只有本模块调用得到）：依据 `oldRecord` 活跃度下推盲集合 `UPDATE ... WHERE`；批量 `IN (...)` 关联水合；`WITH RECURSIVE` 层级传递闭包查询与子树加锁；彻底废除拉全表进内存切片分页与内存 `Cap` 淘汰，全面下推为 SQL `EXISTS`、`COUNT(*) OVER()`、Keyset 游标分页与 `ROW_NUMBER() OVER (PARTITION BY ... ORDER BY ...)` 窗口淘汰；提供 `count`、`aggregate`（`GROUP BY`）、`find_page`、参数化自定义排序/向量距离表达式（如 `pgvector` `<=>`）及跨业务表与内部框架表的 `@pii` 主体级擦除执行器。
4. **闭合同步计算引擎（Relational IVM & Record-Level Event Folding）**：
   - **状态派生轴（Relational IVM）**：
     - **`Keyed GroupBy` 聚合**：解耦物理 `Relation` 与逻辑等值连接键（支持 `Relation` 路径或任意外键/属性元组连接），覆盖阿贝尔群 $O(1)$ 增量算子（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`，支持单条 SQL 差值更新下推）与半格极值算子（**`Min`、`Max`、`LatestBy`**，$O(1)$ 极值刷新 + 依赖合成复合索引的 $O(\log N)$ `LIMIT 1` 删除回退）；
     - **`Lookup`（跨实体指针/外键解引用多列投影）**：精确实现双边连接增量导数（指针切换、目标更新、目标删除/置空自动同步）；
     - **`KeyedProjection`（自然键身份数据投影视图）**：取代旧版位置下标 `Transform`，按显式自然输出键执行确定性 `insert / update / delete` 对齐并保持派生主键稳定；
     - `FilteredEntity` / `FilteredRelation`（行内谓词单遍增量判定与跨表关联差分）、`MergedEntity` / `MergedRelation`、`RealDictionary` 与 `Custom`。
   - **历史折叠轴（Event Folding）**：
     - **`RecordStateMachine`（记录级多列原子状态机）**：单次目标定位、数据库级 `WHERE state = $expected`（及可选版本）CAS 乐观锁、原子多列更新补丁与单条变更事件（彻底根除半更新中间态 Torn Row 与单状态自环碎片化；单列 `StateMachine` 为其兼容特化）；
     - 事件轨道 `Transform` 与基于 `storage.atomic` 的 `ScopedSequence`（支持单号与区间预留）。
5. **交互控制器、同事务 Outbox、持久化定时器与 `ExternalProcess` 端口**：
   - **事实的写入入口**：应用经交互处理器的 `ActionWriteContext` 与事件源写基础事实；迁移写回填值与迁移处理器交回的值；计算只写它在 schema 里声明的目标，由 `authorize_computation_write` 一处判定，外部过程与定时触发器写它们声明的列。`Controller`、`BusinessTransactionScope`、`ManagedRuntime`、审计上下文没有直接写事实的方法。
   - `Controller.dispatch` 与 `dispatch_event_source`：依据 `CompiledSchemaPlan` 直接以静态推导出的模式（只读快照/副本查询并返回 `DispatchResult.data`，或精确隔离级别可重试事务）执行；严格区分并发 CAS/版本/围栏冲突（`ConcurrencyConflict` 细分 `StateCasMismatch | VersionConflict | FenceLost`）与业务准入拒绝（`AdmissionDenied`）；支持定长哈希幂等防重放、`run_in_business_transaction`（`SAVEPOINT` 及安全的事务内组合子派发）与 `@secret` 响应脱敏。
   - **同事务 `_Outbox_` 与 `_ScheduledTrigger_`（真 `RealTime`）**：与主业务写入同事务落库，完整保全 `(record, old_record)` 快照并支持 PostgreSQL `FOR UPDATE SKIP LOCKED`（及 SQLite 原子租约）多副本并发认领、重试退避与死信；持久化截止期触发队列支持带 `generation_fence` 的到期自动状态流转、精准 `RealTime` 重算与配额释放。
   - **声明式 `ExternalProcess` 端口（旧版 BPMN `Activity` 已正式退役移除）**：声明宿主实体的外部异步作业契约（独占 `attempt_fence_property`、允许与同宿主 `RecordStateMachine` 协同管辖 `state_property`、输入投影、超时、纯表达式补丁 AST 终态归约），自动维护单调 `attempt_fence` 代际围栏、Outbox 投递与超时注册，通过 `settle_external_process` 原子拦截僵尸 Worker 迟到写回（返回幂等枚举 `SettleOutcome::StaleAttemptIgnored | AlreadySettled | Applied`）并联动账本/配额结算；同时保留跨事务异步计算任务队列（`AsyncComputationEngine`）。
6. **云原生模块化在线 Schema 迁移引擎（Schema Migration）**：
   - 完整纳管 v2 全部绑定、约束、二级索引、`Decimal`、新衍生算子与 `ExternalProcess` / `_Outbox_` / `_ScheduledTrigger_` 元数据；剥离脆弱的函数源码文本哈希，采用显式计算语义 `version` + 结构化 AST 签名。
   - 采用 PostgreSQL 会话级 `pg_try_advisory_lock`（进程崩溃连接断开即自动释放，杜绝部署死锁）；支持安全列类型升格（`ALTER COLUMN`，如 `Int -> Float/Decimal`）与受审计 `Computation Takeover`（事实列转派生列安全回填/校验）；以**集合级 SQL 回填**与 **Keyset 分批游标重算**彻底取代双遍巨型 `SERIALIZABLE` 全表拉内存迁移，并支持多副本滚动发布 N-1 兼容门禁与故障注入断点续跑（kill-resume）。

### 2.2 明确的非目标与范围边界

- **不支持 MySQL 方言**：仅支持 SQLite 与 PostgreSQL。
- **不依赖 `@delta` 或 `@facet`**：`axiom` 自身管理 SQL 关系映射与事务内派生拓扑，零外部本地模块依赖。
- **不维护全局可变静态注册表**：禁止任何 `Klass.instances` 全局可变单例池或加载期猴子补丁。
- **不内置异构异步 Worker 执行器、50MB 文档内存协同引擎、动态列用户态表格引擎或 HTTP/WS 网络网关**：外部 IO/LLM 流执行、高频画布/时间线内存操作归约与动态电子表格均通过声明式 `ExternalProcess`、`_Outbox_` 与伴生封套标准对接；旧版半成品 BPMN `Activity` 子系统（原 `src/activity/`）已正式退役移除，仓库终态为 8 个活跃子包与统一根包 `@axiom` 门面。

## 3. 技术目标

- **多目标编译与行为一致性**：
  - 全量包（`src/**`）必须在 `--target native` 与 `--target js` 下零警告通过 `moon check --deny-warn` 与 `moon test`。
  - 纯无 FFI 子包（包括旧 v2 的 `src/core`，共享内部包 `src/internal/{kernel,text,digest,calendar}`，以及新内核纯声明/规划/编译子包 `src/ontology`、`src/plan`、`src/sql_compiler`）必须同时通过 `--target wasm-gc` 编译与测试。
  - 同一业务模型在支持的目标后端（`native` 与 `js`；v2 包同时覆盖 SQLite 与 PostgreSQL，新内核 `src/engine` 面向 PostgreSQL 18）上必须产出一对一等价的查询结果、计算收敛值与错误分类（除方言通过 `DriverCapability` 显式声明的能力差异外）。
- **Perceus 原生引用计数零环约束**：
  - MoonBit `--target native` 采用 Perceus 确定性引用计数且无循环垃圾回收器。任何长生命周期结构（`Schema`、`CompiledSchemaPlan`、`CompiledPlan`、`EntityToTableMap`、`ComputationSourceMap`）**严禁**构造跨 `struct` / `enum` / `Ref` / 闭包捕获的双向引用环；一律使用名称键或 Arena 数组下标（`NodeId(Int32)`）表达图边。
- **事务原子性与并发安全**：
  - PostgreSQL 驱动支持多独立连接池并发事务与可选只读副本驱动分流，精确映射可重试冲突（`40001`、`40P01`、`55P03`）、唯一约束冲突（`23505`）与检查约束冲突（`23514` `check_violation`），且仅在 `Entity.identity` 路径生成精确限定目标唯一列集的 `ON CONFLICT (...) DO NOTHING`。
  - 新内核遵循 GitHub Issue `#63` 定稿的「逐条分层折叠」形式语义（同层读层初值、碰撞组按声明全序逐条折叠、层末重算派生列与核对 `GateDecl`、已达成幂等去重与 `O(1)` SQL 纪律）以及 Issue `#78` 的并发安全要求：门锁获取、行预锁与 `ReadCommitted` / `Serializable` 隔离级切换采取 Fail-Closed 静态白名单证明，零死锁、零写偏序/幻读违例、零跨执行路径语义分叉。

## 4. 代码职责

仓库源码位于 `src/`（模块名 `fluxionlab/axiom`），由 `scripts/every-bound-is-needed.py` 强制实施全仓封闭包分区与依赖白名单，分为**新内核四包 + 新内部包 + 对比测试叶包**、**共享基础设施三包**，以及**已冻结的 21 个 v2 对照基线包**：

### 4.1 新内核活跃子包（目标拥有声明式本体与 PostgreSQL 18 引擎）

| 子包路径 | MoonBit 包导入路径 | 核心职责 | 允许依赖的本仓库子包 |
|---|---|---|---|
| `src/ontology/` | `fluxionlab/axiom/ontology` | 目标拥有强类型声明式业务本体：不可变 `Entity` / `EntityAuthority` / `Field`（四角色 `Fact`/`ImmutableRef`/`Derived`/`Registered`/`State` 与四可见性 `Public`/`Personal`/`Secret`/`SecretPersonal`）、`Expr`、`TransitionStmt`、`DerivedDef`（`SameRowScalar`/`GroupAggregate`/`Extremum`/`Lookup`/`KeyedProjection`）、`ActionDecl`、`CascadeRuleDecl`、`GateDecl`、`PolicySpec`、`QuerySpec`、`OutboxDecl`/`TimerDecl`/`ExternalProcessDecl` 与 `SchemaModule`（零 FFI，`native` + `js` + `wasm-gc`） | `internal/{kernel,text,digest,calendar}` |
| `src/plan/` | `fluxionlab/axiom/plan` | 闭合代数静态编译器与规划器（`compile_modules` -> `CompiledPlan`）：唯一拥有权与列角色校验、派生无环图 Graph 1 与传递闭包、级联图 Graph 2 有界层数与 SCC 证明、碰撞分组与排序检查（`collisions.mbt`）、表级写/锁前驱图 `G_tbl`、擦除信息流格与主体擦除计划（`privacy_flow.mbt`）、只读查询规划（`query_plan.mbt`）、异步钩子规划（`async_plan.mbt`）、索引合成、锁门与事务隔离级推导（`analysis.mbt`）（零 FFI，`native` + `js` + `wasm-gc`） | `ontology`, `internal/{kernel,text,digest,calendar}` |
| `src/sql_compiler/` | `fluxionlab/axiom/sql_compiler` | PostgreSQL 18 纯参数化 SQL 编译器（`compile_plan` -> `CompiledSqlBundle`）：业务表/内部表/索引/约束 DDL（`ddl.mbt`）、表达式与 Decimal 精确算术 SQL（`expr_sql.mbt`）、Mode A/B/C/D DML 与门锁/行锁 SQL（`dml_sql.mbt`）、IVM 增量差值/极值/Lookup/KeyedProjection SQL（`ivm_sql.mbt`）、3VL 连接与策略感知只读查询 SQL（`query_sql.mbt`）、异步 Outbox/Timer/Receipt/ExternalProcess SQL（`async_sql.mbt`）、主体擦除 SQL（`erasure_sql.mbt`）及与 `PlanOpTag` 严格 1-to-1 双射的 `SqlPlanOp` ADT（`ops.mbt`）（零 FFI，`native` + `js` + `wasm-gc`） | `ontology`, `plan`, `internal/{kernel,text,digest,calendar}` |
| `src/engine/` | `fluxionlab/axiom/engine` | PostgreSQL 18 执行引擎（`Engine::open`/`dispatch`/`query`/`erase_subject`/Outbox/Timer/Receipt/ExternalProcess）：事务管理与 `40001`/`40P01`/`55P03` 重试循环、门锁与行预锁、Mode A (`CrossTableWarSiblingCte`) / Mode B (`MixedFoldSetSinglePublish`) / Mode C (`set_pushdown.mbt`) / Mode D (`fold.mbt` + `eval.mbt`) 分层执行与 IVM 刷新、只读查询执行与预授权裁剪（`query.mbt`）、因果根仲裁/外部回执/定时器/外部过程（`outbox_timer.mbt`、`causal_external_process.mbt`）、主体擦除与金丝雀扫描（`erasure.mbt`）（`native` + `js`） | `driver`, `ontology`, `plan`, `sql_compiler`, `internal/{kernel,text,digest,calendar}` |
| `src/internal/digest/` | 模块之外不能导入 | 新内核零 FFI 确定性哈希/摘要工具（`native` + `js` + `wasm-gc`） | 无 |
| `src/internal/calendar/` | 模块之外不能导入 | 新内核零 FFI 日历与时区调度计算工具（`native` + `js` + `wasm-gc`） | `internal/text` |
| `src/v2_comparison_test/` | 仅测试叶包（零非测试源码、零导出符号） | `v2` 旧内核与新内核在预约、付款、注销三条业务竖切上的行为与 SQL 条数对照测试（`native` + `js`） | 仅测试块导入 `@axiom`、`core`、`driver`、`engine`、`ontology`、`plan`、`runtime` |

### 4.2 共享基础设施三包与已冻结的 21 个 v2 对照基线包

| 子包路径 | MoonBit 包导入路径 | 核心职责 | 允许依赖的本仓库子包 |
|---|---|---|---|
| `src/driver/` | `fluxionlab/axiom/driver` | 共享异步数据库驱动与连接事务 Trait（`DatabaseDriver`、`TransactionConn`）、含精确 `Decimal` 的 `SqlValue` 与结果行类型、方言能力、PostgreSQL Advisory Lock 与 SQLSTATE 错误分类，以及 SQLite 与 PostgreSQL 双后端驱动实现（仅允许引用 `@core.DecimalValue`） | `core`（仅 `DecimalValue`）, `internal/kernel`, `internal/text` |
| `src/internal/kernel/` | 模块之外不能导入 | 能力类型 `Cap`：参数里有它的公开函数只有本模块调用得到 | 无 |
| `src/internal/text/` | 模块之外不能导入 | 严格 JSON 文本解析、规范化与半代理检测工具（新内核白名单导入） | 无 |
| `src/core/`、`src/storage/`、`src/manifest/`、`src/runtime/`、`src/computations/`、`src/async_computations/`、`src/migration/`、`src/write_model_prototype/`、`src/`（根包）及 12 个旧 `src/internal/*` | `fluxionlab/axiom` 及旧 v2 子包 | **已冻结的 Axiom v2 对照基线**（21 个包）：由 `scripts/every-bound-is-needed.py` 强制校验相对于基准提交 `9cb5d759` 保持**零 tracked diff、零 untracked 文件**；在新内核演进期间不新增特性，仅保持既有全量测试持续全绿 | 按既有 v2 分层冻结不变 |

**严禁违反的依赖与放置规则**：
- **冻结 v2 零触碰**：严禁修改 `scripts/every-bound-is-needed.py` 列出的 21 个冻结 v2 包与 `README.mbt.md` 中的任何文件，也不得在其目录下产生未跟踪文件。
- **能力与边界封口**：能写库、能取得 driver 或内核表映射、能装入未经声明的计算的公开函数，必须带 `@kernel.Cap` 参数；`Cap` 不得出现在公开的返回值、字段、回调参数、枚举变体、常量/类型别名或 `pub(open) trait` 的签名里。
- **新内核纯净度与严格 JSON**：新内核包严禁引用 `@core.*`；严禁调用 `@json.parse`、`Json::stringify`、`.stringify(`；`@text.*` 仅允许 `every-bound-is-needed.py` 白名单符号；`src/ontology`、`src/plan`、`src/sql_compiler` 严禁引入 FFI（必须持续通过 `--target wasm-gc`）。
- **`SqlPlanOp` 1-to-1 双射与泛型边界必要性**：每次增删 `SqlPlanOp` 构造子必须同步维护 `PlanOpTag`、`SqlPlanOp::op_tag`（禁止通配符 `_ =>` 分支，禁止 tag 折叠）与 `all_sql_plan_op_variants_sample()`；新内核公开包的每个泛型 trait bound 与密封 `pub trait` 均受 `scripts/must-not-compile/` 与 `scripts/every-bound-is-needed.py` 的翻转校验约束。
- **严禁反向依赖或 FFI 泄漏**：严禁反向依赖（如 `ontology` -> `plan`，`plan` -> `sql_compiler`/`engine`，`core` -> `storage`/`runtime`）；严禁把 C-FFI 或 JS `extern` 代码散落到 `src/driver/` 以外的子包。
- 并行 `worktree` 任务执行期间，必须严格遵守各自队列项规定的**独占写目录边界**，不得顺手修改相邻子包的 `.mbt` / `moon.pkg` / `pkg.generated.mbti` 文件。

## 5. 编码与修改原则

1. **根因修复与真实下推原则**：遇到 SQL 生成歧义、三值 `NULL` 偏差、增量重算漏触发或并发事务冲突时，必须在编译器 AST、活跃度推导 Pass、依赖图拓扑或 SQL 集合下推层定位修复根因；严禁用“静默拉全表进内存过滤/切片/重算”冒充 SQL 下推或增量分支，严禁吞异常或硬编码测试特例。
2. **生成接口文件（`.mbti`）与格式化规范**：
   - `src/**/pkg.generated.mbti` 由 `moon info` 自动生成，禁止手工编辑。
   - 每次修改公开类型、错误或函数签名后，必须执行 `moon info && moon fmt`，并审阅 `.mbti` diff 确认 native 与 js 目标接口零分叉且只暴露预期公共契约。
3. **MoonBit 1.0 语言与多后端 FFI 规范**：
   - 仅使用 MoonBit 1.0 `moon.mod` 与 `moon.pkg` 新语法；代码块之间以 `///|` 分隔。
   - 黑盒测试放在 `*_test.mbt`，包内白盒测试放在 `*_wbtest.mbt`；测试文件中的辅助 `struct` / `enum` 一律加 `priv`。
   - 错误建模统一使用具名 `suberror`，严格区分同步并发冲突（`ConcurrencyConflict` 含 `StateCasMismatch | VersionConflict | FenceLost`）、准入拒绝（`AdmissionDenied`）、约束违例（`UniqueViolation` / `CheckViolation`）与可重试事务冲突（`RetryableConflict`）；外部异步结算面对旧围栏返回幂等 `SettleOutcome` 而非抛错。
4. **数据模型、定点数、时间单位与确定性随机规则**：
   - 所有 SQL 参数一律绑定传参，标识符必须经方言 `quote_identifier` 转义。
   - 金额、配额与精确计量字段优先使用 `Decimal(precision, scale)` 定点运算，禁止在账本算术中退化为 `Double` 浮点近似。
   - 时间戳统一采用 `Int64` 毫秒（Unix Epoch Milliseconds）并通过可注入 `Clock` 读取。
   - 所有生成式/差分模糊测试统一使用确定性伪随机数发生器（如 `mulberry32(seed)`），断言失败时打印精确 `seed` 与步骤编号。
5. **术语规范**：
   - 代码注释、错误信息、测试名称与设计文档必须使用自解释的专业技术术语（如“backward liveness inference”“fenced external process settlement”“keyed group-by incremental delta”），严禁出现内部轮次代号或历史仓库缩写黑话。

## 6. 调研入口

- **本仓库权威架构与工程入口**：
  - `AGENTS.md`：环境变量、数据库安全红线与日常命令速查。
  - `docs/architecture/interaqt-mesh-practice-review.md`：大规模生产应用 `Mesh` 实践问题全量审计与归因基线。
  - `docs/architecture/axiom-v2-architectural-decisions.md`：Axiom v2 四大核心方向最优架构决策与理论依据。
  - `docs/architecture/compiler-backward-inference-and-annotations.md`：`反向推导 + 标注` 六大编译 Pass 与四族语义标注黄金总纲。
  - `docs/architecture/programming-philosophy-and-prior-art-review.md`：新内核编程理念与先例审视（与 GitHub Issue `#63`、`#78` 共识对应）。
  - 新内核核心源码入口：`src/ontology/{entity,expr,roles,schema,transition}.mbt`、`src/plan/{compile,graph1,graph2,collisions,analysis,privacy_flow,query_plan,async_plan,types}.mbt`、`src/sql_compiler/{ddl,expr_sql,dml_sql,ivm_sql,query_sql,async_sql,erasure_sql,ops}.mbt`、`src/engine/{dispatch,set_pushdown,fold,eval,query,erasure,outbox_timer,causal_external_process,types}.mbt`。
  - `moon.mod`、`scripts/ci.sh`、`scripts/ensure-deps.sh`、`scripts/ensure-pg.sh`、`scripts/must-not-compile.sh`、`scripts/every-bound-is-needed.py`、`scripts/test-in-parts.sh`：模块配置、多目标与架构门禁及隔离 PostgreSQL 启动逻辑。
  - `src/*/pkg.generated.mbti`：各子包当前公共类型与扩展钩子契约。
- **外部只读参考仓库（严禁修改）**：
  - `/Users/camus/Work/interqat/interaqt`：`interaqt` v4.13.0 TypeScript 语义基线。
  - `/Users/camus/Work/medeo/mesh-wt/main`：大规模真实业务场景原型参考（网盘版本指针投影、积分预留账本、LRO 异步媒体生成、画布回执淘汰、账号注销擦除等场景建模参考，严格只读）。

## 7. 测试与运行环境

- **标准完整门禁命令（A 类可执行外部判定器）**：
  ```bash
  bash scripts/ci.sh
  ```
  该脚本按序执行：
  0. `bash scripts/ensure-deps.sh`（链接只读 Node `pg` 依赖至本地 gitignored 的 `node_modules/`，并确保隔离测试容器 `axiom-pg-test` 在 `127.0.0.1:55439` 就绪）；
  1. `moon fmt --check`（代码格式校验）；
  2. `moon info` + native/js `.mbti` 零漂移与零目标分叉校验；
  3. `moon check --deny-warn --target native` 与 `moon check --deny-warn --target js`（双目标零警告静态检查）；
  4. 对纯无 FFI 子包（`src/core`、`src/internal/{kernel,text,digest,calendar}`、`src/ontology`、`src/plan`、`src/sql_compiler`）执行 `moon check --deny-warn --target wasm-gc` 与 `moon test --target wasm-gc`；
  4.5. 静态架构门禁：`bash scripts/must-not-compile.sh` 与 `python3 scripts/every-bound-is-needed.py`（检查冻结 v2 零 diff、封闭包导入白名单、`@text`/JSON 规则、`SqlPlanOp` 1-to-1 双射与泛型边界翻转）；
  5. `moon test --target native`（原生 C-FFI SQLite + 真实 PostgreSQL 18 全量测试）；
  6. `NODE_PATH="$PWD/node_modules" moon test --target js`（Node 26 `node:sqlite` + `pg` 真实 PostgreSQL 18 全量测试）。

  第 5、6 步默认先后执行，并写明原因。本机防火墙的连接状态上限调高过（`sudo pfctl -s memory` 可见，重启后复原）、测试容器的 `max_connections` 也够时，用 `AXIOM_PF_STATES_MAX=100000 bash scripts/ci.sh` 让两个目标同时分份执行，最长的两个包按文件分给几个进程；`AXIOM_CI_IN_PARTS=0` 退回先后执行。两种走法都先拿 `moon test --outline` 与源码里的测试逐条对过，多一条、少一条或用了 `#skip` 都不通过，再核对每一份通过的条数；新加的测试文件自动归入某一份。根包里 README 的例子必须以 `readme: ` 开头命名，别的测试不能这样开头。
- **测试分层与双数据库对账要求**：
  - 凡涉及 SQL 下推、索引/Check/Decimal DDL、事务隔离、层级递归 CTE、Outbox `SKIP LOCKED`、迁移 Advisory Lock 与集合回填的测试，必须在 SQLite 与真实 PostgreSQL 上同时验证。
  - 生成式/差分模糊测试默认在常驻 CI 运行固定种子池（如 `seeds = 1..40`，每种子 `30..60` 步），开发与验收阶段以扩展种子池（`>= 150` 种子）验证零失败。
- **PostgreSQL 隔离环境与多 worktree 并发准入规则（严禁越界）**：
  - 本机宿主机的 `127.0.0.1:5432` 以及其它项目的 `iris-wt-*` / Kubernetes 容器属于外部活跃环境，**严禁连接、修改或清理**。
  - `axiom` 唯一测试实例为 Docker 容器 `axiom-pg-test`（`127.0.0.1:55439`，`AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`）。所有 PostgreSQL 测试必须使用 `@driver.with_isolated_pg_db` 创建带 `axiom_test_<wt_hash>_<seq>` 前缀的独立测试库并在结束后只销毁自己创建的同名库，确保最多 3 个并行 `worktree` 零交叉干扰。
- **既有失败的处理方式**：
  - 每个任务在开始修改代码前必须先运行一次 `bash scripts/ci.sh` 记录干净基线；严禁通过删除断言、跳过测试或篡改门禁脚本掩盖失败。

## 8. 缺陷复盘协议

- 权威规范与分级流程：`.agents/skills/escaped-defect/SKILL.md`（区分 `full` / `lightweight` / `decision` 缺陷与 `capability` 能力增强）。
- 台账位置与封闭词表（`tier`、`status`、`mechanism`、`module`、`lanes`）：`docs/escaped-defects/README.md`，条目文件为 `docs/escaped-defects/<yyyy-mm-dd>-<slug>.md`。
- 逃逸证明与 red-first 证明命令：`bash scripts/escape-proof.sh <pkg> <pre-fix-ref> [test-filter]`（支持 `--target js` 或 `ESCAPE_PROOF_TARGET`）。
- 范围外缺陷与复发机制治理：按上述台账记录条目（未修复项保持 `status: open`、关联跟踪 issue），同 `mechanism` 跨条目复发时建立或更新对应机制的治理 issue。
