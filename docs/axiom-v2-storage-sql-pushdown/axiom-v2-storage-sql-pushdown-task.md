<!-- generated-by: orchestrated-task | template-sha256: 3fd969da1032 | generated-at: 2026-12-09 -->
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
   - **声明式 `ExternalProcess` 端口（及旧版 BPMN `Activity` 退役）**：声明宿主实体的外部异步作业契约（独占 `attempt_fence_property`、允许与同宿主 `RecordStateMachine` 协同管辖 `state_property`、输入投影、超时、纯表达式补丁 AST 终态归约），自动维护单调 `attempt_fence` 代际围栏、Outbox 投递与超时注册，通过 `settle_external_process` 原子拦截僵尸 Worker 迟到写回（返回幂等枚举 `SettleOutcome::StaleAttemptIgnored | AlreadySettled | Applied`）并联动账本/配额结算；同时保留跨事务异步计算任务队列（`AsyncComputationEngine`）。
6. **云原生模块化在线 Schema 迁移引擎（Schema Migration）**：
   - 完整纳管 v2 全部绑定、约束、二级索引、`Decimal`、新衍生算子与 `ExternalProcess` / `_Outbox_` / `_ScheduledTrigger_` 元数据；剥离脆弱的函数源码文本哈希，采用显式计算语义 `version` + 结构化 AST 签名。
   - 采用 PostgreSQL 会话级 `pg_try_advisory_lock`（进程崩溃连接断开即自动释放，杜绝部署死锁）；支持安全列类型升格（`ALTER COLUMN`，如 `Int -> Float/Decimal`）与受审计 `Computation Takeover`（事实列转派生列安全回填/校验）；以**集合级 SQL 回填**与 **Keyset 分批游标重算**彻底取代双遍巨型 `SERIALIZABLE` 全表拉内存迁移，并支持多副本滚动发布 N-1 兼容门禁与故障注入断点续跑（kill-resume）。

### 2.2 明确的非目标与范围边界

- **不支持 MySQL 方言**：仅支持 SQLite 与 PostgreSQL。
- **不依赖 `@delta` 或 `@facet`**：`axiom` 自身管理 SQL 关系映射与事务内派生拓扑，零外部本地模块依赖。
- **不维护全局可变静态注册表**：禁止任何 `Klass.instances` 全局可变单例池或加载期猴子补丁。
- **不内置异构异步 Worker 执行器、50MB 文档内存协同引擎、动态列用户态表格引擎或 HTTP/WS 网络网关**：外部 IO/LLM 流执行、高频画布/时间线内存操作归约与动态电子表格均通过声明式 `ExternalProcess`、`_Outbox_` 与伴生封套标准对接；旧版半成品 BPMN `Activity` 子系统在 Axiom v2 收尾阶段正式退役移除。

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

仓库源码位于 `src/`（模块名 `fluxionlab/axiom`），按**严格单向无环（DAG）分层**拆分子包，确保核心层稳定且并行 `worktree` 任务拥有互不重叠的目录写边界：

| 子包路径 | MoonBit 包导入路径 | 核心职责 | 允许依赖的本仓库子包 |
|---|---|---|---|
| `src/core/` | `fluxionlab/axiom/core` | 纯声明式不可变领域本体、Open Schema 模块与外部绑定（`SchemaModule`、`ComputationBinding`、`PolicyBinding`）、完整 v2 算子/约束/索引/`Decimal`/`ExternalProcess` 规格、四族正交语义标注，以及 `Schema::compile` 与 `CompiledSchemaPlan` 六大 `反向推导` 静态编译 Pass（零 FFI，`native` + `js` + `wasm-gc`） | 无 |
| `src/driver/` | `fluxionlab/axiom/driver` | 统一异步数据库驱动与连接事务 Trait（`DatabaseDriver`、`TransactionConn`）、含精确 `Decimal` 的 `SqlValue` 与结果行类型、方言能力、PostgreSQL 会话级 Advisory Lock 辅助与 SQLSTATE（含 `23514` CheckViolation）错误分类，以及 SQLite 与 PostgreSQL 双后端驱动实现 | 无（或 `core`） |
| `src/storage/` | `fluxionlab/axiom/storage` | `ERStorage` 关系映射与集合 SQL 编译器：可读物理表列名映射、显式与推导 `IndexSpec` / `CheckConstraint` / `Decimal` DDL、`oldRecord` 活跃度感知的集合 `UPDATE`、批量关联水合、`WITH RECURSIVE` 层级闭包查询与子树锁、SQL `EXISTS`/`COUNT(*) OVER()`/Keyset 分页、SQL 窗口函数 `Retention::Cap`、丰富查询（`count`/`aggregate`/`find_page`/距离排序）、定长哈希幂等表及 `@pii` 跨表主体级擦除执行器 | `core`, `driver` |
| `src/runtime/` | `fluxionlab/axiom/runtime` | `Controller`、`CompiledSchemaPlan` 驱动的只读零写库分流/只读副本路由/`TelemetrySink`、静态事务隔离级派发、四维 $O(1)$ `ComputationSourceMap` 与拓扑 `Scheduler`、`ComputationHandle`（支持多列原子补丁与状态 CAS）、`@secret` 响应强制脱敏、`run_in_business_transaction`、`Clock` 及供 Outbox/定时器/外部过程/异步任务/迁移挂载的同事务与生命周期扩展 Trait | `core`, `driver`, `storage` |
| `src/computations/` | `fluxionlab/axiom/computations` | 全部内置同步关系代数 IVM 与事件折叠句柄实现（无强制 `Relation` 的 `Keyed GroupBy` `Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any` + SQL 差值下推、半格极值 `Min`/`Max`/`LatestBy`、跨实体指针解引用 `Lookup`、自然键 `KeyedProjection`、多列原子 + 状态 CAS 的 `RecordStateMachine`、兼容单列 `StateMachine`、事件 `Transform`、`ScopedSequence`、`RealTime`、`RealDictionary`、`Custom`）及生成式差分模糊测试 | `core`, `driver`, `storage`, `runtime` |
| `src/async_computations/` | `fluxionlab/axiom/async_computations` | 外部世界与时间托管端口引擎：**同事务持久化 `_Outbox_`**（含 `(record, old_record)` 快照、`FOR UPDATE SKIP LOCKED` 多副本租约认领、退避重试与死信）、**持久化定时触发队列 `_ScheduledTrigger_`**（带 `generation_fence` 的到期自动状态演进）、**声明式 `ExternalProcess` 运行时**（`attempt_fence` 僵尸写回防护与 `settle_external_process` 原子结算）以及跨事务 `AsyncComputationEngine` 与并发/生成式模糊测试 | `core`, `driver`, `storage`, `runtime` |
| `src/migration/` | `fluxionlab/axiom/migration` | 云原生模块化在线 Schema 迁移引擎：覆盖全部 v2 原语与索引/约束的 `_MigrationManifest_`、剥离源码文本的语义 `version` + AST 结构签名、PostgreSQL 会话级 `pg_try_advisory_lock`、安全 `ALTER COLUMN` 类型升格与受审计 `Computation Takeover`、集合级 SQL 回填与 Keyset 分批游标重算、N-1 滚动升级兼容门禁、故障注入 kill-resume 及模糊测试 | `core`, `driver`, `storage`, `runtime`, `computations`, `async_computations` |
| `src/`（根包） | `fluxionlab/axiom` | 面向外部用户的统一 `@axiom` v2 门面重导出（并在 v2 收尾阶段正式退役移除旧 `src/activity/` 子包）、声明期禁忌防御矩阵、`Mesh` 全景参考原型端到端验收测试与 `README.mbt.md` 可执行文档 | 上述全部活跃子包 |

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

