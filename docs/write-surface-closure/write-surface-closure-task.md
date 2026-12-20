<!-- generated-by: orchestrated-task | template-sha256: 1e225a5e0ab8 | generated-at: 2026-12-20 -->
# Axiom 项目画像

## 1. 项目定位

`fluxionlab/axiom` 是基于 MoonBit 1.0 构建的**闭合编译型声明式业务本体（Business Ontology）与增量关系状态引擎**。它在完整吸收 TypeScript 框架 `interaqt`（v4.13.0，本机只读参考路径 `/Users/camus/Work/interqat/interaqt`）核心理念与大规模生产应用 `Mesh`（`/Users/camus/Work/medeo/mesh-wt/main`，严格只读）实战检验的基础上，在 **Axiom v2** 中全面演进为集「开放模块化规则绑定（Open Schema）+ 闭合关系增量代数 + `反向推导 + 标注` 静态编译器 + 集合级 SQL 下推 + 同事务 Outbox/定时器与声明式 `ExternalProcess` 端口」于一体的第二代引擎。

- **解决的核心问题与主要使用者**：面向业务后端开发者与 AI 编码智能体（AI Agents）。传统后端将业务不变量分散在命令式服务层、手工 SQL 拼接、缓存失效和跨表更新胶水中，极易在并发事务与多模块演进时产生状态漂移或性能悬崖；`axiom` 让开发者只声明纯粹的数据拓扑（`Entity`、`Property`、`Relation`、`RealDictionary`）、开放式衍生与准入绑定（`ComputationBinding`、`PolicyBinding`）、外部异步过程端口（`ExternalProcess`）与正交业务语义标注（`@audit`、`@sensitivity`、`@storageMode`、`@index`、`@readConsistency`），由 `Schema::compile` 统一完成反向活跃度推导、二级索引自动合成、静态隔离级别判定、集合级参数化 SQL 下推与增量状态收敛。
- **架构基本方向**：
  1. **纯 SQL 编译与双数据库方言执行架构**：所有事实读写、多态视图过滤、增量聚合下推、窗口淘汰与持久化信箱/定时器均编译为参数化 SQL，统一在 **SQLite**（`native` 经系统 `-lsqlite3` C-FFI、`js` 经 Node 26 内置 `node:sqlite`）与 **PostgreSQL**（`native` 经 `libpq` C-FFI、`js` 经 `pg` + `@js_async.Promise::wait`）上运行，跨 `native` 与 `js` 双后端保持完全一致的事务与查询语义。
  2. **纯声明式不可变 Open Schema 与闭合编译模型**：彻底废弃旧版 TypeScript 的 `Klass.instances` 全局可变静态单例注册表与跨模块加载期猴子补丁；支持通过 `SchemaModule`、`ComputationBinding`、`PolicyBinding` 跨模块无环组装并在 `Schema::compile` 期执行派生目标唯一写者证明、准入单调 `AND` 合取 + `Protected` 默认 Fail-Closed 校验，以及六大 `反向推导` 静态优化 Pass（产出可自省的 `CompiledSchemaPlan`）。
  3. **独立零耦合定位与清晰伴生边界**：完全独立于 `fluxionlab/delta` 与 `fluxionlab/facet`，零本地模块依赖；对高频 50MB 协同文档归约与运行期动态列电子表格保持清晰的伴生数据面边界（通过 `ExternalBlobRef` 载荷卸载、`ScopedSequence` 与 SQL 窗口级 `Retention::Cap` 回执封套对接），对外暴露类型安全的 `Controller` 派发与结算接口、丰富的 `ERStorage` 查询/聚合/分页接口及同事务 `_Outbox_` 端口。
- **权威工程规则与架构设计文档位置**：
  - 仓库快速守则：`AGENTS.md`
  - 项目完整架构与工程约束：`docs/agent-project-profile.md`（本文）
  - **Axiom v2 三大核心架构基准文档**：
    - 实践问题全量审计：`docs/architecture/interaqt-mesh-practice-review.md`
    - 四大核心架构拍板：`docs/architecture/axiom-v2-architectural-decisions.md`
    - 编译器黄金总纲：`docs/architecture/compiler-backward-inference-and-annotations.md`
  - 统一门禁脚本：`scripts/ci.sh`（自动调用 `scripts/ensure-deps.sh` 与 `scripts/ensure-pg.sh`）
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
   - 高性能集合级读写与丰富查询面：依据 `oldRecord` 活跃度下推盲集合 `UPDATE ... WHERE`；批量 `IN (...)` 关联水合；`WITH RECURSIVE` 层级传递闭包查询与子树加锁；彻底废除拉全表进内存切片分页与内存 `Cap` 淘汰，全面下推为 SQL `EXISTS`、`COUNT(*) OVER()`、Keyset 游标分页与 `ROW_NUMBER() OVER (PARTITION BY ... ORDER BY ...)` 窗口淘汰；提供 `count`、`aggregate`（`GROUP BY`）、`find_page`、参数化自定义排序/向量距离表达式（如 `pgvector` `<=>`）及跨业务表与内部框架表的 `@pii` 主体级擦除/假名化执行器。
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
- **不内置异构异步 Worker 执行器、50MB 文档内存协同引擎、动态列用户态表格引擎或 HTTP/WS 网络网关**：外部 IO/LLM 流执行、高频画布/时间线内存操作归约与动态电子表格均通过声明式 `ExternalProcess`、`_Outbox_` 与伴生封套标准对接；旧版半成品 BPMN `Activity` 子系统（原 `src/activity/`）已正式退役移除，仓库终态为 7 个活跃子包与统一根包 `@axiom` 门面。

## 3. 技术目标

- **多目标编译与行为一致性**：
  - 全量包（`src/**`）必须在 `--target native` 与 `--target js` 下零警告通过 `moon check --deny-warn` 与 `moon test`。
  - 纯无 FFI 声明与编译器分析子包（`src/core`，含 `CompiledSchemaPlan` 全部静态推导 Pass）必须同时通过 `--target wasm-gc` 编译与测试。
  - 同一业务模型在 SQLite 与真实 PostgreSQL 上、在 `native` 与 `js` 后端上必须产出一对一等价的查询结果、计算收敛值与错误分类（除方言通过 `DriverCapability` 显式声明的能力差异如 `GIN`/`HNSW` 专有索引方法或 `SERIALIZABLE` SQLSTATE 外）。
- **Perceus 原生引用计数零环约束**：
  - MoonBit `--target native` 采用 Perceus 确定性引用计数且无循环垃圾回收器。任何长生命周期结构（`Schema`、`CompiledSchemaPlan`、`EntityToTableMap`、`ComputationSourceMap`）**严禁**构造跨 `struct` / `enum` / `Ref` / 闭包捕获的双向引用环；一律使用名称键或 Arena 数组下标（`NodeId(Int32)`）表达图边。
- **事务原子性与并发安全**：
  - PostgreSQL 驱动支持多独立连接池并发事务与可选只读副本驱动分流，精确映射可重试冲突（`40001`、`40P01`、`55P03`）、唯一约束冲突（`23505`）与检查约束冲突（`23514` `check_violation`），且仅在 `Entity.identity` 路径生成精确限定目标唯一列集的 `ON CONFLICT (...) DO NOTHING`。

## 4. 代码职责

仓库源码位于 `src/`（模块名 `fluxionlab/axiom`），按**严格单向无环（DAG）分层**拆分为 7 个活跃子包与顶层统一 `@axiom` 门面根包（旧 `src/activity/` 已正式退役移除），确保核心层稳定且并行 `worktree` 任务拥有互不重叠的目录写边界：

| 子包路径 | MoonBit 包导入路径 | 核心职责 | 允许依赖的本仓库子包 |
|---|---|---|---|
| `src/core/` | `fluxionlab/axiom/core` | 纯声明式不可变领域本体、Open Schema 模块与外部绑定（`SchemaModule`、`ComputationBinding`、`PolicyBinding`）、完整 v2 算子/约束/索引/`Decimal`/`ExternalProcess` 规格、四族正交语义标注，以及 `Schema::compile` 与 `CompiledSchemaPlan` 六大 `反向推导` 静态编译 Pass（零 FFI，`native` + `js` + `wasm-gc`） | 无 |
| `src/driver/` | `fluxionlab/axiom/driver` | 统一异步数据库驱动与连接事务 Trait（`DatabaseDriver`、`TransactionConn`）、含精确 `Decimal` 的 `SqlValue` 与结果行类型、方言能力、PostgreSQL 会话级 Advisory Lock 辅助与 SQLSTATE（含 `23514` CheckViolation）错误分类，以及 SQLite 与 PostgreSQL 双后端驱动实现 | 无（或 `core`） |
| `src/storage/` | `fluxionlab/axiom/storage` | `ERStorage` 关系映射与集合 SQL 编译器：可读物理表列名映射、显式与推导 `IndexSpec` / `CheckConstraint` / `Decimal` DDL、`oldRecord` 活跃度感知的集合 `UPDATE`、批量关联水合、`WITH RECURSIVE` 层级闭包查询与子树锁、SQL `EXISTS`/`COUNT(*) OVER()`/Keyset 分页、SQL 窗口函数 `Retention::Cap`、丰富查询（`count`/`aggregate`/`find_page`/距离排序）、定长哈希幂等表及 `@pii` 跨表主体级擦除执行器 | `core`, `driver` |
| `src/runtime/` | `fluxionlab/axiom/runtime` | `Controller`、`CompiledSchemaPlan` 驱动的只读零写库分流/只读副本路由/`TelemetrySink`、静态事务隔离级派发、四维 $O(1)$ `ComputationSourceMap` 与拓扑 `Scheduler`、`ComputationHandle`（支持多列原子补丁与状态 CAS）、`@secret` 响应强制脱敏、`run_in_business_transaction`、`Clock` 及供 Outbox/定时器/外部过程/异步任务/迁移挂载的同事务与生命周期扩展 Trait | `core`, `driver`, `storage` |
| `src/computations/` | `fluxionlab/axiom/computations` | 全部内置同步关系代数 IVM 与事件折叠句柄实现（无强制 `Relation` 的 `Keyed GroupBy` `Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any` + SQL 差值下推、半格极值 `Min`/`Max`/`LatestBy`、跨实体指针解引用 `Lookup`、自然键 `KeyedProjection`、多列原子 + 状态 CAS 的 `RecordStateMachine`、兼容单列 `StateMachine`、事件 `Transform`、`ScopedSequence`、`RealTime`、`RealDictionary`、`Custom`）及生成式差分模糊测试 | `core`, `driver`, `storage`, `runtime` |
| `src/async_computations/` | `fluxionlab/axiom/async_computations` | 外部世界与时间托管端口引擎：**同事务持久化 `_Outbox_`**（含 `(record, old_record)` 快照、`FOR UPDATE SKIP LOCKED` 多副本租约认领、退避重试与死信）、**持久化定时触发队列 `_ScheduledTrigger_`**（带 `generation_fence` 的到期自动状态演进）、**声明式 `ExternalProcess` 运行时**（`attempt_fence` 僵尸写回防护与 `settle_external_process` 原子结算）以及跨事务 `AsyncComputationEngine` 与并发/生成式模糊测试 | `core`, `driver`, `storage`, `runtime` |
| `src/migration/` | `fluxionlab/axiom/migration` | 云原生模块化在线 Schema 迁移引擎：覆盖全部 v2 原语与索引/约束的 `_MigrationManifest_`、剥离源码文本的语义 `version` + AST 结构签名、PostgreSQL 会话级 `pg_try_advisory_lock`、安全 `ALTER COLUMN` 类型升格与受审计 `Computation Takeover`、集合级 SQL 回填与 Keyset 分批游标重算、N-1 滚动升级兼容门禁、故障注入 kill-resume 及模糊测试 | `core`, `driver`, `storage`, `runtime`, `computations`, `async_computations` |
| `src/`（根包） | `fluxionlab/axiom` | 面向外部用户的统一 `@axiom` v2 门面重导出（完整覆盖全部 7 个活跃子包；旧 `src/activity/` 子包已正式退役移除）、v2 声明期禁忌防御矩阵、`Mesh` 6 模块全景参考原型四象限验收测试、Perceus 原生零环内存稳定性压测与 `README.mbt.md` 可执行文档 | 上述全部 7 个活跃子包 |

**严禁违反的依赖与放置规则**：
- 严禁反向依赖（如 `core` 依赖 `storage`/`runtime`，或 `storage` 依赖 `runtime`/`computations`）。
- 严禁把 C-FFI 或 JS `extern` 代码散落到 `src/driver/` 以外的子包。
- 并行 `worktree` 任务执行期间，必须严格遵守各自队列项规定的**独占写目录边界**，不得顺手修改根包 `src/` 或相邻子包的 `.mbt` / `moon.pkg` / `pkg.generated.mbti` 文件，避免合入 `main` 时发生接口清单冲突。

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
  - `moon.mod`、`src/moon.pkg`、`scripts/ci.sh`、`scripts/ensure-deps.sh`、`scripts/ensure-pg.sh`：模块配置、多目标门禁与本地隔离 PostgreSQL 启动逻辑。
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
  4. 对纯无 FFI 子包（`src/core`、以及若存在的 `src/sql`）执行 `moon check --deny-warn --target wasm-gc` 与 `moon test --target wasm-gc`；
  5. `moon test --target native`（原生 C-FFI SQLite + 真实 PostgreSQL 全量测试）；
  6. `NODE_PATH="$PWD/node_modules" moon test --target js`（Node 26 `node:sqlite` + `pg` 真实 PostgreSQL 全量测试）。