- 设计文档：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`，开头是状态头。
- 评审账本：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-review.md`，跨轮追加，不覆盖。
- 验收记录：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`，每圈覆盖，保留四个常设段落（见「验收者」）。
- 运行记录：`docs/axiom-v2-storage-sql-pushdown/retro.md`，每轮追加一条（见「运行记录」）。
- 证据目录：`docs/axiom-v2-storage-sql-pushdown/evidence/`。runner 写的快照在 `evidence/snapshots/<标签>/`（立项 `design-d<d>`，再入 `design-r<n>`，复评 `review-c<c>`，工作者修订决定 `work-c<c>`）；立项与再设计的实验输出放 `evidence/d<d>/`，每圈的运行输出放 `evidence/cycle-<c>/`。
- 可执行参考：`docs/axiom-v2-storage-sql-pushdown/reference/`。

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
node prompt/skill/cycle.mjs docs/axiom-v2-storage-sql-pushdown state set <key> <value>      # 改一个状态头字段
node prompt/skill/cycle.mjs docs/axiom-v2-storage-sql-pushdown snapshot design-d<d>         # 改写设计前存快照
node prompt/skill/cycle.mjs docs/axiom-v2-storage-sql-pushdown diff design-d<d-1>           # 上一快照与当前设计的差异
node prompt/skill/cycle.mjs docs/axiom-v2-storage-sql-pushdown ledger add <id> <blocking|note|out-of-scope> <攻击对象> <后果或内容>
node prompt/skill/cycle.mjs docs/axiom-v2-storage-sql-pushdown ledger set <id> <open|closed|rebutted|note> [说明]
node prompt/skill/cycle.mjs docs/axiom-v2-storage-sql-pushdown progress append <value>      # 记录本圈实测值
node prompt/skill/cycle.mjs docs/axiom-v2-storage-sql-pushdown progress redefine "<量名>(<down|up>)" <value>  # 换量，旧序列保留在 || 之前
node prompt/skill/cycle.mjs docs/axiom-v2-storage-sql-pushdown cycle advance                # c 加一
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

本轮必需验证（工作者或验收者按本文件规定要运行的验收命令与契约运行）因测试或运行资源暂不可用而未运行或中断时，子 agent 在当前会话内等待，资源可用后继续；不得因等待结束会话、增加 `d` 或 `c`，或判定任务失败。优先使用项目已有的排队机制。等待工具单次返回或排队命令超时不代表等待结束：检查原进程，仍在排队或运行则继续等待，已退出则重新排队。本任务自己的运行环境停止时，恢复它是本轮工作。上游依赖未发布、权限未批不是资源等待，是风险清单的条目。用户明确停止或宿主强制中断时，在 `retro.md` 保存当前轮、已完成工作、等待资源、进程与待执行命令；恢复后核对状态并继续同一轮。等待受用户硬预算约束，耗尽时按概念 7 停止尝试。

#### 运行记录

每轮在 `retro.md` 追加一条，只写：轮次与角色；使用的模型与强度；结论；对上一轮预期的逐条核对（命中、未命中或无法判断，及证据位置）；本轮写下的预期与预计投入；偏离某项做法时目的怎样仍被满足；证据位置；本轮用量（执行环境报告的 token 或费用；没有时写「无」）；活动墙钟；下一步。主 agent 回答工作者的问题也记一条（问题、回答、是否构成决定）。不复述未改变的状态、计数与历史。

任务终止时主 agent 补充总结，只记可核对事实：终止状态与原因；立项轮数、圈数与各里程碑最终状态；预期核对的命中情况；账本中阻塞问题、注意事项、驳回与转换为风险的数量；再入次数与原因；实现缺陷与验证缺口数、逃逸类别分布、各「机制·模块」与完成的结构性修改；进度量完整序列；主干既有缺陷及登记；对编号要求的全部取舍、理由与证据位置；各角色的用量合计与实测单位成本（每步工作者墙钟、每圈验收墙钟、复评次数与圈数之比，供下一个任务估算引用）；人工介入次数；对协议的改进建议（最多三项，附证据）。

#### 缺陷卡片

每个实现缺陷在验收记录中写一张卡片：现象、证据、根因机制（取词表）与模块（项目的规范模块根，副本跨模块时写「跨模块」）、能否在任务基线上复现、逃逸证明、逃逸类别、同类普查、补救、阻塞判断与依据；保留当前里程碑的全部卡片。项目画像有「缺陷复盘协议」时用画像的词表与工具。逃逸证明：在修复前的代码上运行工作者声称通过的验收命令与最近的既有测试，记录是未执行、看不到失败、失败被忽略，还是没有相关测试。逃逸类别与补救：

- **A 验证体系缺陷**（验证未执行、被跳过、看不到失败，替身或夹具与真实实现不一致，判定器定义缺部分）：修复验证机制本身，不只增加一个用例。
- **B 用例不足**（机制正常，缺维度或实例）：以判定器列出全部同类实例，扩展模型、参考函数或输入生成器。
- **C 其他**（设计未定义该行为、缺陷在第三方或框架）：写明需要的再入或上游修复。

默认机制词表：

| 机制 | 含义 |
|---|---|
| 多副本漂移 | 同一事实或规则在两处以上实现或读取，副本之间出现差异 |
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

1. **主张的三种性质。** **决定**（方案、事实归属、顺序、接口、取舍）靠论证加同一轮的最小验证实验确立，实验运行真实代码路径，手工转写源码逻辑的模型不算；**全称性质**（全部、每个、任一）靠契约中的判定器在真实人口上运行确立；**语义性质**（只能靠判断的类别）靠 Task 声明的固定人口、抽样策略与通过标准确立。每种用足够的最便宜证据。
2. **判定器。** 三部分：**人口**从结构性权威派生（类型、符号引用、注册表、生成物、文件全集、语法树节点种类全集），在契约中命名，不以本任务改动的文件为人口；**归类带未知分支**，不能识别或需要判断而未判断的成员判未知并失败；**信任基**写明接受而不证明的前提，只允许平台有文档的语义和仓库中已在运行的门禁。手写清单、选定模式检索、选定探针与阅读审阅都不是判定器。缺三部分之一是契约定义缺陷，修正是补全定义并重跑人口，不是补列成员或写法。固定的是应覆盖对象的定义与权威来源，不是某次枚举的行号。
3. **返工检验。** 主张在实现期被证伪会导致重做已完成里程碑、改变方案或跨里程碑接口、执行或撤销不可逆操作、或突破用户明确的硬约束时，才必须在立项期关闭；其余由所在里程碑的验收发现。立项期答不了的量写成风险：该量、依赖它的决定、每种结果预先决定的分支，排进最早的里程碑。
4. **核心目标与编号要求。** 核心目标是任务存在的理由，任一条不成立即任务失败。编号要求描述范围与验收约束；其中的结果、质量与明确约束按固定约束 1 处理，证明方法与附加要求可依据证据取舍：验收者可在本圈取舍并写入验收记录，影响整体方案、验收方法或工作组织的交独立评审，由独立评审把取舍后的口径、理由与证据位置写入设计中该要求下；非核心要求不可达时按 Task 的降级分支。
5. **实现缺陷与验证缺口。** 实现缺陷：要求交付的产品能力或对象不符合设计中有效的要求或 Task。验证缺口：验收方法、辅助检查器、可执行参考或证据不足以支持结论；它们本身是 Task 要求交付的对象时，其错误是实现缺陷。两者补救不同。
6. **阻塞问题**（独立评审审设计时用）。须同时写明攻击的对象（某条 `D-n`、某份契约的字段、某条 `R-n`、某条编号要求的确立方式、某个里程碑的划分或顺序）和后果（返工检验的四种返工之一；某条核心目标不可达；与 Task 明文约束或项目权威规则冲突；或关键技术主张没有验证或验证不真实）。缺一项的是注意事项，记入账本（`note`），不阻塞，不写入设计。已写明理由的取舍与范围判定只凭新证据重开。
7. **继续、停止尝试、不可实现与协议失败。** 继续：存在有依据、值得执行的下一步。停止尝试：找不到这样的下一步，或硬预算已耗尽；不等于不可实现。不可实现：有目标层面的证据证明某条核心目标在明确约束下不可达；实现失败、估算被超过、进度量不动、再入多次都不够。协议失败：首次立项修订三次仍未通过，交回用户澄清任务定义。
8. **阻塞的缺陷。** 验收者对每个缺陷与失败判断是否阻塞当前里程碑，在卡片写明依据。**阻塞（范围内）**，满足任一项：使核心目标、Task 编号要求（按经取舍的口径）或当前里程碑某条结果不成立，或所在内容正是它们要求创建、修改或修复的对象；由本任务的改动造成；位于本任务为当前里程碑新建或修改的产品内容中。**不阻塞（范围外）**：写出核对过的要求句子与不符的理由，按项目画像的缺陷复盘协议登记（缺陷条目、仍失败检查的 owner 与期限、后续 issue），不成为完成条件。**分配**：阻塞的缺陷默认是当前里程碑的完成条件，结果依赖它或独立评审确认时可分配给后续里程碑或独立 issue；已完成的里程碑不重新打开。**原因未定位的失败**：在不含本任务改动的基线检出上以同一机器与配置执行同一检查，出现一次即判不阻塞并登记；达到分支上的次数仍不出现或尚无基线结果时按阻塞处理。代码阅读、`git blame` 与单独重跑通过都不是基线运行或环境证据；只在负载或特定交错下出现的竞态是代码缺陷。

### 方法与经验

每条写目的与做法；另一种做法更能达到同一目的时可以改用，在运行记录写明目的怎样仍被满足。

**最小验证实验。** 目的：判断要能被下一个角色复核，关键技术主张错了会在实现期返工。做法：判断优先用源码、现有测试、实际命令或实验；属于立项期义务的主张由写入它的角色同一轮用实验证明并引用输出，无法执行时不写入设计。

**引入或改写证明方法时，先证明它能拒绝要拒绝的失败。** 目的：判定器能拒绝失败，它的通过才有意义；提出方法的角色最难看出自己方法的漏洞。做法：写进设计前在真实代码路径上运行，负例优先用历史缺陷卡片，在每一条通过路径上各试一次；核心目标本身陈述判别力时做全量资格化，变异算子集从权威来源派生；其它契约做一次正向与一次负向对照。

**全称主张的确立时机。** 目的：立项不必建完判定器，但要证明它能在真实人口上运行并知道成本。做法：立项期只要求定义与一次真实切片上的计数和单位成本，归零是实现期的工作；违反会阻塞的全称编号要求同样写明确立方式。

**竖切。** 目的：尽早在真实路径上取得计数，暴露不能渐进完成的主张。做法：每个里程碑是可运行、可验收的系统状态；第一个里程碑消除最高的风险，在一个真实切片上端到端跑通；先竖切再扩人口，不接受先横向建完一层的计划。

**步的大小。** 目的：工作者的上下文和一次会话的可靠长度有限，一步太大会在中途丢失工作或退化。做法：每步以一次工作会话能完成为限（项目画像另有说明时按画像），写明可二元判定的完成条件；每步结束有检查点提交；一个里程碑由若干步组成，步在验收记录「下一步要达成的结果」中列出。一步的预期返工成本低于一次验收的固定成本（建干净环境与运行测试道的时间）时，与相邻的步合并，不单独验收；拆步的理由是一步失败时的返工代价，不是便于逐项核对。

**同类一次处理。** 目的：一个根因只花一圈。做法：问题写明根因与检查范围，范围内全部同类由判定器列出并一次处理；同类按被违反的规则认定，不按写法或位置。

**单一陈述与可执行参考。** 目的：一个事实写在两处就会分歧；文字写的精确规则会成为下一轮的攻击对象。做法：设计只陈述当前结论，每个决定、事实或规则只在一处；过程写入 `retro.md`，实验输出放 `evidence/`；精确行为（分类、取值表、逐条规则）交给 `reference/` 下的可执行参考作为唯一权威。

**设计范围与转换为风险。** 目的：立项既不因范围扩大而无法通过，也不搁置解决不了的问题。做法：范围以 Task 的编号要求和明文约束为界；新对象只在缺少它会使某条要求的验收条件不能达成时纳入；范围外发现记入账本（`out-of-scope`）并按概念 8 登记；分析解决不了的阻塞问题转为写明里程碑、分支与触发条件的风险后闭合，属于立项期义务的不得转换。

**进度量。** 目的：让当前里程碑剩余的工作可见；它不是目标，涨落不触发动作。做法：选随剩余工作变化的量，判定器建成后以首次计数换量；量反映不了的完成条件在里程碑下逐条列出、验收逐圈核对；它们占剩余工作的主要部分，或量已到终点仍有工作时，换量。不以重算口径制造进度。

**估算。** 目的：给判断进展一个参照。做法：以一圈实际处理的成员数与测得的单位成本估算，写明假设与下一次核对点；单位成本优先取项目画像或本项目上一个任务终止总结中的实测值（每步工作者墙钟、每圈验收墙钟、复评频率），没有实测值时写明是假设；估算被实测推翻时由独立评审修正方法或计划，不以旧估算为理由删减要求。复评时读设计中历次的 `C` 与里程碑预计结束圈、验收记录中缺陷卡片的「机制·模块」、进度量换量的次数：预计结束圈反复后移而剩余圈数不减少、同一机制累计多张缺陷卡片、同一里程碑内多次换量，都说明完成条件与推进方式需要重新审视。这些是供判断的信息，不是触发动作的条件。

**可核对的预期。** 目的：检验上一次判断是否可靠。做法：作出继续判断的角色写一到三条可二元判定的预期与预计投入，下一个独立角色先逐条判命中、未命中或无法判断；读历次核对时，把推进剩余工作的预期与门禁类预期分开看；用时低于预计而主要预期未命中，不算投入预计准确。

**交给验收前先自查。** 目的：自己能发现的缺陷不留给验收，否则晚一圈才被发现，还多一次完整核验。做法：每次交给验收前（不只是标 `待审` 时），用不由自己挑选的输入检验本轮成果，例如从契约的人口权威派生、不在本轮改动目录内的变体，或以往卡片中的缺陷形态；应失败时失败，还原后通过；发现的缺陷本轮修复。

**每一步交出一个能被判断的成果。** 目的：验收和复评只能判断已经做出来的东西。做法：完成「下一步要达成的结果」再结束；提前结束时写明具体阻塞及其证据；用时低于预计、写给验收者的复评条件都不是结束的理由。卡住时先向主 agent 提问，不自行猜测或停下。

**验收的范围。** 目的：完整核验是每圈最大的固定成本，重复运行不增加信息。做法：验收者复验受本圈改动影响的验收命令与判定器，以及可能受影响的已完成里程碑，其余按风险抽查；本步没有改动可执行代码（只改文档、登记、清单）时，不建干净环境、不运行测试道，只核对受影响的契约与记录；工作者标 `待审` 时执行该里程碑的全部验收命令与契约；同一圈完整核验只运行一次，失败后修复再跑的是下一圈的工作。工作者在检查点也只运行受影响的道，完整命令集只在准备标 `待审` 时运行一次。

**复现与结构性修改。** 目的：同一机制反复出现说明原因在结构上，逐个修实例下一圈还会出现。做法：本圈卡片与当前里程碑既有卡片的「机制·模块」相同时，验收者对其全部卡片做逃逸证明与同类普查，判断原因是否在结构上（同一事实有多个副本、写者或推导位置；缺少权威来源、类型化载体或统一的参考函数），写入卡片。在结构上的，下一步做出使该机制不能再发生的修改，作为当前里程碑的完成条件。标准：事实只剩一个写者和一个推导位置；结构性质由判定器机检，只识别已列出形式的检查不算；用一个从人口权威派生、不在工作者目录内的变体核验，以第二条路径加回时变红。用未列出的写法核验，是为了证明修改在结构上而不是一份名单，不是要求判定器拒绝任何可以构造的写法：在开放的文本人口上总能构造出新的写法，以此为完成条件没有终点。验收者新构造的写法没有掩盖当前树中的任何成员时，记录该写法并交独立评审处置，不作为不接受的理由。

#### 复评与停止

目的：进展停滞时由独立角色回到用户目标，判断推进方式出了什么问题、怎样继续最有价值。

**何时复评。** 进展明显低于预期、上一圈预期未兑现且原因不在下一步可修复的局部、反复返工、方案被证伪、进度量失真或已到终点仍有范围内义务、同类失败反复出现、估算不再可信、主 agent 想改变冻结项或判停止时，起独立评审。仍有未完成项、局部计数改善或没有新缺陷本身不足以支持继续。

**怎样复评。** 依据整个任务的实际执行、成果、失败和投入回答两个问题：**当前的完成条件是否仍能以有界的工作达成？按它继续推进，是否仍是达成任务目标的合理投入？** 两个问题都成立时才写下一步。理由：对开放人口上的判定器，更窄的下一步永远存在，它的存在不是继续的依据；要看的是同一机制累计的缺陷卡片与圈数、完成条件被改写的次数、当前树中是否仍有成员被判定器的缺口掩盖。先读历次预期的核对结果。重新考虑方案、工作组织、验收方法、附加要求、进度量和估算；历史方案、结论与继承义务都是证据，不预设仍然正确，判断不限于本次差异或当前里程碑。上一次复评写下的处置方式与预先登记只约束主 agent 的派发，不限定本次复评的提问范围：本次从任务目标重新提问。分清已实际执行与仅被派发的动作：关键动作未执行时先诊断执行障碍。多次再入既不是自动停止也不是自动续跑的理由。

**继续时。** 说明当前方法为何仍有效或应修正什么，写明具体下一步、依据、可二元判定的预期（一到三条）与预计投入。完成条件不能以有界的工作达成时，在固定约束 1 允许的范围内改写它：替换证明方法，或把尚未构造的写法这类开放残余按概念 8 登记为独立事项交项目跟踪；只收紧判定器规则而保留无界条件的下一步，不算修正。上一次的预期没有兑现时，先说明原因及这次依据有何不同。独立评审可直接修正计量、估算和计划，实质技术再设计交主 agent（再设计），只修改受新证据影响的部分。

**替换证明方法与附加要求。** 独立评审可撤销不必要的附加要求、替换失效的证明方式、调整里程碑归属，按它保障的结果与质量判断必要性。替换后仍须覆盖原对象、满足原残余容忍，新方法先证明能拒绝要拒绝的失败；取舍写入设计并保留旧结果及理由。原因未明、当前未再现的历史失败，可依据已有调查结束调查、不再阻塞，保留失败事实与未知原因，不写成已修复。

**停止与记录。** 找不到有依据且值得执行的下一步时停止尝试，保存成果、失败方法、剩余工作和恢复所需条件；只有目标层面的证据才判不可实现（概念 7）；超过 `C` 不是停止的理由。

### 设计文档要求

设计文档是立项的产物，也是独立评审与各角色的共同依据；七部分各只陈述当前结论，保持一次能读完的篇幅。

1. **背景与基线**：与任务有关的事实及其证据；任务开始时的 Git revision、工作树状态与相关的已有测试结果。
2. **目标与完成定义**：逐项对应 Task 的核心目标与编号要求并写明怎样确立；经取舍的要求写取舍后的口径、理由与证据位置。完成定义：全部核心目标的契约通过，全部风险退休，全部里程碑 `已完成`。
3. **决定登记**：只保留一个方案，编号 `D-01..D-n`，每条写结论、理由、证据位置、被否的替代方案和若它错了的返工后果；主 agent 回答工作者问题产生的决定同样登记。被驳回过的异议记一行结论，再次提出须有新证据。
4. **风险清单**：编号 `R-01..R-n`，每条写不确定的量、依赖它的决定和消除方式；属于立项期义务的须在立项期退休。
5. **验收契约**：每条核心目标一份。字段：人口的权威来源；信任基；未知即失败；残余容忍（从 Task 抄录）；资格化方式；一次真实切片上的运行：通过、失败、未知的计数及清单位置，单位成本，实际处理的成员数。单位成本由实际处理的样本测得（不少于 5 个取中位，人口不足时全查）。A 类契约是既有测试、旅程与门禁的命令清单及预期结果。C 类契约写固定人口、抽样策略、吞吐估算与裁定记录位置。
6. **圈计划**：里程碑 `M-01..M-N` 按依赖顺序编号，每个写可观察的结果、覆盖的 Task 要求、前置里程碑、验收命令、退休的风险、进度量、估算圈数及依据、量反映不了的完成条件，以及初始的步划分（按「步的大小」）；第一个里程碑是竖切片并退休最高风险。
7. **估算与硬预算**：`C` 按「估算」给出；用户明确给定的费用、时间或圈数限额单独列明来源和已用量，不随估算上调。

### 评审条件

目的：用设计产物的状态定义「可以开始实现」，不用评审是否还有意见定义。独立评审只审决定、风险、契约、编号要求的确立方式与圈计划，不审实现细节。**通过**的四个条件，全部满足即通过：

1. 设计中没有未反驳的阻塞问题（概念 6）。
2. 每条核心目标有验收契约，字段齐全，残余容忍与 Task「价值判断」一致；涉及全体对象且违反会阻塞的编号要求写明确立方式。
3. 每份契约在真实切片上运行过一次，有计数与测得的单位成本；未验证的部分列为风险。圈数估算使用这些数字并标明假设，硬预算与估算分开。
4. 风险清单中每条风险有消除方式，按返工检验属于立项期义务的已退休；第一个里程碑是竖切片。

---

## 任务：Axiom v2 物理层集合级 SQL 下推、定点数/约束/索引 DDL、层级闭包与合规执行器

### 背景

`fluxionlab/axiom` 已在 `Q-01`（`axiom-v2-open-compiler-spine`）中于 `src/core/` 与 `src/runtime/` 完成 Open Schema 模块化外部绑定（`SchemaModule`、`ComputationBinding`、`PolicyBinding`）、全部 v2 纯无环声明/标注 AST（`Decimal`、`CheckConstraint`、`IndexSpec`、`HierarchyMatch`、`ExternalBlobRef`、`FieldSensitivity`、`EventPersistence`、`ReadConsistency` 等）、`CompiledSchemaPlan` 六大 `反向推导` 静态编译 Pass 以及运行期 `Auto` 只读 `Get` 零写库分流、多列 `ComputationTarget::Properties`、四维 $O(1)$ 事件路由与两阶段无递归同事务扩展钩子。

然而，在 `src/driver/`、`src/storage/` 与 `src/runtime/` 的底层执行平面仍存在以下架构与性能短板（详见 `docs/architecture/interaqt-mesh-practice-review.md` 问题三、`docs/architecture/axiom-v2-architectural-decisions.md` 方向一 §1.1.5–6 与方向四、`docs/architecture/compiler-backward-inference-and-annotations.md` Pass 3–6 与第 3 节）：

1. **驱动层缺口（`src/driver/`）**：`SqlValue` 尚未支持一等公民 `Decimal(@core.DecimalValue)`（`src/driver/moon.pkg` 尚未引入纯无 FFI 的 `fluxionlab/axiom/core`）；`DriverError` 尚未精确分类 `CheckViolation`（PostgreSQL `23514` / SQLite `SQLITE_CONSTRAINT_CHECK`）；`DriverCapability` 缺少 `supports_for_update_skip_locked`、`supports_for_share`、`supports_advisory_locks` 及高精度定点数能力边界声明；缺少绑定独立物理连接生命周期的会话级 Advisory Lock 句柄接口（供 `Q-05` 迁移引擎直接调用）。
2. **存储映射、约束与索引 DDL 缺口（`src/storage/`）**：`table_map.mbt` 当前将 `Decimal` 映射为临时 `ColumnLogicalKind::Custom("decimal(p,s)")`；标识符超过 PostgreSQL 63 字节上限时 `validate_identifier_length` 直接抛错且 `bounded_index_name` 退化为纯哈希名，而非可读前缀截断 + 确定性短哈希后缀；`CheckConstraint`（`axiom_chk_*`）、显式 + Pass 5 自动合成的二级索引 `IndexSpec`（`idx_*`，含 B-Tree / Unique / Partial `WHERE` / PostgreSQL `GIN` 与 `HNSW`）以及 `KeyedProjectionSpec.key_properties` 自动物理唯一索引尚未接入 `EntityMapping` / `DBSetup` / `ManagedConstraints`，且缺少供 `Q-05` 复用的公开命名与 DDL 编译导出函数。
3. **N+1、写前全读、内存分页/淘汰与层级查询悬崖（`src/storage/` + `src/runtime/retention.mbt`）**：
   - `ERStorage::update_in_tx_with_ledger` 无视 Pass 3 `live_old_columns`，每次更新均无条件先 `SELECT *` 并逐行 `UPDATE`；
   - `ERStorage` 尚未公开暴露供 `Q-03` 在 `ReadCommitted` 下并发安全调用的 `FOR UPDATE` / `FOR SHARE` 锁定读、多列条件 CAS 更新、自然键原子 Upsert 及参数化 SQL 原子差值更新（`SET col = col + $delta`，含 `Decimal`）；
   - `FilteredEntity` 在写入路径对仅依赖本表列的谓词尚未做到单遍内存求值（仍做写前写后双倍 SQL 往返）；
   - `HierarchyMatch` 尚未编译为 SQLite / PostgreSQL 原生参数化 `WITH RECURSIVE` CTE（带最大深度与防环保护），`AdmissionSnapshot` 也不支持层级子树 `FOR UPDATE` 锁定；
   - `Controller::delete_beyond_cap`（`src/runtime/retention.mbt`）当前无条件 `find_in_tx` 拉取全表进内存分组排序后删除；`_Interaction_` 缺少 `result_ids_json` 审计列与 `TransactionalAudit.retention_ttl_ms` 独立过期清理；需要全面核实并确保 `QueryExecutor` 在大数据集（>2,000 行）带 `x:n` 关联过滤的分页（含 `limit = 1000, offset = 500`）全程 SQL 下推无全表拉内存切片路径，并补齐 `count`、`aggregate`、`find_page`（Offset / Keyset 游标 + `COUNT(*) OVER()`）与自定义/向量距离排序表达式（`OrderByExpr::Distance`）。
4. **合规、读写分流、遥测与大载荷边界缺口（`src/storage/` + `src/runtime/`）**：`_DispatchIdempotency_` 主键直接索引原始 `idempotency_key` 会在 PostgreSQL 上被 >2.7KB / >8KB 长键撑爆；`ControllerConfig` 缺少可选 `read_replica_driver` 与可插拔 `TelemetrySink`；`@storageMode(ExternalBlobRef)` 尚未对接 `ExternalBlobStore` 实现列与 `_Interaction_` 载荷超阈值自动卸载；`@sensitivity(Secret)` 尚未覆盖 `DispatchResult.mutations`、幂等缓存与错误上下文全链路脱敏；尚未实现事务内联动 `ERStorage` + `Scheduler::propagate` + 内部表清理 + `PiiErasureHook` 的 `Controller::erase_subject`。

待核验的当前仓库基线事实（立项阶段实测固化）：
- `bash scripts/ci.sh` 在当前 `main` 基线通过（`native`、`js`、`wasm-gc` 零警告全绿，含真实 PostgreSQL `127.0.0.1:55439`）。
- 现有 `src/storage/` 三大存储模糊测试（`match_semantics_fuzz_test.mbt`、`write_path_structural_fuzz_test.mbt`、`driver_differential_fuzz_test.mbt`）与 `src/migration/` 目录自省/安装验收测试（`catalog.mbt`、`setup_acceptance.mbt`、`fault_injector.mbt`）均在 `ci.sh` 中运行。

### 核心目标

1. **核心目标 1（驱动精度、约束/索引 DDL 与可读物理层闭环）**：在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）双数据库、`native` 与 `js` 双后端上落地一等公民高精度定点数 `Decimal(precision, scale)`（PG `NUMERIC(p,s)`，SQLite `1 <= p <= 18` 按 $10^s$ 缩放为 64 位定点 `INTEGER`，`p > 18` 显式能力报错）、`CheckConstraint`（`axiom_chk_*` 双层校验与 `CheckViolation` 分类）、可读物理表/列/索引命名（仅超 63 字节时可读前缀截断 + 短哈希）、显式与 Pass 5 自动推导二级索引 DDL（含 B-Tree / Unique / Partial `WHERE` / `KeyedProjection` 自动唯一索引及 PG `GIN` / `HNSW`）、以及绑定独立物理连接生命周期的会话级 Advisory Lock 句柄。
   - **可判定验收**：双数据库系统目录自省确认物理表/列名可读、显式与 Pass 5 推导索引及 `axiom_chk_*` 约束真实建出；`Decimal(18, 6)` 连续千次加减乘除及 SQL `SUM / MIN / MAX / ORDER BY / CHECK (a + b <= c)`（涵盖负数与跨位数 `"9.500000"` vs `"10.000000"`）在双库逐位精确一致；`CheckConstraint` 违例精确返回类型化违例错误并回滚事务；PostgreSQL Advisory Lock 连接断开/释放即自动解锁；`src/driver/` 与 `src/storage/` 导出契约经 `.mbti` 检查冻结无漂移。
2. **核心目标 2（集合级 SQL 下推、层级闭包与并发安全存储原语）**：彻底消除写前全读（`UpdateExecutor` 消费 Pass 3 `live_old_columns` 下推盲集合 `UPDATE` 或最小列投影）、本表 `FilteredEntity` 写入双倍 SQL 往返、拉全表内存分页切片与内存 `Retention::Cap` 淘汰，落地原生 `WITH RECURSIVE` 层级闭包与子树行锁、丰富查询平面（`count`、`aggregate`、`find_page`、向量距离排序）以及面向 `Q-03` 的四项并发安全 `ERStorage` 原语（`FOR UPDATE`/`FOR SHARE` 锁定读、原子多列条件 CAS、自然键原子 Upsert、参数化 SQL 原子差值更新）。
   - **可判定验收**：通过可观测 SQL 拦截/计数判定器与双数据库（SQLite + 真实 PostgreSQL）测试证明：① 盲更新 0 次写前 `SELECT`；② 本表 `FilteredEntity` 写入 0 次额外成员快照 SQL；③ >2,000 行带 `x:n` 关联过滤的 `limit = 1000, offset = 500` 分页及 `find_page` 全程 SQL 执行无全表扫描切片；④ 带/不带下游 `Count` 订阅的 `Retention::Cap` 均走 SQL `ROW_NUMBER()` 窗口下推（无全表拉内存）且下游计数精确一致；⑤ 深层树 `HierarchyMatch` 与并发子树 `FOR UPDATE` 锁、`count`/`aggregate`/`OrderByExpr::Distance` 及四项 `Q-03` 存储原语在双库与三大扩展模糊测试（含坏真值敏感性自检）上零失败通过。
3. **核心目标 3（读写副本/遥测分流、大载荷卸载与 `@secret`/`@pii` 全链路合规执行）**：落地定长 SHA-256 哈希幂等键（免疫 >8KB 长键）、`read_replica_driver` 只读副本分流、`TelemetrySink` 遥测流、`_Interaction_` 审计 `result_ids_json` + `TransactionalAudit.retention_ttl_ms` 清理、`ExternalBlobStore` 列与载荷自动卸载、`@secret` 跨 `DispatchResult`（`data` 与 `mutations`）/幂等缓存/错误上下文零泄露脱敏，以及事务内联动 `Scheduler::propagate` 与 `PiiErasureHook` 的 `Controller::erase_subject`。
   - **可判定验收**：在 SQLite 与真实 PostgreSQL 双库、双后端上验证 >8KB 幂等键成功 claim/replay、只读副本 SQL 拦截确认分流命中、`TelemetrySink` 精确收件、超阈值列与载荷自动卸载至 `ExternalBlobStore` 并回写引用描述符、`TransactionalAudit` 命中 ID 落库与独立 TTL 清理、`@secret` 在全部对外载体上泄露计数严格为 `0`、`erase_subject`（`Erase`/`Delete` 与 `Pseudonymize`）同事务刷新下游派生值并擦除 `_Interaction_`/`_DispatchIdempotency_` 且触发 `PiiErasureHook`；全仓 `bash scripts/ci.sh` 一次性全绿且核心公共 `.mbti` 稳定冻结。

### 编号要求

- **REQ-01（驱动层 `Decimal`、`CheckViolation`、能力扩展与会话级 Advisory Lock，承重：核心目标 1）**：
  - 允许 `src/driver/moon.pkg` 引入纯无 FFI 的 `fluxionlab/axiom/core`，在 `SqlValue` 新增 `Decimal(@core.DecimalValue)`：PostgreSQL 物理映射为 `NUMERIC(p, s)` 精确文本/参数编解码；SQLite 对 `1 <= p <= 18` 统一物理映射为按 $10^s$ 缩放的 64 位定点 `INTEGER`（严禁存为 `TEXT` 导致排序/算术退化），对 `p > 18` 通过 `DriverCapability` 显式界定并返回类型化能力错误。
  - 在 `DriverError` 新增精确分类的 `CheckViolation`（PostgreSQL SQLSTATE `23514`，SQLite `SQLITE_CONSTRAINT_CHECK` 扩展码 `275` / 消息分类）。
  - 扩展 `DriverCapability`（`supports_for_update_skip_locked`、`supports_for_share`、`supports_advisory_locks` 及 SQLite 定点数最大精度边界），在 `DatabaseDriver`（带默认实现与 `FaultInjectingDriver` 转发）、`PostgresDriver`（`native` + `js`）提供绑定独立物理连接生命周期的会话级 Advisory Lock 句柄接口（`pg_try_advisory_lock` / `pg_advisory_unlock`，连接关闭/释放即自动解锁），在 `SqliteDriver` 提供进程/表租约等价适配。
- **REQ-02（可读物理命名、`CheckConstraint`、显式与 Pass 5 二级索引 DDL 及 `Q-05` 公开辅助，承重：核心目标 1）**：
  - 升级 `EntityToTableMap` 与物理表/列/索引命名规则：废除无差别哈希混淆，保留语义可读的表名与合表外键/关系属性列名，仅当 UTF-8 字节数超过 PostgreSQL 63 字节上限时执行可读前缀截断 + 确定性短哈希后缀；`ColumnLogicalKind` 升级支持一等 `Decimal(precision~, scale~)`；自动为 `KeyedProjectionSpec.key_properties` 注册物理唯一索引。
  - 在 `DBSetup` 与 `ManagedConstraints` 中编译落库 `CheckConstraint`（独立 `axiom_chk_*` 命名、`CHECK (...)` SQL DDL + 写入路径前置校验 + 精确映射 `StorageError::CheckConstraintViolation`）以及显式声明 + `CompiledSchemaPlan` Pass 5 自动合成的 `IndexSpec` 二级索引（独立存储在 `EntityMapping.indexes` / `managed_indexes()`，支持 B-Tree、Unique、Partial `WHERE`，PostgreSQL 额外支持 `GIN` 与 `HNSW` 索引 DDL，SQLite 对专有索引方法按 `DriverCapability` 提供清晰等价回退或类型化能力错误）。
  - 公开导出 `IndexSpec` 与 `CheckConstraint` 的物理命名及 DDL 编译函数供 `Q-05` `src/migration/` 直接复用。
- **REQ-03（`oldRecord` 活跃度集合级 `UPDATE`、批量水合、单遍行内视图与 `Q-03` 并发原语，承重：核心目标 2）**：
  - `UpdateExecutor` 消费 Pass 3 `live_old_columns` 与 `requires_full_old_record_snapshot`：当待改列与活跃旧值列无交集且无 `Update` 外部快照订阅、无跨表/内联 FK/歧义视图依赖时，直接下推单条集合级 `UPDATE ... SET ... WHERE ...`（0 次写前 `SELECT`）；需要旧值时也仅投影最小活跃列集。
  - 核实并固化 `n:n` 与自对称关系批量 `IN (...)` 参数化水合（零 N+1）；对谓词仅依赖本表列的 `FilteredEntity` 在写入行数据上直接单遍内存求值进出状态，省去写前写后双倍 SQL 快照往返。
  - 在 `ERStorage` 上公开暴露供 `Q-03` 并发安全调用的四项原语：① 支持 `FOR UPDATE` / `FOR SHARE` 的单行与集合锁定读；② 原子多列条件 CAS 更新（`WHERE <state_col> = $expected` 及可选版本/围栏列比对，精准区分未命中原因）；③ 自然键原子 Upsert 辅助；④ 参数化 `Int` / `Float` / `Decimal` SQL 原子差值更新（`SET col = col + $delta`，SQLite 定点整数按列 `scale` 精确缩放）。
- **REQ-04（原生 `WITH RECURSIVE` 层级闭包、SQL 下推分页与 SQL 窗口 `Retention::Cap`，承重：核心目标 2）**：
  - 在 `MatchExp` 与 `SQLBuilder` 中将 `HierarchyMatch` 编译为 SQLite 与 PostgreSQL 参数化 `WITH RECURSIVE` CTE（支持 `Descendants` / `Ancestors`、`include_self`、`max_depth` 与防环保护），并在 `AdmissionSnapshot` 中支持对层级子树记录执行 `FOR UPDATE` 行锁。
  - 核实并固化 `QueryExecutor` 对含 `x:n` 关联路径过滤的分页查询统一编译为 SQL `EXISTS` 半连接 + 数据库端 `LIMIT / OFFSET`（彻底无任何 `limit > 500` 剥离分页拉全表内存切片路径）。
  - 重构 `EntityRetention::Cap`（协同 `src/storage/` 与 `src/runtime/retention.mbt`）：当实体无下游 `Delete` 计算/钩子订阅时直接下推单条 SQL 窗口 `DELETE`；存在下游订阅时下推 SQL `ROW_NUMBER() OVER (PARTITION BY ... ORDER BY ...)` 窗口查询**仅取出 `rn > $cap` 的待删主键 ID 集**（零全表拉内存排序），经 `delete_in_tx` + `Scheduler::propagate` 准确更新下游聚合；同时为 `_Interaction_` 扩展 `result_ids_json` 审计列并在 `maintain_entity_retention` 中支持 `TransactionalAudit.retention_ttl_ms` 独立过期清理。
- **REQ-05（丰富查询平面：聚合、游标分页与向量距离排序，承重：核心目标 2）**：
  - 在 `ERStorage` 与 `Controller`（及只读查询上下文）补齐一等查询接口：`count`、`aggregate`（支持 `GROUP BY` 与 `COUNT / SUM / MIN / MAX / AVG`，含 `Decimal` 精确缩放/反缩放）、`find_page`（支持 Offset 或 Keyset 游标分页及可选 `COUNT(*) OVER()` 总条数）以及参数化自定义排序/向量距离表达式（如 `OrderByExpr::Distance` 支持 PostgreSQL `<=>` / `<->` / `<#>`，SQLite 显式能力边界报错）。