- **测试分层与双数据库对账要求**：
  - 凡涉及 SQL 下推、索引/Check/Decimal DDL、事务隔离、层级递归 CTE、Outbox `SKIP LOCKED`、迁移 Advisory Lock 与集合回填的测试，必须在 SQLite 与真实 PostgreSQL 上同时验证。
  - 生成式/差分模糊测试默认在常驻 CI 运行固定种子池（如 `seeds = 1..40`，每种子 `30..60` 步），开发与验收阶段以扩展种子池（`>= 150` 种子）验证零失败。
- **PostgreSQL 隔离环境与多 worktree 并发准入规则（严禁越界）**：
  - 本机宿主机的 `127.0.0.1:5432` 以及其它项目的 `iris-wt-*` / Kubernetes 容器属于外部活跃环境，**严禁连接、修改或清理**。
  - `axiom` 唯一测试实例为 Docker 容器 `axiom-pg-test`（`127.0.0.1:55439`，`AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`）。所有 PostgreSQL 测试必须使用 `@driver.with_isolated_pg_db` 创建带 `axiom_test_<wt_hash>_<seq>` 前缀的独立测试库并在结束后只销毁自己创建的同名库，确保最多 3 个并行 `worktree` 零交叉干扰。
- **既有失败的处理方式**：
  - 每个任务在开始修改代码前必须先运行一次 `bash scripts/ci.sh` 记录干净基线；严禁通过删除断言、跳过测试或篡改门禁脚本掩盖失败。

## 共享规范

### 这个任务怎样执行

本任务由一个常驻的**主 agent** 和按需启动的**子 agent** 完成。主 agent 负责立项、派发、回答工作者的问题、执行独立评审与验收者的结论；它不写产品代码，不判定任何成果是否完成，也不审查自己的设计。子 agent 有三种角色，每个子 agent 的上下文与主 agent 和其它子 agent 隔离：

| 角色 | 寿命 | 读什么 | 写什么 | 结论约束谁 |
|---|---|---|---|---|
| 工作者 | 一步（一次工作会话能完成的量），同一步内可被续用 | 本文件、设计文档、验收记录、`next-step` | 代码、检查点提交、`evidence/cycle-<c>/`、验收记录末尾的「工作者提案」 | 无；由验收者判定 |
| 验收者 | 一圈，每圈新起 | 本文件、设计文档、验收记录、最后提交的干净克隆 | 验收记录四个常设段落、进度量、里程碑状态 | 主 agent 与工作者 |
| 独立评审 | 一次调用，每次新起 | 本文件、设计文档、账本、验收记录、运行记录 | 评审账本、设计中受修正的段落、状态头 | 主 agent |

子 agent 之间只通过本文件与下列流程文件交接；主 agent 派发时只传本文件路径、角色名与步或圈的编号，不传自己的预期或结论。子 agent 执行自己的角色段；其它角色段说明别的角色会怎样处理它的产出，可以参考。任务无人值守：用户的决定在生成时写入 Task，终止时交回用户。

本文件分四类内容：**固定约束**任何角色都不放宽；**交接与账目**是角色之间的接口，连同「设计文档要求」「评审条件」与各角色段的步骤，按原文执行；**概念**是判断用的定义，按原文适用；**方法与经验**写目的与做法，另一种做法更能达到同一目的时可以改用，偏离者在运行记录写明目的怎样仍被满足，由下一个独立角色按目的核对。

### 固定约束

1. **核心目标与质量不变。** 核心目标的结果与质量标准（错误定义、应覆盖对象、残余容忍）、标「承重：核心目标 n」的编号要求、用户明确的范围、权限、资源约束与硬预算、项目权威规则，任何角色都不放宽。证明方法、附加完成条件、决定、风险、进度量、估算与圈计划可依据证据修正（独立评审修正方案、证明方法、计划与估算；验收者在本圈换量、确认契约定义缺陷、按概念 4 取舍编号要求的证明方法）。修正不得靠删去应覆盖的对象、放宽残余、扩大信任基或隐藏失败取得通过。
2. **判断不由被判断的角色做。** 评判自己的成果或自己提出的方法时会偏向方便的结论，与能力无关。因此：工作者不判定自己的成果完成；验收者不信任工作者的结论，自己取得进度数字；主 agent 不审查自己的设计、不对自己的计划判停止或再设计，这些判断交独立评审；验收者与独立评审写要达成什么，不替工作者设计实现；提出证明方法的角色先用实验证明它；作出继续判断的角色写下下一圈可二元判定的预期与预计投入，下一个独立角色先核对。
3. **验收与评审的结论对主 agent 有约束力。** 验收者判「不接受」时主 agent 不得放行；独立评审判「停止尝试」「不可实现」「再设计」时主 agent 照办。主 agent 对结论有异议时，只能带新证据再起一次独立评审，不能自行改判。理由：主 agent 是设计与计划的作者，它能绕过判定者时独立判断只剩形式。
4. **未知不冒充通过，失败不被隐藏。** 判定器识别不了的成员判未知并失败；原因未查明的失败在取得基线证据前按阻塞处理（独立评审按「复评与停止」结束调查的历史失败除外）；无法判断是否阻塞时按阻塞处理；受验证错误影响的通过结论须重新验证。
5. **用户的决定不由循环代做。** 价值判断（残余容忍、抽样策略、付费上限、范围判定、降级分支）只来自 Task。未规定的事项依据任务目标、项目原则与证据决定并记录理由。不扩大授权、不提高硬预算，执行会突破硬预算的工作前停止尝试并记录已用量。继续确实需要改变用户目标、质量、授权或硬约束时停止尝试，写明约束、证据与建议交负责人。
6. **主 agent 的权限边界。** 主 agent 可以：写设计与计划、派发与续用子 agent、回答工作者的问题、按独立评审的结论修订设计、记录与报告。主 agent 不可以：写产品代码或测试、代替验收者运行验收并宣布通过、改变验收者或独立评审的结论、在没有独立评审的情况下改变冻结项（决定 `D-n`、验收契约、里程碑划分、`C`、停止）。回答工作者问题时产生的新决定，按「对话边界」登记。
7. **子 agent 的寿命与隔离。** 工作者按步起，一步结束必须有检查点提交；验收者每圈新起；独立评审每次调用新起。同一工作者只在同一步内、因验收不接受而续用。验收者与独立评审不读工作者的对话记录，不读主 agent 的推理，只读文件。同一时刻一个任务目录只有一个子 agent 在写。
8. **派发前状态落盘。** 主 agent 每次派发前用 runner 写好状态头；每个子 agent 把结论写进自己负责的文件，不只放在返回值里。主会话中断后，新的主 agent 读本文件「主 agent」段、状态头与运行记录最后一条即可继续，不依赖旧会话的上下文。
9. **产品结果优先。** 流程文件服务于交付。记录写结论、证据位置与下一步；不为证明没有改动什么而计算哈希、封存清单或复述未变化的状态与计数。
10. **各角色使用本文件**，不自行同步其它版本；用户明确要求迁移时，保存旧任务、状态与证据，记录修订范围，从指定恢复点继续。

### 交接与账目

#### 文件

- 设计文档：`docs/write-surface-closure/write-surface-closure.md`，开头是状态头。
- 评审账本：`docs/write-surface-closure/write-surface-closure-review.md`，跨轮追加，不覆盖。
- 验收记录：`docs/write-surface-closure/write-surface-closure-acceptance.md`，每圈覆盖，保留四个常设段落（见「验收者」）。
- 运行记录：`docs/write-surface-closure/retro.md`，每轮追加一条（见「运行记录」）。
- 证据目录：`docs/write-surface-closure/evidence/`。runner 写的快照在 `evidence/snapshots/<标签>/`（立项 `design-d<d>`，再入 `design-r<n>`，复评 `review-c<c>`，工作者修订决定 `work-c<c>`）；立项与再设计的实验输出放 `evidence/d<d>/`，每圈的运行输出放 `evidence/cycle-<c>/`。
- 可执行参考：`docs/write-surface-closure/reference/`。

#### 状态头与 runner

设计文档开头维护状态头，字段与取值固定，各角色与项目工具按原样读取：

```text
status: 立项中 | 实现中 | 已完成 | 停止尝试 | 不可实现 | 协议失败
design-round: d/3
cycle: c/C
current-milestone: M-xx
milestones: <已完成数>/<总数>
risks: <已退休数>/<总数>
progress: <进度量名>(<down|up>): v0, v1, ...
reentries: n
next-step: <验收者或独立评审接受的下一步；立项通过时由独立评审写 M-01 的第一步>
```

账目由 `prompt/skill/cycle.mjs` 维护，不手改数字；runner 只记录事实，不判断进展，不触发任何动作：

```bash
node prompt/skill/cycle.mjs docs/write-surface-closure state set <key> <value>      # 改一个状态头字段
node prompt/skill/cycle.mjs docs/write-surface-closure snapshot design-d<d>         # 改写设计前存快照
node prompt/skill/cycle.mjs docs/write-surface-closure diff design-d<d-1>           # 上一快照与当前设计的差异
node prompt/skill/cycle.mjs docs/write-surface-closure ledger add <id> <blocking|note|out-of-scope> <攻击对象> <后果或内容>
node prompt/skill/cycle.mjs docs/write-surface-closure ledger set <id> <open|closed|rebutted|note> [说明]
node prompt/skill/cycle.mjs docs/write-surface-closure progress append <value>      # 记录本圈实测值
node prompt/skill/cycle.mjs docs/write-surface-closure progress redefine "<量名>(<down|up>)" <value>  # 换量，旧序列保留在 || 之前
node prompt/skill/cycle.mjs docs/write-surface-closure cycle advance                # c 加一
```

脚本不可用时，手工完成同样的更新并在 `retro.md` 记一行原因。

- `d` 由独立评审在结论为「需要修订」时增加。首次立项第三次修订仍未通过时以 `协议失败` 交回用户，这是本文件唯一的计数终止。
- `c` 由验收者在一圈结束时增加；运行期复评作出结论也计一圈，再设计不另加。
- `C` 是预计总圈数，由立项给出、独立评审依据实测修正并保留旧值；到达它不触发动作。
- `progress` 记录进度量的实测序列；换量用 `progress redefine`，旧序列保留，不跨口径比较。
- `next-step` 是下一步工作的唯一权威；验收记录的「下一步要达成的结果」是它的展开。

里程碑状态只有：`开放`、`待审`（工作者已取得通过证据，等待验收）、`已完成`（验收者独立复验通过）。

#### 派发与 brief

主 agent 派发子 agent 时，brief 只含四项：本文件的仓库相对路径；角色名（工作者、验收者、独立评审）；步编号或圈编号（独立评审写进入方式：首次立项的评审、运行期复评）；一句「按本文件『<角色>』段执行」。brief 里不写主 agent 对结果的预期、对缺陷的猜测、对验收结论的期望。验收者核对的预期从验收记录读，工作者的任务从 `next-step` 与验收记录读。理由：子 agent 拿到派发者的假设时倾向于把它确认回来。

主 agent 在派发时按「模型放置」为该角色指定模型与强度，记入运行记录。

#### 对话边界

- 工作者可以向主 agent 提问并等待回答；主 agent 依据 Task、设计与项目规则回答。回答只是澄清时，记入运行记录；回答构成新决定时，主 agent 在设计「决定登记」追加 `D-n` 并记录依据；回答会改变冻结项（已有决定、验收契约、里程碑划分、核心目标的确立方式）时，主 agent 不直接回答，先起独立评审，按其结论回答。
- 同一步内工作者的多个问题都触及冻结项时，后续问题可以交给同一次在途的独立评审续答；这属于同一次调用，不另起评审，也不另计圈。理由：该评审已经读过本步的证据，续答的成本远低于新起一次评审。
- 主 agent 可以向同一步内运行中或已结束的工作者追加要求，内容限于验收记录「下一步要达成的结果」与「未闭合缺陷」的转述。
- 验收者与独立评审在运行中不与主 agent 对话，只在执行资源不可用而需要主 agent 处理环境时报告资源阻塞。
- 执行环境不支持提问并等待回答时的降级方式：工作者把问题写进运行记录并结束本步，主 agent 把回答写进 `next-step` 后重新起工作者。

#### 资源等待不结束轮次

本轮必需验证（工作者或验收者按本文件规定要运行的验收命令与契约运行）因测试或运行资源暂不可用而未运行或中断时，子 agent 在当前会话内等待，资源可用后继续；不得因等待结束会话、增加 `d` 或 `c`，或判定任务失败。优先使用项目已有的排队机制。等待工具单次返回或排队命令超时不代表等待结束：检查原进程，仍在排队或运行则继续等待，已退出则重新排队。对长驻服务、守护进程或可能进入网络监听/交互等待的可执行文件做前台 CLI 探测（尤其是预期启动报错退出的负向探测）时，必须包裹硬超时（如 `perl -e 'alarm 10; exec @ARGV'`、`timeout` 或工具级超时通知）并确保清理残留子进程，严禁裸跑无超时前台服务导致后台命令永久挂起。本任务自己的运行环境停止时，恢复它是本轮工作。上游依赖未发布、权限未批不是资源等待，是风险清单的条目。用户明确停止或宿主强制中断时，在 `retro.md` 保存当前轮、已完成工作、等待资源、进程与待执行命令；恢复后核对状态并继续同一轮。等待受用户硬预算约束，耗尽时按概念 7 停止尝试。

#### 运行记录

每轮在 `retro.md` 追加一条，只写：轮次与角色；使用的模型与强度；结论；对上一轮预期的逐条核对（命中、未命中或无法判断，及证据位置）；本轮写下的预期与预计投入；偏离某项做法时目的怎样仍被满足；证据位置；本轮用量（执行环境报告的 token 或费用；没有时写「无」）；活动墙钟；下一步。主 agent 回答工作者的问题也记一条（问题、回答、是否构成决定）。不复述未改变的状态、计数与历史。

验收者在本轮记录里为新增、复发或关闭的同类缺陷各留一行，供跨里程碑、跨任务检索。用 `缺陷 | 规则出处 | 机制·模块 | 漏掉的条件 | 卡号及结论 | 证据或修复提交`。同组可合并，已有项目台账时只留检索键和链接。

任务终止时主 agent 补充总结，只记可核对事实：终止状态与原因；立项轮数、圈数与各里程碑最终状态；预期核对的命中情况；账本中阻塞问题、注意事项、驳回与转换为风险的数量；再入次数与原因；实现缺陷与验证缺口数、逃逸类别分布、各「机制·模块」与完成的结构性修改；进度量完整序列；主干既有缺陷及登记；对编号要求的全部取舍、理由与证据位置；各角色的用量合计与实测单位成本（每步工作者墙钟、每圈验收墙钟、复评次数与圈数之比，供下一个任务估算引用）；人工介入次数；对协议的改进建议（最多三项，附证据）。

#### 缺陷卡片

每个实现缺陷在验收记录中写一张卡片：现象、证据、根因机制（取词表）与模块（项目的规范模块根，副本跨模块时写「跨模块」）、能否在任务基线上复现、逃逸证明、逃逸类别、同类普查、补救、阻塞判断与依据；保留当前里程碑的全部卡片。项目画像有「缺陷复盘协议」时用画像的词表与工具。逃逸证明：在修复前的代码上运行工作者声称通过的验收命令与最近的既有测试，记录是未执行、看不到失败、失败被忽略，还是没有相关测试。逃逸类别与补救：

- **A 验证体系缺陷**（验证未执行、被跳过、看不到失败，替身或夹具与真实实现不一致，判定器定义缺部分）：修复验证机制本身，不只增加一个用例。
- **B 用例不足**（机制正常，缺维度或实例）：按「同类一次处理」核对缺失的维度，补足对应的验证。
- **C 其他**（设计未定义该行为、缺陷在第三方或框架）：写明需要的再入或上游修复。

默认机制词表：

| 机制 | 含义 |
|---|---|
| 多副本漂移 | 同一事实或规则在两处以上代码或存储状态中实现或读取，副本之间出现行为或状态差异 |
| 证据归属或范围误差 | 报告、审计、契约核对或交接陈述中，将局部证据外推为全覆盖、错归入口或测试条件，或确定性计数/差集与原件不符 |
| 手工注册表遗漏 | 手工维护的列表、映射、分支或白名单漏项 |
| 跨边界丢字段 | 值在跨越边界（接口、序列化、进程、存储映射、工具输入输出）时丢失或被错误转换 |
| 状态模型缺维度 | 状态模型缺少状态或维度，或把两个状态混为一个 |
| 异步竞态 | 顺序或交错问题：竞态、更新丢失、过期闭包、乱序事件 |
| 生命周期未闭合 | 资源、订阅、租约、计时器或操作没有释放，或没有到达终态 |
| 失败通道丢失 | 错误被吞掉、没有传播、没有呈现，或被错误分类 |
| 性能放大 | 工作量被放大：每次变更全量重建、平方级循环、无界增长 |
| 上游契约不符 | 对外部服务或依赖契约的假设与实际不符 |
| 配置接线 | 配置、环境、构建常量、依赖或进程入口接线错误 |
| 第三方缺陷 | 缺陷位于第三方或框架包内 |
| 其它 | 以上都不是；必须写明理由，下一验收可以重新归类 |

### 概念

1. **主张的三种性质。** **决定**靠论证和同一轮最小实验确立，运行真实路径，手工转写源码逻辑的模型不算。**全称性质**须核清全部适用对象。对能独立确定的性质，用契约中的判定器跑全体。涉及**语义性质**时，将覆盖与裁定分开，按 Task 独立核对。全查逐项裁定，获准抽样时结论限于约定范围。每种用足够的最便宜证据。
2. **判定器。** **人口**由契约指定的结构性权威派生，如类型、注册表、文件全集，不能只取改动文件或待验清单。**归类**须有独立、确定的依据，无法识别或缺少必需裁定时判未知并失败。**信任基**只允许平台有文档的语义和仓库中已在运行的门禁。缺项须补定义并重跑人口。手写清单、选定探针、模式检索和人工审阅均不能代替判定器。程序可核对覆盖、原始状态，以及结论是否与独立审定的结果一致。引用存在或同源副本一致不能证明语义正确。缺少独立判据时，不得为自动验收把语义判断改写成关键词、文案模板或预置答案。
3. **返工检验。** 主张在实现期被证伪会导致重做已完成里程碑、改变方案或跨里程碑接口、执行或撤销不可逆操作、或突破用户明确的硬约束时，才必须在立项期关闭；其余由所在里程碑的验收发现。立项期答不了的量写成风险：该量、依赖它的决定、每种结果预先决定的分支，排进最早的里程碑。
4. **核心目标与编号要求。** 核心目标是任务存在的理由，任一条不成立即任务失败。编号要求描述范围与验收约束；其中的结果、质量与明确约束按固定约束 1 处理，证明方法与附加要求可依据证据取舍：验收者可在本圈取舍并写入验收记录，影响整体方案、验收方法或工作组织的交独立评审，由独立评审把取舍后的口径、理由与证据位置写入设计中该要求下；非核心要求不可达时按 Task 的降级分支。
5. **实现缺陷与验证缺口。** 实现缺陷：要求交付的产品能力或对象不符合设计中有效的要求或 Task。验证缺口：验收方法、辅助检查器、可执行参考或证据不足以支持结论；它们本身是 Task 要求交付的对象时，其错误是实现缺陷。两者补救不同。
6. **阻塞问题**（独立评审审设计时用）。须同时写明攻击的对象（某条 `D-n`、某份契约的字段、某条 `R-n`、某条编号要求的确立方式、某个里程碑的划分或顺序）和后果（返工检验的四种返工之一；某条核心目标不可达；与 Task 明文约束或项目权威规则冲突；或关键技术主张没有验证或验证不真实）。缺一项的是注意事项，记入账本（`note`），不阻塞，不写入设计。已写明理由的取舍与范围判定只凭新证据重开。
7. **继续、停止尝试、不可实现与协议失败。** 继续：存在有依据、值得执行的下一步。停止尝试：找不到这样的下一步，或硬预算已耗尽；不等于不可实现。不可实现：有目标层面的证据证明某条核心目标在明确约束下不可达；实现失败、估算被超过、进度量不动、再入多次都不够。协议失败：首次立项修订三次仍未通过，交回用户澄清任务定义。
8. **阻塞的缺陷。** 验收者对每个缺陷与失败判断是否阻塞当前里程碑，在卡片写明依据。**阻塞（范围内）**，满足任一项：使核心目标、Task 编号要求（按经取舍的口径）或当前里程碑某条结果不成立，或所在内容正是它们要求创建、修改或修复的对象；由本任务的改动造成；位于本任务为当前里程碑新建或修改的产品内容中。**不阻塞（范围外）**：写出核对过的要求句子与不符的理由，按项目画像的缺陷复盘协议登记（缺陷条目、仍失败检查的 owner 与期限、后续 issue），不成为完成条件。**分配**：阻塞的缺陷默认是当前里程碑的完成条件，结果依赖它或独立评审确认时可分配给后续里程碑或独立 issue；已完成的里程碑不重新打开。**原因未定位的失败**：在不含本任务改动的基线检出上以同一机器与配置执行同一检查，出现一次即判不阻塞并登记；达到分支上的次数仍不出现或尚无基线结果时按阻塞处理。代码阅读、`git blame` 与单独重跑通过都不是基线运行或环境证据；只在负载或特定交错下出现的竞态是代码缺陷。

### 方法与经验

每条写目的与做法；另一种做法更能达到同一目的时可以改用，在运行记录写明目的怎样仍被满足。

**最小验证实验。** 目的：判断要能被下一个角色复核，关键技术主张错了会在实现期返工。做法：判断优先用源码、现有测试、实际命令或实验；属于立项期义务的主张由写入它的角色同一轮用实验证明并引用输出，无法执行时不写入设计。

**引入或改写证明方法时，先验证其判别力。** 写进设计前在真实路径上做正反对照，优先用历史缺陷，每条通过路径都要检验。对程序负责的确定性性质，验证出错时拒收、还原后通过。语义由独立角色对照原证辨别，改变实质结论应能发现，含义相同且符合契约的改写应获接受。核心目标本身要求判别力时做全量资格化，变异算子集从权威来源派生。其它契约各做一次正反对照。

**全称主张的确立时机。** 立项时定义覆盖与判据，在真实切片上试行相应方法，测得计数和单位成本。需要独立裁定时计入复核成本。实现期再扩至全体。违反会阻塞的全称编号要求同样写明确立方式。

**竖切。** 目的：尽早在真实路径上取得计数，暴露不能渐进完成的主张。做法：每个里程碑是可运行、可验收的系统状态；第一个里程碑消除最高的风险，在一个真实切片上端到端跑通；先竖切再扩人口，不接受先横向建完一层的计划。

**立项经验 · 业务规则。** 对 PRD、用户需求或项目自行定义的业务规则，考虑遗漏、冲突及规则组合未定义会造成多大返工。风险重大时，优先安排独立里程碑，用真实业务路径验证规则的一致性、完备性与可实现性。按「探索边界」限定范围，检查各项必达行为能否从现有规则确定预期、能否同时满足。已有权威规范充分定义的行为无需重复分析。具体方法由 agent 自选。

**立项经验 · 模型与确定性系统。** 涉及 LLM 等模型能力时，先核对两端的职责不变量：开放自然语言理解、归纳、生成或语义评判由真实模型承担并在授权预算内用真实模型验证，不为迁就离线测试降级为手写规则伪实现；权限、数据隔离、精确算术、状态机与事务等不可违背的硬约束由确定性代码独立兜底（不依赖提示词自觉），在离线快门禁中用模拟输出即可验证。模型与代码之间的协作架构（工具调用、多步循环、结构化输出，以及针对明确形式语法、脱敏或确定性快路径的代码处理）由 agent 按问题性质自选。

**步的大小。** 目的：工作者的上下文和一次会话的可靠长度有限，一步太大既会在中途退化，也会在合取验收下触发整批返工与单次验收漏检。做法：每步以一次工作会话能可靠完成与高召回验收为限（项目画像另有说明时按画像），写明可二元判定的完成条件，每步结束有检查点提交；按本步结论的证明载体与验收固定成本区分步长：

- **可执行门禁主导的步**（改动代码或脚本，需建干净环境运行编译与测试道，且本步独立业务规则 ≤ 5 条）：按可独立编译测试的最小业务竖切或功能块划分；一步预期返工成本低于一次验收固定成本（建干净环境与运行测试道的时间）时与相邻步合并，不拆成无法独立验证的零碎代码片段。若单步同时涉及 > 8 条须逐条对照规范验语义的独立业务规则，首步只切 1–2 条真实链路校准入口与测试夹具（禁止预填绕过），后续按 3–5 条规则分步推进并由新增回归测试锁入测试道。
- **逐项语义裁定主导的步**（不改可执行代码、不运行测试道，包含 > 8 条须由验收者逐条对照原件裁定的独立条目或结论，如审计、规则映射、题库核对、规划清单）：固定测试成本接近零，但整批退回概率与单人首验漏检率随条数急剧上升——**首步只交 4–6 条代表性条目做微验收校准口径**（及早拦截系统性推理误区），口径跑通后每步控制在 8–12 条强内聚条目以内，禁止将二十条以上独立判断捆成一步一次交审。

**同类一次处理。** 为避免逐个补例，首次发现缺陷就回到被违反的规则。由发现或接手缺陷的角色按规则和机制检索本项目相关任务 `retro.md`、缺陷卡片或已有台账，复用相关证据。相同标签只是线索。由权威规格确定预期，由契约和实际系统找出适用入口、角色、状态、数据副本及事件顺序。对确定性行为用判定器列全范围内同类，按需扩展参考函数或输入生成器。对语义性质按 Task 约定的覆盖范围、抽样和裁定方法核验。检查哪些条件会改变结果或副作用。说明排除不可达组合、合并等价条件的依据。还要检查规范要求拒绝的输入。历史检索不能代替普查，常规步骤无需预读缺陷史。

**探索边界。** 先在现有契约或「下一步要达成的结果」中明确规则依据、适用范围、可观察结果和停止条件。按需用决策表、状态转移或有界交错找反例。覆盖约定对象和必要边界、通过独立对照且无未决阻塞项后，结束该项探索。有界测试的结论仅限其覆盖范围，不能替代全称契约或降低既定门槛。

可以自由提出假设。把新场景列为缺陷时，给出现行要求出处、可达路径或规范要求支持的行为、预期与实际差异及证据，按概念 5、8 判定。缺失的必需入口、未归类的范围内成员、明确矛盾的要求和能推翻已有结论的新证据都要处理。即使基线同样失败，已经证实违反本任务必达要求的结果仍不能放行。单凭想象的新业务前提、未来功能、无判别力的等价变体不增加完成条件，也不单独触发复评或新一圈。区分待裁定的需求与已证实的缺陷，确实影响必达结果的歧义按固定约束 5 处理。

**单一陈述与可执行参考。** 目的：一个事实写在两处就会分歧；文字写的精确规则会成为下一轮的攻击对象。做法：设计只陈述当前结论，每个决定、事实或规则只在一处；过程写入 `retro.md`，实验输出放 `evidence/`；优先复用项目固有的编译、测试与架构门禁。涉及文件差集、计数或调用存在性时，直接用 `git`、`rg` 等一次性命令核对原始输出，不凭阅读印象估算；**严禁为单个任务的文档、审计或业务语义结论专门新造待维护的文本/正则检查程序，一次性取数命令不入验收契约、也不作为变体拒收的审查对象**。确需长期可执行参考时，只在 `reference/` 中表达有独立权威依据的确定性结构不变量，避免转写语义判断。