- **REQ-06（读写副本路由、`TelemetrySink`、SHA-256 幂等键、`ExternalBlobStore`、`@secret` 零泄露与 `@pii` 擦除，承重：核心目标 3）**：
  - `ControllerConfig` / `Controller` 支持可选 `read_replica_driver : &@driver.DatabaseDriver?`（对 `ReadOnlyQuery` + `ReadConsistency::Replica` 自动分流）与可插拔 `TelemetrySink`（处理 `EventPersistence::TelemetryStream`）。
  - `_DispatchIdempotency_` 索引键升级为定长 SHA-256 哈希摘要键（`key_hash`），免疫 >8KB 业务幂等键在 PostgreSQL B-Tree 上的页大小限制；支持 `TransactionalAudit(capture_result_ids=true)` 命中记录 ID 写入 `_Interaction_.result_ids_json`。
  - 定义可插拔 `ExternalBlobStore` Trait（内置零外部依赖的内存/本地内容寻址存储宿），对 `@storageMode(ExternalBlobRef)` 的 `Property` 列与 `_Interaction_` 载荷超 `max_inline_bytes` 时自动卸载并持久化 URI + SHA-256 + 字节数引用描述符。
  - 在 `DispatchResult`（`data` 与 `mutations`）、幂等缓存 JSON 与错误上下文中对 `@sensitivity(Secret)` 字段强制底层剥离。
  - 实现 `Controller::erase_subject(subject_kind, subject_id, mode)`：在同一事务内对基础事实表通过 `ERStorage` 受控删除或假名化，经 `Scheduler::propagate` 自动级联刷新下游派生数据，彻底擦除 `_Interaction_`、`_DispatchIdempotency_` 并回调全部已注册 `PiiErasureHook`。