**设计范围与转换为风险。** 目的：立项既不因范围扩大而无法通过，也不搁置解决不了的问题。做法：范围以 Task 的编号要求和明文约束为界；新对象只在缺少它会使某条要求的验收条件不能达成时纳入；范围外发现记入账本（`out-of-scope`）并按概念 8 登记；分析解决不了的阻塞问题转为写明里程碑、分支与触发条件的风险后闭合，属于立项期义务的不得转换。

**进度量。** 目的：让当前里程碑剩余的工作可见；它不是目标，涨落不触发动作。做法：选随剩余工作变化的量，判定器建成后以首次计数换量；量反映不了的完成条件在里程碑下逐条列出、验收逐圈核对；它们占剩余工作的主要部分，或量已到终点仍有工作时，换量。不以重算口径制造进度。

**估算。** 目的：给判断进展一个参照。做法：以一圈实际处理的成员数与测得的单位成本估算，写明假设与下一次核对点；单位成本优先取项目画像或本项目上一个任务终止总结中的实测值（每步工作者墙钟、每圈验收墙钟、复评频率），没有实测值时写明是假设；估算被实测推翻时由独立评审修正方法或计划，不以旧估算为理由删减要求。复评时读设计中历次的 `C` 与里程碑预计结束圈、验收记录中缺陷卡片的「机制·模块」、进度量换量的次数：预计结束圈反复后移而剩余圈数不减少、同一机制累计多张缺陷卡片、同一里程碑内多次换量，都说明完成条件与推进方式需要重新审视。这些是供判断的信息，不是触发动作的条件。

**可核对的预期。** 目的：检验上一次判断是否可靠。做法：作出继续判断的角色写一到三条可二元判定的预期与预计投入，下一个独立角色先逐条判命中、未命中或无法判断；读历次核对时，把推进剩余工作的预期与门禁类预期分开看；用时低于预计而主要预期未命中，不算投入预计准确。

**交给验收前先自查。** 为尽早发现漏检，每次交验前用权威来源派生的独立输入或历史反例检验本步。预期取自规则、独立参考或应保持的关系。两个路径给出相同结果也可能同错。对确定性修复用同一回归用例证明修复前在目标断言失败、修复后通过，沿用有效证据。对语义结论先从原证核清生效条件、实际结果及共用结论的适用范围，修复时按 Task 比较前后。验证判定器时让已知错误产生预期失败，还原后通过。编译或夹具错误不算命中。发现的范围内缺陷本步处理。

**每一步交出一个能被判断的成果。** 目的：验收和复评只能判断已经做出来的东西。做法：完成「下一步要达成的结果」再结束；提前结束时写明具体阻塞及其证据；用时低于预计、写给验收者的复评条件都不是结束的理由。卡住时先向主 agent 提问，不自行猜测或停下。

**验收经验 · 模型能力与模拟验证。** 区分模型的语义质量、给定模型输出时系统的行为以及两者组合的产品效果，只核验 Task 承诺的性质。模拟或录制回放可以验证接口、数据流、权限和异常处理，不能单凭模拟或回放通过认定实际模型或端到端语义质量达标。缺少必需的证据时标明未验证，不得放行该项。

对错误、不完整或不可信的模型输出，验证产品约定的处置和必须始终成立的约束。若模拟输入省略了判断所需的信息，先核对接口和验收预期，不自行要求代码还原缺失的语义。不能以模型可能出错为由放过越权、泄露或其它违反硬约束的行为。

**验收的范围与局部保留续验。** 目的：完整核验与全稿重审是每圈最大的重复成本，在守住零退化前提下应保留已核验成果、缩小返工与续验面。做法：

- **首次验收**：复验受本圈改动影响的验收命令与判定器，以及可能受影响的已完成里程碑，其余按风险抽查；本步没有改动可执行代码（只改文档、登记、清单）时，不建干净环境、不运行测试道，只核对受影响的契约与记录；工作者标 `待审` 时执行该里程碑的全部验收命令与契约；同一圈完整核验只运行一次。工作者在检查点也只运行受影响的道，完整命令集只在准备标 `待审` 时运行一次。
- **退回后的局部返工与局部续验**：
  - *可执行门禁主导的步*：返工后完整运行受影响的自动化测试与项目门禁防止代码退化；验收者的人工对抗审查聚焦于未闭合缺陷卡、本次 `git diff` 及受影响的跨模块接口，不重复人工通读未改动且自动化回归全绿的模块。
  - *逐项语义裁定主导的步*（已按小粒度完成首次逐条独立核验时）：验收者在验收记录中明确区分**已核验通过并锁定保留的条目**与**未闭合阻塞条目**；单名返工工作者**只修改阻塞条目及受其直接牵连的跨项汇总行（保持已锁定条目只读不变）**，续验者**只复核被修改条目与跨项总账一致性**；仅当阻塞项暴露了可能贯穿全稿的同一具体推理误区时，才针对该单一误区对已锁定条目做定向扫查，不盲目整稿重写或全量重验。**禁止将同一步的多个缺陷拆给多名并行子 agent 同时修复**（冷启动重读代码成本高且易引入跨片口径冲突）。

**复现与结构性修改。** 为避免在不同位置重复修补，首次发现就检查有无多处独立推导、写者冲突、缺失的状态或权威来源。验收者核对当前里程碑「机制·模块」相同的全部卡片及跨模块、跨里程碑、跨任务的相关证据，**按被违反的具体规则与实际失效因果关系确认是否真属同因复发（不得仅因外层模块名、文档目录或大类标签相同，将具体推理前提不同的独立错误机械归为同因复发）**。确认同因复发时说明上次定向排查为何漏掉、这次如何修正覆盖或判定方法。无需重开历史里程碑。

原因在结构上时，把消除该机制列入当前里程碑完成条件。对重复推导要求单一权威、写者与推导位置。对可独立确定的结构性质用判定器机检，不能只识别已见写法。语义归属按契约独立核对。验收者从权威来源独立派生工作者未列的变体，确认恢复错误路径会失败。按「探索边界」收口，未掩盖当前成员的假想写法按验收者第 2 步处理。

#### 复评与停止

目的：进展停滞时由独立角色回到用户目标，判断推进方式出了什么问题、怎样继续最有价值。

**何时复评。** **任一具体步骤的首次验收 `不接受` 属于正常的局部质量反馈，直接由工作者按未闭合缺陷局部返工，不因此提请运行期独立复评。** 仅当出现以下情形之一时，才起运行期独立评审：① **同一步连续第二次验收 `不接受`**；② 进度量连续两圈零推进或已到终点仍有范围内义务；③ 方案关键假设被证伪、估算失真，或主 agent / 工作者 / 验收者需改变冻结项（决定、契约、里程碑划分、授权边界）或评估停止尝试 / 不可实现；④ 同一具体失效因果跨步骤重复逃逸且现有验证方法无法在首验有效拦截。仍有未完成项、局部计数改善或没有新缺陷本身不足以支持继续。

**怎样复评。** 依据整个任务的实际执行、成果、失败和投入回答两个问题：**当前的完成条件是否仍能以有界的工作达成？按它继续推进，是否仍是达成任务目标的合理投入？** 两个问题都成立时才写下一步。理由：对开放人口上的判定器，更窄的下一步永远存在，它的存在不是继续的依据；要看的是同一机制累计的缺陷卡片与圈数、完成条件被改写的次数、当前树中是否仍有成员被判定器的缺口掩盖。先读历次预期的核对结果。同因复发时查明原方法能否分辨真实错误、是否适用于后续各批。比较沿用和替换的剩余验证与返工成本，把适用的修正写入共用契约或「下一步要达成的结果」。重新考虑方案、工作组织、验收方法、附加要求、进度量和估算；历史方案、结论与继承义务都是证据，不预设仍然正确，判断不限于本次差异或当前里程碑。上一次复评写下的处置方式与预先登记只约束主 agent 的派发，不限定本次复评的提问范围：本次从任务目标重新提问。分清已实际执行与仅被派发的动作：关键动作未执行时先诊断执行障碍。多次再入既不是自动停止也不是自动续跑的理由。

**复评经验 · 业务规则。** 持续发现规则遗漏、冲突或组合问题时，回看立项时的验证是否足以支撑当前方案。若证据表明规则存在影响整体方案或后续交付的系统性缺口，独立评审应考虑判「再设计」，优先补足受影响范围的验证。预期已明确的局部实现缺陷按原流程处理。

**复评经验 · 模型职责。** 涉及模型能力且失败反复集中在措辞、语序、上下文或模型输出差异时，检查代码是否重复承担开放式语义判断、系统是否把必须保证的约束委托给模型、模拟验证是否掩盖能力缺口。若分工或验收方法影响整体方案或后续多个步骤，考虑判「再设计」，优先验证职责划分与验收契约。

**继续时。** 说明当前方法为何仍有效或应修正什么，写明具体下一步、依据、可二元判定的预期（一到三条）与预计投入。完成条件不能以有界的工作达成时，在固定约束 1 允许的范围内改写它：替换证明方法，或把尚未构造的写法这类开放残余按概念 8 登记为独立事项交项目跟踪；只收紧判定器规则而保留无界条件的下一步，不算修正。上一次的预期没有兑现时，先说明原因及这次依据有何不同。独立评审可直接修正计量、估算和计划，实质技术再设计交主 agent（再设计），只修改受新证据影响的部分。

**替换证明方法与附加要求。** 独立评审可撤销不必要的附加要求、替换失效的证明方式、调整里程碑归属，按它保障的结果与质量判断必要性。替换后仍须覆盖原对象、满足原残余容忍，新方法按性质验证判别力；取舍写入设计并保留旧结果及理由。原因未明、当前未再现的历史失败，可依据已有调查结束调查、不再阻塞，保留失败事实与未知原因，不写成已修复。

**停止与记录。** 找不到有依据且值得执行的下一步时停止尝试，保存成果、失败方法、剩余工作和恢复所需条件；只有目标层面的证据才判不可实现（概念 7）；超过 `C` 不是停止的理由。

### 设计文档要求

设计文档是立项的产物，也是独立评审与各角色的共同依据；七部分各只陈述当前结论，保持一次能读完的篇幅。

1. **背景与基线**：与任务有关的事实及其证据；任务开始时的 Git revision、工作树状态与相关的已有测试结果。
2. **目标与完成定义**：逐项对应 Task 的核心目标与编号要求并写明怎样确立；经取舍的要求写取舍后的口径、理由与证据位置。完成定义：全部核心目标的契约通过，全部风险退休，全部里程碑 `已完成`。
3. **决定登记**：只保留一个方案，编号 `D-01..D-n`，每条写结论、理由、证据位置、被否的替代方案和若它错了的返工后果；主 agent 回答工作者问题产生的决定同样登记。被驳回过的异议记一行结论，再次提出须有新证据。
4. **风险清单**：编号 `R-01..R-n`，每条写不确定的量、依赖它的决定和消除方式；属于立项期义务的须在立项期退休。
5. **验收契约**：每条核心目标一份。同一契约可包含 A、B、C 类性质，分别写明证据和通过标准，各项均须达到对应标准。按「探索边界」写清适用条件、应有结果与结束依据。字段：人口的权威来源；信任基；未知即失败；残余容忍（从 Task 抄录）；资格化方式；一次真实切片上的运行：通过、失败、未知的计数及清单位置，单位成本，实际处理的成员数。单位成本由实际处理的样本测得（不少于 5 个取中位，人口不足时全查）。A 类列出测试、旅程与门禁的命令及预期结果。C 类写固定人口、全查或抽样策略、独立裁定依据、吞吐估算与裁定记录位置。
6. **圈计划**：里程碑 `M-01..M-N` 按依赖顺序编号，每个写可观察的结果、覆盖的 Task 要求、前置里程碑、验收命令、退休的风险、进度量、估算圈数及依据、量反映不了的完成条件，以及初始的步划分（按「步的大小」）；第一个里程碑是竖切片并退休最高风险。
7. **估算与硬预算**：`C` 按「估算」给出；用户明确给定的费用、时间或圈数限额单独列明来源和已用量，不随估算上调。

### 评审条件

目的：用设计产物的状态定义「可以开始实现」，不用评审是否还有意见定义。独立评审只审决定、风险、契约、编号要求的确立方式与圈计划，不审实现细节。**通过**的四个条件，全部满足即通过：

1. 设计中没有未反驳的阻塞问题（概念 6）。
2. 每条核心目标有验收契约，字段齐全，残余容忍与 Task「价值判断」一致；涉及全体对象且违反会阻塞的编号要求写明确立方式。确认覆盖与结论各有依据，自动检查只承诺可独立判定的性质；涉及模型能力的设计未将产品的开放语义职责降级为离线规则伪实现，确定性硬约束验证与真实模型语义验证分工成立。
3. 每份契约在真实切片上运行过一次，有计数与测得的单位成本。按性质标明实测范围，未验证的部分列为风险。圈数估算使用这些数字并标明假设，硬预算与估算分开。
4. 风险清单中每条风险有消除方式，按返工检验属于立项期义务的已退休；第一个里程碑是竖切片。

---

## 任务：关闭交互之外的不透明写面（写入模型内核改造第 1 项）

### 背景