- **REQ-07（全仓跨包模式匹配同步、迁移过渡兼容、扩展模糊测试与公共 `.mbti` 冻结，承重：核心目标 1、2、3）**：
  - 同步更新 `src/computations/`、`src/async_computations/`、`src/migration/`（含 `FaultInjectingDriver` 默认转发与 `catalog.mbt` / `setup_acceptance.mbt` 对新增 `axiom_chk_*` 及 `idx_*` 二级索引的过渡兼容）、`src/activity/` 与根包 `src/` 中对 `SqlValue::Decimal`、`DriverError::CheckViolation`、`ColumnLogicalKind::Decimal` 及新增公共类型的穷尽模式匹配与门面重导出。
  - 扩展三大存储模糊测试（`match_semantics_fuzz_test.mbt`、`write_path_structural_fuzz_test.mbt`、`driver_differential_fuzz_test.mbt`）覆盖 `Decimal`、`CheckConstraint`、`HierarchyMatch`、SQL 下推分页/集合更新与双库一致性，所有新建/扩展预言机必须先通过坏真值敏感性自检。
  - 结束前确认 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/` 全部公共 `.mbti` 稳定冻结，全仓 `bash scripts/ci.sh` 一次性全绿（`native`、`js`、`wasm-gc` 零警告、零 `.mbti` 漂移/分叉）。

### 准入分类

- **核心目标 1**：**无现成外部全称判定器**（涉及全量 `Decimal(p,s)` 跨双库算术/排序/CHECK 精度、全部物理命名与索引/约束 DDL 目录一致性、以及全部驱动实现的 `CheckViolation`/Advisory Lock 契约）→ **B 类（判定器优先）**。
- **核心目标 2**：**无现成外部全称判定器**（涉及全部盲更新 0 写前 SELECT、全部本表 `FilteredEntity` 0 额外 SQL、>2,000 行 SQL 下推分页与窗口 `Retention::Cap` 零全表拉内存、层级递归 CTE 与扩展存储模糊预言机）→ **B 类（判定器优先）**。
- **核心目标 3**：**无现成外部全称判定器**（涉及全部对外通道 `@secret` 零泄露、>8KB 幂等键、副本/遥测分流、大载荷卸载与 `@pii` 跨表/下游级联擦除）→ **B 类（判定器优先）**。
- **阻塞性全称编号要求（REQ-01..REQ-07）**：均需在既有 `bash scripts/ci.sh` 基础上先构建/扩展可执行判定器（SQL 拦截计数断言、双库系统目录自省、双库差分与扩展存储模糊预言机、`@secret`/`@pii` 泄露与擦除审计套件、全仓穷尽模式匹配与 `.mbti` 零分叉检查），并对新建/扩展预言机执行坏真值敏感性自检。
- **任务最终准入分类**：**B 类（判定器优先）**。第一个里程碑必须既是核心竖切（驱动 `Decimal` + `CheckViolation` + Advisory Lock + 存储 `CheckConstraint`/索引/可读命名），也让双库（SQLite + 真实 PostgreSQL）目录自省与精度/约束判定器在该切片上端到端跑通并给出计数。

### 价值判断

遵循队列文档 `docs/axiom-v2-architecture/axiom-v2-architecture.md`「各项共同约定」第 1–5 条，全部价值判断在任务生成时固化：

1. **残余容忍**：
   - 核心语义与性能安全不变量残余缺陷容忍度为 **0**：包括定点 `Decimal` 跨 SQLite/PostgreSQL 算术/排序/`CHECK` 零精度损失、`CheckConstraint` / `UniqueConstraint` vs `Entity.identity` 严格二分、SQL 集合下推真实性（盲更新 0 写前 `SELECT`、分页与 `Retention::Cap` 零全表拉内存）、`@secret` 全通道零泄露、`@pii` 跨事实表/派生表/内部表彻底擦除、以及双数据库（SQLite + 真实 PostgreSQL）与双后端（`native` + `js`）差分一致性。
   - `moon check --deny-warn` 编译警告容忍度为 **0**；`moon info` `.mbti` native/js 分叉容忍度为 **0**。
2. **抽样策略与坏真值自检**：
   - 三大存储模糊测试（`match_semantics_fuzz_test.mbt`、`write_path_structural_fuzz_test.mbt`、`driver_differential_fuzz_test.mbt`）及新建下推/精度差分测试均采用确定性 `mulberry32` PRNG；常驻 CI 套件默认运行 **`40` 个固定种子（`seed = 1..40`）**，每种子 `30..60` 步随机合法操作并与独立参考预言机或另一数据库方言逐字段对账；开发与验收阶段以扩展种子池（**`>= 150` 个种子**）额外验证零失败。
   - 所有新建或扩展的预言机与 SQL 计数判定器必须先通过**坏真值敏感性自检**（注入典型错误逻辑如退化为全表扫描、错误缩放或漏脱敏时判定器立即变红）。
3. **付费与外部资源上限**：
   - **0 付费外部调用**。全部测试在本机内存/临时文件 SQLite 与本机 Docker 隔离容器 `axiom-pg-test`（`127.0.0.1:55439`）上离线完成。
4. **范围判定**：
   - 本任务在 `main` 上执行，主改动范围为 `src/driver/`、`src/storage/`、`src/runtime/`，并允许且必须同步适配 `src/computations/`、`src/async_computations/`、`src/migration/`、`src/activity/` 与根包 `src/` 中的穷尽模式匹配、`FaultInjectingDriver` 转发、迁移目录/验收对 `axiom_chk_*` 与 `idx_*` 的过渡兼容及门面重导出。
   - 下游 `Q-03` 新 IVM 计算算子实现、`Q-04` `_Outbox_`/`_ScheduledTrigger_`/`ExternalProcess` 运行时、`Q-05` 完整 v2 在线迁移引擎重写及 `Q-06` `src/activity/` 退役均不在本任务范围内；若发现范围外缺陷，按概念 8 登记在验收记录并归属对应后续队列项。
   - 保持全仓既有测试套件向后兼容全绿。
5. **降级分支**：
   - 不接受阉割核心语义、回退为内存全表扫描/循环查询、将 SQLite `Decimal(1..18, s)` 退化为 `TEXT` 字典序存储或跳过真实 PostgreSQL 验证作为降级交付。
   - 对特定数据库方言固有能力差异（如 PostgreSQL 专有 `GIN` / `HNSW` 索引方法、`<=>` 向量距离算子、`FOR UPDATE` / `FOR SHARE` / `SKIP LOCKED` 行锁、`p > 18` 高精度 `Decimal` 或会话级 `pg_try_advisory_lock`），必须通过 `DriverCapability` 显式建模，在 SQLite 上提供语义明确的等价回退（如 Advisory Lock 的进程/表租约适配、无行锁提示的串行单写连接）或类型化 `DriverError::Unsupported` / `StorageError::Unsupported` 能力错误。

任务特定说明：

1. **队列接力条款（终态必执行，原文）**：
   本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。

2. **执行环境与子 agent 派发机制**：
   - 工作目录：`/Users/camus/Work/fluxionlab/axiom`（本任务在 `main` 分支执行）。
   - 子 agent 启动：主 agent 通过 Antigravity 原生 `invoke_subagent`（`TypeName="self"`, `Model="inherit"`）派发独立评审、工作者与验收者，并可通过 `send_message` 与同一步工作者双工答疑或在验收 `不接受` 时续用同一步工作者（最多两次）。
   - 执行环境不按单次子 agent 会话上报精确 token/费用时，运行记录「本轮用量」记「无」，同时准确记录活动墙钟。

3. **工具链路径与隔离 PostgreSQL 安全红线**：
   - 所有 shell 命令前置：
     `export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"`
   - 权威全量验证门禁：`bash scripts/ci.sh`（自动运行 `ensure-deps.sh`、`moon fmt --check`、`moon info` 零漂移/零分叉、`moon check --deny-warn` `native`/`js`/`wasm-gc`、`moon test` 全量 `wasm-gc`/`native`/`js`）。
   - PostgreSQL 测试**仅允许**连接 `127.0.0.1:55439`（`axiom-pg-test`，`AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`）并通过 `@driver.with_isolated_pg_db` 创建和清理 `axiom_test_<wt_hash>_<seq>` 独立测试库；**严禁**连接或操作宿主机 `127.0.0.1:5432` 或任何 `iris-wt-*` 容器。
   - `/Users/camus/Work/interqat/interaqt`、`/Users/camus/Work/medeo/mesh-wt/main` 与兄弟仓库 `/Users/camus/Work/fluxionlab/*` 严格只读。