**来历。** issue #23 的根问题是「基础事实由谁写」：处理器经 `Controller::register_action` 以命令式方式写基础事实，声明不约束写入。此前两条线已合入 `main`：PR #25 让已声明的保证在运行时兑现或在编译期被拒绝；PR #33 合入写入模型目标形态的设计说明 `docs/write-model-target-shape/write-model-target-shape.md`、一次性原型 `src/write_model_prototype/` 与运行证据。该说明第 1 节是已定结论，第 8 节把内核改造分成 10 项并给出依赖顺序（1 → 2 →（3 → 4）与 5 并行 → 6 → 7 → 8；9 跟在 5、6 之后；10 跟在 7 之后）。本任务是第 1 项，无前置，尚未开始；第 2–10 项各自另行立项，不在本任务内。

**已定结论中与本任务直接有关的一条**（设计说明第 1 节第 4 条第 4 款，抄录）：关闭交互之外的不透明写面——`Controller` 的直写接口与 `BusinessTransactionScope` 的写接口。它是四项正确性能力之一。设计说明第 6 节第 1 条同时写明边界：关闭这两类接口能去掉内核自己提供的旁路，去不掉应用自己带进来的（决策是宿主语言的函数，可以捕获它自己持有的数据库句柄）；该文没有找到编译期手段，本任务不承诺解决它。

**基线。** `main` = `e225a67`。生成本文件时没有运行 `bash scripts/ci.sh`；立项第一步按项目画像第 7 节在基线上运行并记录。设计说明第 10 节记录的最近一次全量门禁结果（合入 `3cdf198` 之后：wasm-gc 82、native 839、js 806，失败 0）是待核验的参照，不是本任务的基线证据。

**为什么这是一个写面问题。** 交互派发（`Controller::dispatch` / `dispatch_internal`）是唯一同时具备下列性质的写入口：有 `Interaction` 声明、经准入（条件、策略、载荷校验）、落 `_InteractionEvent_`、其隔离级由 `CompiledSchemaPlan` 推导。下面调研到的其它入口在不具备这些性质的前提下写基础事实；编译器对它们写什么一无所知，第 2 项要建立的「每个交互声明完整写集并强制」在这些入口存在时没有意义，所以本项排在最前。

**调研快照**（在 `e225a67` 上读码与一次性命令得到；计数是近似值，行号可能随后续提交偏移；立项时须按编号要求 REQ-01 重新派生，不得直接采信本节）。从写汇点向上追调用方：汇点取 `@storage.ERStorage` 的公开写方法（`pkg.generated.mbti` 中 40 个，含 `_in_tx` 形式）、`src/runtime/row_insert.mbt` 的 5 个建行助手，以及 `src/driver`、`src/storage` 之外对 `.execute(` 的调用与带 DML 文本的 `.query(` 调用。`src/**` 全部非测试 `.mbt` 文件（121 个；`src/write_model_prototype/` 只有一个 10 行的常量文件，无写汇点调用，其余逻辑都在白盒测试文件里）中共约 248 处汇点调用，落在约 158 个函数里。按「谁能从包外调用、凭什么写」分成五组：

- **G1 交互之外的业务行直写接口（公开方法，直接写基础事实）**
  - `Controller` 9 个：`create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`（`src/runtime/controller.mbt:4597` 起，各自开一个默认 `ReadCommitted` 的事务，过 `DerivedFieldGuard`，传播同步计算）、`atomic_increment`、`atomic_compare_and_set`（`:5184` 起，直接转给 `ERStorage` 的非事务形式）。
  - `BusinessTransactionScope` 9 个同名方法（`src/runtime/business_transaction.mbt:681` 起），由 `Controller::run_in_business_transaction` 交给应用闭包。
  - `StorageTransactionScope` 2 个：`create_fact`、`create_facts_batch`（同文件 `:1504` 起），由 `Controller::run_in_storage_transaction` 交给应用闭包。
  - `TransactionalAuditContext` 2 个：`create_fact`、`create_facts_batch`（`src/runtime/audit.mbt:168` 起），由 `Controller::register_transactional_audit_callback` 注册的回调在派发事务内调用。
  - 根门面 `ManagedRuntime` 2 个：`create_fact`、`create_facts_batch`（`src/facade.mbt:714` 起），是 `Controller` 同名方法的转发。
  - 非测试代码中的调用方：`Controller::create_fact` 与 `create_facts_batch` 只被 `ManagedRuntime` 的两个转发调用；G1 其余方法在 `src/**` 非测试代码中没有任何调用方。
- **G2 原始句柄经公开符号外露（调用图上看不出，但组合起来等价于直写）**
  - `Controller` 的公开只读字段 `storage : @storage.ERStorage`，加上 `Controller::driver()`、根门面重导出的 `ERStorage`、`with_transaction`、`DatabaseDriver`、`TransactionConn`：包外代码可直接调用 `ERStorage` 的 40 个写方法，不过 `DerivedFieldGuard`、不发事件、不传播。〔读代码，未执行〕
  - 把 `&TransactionConn` 交给调用方闭包或要求调用方传入的公开方法：`Controller::run_in_retryable_framework_transaction`、`propagate_mutations_in_tx`、`propagate_mutations_with_phase1_in_tx`、`claim_idempotency_in_tx`、`finish_idempotency_in_tx`、`notify_before_commit_in_tx`、`Scheduler::propagate*`、`Scheduler::initialize_all*`。它们是内核跨包管道（`src/async_computations`、`src/computations/scoped_sequence.mbt` 在用），因包边界而公开。
  - `ComputationContext::new`（公开，接受原始 `ERStorage` 与事务连接）及其 17 个写方法（`create_owned_entity`、`update_owned_entity`、`compare_and_set_owned` 等，`src/runtime/protocol.mbt`）。
  - 公开字段带出的 `Controller`：`ManagedRuntime.controller`、`@migration.MigrationHandlerContext.controller`。
- **G3 应用可实现的扩展 trait 与回调，其方法拿到原始句柄或可写上下文**
  - `pub(open)` trait：`RuntimeHook`（`before_commit` 等拿到 `&TransactionConn`，`on_setup` 拿到 `ERStorage` 与驱动）、`AsyncTaskLifecycleHook`、`PiiErasureHook`、`SetupAcceptanceHook`、`ComputationHandle`（方法拿到 `ComputationContext`）；对应的注册入口是 `Controller::register_hook`、`register_async_hook`、`register_pii_erasure_hook`、`register_setup_hook`、`register_computation` 与各 `register_*_factory`。
  - `@computations.ComputationCallbacks` 注册的回调（`Custom`、`Transform`、状态机补丁等）拿到 `ComputationContext`。
- **G4 交互之外、由声明驱动的框架写**（写基础事实或宿主状态，但写什么由 schema 声明决定）
  - `Controller::dispatch_event_source`、`erase_subject`、`maintain_entity_retention`；`@async_computations` 的 `settle_external_process`、`drain_due_triggers`、`ManagedWorker`、`OutboxEngine` 与 `ScheduledTriggerEngine` 的认领与结算方法、`AsyncComputationEngine::complete_task_as_worker` / `handle_async_return`；`@computations.reserve_sequence_range`；`@migration.MigrationEngine` 的回填与重算。
  - 其中有的把应用提供的值写进声明的目标（异步计算的返回值、外部过程的结算结果、迁移处理器），它们算不算「不透明」是待定项（见价值判断）。
- **G5 交互之内的写**：`ActionWriteContext` 的 9 个写方法（处理器内）。按设计说明第 8 节属于第 2、3 项，本任务不改其形态（待 P-14 确认）。

**既有使用量**（一次性命令，按接收者变量名统计，近似）。测试文件与 `README.mbt.md` 中对上述 9 个方法名的调用约 3040 处、136 个文件：其中接收者形如处理器上下文的约 372 处（G5），形如存储句柄的约 166 处，形如事务作用域的约 89 处，其余约 2400 处是经 `Controller` 的直写，绝大多数是测试夹具播种数据。按目录：`src/computations` 约 1196 处、`src/migration` 约 583 处、根包约 447 处、`src/async_computations` 约 364 处、`src/runtime` 约 314 处、`src/storage` 约 136 处。`run_in_business_transaction` 与 `run_in_storage_transaction` 在 35 个测试文件中约 82 处；`register_transactional_audit_callback` 在 5 个文件中 6 处；`README.mbt.md` 中经 `Controller` 或 `ManagedRuntime` 的直写约 15 处。这是本任务工作量的主体，也是「测试数据从哪条路进来」这一待定项的来由。

**待验证的缺陷候选**（issue #23 最后一条评论列出、落在本项范围内的三处；全部只读过代码，没有执行过。第一处含「不过守卫」与「不发事件」两个互相独立的论断，拆成 H-1、H-2 两行，所以下表是三处候选、四行。每行再按「持有者 × 操作 × 目标」拆成格子，因为各持有者的实现并不相同，同一句话未必在每一格都成立）：

| 编号 | 候选 | 持有者与位置 | 读码所见〔未执行〕 |
|---|---|---|---|
| H-1 | `atomic_increment` / `atomic_compare_and_set` 不过 `DerivedFieldGuard` | `Controller`（`controller.mbt:5184`、`:5196`）；`BusinessTransactionScope`（`business_transaction.mbt:1362`、`:1393`）；`ActionWriteContext`（`controller.mbt:911`、`:937`）；目标分 `AtomicTarget::RecordField` 与 `GlobalKey` | 三个持有者的实现都没有调用 `derived_guard` 的任何检查。目标是派生列、状态机拥有的列或派生实体上的列时是否真的写得进去，未验证 |
| H-2 | 同一组方法不发变更事件 | 同上三个持有者 × 两种目标 | `Controller` 的两个方法不开框架事务、不收集事件、不传播。事务内的两处在第一次原子写之前读一份基线快照（`src/runtime/atomic_baseline.mbt`），并入此后同一行的 `Update` 事件；此后没有 `Update` 时这份快照是否产生任何事件、下游计算是否被唤醒，未验证。`GlobalKey` 目标不走基线 |
| H-3 | `BusinessTransactionScope::dispatch` 不读计划隔离级 | `business_transaction.mbt:285` 起 | 事务隔离级取 `BusinessTransactionOptions.isolation`（默认 `ReadCommitted`）；派发时把它原样传下去。被派发的交互的计划隔离级更高时是否被拒绝、升级或静默降级，未验证。PR #25 对 `Controller::dispatch` 做的「开事务前取较高者」是否覆盖这条路径，未验证 |
| H-4 | `TransactionalAuditContext::create_fact` 丢弃变更事件 | `audit.mbt:168`、`:197` | 事件收集进一个局部数组后不再使用。写入的行是否触发以该实体为源的计算、是否进入 `DispatchResult.mutations`、Outbox 与留存策略是否看得见它，未验证 |

同一条评论里的第四处（Pass 6 不建模级联删除、内联外键置空与尾部擦除）属于第 2、8 项，本任务只登记不处理。

**负责人的判据**（2026-12-20）：只按架构正确性判断，不考虑历史负担与下游迁移成本；新的大改动先确认再执行。因此本文件先交负责人确认，价值判断一节标「待负责人拍板」的各项填入之前不进入立项。

### 核心目标

1. **交互之外不再有内核提供的不透明基础事实写入口。** 在本任务最后一个提交上，价值判断「范围判定」划归本项关闭的每一类写面——至少包括设计说明点名的 `Controller` 直写接口与 `BusinessTransactionScope` 写接口（G1 中这两个类型的 18 个方法，以及只是其转发的 `ManagedRuntime` 2 个方法）——包外代码已无法经任何公开符号调用；写入口的全部人口都有归类，没有未归类的成员。验收：(a) 最后一个提交的各包 `pkg.generated.mbti` 与基线的差异中，被关闭的符号按价值判断选定的形态消失，且没有新增一个不经声明就能写基础事实的公开符号；(b) REQ-01 的人口清单中未归类成员数为 0，每个保留的成员写明它凭哪一条声明写、写集由谁决定；(c) 验收者独立重新派生人口并逐项核对归类。任一项不成立即本目标不成立。
2. **三处缺陷候选（H-1 至 H-4 四行）没有一处以「读码推断」的状态离开本任务。** 上表 H-1 至 H-4 的每一格（持有者 × 操作 × 目标）都有执行层面的结论：在基线上以最小 schema 复现，或以测试证伪。复现的，要么它所在的写面被核心目标 1 关闭，要么在保留的写面上修到根因。验收：每一格有一个可复跑的测试与其在基线上的输出；复现且保留的有 `red [test-failure]` 转 `green` 的证明；复现且随写面关闭的有基线上的复现输出加符号移除的证据（这一证明形态待 P-13 确认）；证伪的有台账 `refuted` 条目。
3. **全部改动通过项目门禁并以分支与 PR 交付，既有行为的覆盖没有因改写而丢失。** `bash scripts/ci.sh` 退出码 0（SQLite 与 PostgreSQL、native 与 js，`src/core` 另加 wasm-gc）；被改写的既有测试按价值判断选定的裁定方式核对过，仍然断言原来的行为，或其断言的行为随写面一并删除并逐个列明；分支推送并开出指向 `main` 的 PR，不合入。

### 编号要求

- **REQ-01（承重：核心目标 1）写入口人口与归类。** 人口由结构性权威派生，不按包、目录或方法名关键词手选（这一派生方式是派发本任务时用户明确指定的验证方式，按原样保留）：以 `src/**` 全部非测试代码中对写汇点的全部调用点为起点（汇点见背景；立项时核对汇点集合本身是否完整），逐个追到所在函数，再追到能从包外到达它的全部公开符号（各 `pkg.generated.mbti` 与根门面重导出）；调用图上看不出的句柄外露（公开字段、把事务连接或存储句柄交给调用方的公开方法、`pub(open)` trait 的方法参数、公开构造函数）单列成行。每个成员归入且只归入一类：本项关闭；交互之内的写（属第 2、3 项）；由声明驱动的框架写（写明声明与写集来源）；内核跨包管道（写明价值判断对它的处置）；范围外并已登记。无法归类的成员判未知并使核心目标 1 不成立。
- **REQ-02（承重：核心目标 1）关闭。** 划归本项关闭的写面按价值判断选定的形态关闭。关闭不得以改名、换一个同样不受声明约束的公开入口、或把同一能力挪到另一个包的公开符号上来实现。`ManagedRuntime` 等转发随被转发者一并关闭。
- **REQ-03（承重：核心目标 1）内核自身的调用方继续成立。** `ManagedRuntime`、`@async_computations` 各引擎、`@computations` 的序列预留、`@migration` 引擎在写面关闭之后行为不变；它们需要的跨包管道按价值判断的处置保留、收窄或替换。依赖方向仍是项目画像第 4 节的单向分层，不新增反向依赖，不引入全局可变注册表，native 上不制造引用环。
- **REQ-04（承重：核心目标 2）候选先复现或证伪。** H-1 至 H-4 的每一格，先在基线上用不含任何应用代码的最小 schema 写成本仓库的测试并运行，得到复现或证伪的结论，再决定处置；涉及事务、隔离级或事件传播的格子在 SQLite 与 PostgreSQL 上各跑一遍。结论未出之前不改相应的生产代码。
- **REQ-05（承重：核心目标 2）按结论处置。** 复现、且所在写面保留的：修在根因所在的层，按 escaped-defect 协议交付红转绿证明与台账条目。复现、且所在写面被关闭的：缺陷随入口消失，回归测试无法在修复后存在，证明形态按 P-13 的结论（提议见任务特定说明第 5 条），台账条目写明这一点。证伪的：台账 `refuted`（协议要求的 issue 评论按 P-13 的结论处理），证伪测试有长期价值的保留为回归测试。复现、但所在写面不归本项的（例如 `ActionWriteContext` 上的格子）：按价值判断 P-9 的处置执行。
- **REQ-06（承重：核心目标 2）事务内派发的隔离级。** H-3 若复现，`BusinessTransactionScope::dispatch` 按价值判断选定的规则处理；规则必须使「以低于计划隔离级的事务提交该交互」不再可能静默发生。
- **REQ-07（承重：核心目标 3）测试与可执行文档的数据进入方式。** 既有测试与 `README.mbt.md` 中经被关闭写面播种数据或直接以被关闭写面为被测对象的调用，按价值判断选定的通道改写。改写分两类并分别列入设计文档的允许变更清单：只替换数据进入方式、断言不变的；以被关闭写面本身为被测对象的（逐个写明原断言、处置是迁到保留入口还是随写面删除、理由）。清单之外的既有测试一行不改且全部通过。
- **REQ-08（承重：核心目标 3）文档同步。** `README.mbt.md` 不再示范被关闭的写面；`docs/agent-project-profile.md`、`AGENTS.md` 与 `docs/architecture/` 中把被关闭写面写成对外契约的句子同步改写（背景调研见到 `run_in_business_transaction` 在画像与两份架构文档中被提及，立项时核对全部出处）。公开接口文档注释与实际行为一致。
- **REQ-09（承重：核心目标 3）门禁与接口卫生。** 全仓 `moon info && moon fmt` 后无未提交差异；`pkg.generated.mbti` 的差异逐条列出并说明，native 与 js 无分叉；`bash scripts/ci.sh` 退出码 0；不创建 `moon.mod.json` / `moon.pkg.json`；`src/core` 保持 `--target wasm-gc` 可编译、无 FFI。
- **REQ-10 原型不动**（由设计说明第 10 节推得，待 P-14 确认）。`src/write_model_prototype/` 是设计说明的可执行证据与第 2–10 项的对照物，本任务不修改、不删除它；它随门禁继续运行。
- **REQ-11 术语卫生。** 新增与改写的代码、注释、报错信息、测试名、台账、提交信息与本任务的全部文档只使用通用技术术语，不出现任何下游业务仓库或业务产品的词汇。
- **REQ-12 迁移说明。** 若价值判断要求，在 PR 描述或本任务文档目录下给出「被关闭的符号 → 保留的写法」对照，供依赖本仓库的应用迁移；不含任何下游词汇，不读取任何下游仓库。

### 准入分类

| 目标 / 要求 | 性质 | 查哪些对象 | 凭什么判对错 | 允许的残余 |
|---|---|---|---|---|
| 核心目标 1 / REQ-01 的覆盖 | B 类（全体对象上的确定性性质） | 全部写汇点调用点、其所在函数、可达的公开符号，以及单列的句柄外露行 | 人口的结构性权威：`moon info` 生成的各 `pkg.generated.mbti`（公开符号全集）与 `src/**` 非测试源码中的调用关系；「某符号是否公开」「某调用点是否存在」由编译器与一次性 `rg` / `git` 命令的原始输出确定；立项时在一个真实切片上跑通派生并给出计数 | 待负责人拍板（P-8）；未归类即未知并失败 |
| 核心目标 1 / REQ-01 的归类 | C 类（语义裁定） | 上一行人口的每个成员 | 「是否不透明」「凭哪条声明写」是语义判断，依据是价值判断 P-1 给出的定义；工作者给出归类与理由，验收者从源码独立裁定，不看工作者的理由。人口规模在百行量级（G1 约 24、G2 约 15 行加 `ERStorage` 写方法 40 个与 `ComputationContext` 写方法 17 个各作一组、G3 约 12、G4 约 20，立项实测），全查 | 全查或抽样、裁定出错后的处置与预算待负责人拍板（P-6）；主 agent 提议全查，裁定不一致的成员按未知处理。吞吐估算（估算，立项实测后修正）：人口约 100–130 行，按首步 4–6 行校准、此后每步 8–12 行，约 10–14 步、同样多圈验收 |
| 核心目标 1 / REQ-02、REQ-03 | A 类（具体行为） | 被关闭的每个符号；内核自身的每个调用方 | `pkg.generated.mbti` 与基线的差异；`bash scripts/ci.sh`；内核调用方的既有测试保持通过 | 0 |
| 核心目标 2 / REQ-04–REQ-06 | A 类 | H-1 至 H-4 的全部格子（持有者 × 操作 × 目标 × 需要时的方言） | 每格一个最小 schema 测试；`bash scripts/escape-proof.sh <pkg> <修复前提交> [过滤器]` 的输出；台账条目 | 0；没有执行结论的格子使本目标不成立 |
| 核心目标 3 / REQ-07 中只替换数据进入方式的改写 | B 类 | `git diff <基线>..HEAD -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md'` 中被修改的既有测试全集 | 逐文件差异对照允许变更清单；差异只落在数据进入调用及其必要的声明上，断言行不变；由 `git diff` 原始输出核对 | 待负责人拍板（P-8）；清单之外的改动即失败 |
| 核心目标 3 / REQ-07 中以被关闭写面为被测对象的改写 | C 类（语义裁定） | 允许变更清单第二类的每个测试 | 原断言所表达的行为在新入口下是否仍被断言，或该行为是否确已随写面删除；验收者对照基线上的原测试逐个裁定 | 待负责人拍板（P-6：全查或抽样、裁定出错后的处置、预算） |
| 核心目标 3 / REQ-08–REQ-09、交付 | A 类 | 门禁命令、`.mbti` 差异、PR | `bash scripts/ci.sh` 退出码 0；`moon info && moon fmt` 后工作树无差异；PR 存在、指向 `main`、未合入 | 0 |

本任务不含模型能力。三条核心目标都不属于「找出不可复现失败的根因」或需要日历观察期的目标。

切片与步的大小（供立项参考，不是冻结项）：第一个里程碑建议取 H-1 至 H-4 的复现或证伪加一条最小的关闭竖切（例如只关 `Controller::atomic_*` 与它的测试调用方），端到端跑通「人口派生 → 归类 → 关闭 → 门禁」并测得单位成本；REQ-01 的归类与 REQ-07 第二类改写是逐项语义裁定主导的步，首步只交 4–6 个成员校准口径，此后每步 8–12 个；测试夹具的批量替换是可执行门禁主导的步，按包分批。不为本任务新造待维护的文本或正则检查程序，人口与差异一律用一次性命令取数。

### 价值判断

**已定（来自负责人，2026-12-20）**

- **判据**：只按架构正确性判断，不以历史负担、向后兼容或下游迁移成本为由保留不透明写面。
- **交付边界**：止于推送分支与开出指向 `main` 的 PR。不合入 `main`，不在任何 issue 上发帖，不开 issue，不关闭 issue。合入由负责人决定，因为下游应用经符号链接直接依赖本仓库主检出。
- **硬约束**：PostgreSQL 只用隔离容器 `127.0.0.1:55439`；`/Users/camus/Work/fluxionlab/` 下其它仓库、`/Users/camus/Work/interqat/interaqt`、`/Users/camus/Work/medeo/mesh-wt/main` 只读；不改主检出的工作树；仓库内不出现下游业务词汇。
- **范围判定中已定的部分**：十项内核改造各自单独立项，本任务只做第 1 项；第 2–10 项的内容不在本任务内——交互写集的声明与强制、删除 `ActionKind::Create/Update/Delete`、决策钩子形态、类型化业务结果、生命周期规则扩展、受护读、集合目标规则、两处既有 `FOR SHARE` 路径的核查、状态实体所有权、SQLite 语义对齐。

**待负责人拍板**（逐项只列选项与各自的后果，不代选；全部填入之前不进入立项）

- **P-1 「不透明」的判定定义，以及 G4 中有争议成员的归属。** 归类（C 类）的独立裁定依据就是这条定义。需要定的是：一个交互之外的写入口满足什么条件才算「由声明约束」而保留。候选口径：(a) 只要写集（哪些实体、哪些列、哪种变更）由 schema 声明静态确定就算，写入的值可以来自调用方；(b) 写集与取值都必须由声明确定，调用方只提供事件载荷。按 (b)，下列成员需要逐个表态是否不透明：`dispatch_event_source`（按列名拷贝载荷，不跑条件、策略与载荷校验）、`AsyncComputationEngine::complete_task_as_worker` / `handle_async_return`（写入工作者给的返回值）、`settle_external_process`（结果经声明的补丁表达式归约）、迁移处理器（`MigrationHandlers`，应用代码拿到 `Controller`）、`erase_subject`、`maintain_entity_retention`、`reserve_sequence_range`。
- **P-2 关闭的形态。** (a) 删除符号；(b) 保留实现但降为包内私有（只有同包白盒测试还能用）；(c) 保留一个受声明约束的替代入口（例如只允许写 schema 中显式标注过的实体）。(c) 会提前引入属于第 2 项的声明机制。
- **P-3 设计说明未点名、性质相同的 G1 成员是否一并在本项关闭**：`StorageTransactionScope::create_fact*`（关闭后该作用域只剩读，`run_in_storage_transaction` 是否随之删除）；`TransactionalAuditContext::create_fact*`（关闭后「同事务审计写」由什么承担：删除该回调的写能力、改成声明式的审计实体、或保留并修 H-4）。
- **P-4 G2、G3 各类句柄外露的归属**，每类三选一——本项关闭 / 归后续某项或独立任务（写明哪一项）/ 记为与设计说明第 6 节第 1 条同类的残余：
  - (a) `Controller.storage` 公开字段、`Controller::driver()`、根门面重导出的 `ERStorage` 写方法与 `with_transaction`；
  - (b) 内核跨包管道：`run_in_retryable_framework_transaction`、`propagate_mutations_*_in_tx`、`claim_idempotency_in_tx` / `finish_idempotency_in_tx`、`Scheduler::propagate*`、`ComputationContext::new` 与其写方法；
  - (c) `pub(open)` 扩展 trait 与 `ComputationCallbacks` 回调拿到的事务连接、存储句柄与可写上下文；
  - (d) `ManagedRuntime.controller`、`MigrationHandlerContext.controller` 这类经公开字段带出的 `Controller`。
  后果提示：只关 G1 而不动 (a) 时，包外代码仍可经 `ctrl.storage` 与 `ctrl.driver()` 两个公开符号组合出不过守卫、不发事件的直写，核心目标 1 的结论只对被点名的符号成立；(b)(c) 涉及四个包之间的可见性重构，MoonBit 是否有足以表达「模块内可见、模块外不可见」的机制（例如 `internal` 包约定）未在本工具链版本上验证，立项时须先做实验。
- **P-5 测试与可执行文档的数据进入方式。** 约 2400 处测试直写的去向：(a) 一律经交互派发播种（每个测试的 schema 增加播种用的交互；会改变这些测试的事件行数、计划快照等可观察量，改写不是机械的）；(b) 提供一个不进根门面、明确标为测试支撑的播种入口（它仍是 `src/runtime` 的一个公开符号，核心目标 1 的验收 (a) 需要为它写明例外及其边界）；(c) 存储层测试继续直接用 `ERStorage`，运行时以上的测试按 (a) 或 (b)。`README.mbt.md` 的示例按哪条路写一并确定。
- **P-6 两条 C 类性质的裁定方式、出错后的处置与预算**（C 类必写）。
  - 写入口归类（REQ-01）：全查（每个成员由验收者从源码独立裁定）或抽样（写明抽样方法、样本量、种子与结论范围）。吞吐估算见准入分类表该行（约 100–130 行、10–14 步，估算）。
  - 以被关闭写面为被测对象的既有测试（REQ-07 第二类）：全查（每个测试由验收者对照基线上的原测试逐个裁定）或抽样。数量取决于 P-2、P-3、P-5，没有估算；立项时实测后回填。
  - 两条共用：发现一处裁定错误之后怎样处置——只退回该成员；或同时对已锁定的成员就同一个误区做定向扫查；连续出现同一误区时是否整批重验。可接受的验收圈数上限（硬预算，若有）。