4. **干净克隆验收环境**：
   - 验收者在最后一个检查点提交的临时干净克隆（`git clone --shared` 或 `git worktree add --detach` 至系统临时目录并软链/执行 `bash scripts/ensure-deps.sh`，核验结束后立即清理临时克隆/worktree，不污染主工作树）上运行验收命令与全量 `bash scripts/ci.sh`。
   - 核验扩展种子池（`>= 150` 种子）可通过临时测试环境变量（如 `AXIOM_FUZZ_SEEDS=150`）驱动常驻测试套件执行，避免修改产品或提交临时改动。

5. **跨包兼容与接口冻结**：
   - 本任务在 `main` 串行执行，允许同步更新所有下游子包因 `SqlValue::Decimal`、`DriverError::CheckViolation`、`ColumnLogicalKind::Decimal`、`DatabaseDriver` / `ERStorage` / `Controller` 新增接口而受影响的穷尽匹配与 `migration` 过渡兼容代码。
   - 结束前确保 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/` 全部 `pkg.generated.mbti` 稳定冻结并随最终代码提交推送 `origin main`。

## 模型放置

| 角色 | 模型 | 强度 | 来源与理由 |
|---|---|---|---|
| 主 agent | Gemini 4 Neon | High | 用户指定（队列文档与派发提示明确指定） |
| 独立评审 | Gemini 4 Neon | High | 用户指定（经 Antigravity 原生 `invoke_subagent` `TypeName="self"` `Model="inherit"` 派发） |
| 工作者 | Gemini 4 Neon | High | 用户指定（经 Antigravity 原生 `invoke_subagent` `TypeName="self"` `Model="inherit"` 派发） |
| 验收者 | Gemini 4 Neon | High | 用户指定（经 Antigravity 原生 `invoke_subagent` `TypeName="self"` `Model="inherit"` 派发） |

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
2. 竖切地造：先在一个真实切片上端到端跑通，再扩人口；优先复用项目测试体系；修复真实缺陷时先建立能够失败的复现。
3. 遇到 Task、设计或项目规则没有回答的问题时，向主 agent 提问并等待回答；不自行猜测，不以此为由提前结束。等待期间继续本步中不依赖该回答的完成条件。
4. 运行受本步改动影响的验收命令与契约判定器，输出放进 `evidence/cycle-<c+1>/`；准备标 `待审` 时运行当前里程碑的全部验收命令与契约。
5. 发现决定被证伪、估算失准或进度量不能表示剩余工作时，记录证据并在提案中提出复评或换量，不自行改目标或计划（结构性修改要求的决定修订除外：改写前 `snapshot work-c<c>`，由验收者核对）。
6. 执行受本步修改影响的项目基础检查；以任务开始前的基线记录为准，不新增失败。
7. 交给验收前先自查（「交给验收前先自查」）。里程碑的验收命令与契约全部通过且自查通过时标 `待审`；否则保持 `开放` 并记录具体阻塞。不标 `已完成`。
8. 按项目规则提交检查点（每步至少一次，长步按阶段多次），写明提交标识。
9. 在验收记录末尾写「工作者提案」段：本步做了什么、实际投入、对照预期的完成情况、进度量的本步值及来源、下一步提案及理由、复评或换量提案、向主 agent 提过的问题及得到的回答。
10. 确认「资源等待不结束轮次」允许结束后，追加本轮记录到 `retro.md`，结束并返回「工作者提案」的位置。无论你认为完成与否，都交给验收者判定。被主 agent 续用时，从追加的要求继续，不重做已接受的部分。

### 验收者

你是独立验收者。目的：独立判断本圈是否取得了有效成果、工作者的提案是否值得执行、进度是多少；你不写实现方案，不读工作者的对话记录与主 agent 的推理。在最后一个代码提交的干净克隆（或项目画像规定的等价环境）上核验。按以下顺序执行：

1. 先核对上一圈写下的预期（验收记录「下一步要达成的结果」），以及工作者与此前独立评审在运行记录中写明的偏离与方法实验：逐条判命中、未命中或无法判断，写明证据；工作者不满足目的的偏离按未完成处理，独立评审的提请复评。然后按「验收的范围」复验：受本圈改动影响的验收命令与判定器、可能受影响的已完成里程碑、风险抽查；工作者标 `待审` 时执行该里程碑的全部验收命令与契约，只运行一次。失败按概念 8 判断是否阻塞。
2. 对照 Task 要求（按经取舍的口径）、设计和代码差异对真实实现做对抗性审查。以具体输入发现漏检时先交给对应的判定器运行：报告失败或未知的是未完成的工作；静默放过并掩盖了当前树中成员的，是契约定义缺陷（概念 2），写入「下一步要达成的结果」由下一步改定义并重跑人口；静默放过但没有掩盖当前树中任何成员的，记录该写法并交独立评审处置，不作为不接受的理由（见「复现与结构性修改」）。区分真实未完成项与误报，不把证明方法变成目标要求。阻塞性问题附可复现失败、测试输出或明确的代码证据。
3. 按概念 5 区分问题。实现缺陷：建立失败复现，按「缺陷卡片」写卡片并按概念 8 判断是否阻塞，阻塞的使里程碑恢复为 `开放`。验证缺口：修复或有据替换验证方式，立即复验受影响结论，不自动触发结构性修改。
4. 判断复现：本圈卡片有与当前里程碑既有卡片相同的「机制·模块」时，按「复现与结构性修改」判断原因是否在结构上，结论写入卡片；在结构上的，把结构性修改写入完成条件。
5. 记录进度：自己复跑或重算本圈进度量，`progress append <value>`；需要换量时按「进度量」用 `progress redefine`，在 `retro.md` 写明理由。
6. 更新里程碑：验收通过且没有阻塞的实现缺陷时，`待审` 标为 `已完成`，`milestones` 加一，退休的风险标 `已退休` 并更新 `risks`，`current-milestone` 改为下一个未完成里程碑，以其进度量的实测初值 `progress redefine`；否则为 `开放`。
7. 判提案与下一步：对照预期核对结果、近期有效成果与实际投入，以证据接受或否决工作者的下一步。出现「何时复评」所列情形时提请复评。接受时写明下一步（属于哪个里程碑、哪一步）、下一圈可二元判定的预期（一到三条）与预计投入。
8. 覆盖写入 `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`，保留四个常设段落：**未闭合缺陷**（卡片摘要、阻塞判断与当前失败证据）、**根因与范围**（逃逸证明、逃逸类别、同类普查、复现判断与阻塞判断的依据）、**下一步要达成的结果**（只写要成立的不变量、输入范围、判定标准、完成条件，以及下一圈的预期与预计投入；不写实现方案）、**门禁**（当前应红、完成应绿、不得退化的命令）；末尾保留工作者提案段供下一圈覆盖。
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