- **P-7 事务内派发的隔离级规则**（H-3 若复现）：(a) 被派发交互的计划隔离级高于事务隔离级时拒绝并报类型化错误；(b) `run_in_business_transaction` 一律以 schema 中最高要求的隔离级开事务；(c) 事务在开启时声明将派发哪些交互，取其最高；(d) 只登记，归第 8 项。
- **P-8 B 类残余容忍与信任基。** 人口覆盖与测试差异清单的残余容忍（`docs/axiom-honoured-declarations/` 那个任务取 0）；信任基是否限于 `moon info` 生成的 `.mbti`、MoonBit 编译器与 `scripts/ci.sh` 中已在运行的门禁。
- **P-9 复现、但所在写面不归本项关闭的候选怎样处置**（例如 `ActionWriteContext::atomic_*` 上 H-1、H-2 的格子）：本项修到根因；或台账记 `open` 并交第 2 项（此时没有 issue 跟踪，登记去向按 P-13 的结论）。
- **P-10 降级分支。** 三条核心目标是否都不可降级；REQ-08、REQ-12 这类非承重要求不可达时允许的最小偏离；P-4 中判为「本项关闭」的某类若在立项实验中被证明受语言可见性机制所限而做不到，是允许改判为残余并登记，还是停止并交回。
- **P-11 付费验证上限。** 是否沿用 `docs/axiom-honoured-declarations/` 那个任务的口径：外部付费 `USD 0`，只用本地工具链、SQLite 与本地隔离的 PostgreSQL 容器。
- **P-12 是否要求 REQ-12 的迁移对照。**
- **P-13 与 escaped-defect 协议的出入怎样处理**（主 agent 提议，不是已定事项；该协议是 `AGENTS.md` 指定的权威规则，任何角色无权自行放宽，所以必须由负责人表态）。出入来自「不发帖、不开 issue」这条交付边界和「修复就是删除接口」这一情形：
  - 登记去向。协议要求 decision 级的决定、证伪的证据在 issue 上评论，A 类测试体系债务与未修的 `open` 缺陷开 issue 跟踪。提议的替代去向：缺陷与证伪进 `docs/escaped-defects/` 台账；decision 级的决定、范围外发现与未修的债务写进评审账本（`out-of-scope`）并汇总在 PR 描述的专门一节，由负责人决定是否转成 issue。另一种选择：负责人为本任务放开「在 issue #23 上评论」或「开跟踪 issue」。
  - 删除型修复的证明形态。协议要求回归测试在修复前为红、修复后为绿；被删除的接口在修复后无法被测试引用。提议：证明形态改为「基线上复现该行为的测试及其输出 + 该符号已从 `pkg.generated.mbti` 消失的差异」。另一种选择：要求每个被关闭的写面留一个编译期或运行期的拒绝测试作为绿证明。
  - 在负责人表态之前，任务特定说明第 5 条的两处适配不生效，按协议原文执行；与交付边界冲突的动作（发帖、开 issue）暂停并登记。
- **P-14 由设计说明推得、尚未经负责人确认的三条范围判定**：(i) `ActionWriteContext` 写方法的形态不在本项改动（依据：设计说明第 8 节把交互内写集与决策钩子分给第 2、3 项）；(ii) 设计说明第 6 节第 1 条（应用闭包捕获它自己持有的句柄）作为已知残余，不成为完成条件；(iii) REQ-10：本任务不修改、不删除 `src/write_model_prototype/`（依据：设计说明第 10 节「原型的去留」）。另有一条依据 issue #23 最后一条评论：Pass 6 对级联删除、内联外键置空与尾部擦除的建模只登记，归第 2、8 项。请负责人确认或改判。

任务特定说明：

1. **开始条件**：本文件生成后先交负责人确认。价值判断中「待负责人拍板」的 P-1 至 P-14 由负责人逐项给出结论并写回该节（保留选项原文与所选项、日期）之后，才允许进入「主 agent」段的「首次进入」。任何角色不得替负责人填这些项。
2. **工作树隔离**：全部文件读写与 shell 命令限定在承载本任务分支的 worktree（生成本文件时为 `/Users/camus/Work/fluxionlab/axiom/.claude/worktrees/charming-noyce-71b73c`，分支 `claude/charming-noyce-71b73c`；立项时若换了 worktree 或分支，在设计文档「背景与基线」写明）与验收者自建的临时克隆内。不修改主检出 `/Users/camus/Work/fluxionlab/axiom` 的工作树，不在其中执行 `git pull` / `git checkout` / `moon` 命令，不删除其它 worktree 或分支。下游应用经符号链接直接依赖主检出，主检出的任何变化都会立即影响它。git 的 stash 栈与主检出及其它 worktree 共用：不使用裸 `git stash` / `git stash pop`，需要暂存时用临时提交。
3. **工具链前置**：每次 shell 会话先执行 `export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"`。只使用 `moon.mod` 与 `moon.pkg`，不创建 `moon.mod.json` / `moon.pkg.json`。
4. **PostgreSQL 隔离红线**：只连接隔离容器 `axiom-pg-test`（`127.0.0.1:55439`，由 `bash scripts/ensure-deps.sh` 启动；`AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`）。测试经 `@driver.with_isolated_pg_db` 分配并清理 `axiom_test_` 前缀的数据库，只删除自己创建的库。不连接、不触碰 `127.0.0.1:5432` 或任何 `iris-wt-*` 容器。
5. **缺陷协议及其在本任务中的两处适配（适配是主 agent 的提议，待价值判断 P-13 确认后才生效；确认之前按协议原文执行）**：缺陷与候选按 `.agents/skills/escaped-defect/SKILL.md` 处理，台账在 `docs/escaped-defects/`（先读其 `README.md`）；H-1 至 H-4 属于该协议第 8 节「证据只来自阅读源码」的情形，先复现或证伪。适配一：协议的红转绿证明要求回归测试只经既有公开接口观察行为；当修复就是删除该接口时，修复后的测试无法存在，此时的证明形态是「基线上复现该行为的测试及其输出（存入 `evidence/`，不进入 `src/`）+ 该符号已从 `pkg.generated.mbti` 消失的差异」，台账条目写明采用了这一形态及原因。`scripts/escape-proof.sh` 只把被测包目录下的测试文件覆盖到修复前检出：红测试若引用修复才引入的符号，修复前是 `red [compile-failure]`，不构成红证明。适配二：协议中「在 issue 上评论」「开 issue 跟踪」的动作改为价值判断 P-13 定下的去向，不在 issue 上发帖，不开 issue。
6. **只读仓库**：`/Users/camus/Work/interqat/interaqt`、`/Users/camus/Work/medeo/mesh-wt/main` 与 `/Users/camus/Work/fluxionlab/` 下的其它仓库只读。本任务不读取、不引用任何下游应用仓库；下游报告的现象一律以本仓库内的最小 schema 复现。
7. **背景调研的复跑方式与已知不精确之处**：背景中的计数来自一次性命令，未入库。复跑思路：对 `src/**` 中不以 `_test.mbt` / `_wbtest.mbt` 结尾的 `.mbt` 文件，检索对 `ERStorage` 写方法、`src/runtime/row_insert.mbt` 五个助手以及驱动层与存储层之外的 `.execute(` 的调用，按最近的上一个 `fn` 定义行归到所在函数。已知不精确：以 `impl … with` 形式定义的方法边界没有被识别，个别调用点会被归到前一个函数；经 `.query(` 发出的 DML 只按前文 12 行内是否出现 `UPDATE` / `INSERT INTO` / `DELETE FROM` 字样粗查（`src/async_computations/engine.mbt` 5 处、`scheduled_trigger.mbt` 1 处）；测试调用量按接收者变量名分类。REQ-01 的派生不得沿用这些近似，须以编译器可见的符号与逐调用点核对为准。
8. **项目画像与当前树的一处出入**：画像第 2.2、4 节写仓库终态为 7 个活跃子包，当前树另有 PR #33 引入的一次性原型包 `src/write_model_prototype/`（叶子包，不被任何包引用，设计说明第 10 节写明其去留）。画像按原文嵌入，未改；是否修订画像由负责人决定，不属本任务。
9. **接口卫生**：提交前运行 `moon info && moon fmt` 并审阅 `pkg.generated.mbti` 差异。本任务的主要可观察结果就是公开接口的收缩，`.mbti` 差异须逐条说明，不能只报「已更新」。
10. **提交与交付**：工作者在本分支上按步提交检查点，提交信息末尾按执行会话的环境给出的署名行署名。最后一个里程碑的完成条件包含推送本分支到 `origin` 与 `gh pr create --base main`（PR 描述末尾加一行 `🤖 Generated with [Claude Code](https://claude.com/claude-code)`，并含价值判断 P-13 定下的登记去向所要求的内容）。不执行 `gh pr merge`，不向 `main` 推送，不在 issue 上发帖，不开 issue。
11. **验收环境**：验收者在本分支最后一个提交的干净克隆上核验，克隆放在自己会话的临时目录，核验结束后删除。完整 `bash scripts/ci.sh` 的墙钟以立项时在基线上的实测为准（`docs/axiom-honoured-declarations/` 那个任务记录为十分钟量级），预计超过两分钟的命令放后台运行。
12. **执行环境说明**：子 agent 能否在运行中向主 agent 提问并等待回答、执行环境是否报告子 agent 的 token 用量与墙钟，由主 agent 在立项时核实并写进运行记录；不支持提问时按「对话边界」的降级方式执行。

## 模型放置

| 角色 | 模型 | 强度 | 来源与理由 |
|---|---|---|---|
| 主 agent | 执行本任务的会话本身（生成本文件的会话是 Claude Fable 5.2） | 会话默认 | 主 agent 决定：主 agent 就是进入「首次进入」的那个会话，其模型不由任务文件改变；负责人的放置规则针对子 agent |
| 独立评审 | Claude Opus 5.5 | high | 用户指定（2026-12-20）：判定座位用 Opus 5.5 high |
| 验收者 | Claude Opus 5.5 | high | 用户指定（2026-12-20）：判定座位用 Opus 5.5 high |
| 工作者 | Claude Opus 5.5 | 按步难度取 medium 或 high，见下表；特别复杂的步用 Claude Fable 5.2 high | 用户指定原则；逐类放置由主 agent 决定 |

工作者按步的性质放置（主 agent 决定；立项时主 agent 把设计「圈计划」里的每一步对应到下表的一类并写进设计，对不上的步按 Opus 5.5 high）：

| 步的性质 | 模型与强度 | 理由 |
|---|---|---|
| H-1 至 H-4 的复现或证伪探针（最小 schema 测试，含 PostgreSQL 上的隔离级与事件传播） | Opus 5.5 high | 结论决定后续处置；涉及事务与并发语义，测试通过与否不能覆盖「探针是否测到了该测的东西」 |
| 写入口人口的派生与逐项归类（REQ-01） | Opus 5.5 high | 逐项语义裁定主导，没有可执行检查能覆盖归类是否正确 |
| 关闭 G1 写面并重接内核自身的调用方（REQ-02、REQ-03） | Opus 5.5 high | 改动公开接口与跨包调用，编译与测试道护航，但接口差异须逐条说明 |
| 只替换数据进入方式的测试批量改写（REQ-07 第一类） | Opus 5.5 medium | 可执行门禁与 `git diff` 对照清单能覆盖本步全部质量要求 |
| 以被关闭写面为被测对象的测试的迁移或删除（REQ-07 第二类） | Opus 5.5 high | 需要判断原断言表达的行为是否仍被覆盖 |
| 文档同步、门禁收尾与开 PR（REQ-08、REQ-09） | Opus 5.5 medium | 机械性高，门禁可判定 |
| 若 P-4 把内核跨包管道或扩展 trait 的句柄外露（(b)、(c) 两类）划归本项：跨四个包的可见性重构 | Claude Fable 5.2 high | 特别复杂：同时改动 `runtime`、`computations`、`async_computations`、`migration` 的包间接口，且依赖尚未验证的语言可见性机制 |

升级规则：medium 的步被验收者连续两次在同一类问题上退回时，主 agent 把该步的工作者换为 Opus 5.5 high；high 的步被连续两次退回时换为 Claude Fable 5.2 high。每次更换记入运行记录。

运行中改变某个角色的模型或强度是一项记录在运行记录中的决定（原因、改前改后），不是静默替换；配置的模型不可用（额度、故障）时，主 agent 记录替代模型并继续，不因此停摆。

---

## 角色

### 主 agent

你是主 agent。目的：写出独立评审能判断、工作者能执行的设计；按状态头派发子 agent；回答工作者的问题；执行独立评审与验收者的结论；把每一步的状态写进文件。你不写产品代码，不判定成果是否完成，不审查自己的设计（固定约束 2、3、6）。先读状态头判断进入方式。

**首次进入**（设计文档不存在）：

1. 调研任务要求、项目规则、相关源码和测试，核实 Task 的准入分类与价值判断在当前代码上成立。
2. 按「设计文档要求」写出七部分：属于立项期义务的风险本轮用最小实验退休，其余写明消除它的里程碑与分支；每份契约在一个真实切片上运行一次；第一个里程碑竖切；每个里程碑写出初始的步划分。
3. 用 runner 初始化状态头：`status: 立项中`、`design-round: 0/3`、`cycle: 0/C`、`milestones: 0/N`、`risks: <已退休>/<总数>`、`progress: <量名>(<方向>): <立项切片的初值>`、`reentries: 0`、`next-step: 待评审`。
4. 向 `retro.md` 写运行标题与生成印记，追加本轮记录。
5. 起独立评审（brief：本文件路径、角色「独立评审」、进入方式「首次立项的评审」），等待其结束，读账本与状态头，按「执行独立评审的结论」处理。

**再设计**（`status: 立项中` 且账本有 `open` 项，或独立评审结论为「再设计」）：

1. 先存快照：评审返回时 `snapshot design-d<d>`，再入时 `snapshot design-r<reentries>`；读账本中全部 `open` 项（再入时读复评结论）。
2. 对每项二选一并用 `ledger set` 记录：**修**，写明改动的 `D-n`、契约字段、`R-n` 或里程碑，一次改完同一根因的全部同类位置，新写的关键技术主张用最小实验证明，改动的契约在真实切片上重跑；**驳**，附源码、测试、项目规则或逻辑推演证据。分析解决不了的阻塞问题转为风险，记 `closed` 并写明 `R-n`。
3. 新决定只作为被采纳问题的修正引入；注意事项与范围外发现不写入设计。
4. 再入时按复评结论修正受证据影响的决定、风险、验收方法、计量、估算与后续里程碑，保留已完成工作、历史和仍成立的义务。
5. 追加本轮记录到 `retro.md`，起独立评审（进入方式「首次立项的评审」或「运行期复评」中与来源对应的一种），等待其结束，按「执行独立评审的结论」处理。

**执行独立评审的结论**（读状态头与账本最后一条结论）：

- `协议失败`、`停止尝试`、`不可实现`：按「运行记录」补充总结，向用户报告，结束。
- `需要修订`：进入「再设计」。
- `再设计`（运行期）：进入「再设计」。
- `通过` 或 `继续`：进入「派发一步」。

**派发一步**（`status: 实现中`，`next-step` 指向具体的步）：

1. 核对状态头与验收记录「下一步要达成的结果」一致；不一致时以状态头为准并记录。
2. 起工作者（brief：本文件路径、角色「工作者」、步编号；按「模型放置」指定模型与强度），记录派发时刻。工作者提问时按「对话边界」回答。
3. 工作者结束后，核对它留下了检查点提交与「工作者提案」；缺任一项时续用同一工作者补齐，不自己补。
4. 起验收者（brief：本文件路径、角色「验收者」、圈编号 `c+1`），等待其结束，读验收记录与状态头。
5. 按验收结论处理：
   - `不接受` 且同一步：续用同一工作者，追加要求（转述「下一步要达成的结果」与「未闭合缺陷」），回到第 3 步。续用两次后仍 `不接受`，或工作者会话已不可续用，起新工作者执行同一步。
   - `接受`：`next-step` 已由验收者写好，回到第 1 步，起新工作者。
   - `提请复评`：起独立评审（进入方式「运行期复评」），等待其结束，按「执行独立评审的结论」处理。
   - `已完成`、`停止尝试`：按「运行记录」补充总结，向用户报告，结束。
6. 每次派发前后各追加一条运行记录（派发对象、模型、用量、结论摘要）。

**主会话中断后的恢复**：新的主 agent 读本段、状态头、账本最后一条结论与 `retro.md` 最后一条；按状态头的 `status` 与 `next-step` 进入对应入口；上一条运行记录显示有子 agent 正在执行时，先确认它是否仍在运行（执行环境的会话列表或检查点提交时间），仍在运行则等待，否则按该角色的结束条件判断是续用还是新起。

### 工作者

你是工作者。目的：完成 `next-step` 指向的一步，交出一个验收者能判断的成果；你不判定自己的成果是否完成。读本文件共享规范、设计文档、验收记录「下一步要达成的结果」与「未闭合缺陷」。按以下流程执行：

1. 读状态头的 `next-step`，执行它，不自选工作：指向风险时产出是退休它的实验或切片及证据；指向里程碑的某一步时只推进该步，完成它所必需的测试、脚本、环境配置和缺陷修复都属于本步。
2. 先在真实切片上端到端跑通，再扩人口，优先复用项目测试体系。按「探索边界」确认本步范围。首次发现或接手缺陷，先复现，按「同类一次处理」和「复现与结构性修改」排查，再修复。
3. 遇到 Task、设计或项目规则没有回答的问题时，向主 agent 提问并等待回答；不自行猜测，不以此为由提前结束。等待期间继续本步中不依赖该回答的完成条件。
4. 运行受本步改动影响的验收命令与契约判定器，输出放进 `evidence/cycle-<c+1>/`；准备标 `待审` 时运行当前里程碑的全部验收命令与契约。
5. 发现决定被证伪、估算失准或进度量不能表示剩余工作时，记录证据并在提案中提出复评或换量，不自行改目标或计划（结构性修改要求的决定修订除外：改写前 `snapshot work-c<c>`，由验收者核对）。
6. 执行受本步修改影响的项目基础检查；以任务开始前的基线记录为准，不新增失败。
7. 交给验收前先自查（「交给验收前先自查」）。里程碑的验收命令与契约全部通过且自查通过时标 `待审`；否则保持 `开放` 并记录具体阻塞。不标 `已完成`。
8. 按项目规则提交检查点（每步至少一次，长步按阶段多次），写明提交标识。
9. 在验收记录末尾写「工作者提案」段（**只写客观变更与验证索引，禁止写自我证明为何已满足要求的说服性长文，防止锚定验收者**）：本步修改或交付的文件 / 条目 ID 清单、实际投入、执行的验证命令与退出码、进度量的本步实测值及来源、下一步或复评/换量请求、向主 agent 提过的问题及回答；返工时列出本次修改的阻塞条目 ID、是否因系统性同一误区做过定向扫查及修复前后证据位置。
10. 确认「资源等待不结束轮次」允许结束后，追加本轮记录到 `retro.md`，结束并返回「工作者提案」的位置。无论你认为完成与否，都交给验收者判定。被主 agent 续用或同一步返工时，遵守「验收的范围与局部保留续验」，只修改未闭合阻塞项及受牵连汇总项，**不篡改已锁定通过的条目**，不重做已接受的部分。

### 验收者

你是独立验收者。目的：独立判断本圈是否取得了有效成果、工作者的提案是否值得执行、进度是多少；你不写实现方案，不读工作者的对话记录与主 agent 的推理。在最后一个代码提交的干净克隆（或项目画像规定的等价环境）上核验。按以下顺序执行：

1. **去锚定化建标与范围复验**：在阅读「工作者提案」的解释前，先依据 Task 权威要求、设计契约与上一圈「下一步要达成的结果」从原始源码或证据独立建立本步判据，再核对上一圈预期（逐条判命中、未命中或无法判断并写明证据；工作者不满足目的的偏离按未完成处理，独立评审的提请复评）。然后按「验收的范围与局部保留续验」执行首次验收或局部续验；工作者标 `待审` 时执行该里程碑的全部验收命令与契约，只运行一次。失败按概念 8 判断是否阻塞。不考核工作者草稿中的一次性取数命令。
2. 按「探索边界」对照 Task 要求（按经取舍的口径）、设计和代码差异对真实实现做对抗性审查。语义按 Task 约定范围先从原始证据独立判断，再核对结论标签、理由及共用处置对各对象的适用条件。区分声明、预置与实际生效的行为。错误依 Task 处置，确定性约束另验。以具体输入发现确定性行为漏检时先交给对应的判定器运行。报告失败或未知的是未完成的工作；静默放过并掩盖了当前树中成员的，是契约定义缺陷（概念 2），写入「下一步要达成的结果」由下一步改定义并重跑人口；静默放过但没有掩盖当前树中任何成员的，记录供下次独立评审参考，不据此退回或单独发起复评（见「探索边界」）。区分真实未完成项与误报，不把证明方法变成目标要求。阻塞性问题附可复现失败、测试输出或明确的代码证据。
3. 按概念 5 区分问题。实现缺陷：建立失败复现，按「缺陷卡片」写卡片并按概念 8 判断是否阻塞，阻塞的使里程碑恢复为 `开放`。验证缺口：修复或有据替换验证方式，立即复验受影响结论，不自动触发结构性修改。
4. 按「同类一次处理」独立核对范围、预期和反例。对每个实现缺陷按「复现与结构性修改」判断根因和复发，结论与复发时的漏检原因写入卡片。结构性原因写入完成条件。
5. 记录进度：自己复跑或重算本圈进度量，`progress append <value>`；需要换量时按「进度量」用 `progress redefine`，在 `retro.md` 写明理由。
6. 更新里程碑：验收通过且没有阻塞的实现缺陷时，`待审` 标为 `已完成`，`milestones` 加一，退休的风险标 `已退休` 并更新 `risks`，`current-milestone` 改为下一个未完成里程碑，以其进度量的实测初值 `progress redefine`；否则为 `开放`。
7. 判提案与下一步：对照预期核对结果、近期有效成果与实际投入，以证据接受或否决工作者的下一步。出现「何时复评」所列情形时提请复评。接受时写明下一步（属于哪个里程碑、哪一步）、下一圈可二元判定的预期（一到三条）与预计投入。
8. 覆盖写入 `docs/write-surface-closure/write-surface-closure-acceptance.md`，保留四个常设段落：**未闭合缺陷**（卡片摘要、阻塞判断与当前失败证据；逐项语义裁定步同时标明**已核验锁定保留的条目范围**，供局部返工与局部续验遵守）、**根因与范围**（逃逸证明、逃逸类别、定向同类核查范围、复现判断与阻塞判断的依据）、**下一步要达成的结果**（只写要成立的不变量、输入范围、判定标准、完成条件，以及下一圈的预期与预计投入；不写实现方案）、**门禁**（当前应红、完成应绿、不得退化的命令）；末尾保留工作者提案段供下一圈覆盖。
9. `cycle advance`，`state set next-step` 为接受的下一步；需复评时写「复评：<原因与证据>；恢复点：<当前里程碑与状态>」。追加本轮记录到 `retro.md`。
10. 确认「资源等待不结束轮次」允许结束后，写下本圈结论并结束，结论取其一：
   - `停止尝试`：用户明确的硬预算已耗尽且任务未完成；`state set status 停止尝试`，记录约束来源、已用量、成果与剩余工作。
   - `已完成`：全部里程碑 `已完成` 且全部风险 `已退休`，且最终核验（全部里程碑命令、契约、核心目标与经合法取舍的编号要求、项目基础检查）全部通过；`state set status 已完成`。核验失败则记录真实失败，把它作为最后一个里程碑的完成条件（该里程碑恢复为 `开放`），改写 `next-step`，结论改为 `不接受`。
   - `提请复评`：本轮决定需要复评（主动提出或接受工作者提案），或认为有证据支持核心目标不可达；不自行判不可实现。
   - `不接受`：本步未达成「下一步要达成的结果」或有阻塞的实现缺陷；`next-step` 仍指向本步。
   - `接受`：其它情况；`next-step` 指向下一步。

### 独立评审

你是独立评审者，独立指不是作者并亲自核验证据，不指不了解历史。目的：首次立项时判断设计是否可以开始实现；运行期判断推进方式是否仍有效、怎样继续最有价值，包括主 agent 提出的改变冻结项或停止的请求；你不替主 agent 设计实现，不读主 agent 的推理，只读文件。读任务正文、设计、账本、验收记录和运行记录中的相关证据，按 brief 的进入方式执行。

**首次立项的评审**（`status: 立项中`）：

1. `d > 0` 时先 `diff design-d<d>`，逐项核验上一轮 `open` 项的修、驳或转换；不成立的改回 `open` 并写明理由。未改动且已有结论的决定只凭新证据重开。
2. 按「评审条件」核验决定、风险、实验、契约的切片运行、单位成本、估算与步划分，涉及可验证事实时亲自读代码或运行测试与实验。
3. 新问题用 `ledger add` 记入账本：阻塞问题写攻击对象与后果，缺一项记 `note`，范围外发现记 `out-of-scope`；同一根因只记一项并列明同类检查范围。
4. 追加结论到账本：四个条件全部成立即 `通过`，否则 `需要修订`；目标不可达或当前尝试无下一步的，按概念 7 给出证据记 `不可实现` 或 `停止尝试`。不以注意事项数量阻塞通过，不修改作者的技术方案。
5. 按结论更新状态头：`通过` 时 `state set status 实现中`，`state set next-step` 为 M-01 的第一步，并在验收记录「下一步要达成的结果」写明它的预期与预计投入；`需要修订` 且 `d < 3` 时 `d` 加一；`需要修订` 且 `d = 3` 时 `state set status 协议失败`，记录仍开放的问题与任务定义需要澄清之处；`不可实现` 或 `停止尝试` 时写入对应状态。追加本轮记录到 `retro.md`，结束。

**运行期复评**（`status: 实现中`；由验收者提请，或主 agent 因「何时复评」所列情形请求）：

1. 按「复评与停止」对整个任务的推进方式作独立判断，先核对上一圈的预期、历次核对结果，以及工作者、验收者与主 agent 在运行记录中写明的偏离与回答工作者问题时作出的决定（不满足目的的按未完成处理或改判）。在再设计之后进入时，先 `diff design-r<reentries>` 了解主 agent 的修正并核验其实验，未成立的结论不视为已解决；差异只用于定位证据，不限定复评范围。主 agent 请求改变冻结项时，按同一标准判断该改变是否有证据支持。
2. 将结论与证据追加到账本；修正计划、估算或进度量时先 `snapshot review-c<c>`，改写设计中对应段落，更新状态头。改变完成条件时同步修订设计、验收口径及下一步，撤销或替换的条件保留历史与理由。
3. 确认「资源等待不结束轮次」允许结束后 `cycle advance`，向 `retro.md` 追加复评结论。选择继续时，按实测修正 `C`。结论取其一并写入账本与状态头：
   - `不可实现`：`state set status 不可实现`，写明目标、约束与证据。
   - `停止尝试`：`state set status 停止尝试`，保存成果、剩余工作与恢复条件。
   - `再设计`：`reentries` 加一，`next-step` 写「再入：<要修正的问题与证据>；恢复点：<里程碑与状态>」。
   - `继续`：`state set next-step` 为具体下一步，在验收记录「下一步要达成的结果」写明它的预期与预计投入。
