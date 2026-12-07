<!-- generated-by: orchestrated-task | template-sha256: 3fd969da1032 | generated-at: 2026-12-08 -->
# Axiom 项目画像

## 1. 项目定位

`fluxionlab/axiom` 是基于 MoonBit 1.0 构建的声明式实体关系（Entity-Relation）与事务型响应式状态引擎，是对 TypeScript 框架 `interaqt`（v4.13.0，本机只读参考路径 `/Users/camus/Work/interqat/interaqt`）的完整原生重写。

- **解决的核心问题与主要使用者**：面向业务后端开发者与 AI 编码智能体（AI Agents）。传统后端将业务不变量分散在命令式服务层、手工 SQL 拼接、缓存失效和跨表更新脚本中，极易在并发事务与需求演进时产生状态漂移；`axiom` 让开发者只声明数据拓扑（`Entity`、`Property`、`Relation`、`RealDictionary`）、派生不变量（`Computation`）与动作准入规则（`Interaction`、`Activity`），由引擎统一编译为原子 SQL 读写与增量派生维护。
- **架构基本方向**：
  1. **纯 SQL 编译与双数据库方言执行架构**：所有事实读写、多态视图过滤、增量聚合读取与持久化状态变更均编译为参数化 SQL，统一在 **SQLite**（`native` 经系统 `-lsqlite3` C-FFI、`js` 经 Node 26 内置 `node:sqlite`）与 **PostgreSQL**（`native` 经 `libpq` C-FFI、`js` 经 `pg` + `@js_async.Promise::wait`）上运行，跨 `native` 与 `js` 双后端保持完全一致的事务与查询语义。
  2. **纯声明式不可变 Schema 值模型**：彻底废弃旧版 TypeScript 的 `Klass.instances` 全局可变静态单例注册表；所有概念声明均为不可变 MoonBit 值并显式组装进 `Schema` 与 `Controller`，天然支持多实例并发隔离、确定性哈希签名与无副作用测试。
  3. **独立零耦合定位**：在 v1 中完全独立于 `fluxionlab/delta` 与 `fluxionlab/facet`，零本地模块依赖，对外暴露清晰的 `Controller` 事务派发接口、`ERStorage` 查询接口与 `RecordMutationEvent` 变更事件流。
- **权威工程规则位置**：
  - 仓库快速守则：`AGENTS.md`
  - 项目完整架构与工程约束：`docs/agent-project-profile.md`（本文）
  - 统一门禁脚本：`scripts/ci.sh`（自动调用 `scripts/ensure-deps.sh` 与 `scripts/ensure-pg.sh`）
  - 语义参考基线（严格只读）：`/Users/camus/Work/interqat/interaqt`（重点对照 `AGENTS.md`、`src/` 与 `tests/`）

## 2. 功能目标

### 2.1 长期产品能力与核心业务概念

1. **声明式数据与概念模型（Concept Model）**：
   - `Entity`：事实实体与计算派生实体；支持 `UniqueConstraint`（完整性约束，冲突报错回滚）、`Entity.identity`（自然键幂等集合观测语义，并发重复插入经 `ON CONFLICT DO NOTHING` + 回查收敛到同一记录）、`Entity.retention`（生命周期自动淘汰策略）、`FilteredEntity`（按谓词动态投影的派生子集实体）与 `MergedEntity`（多输入实体统一合并视图与路由写入）。
   - `Property` 与自定义 `PropertyType`：支持标量、JSON 结构化字段、默认值、计算派生属性，以及带逻辑编解码与方言列类型映射的自定义属性类型扩展。
   - `Relation`：支持 `1:1`、`1:n`、`n:1`、`n:n` 及自对称关系（symmetric relation）、从属级联删除（reliance cascade）、关系自身扩展属性、`FilteredRelation` 与 `MergedRelation`。
   - `RealDictionary`（全局键值状态字典）、`EventSource`（统一事件源抽象）与 `BoolExp`（布尔组合表达式，用于准入条件与谓词声明）。
2. **关系型对象存储编译器（`ERStorage`）**：
   - `EntityToTableMap` 与表合并优化：将 `1:1` / `n:1` / `1:n` 关系按基数自动内联合并到宿主表外键列，将 `n:n` 或独立属性关系映射为连接表，对应用层屏蔽物理外键布局并暴露统一的逻辑实体与关系查询接口。
   - `MatchExp`、`AttributeQuery` 与 `Modifier`：支持完整三值 `NULL` 布尔语义、任意嵌套关联路径过滤与 `exist` 子查询、树状关联属性水合加载，以及 `limit` / `offset` / `orderBy` SQL 下推。
   - 原子存储原语与变更事件流：提供 `storage.atomic`（`compare_and_set` 与原子数值递增）以及覆盖物理写入与虚拟视图成员变化的 `RecordMutationEvent`（`create` / `update` / `delete`）。
3. **同步计算引擎（Synchronous Computations）**：
   - 支持 `global`、`entity`、`relation`、`property` 四种挂载作用域，按 `ComputationSourceMap` 拓扑依赖图自动在单次事务内收敛。
   - 完整实现两类同步计算协议：
     - **数据驱动计算（`DataBasedComputation`）**：遵循 `plan_incremental` 协议（显式返回增量补丁 `Incremental`、退化全量重算 `FullRecompute` 或空操作 `Skip`），涵盖 `Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`、`Transform`（数据轨道）、`RealTime`（注入式时钟驱动的时间边界重算）与 `Custom`。
     - **事件驱动计算（`EventBasedComputation`）**：涵盖 `StateMachine`（含 `StateNode.compute_value` 与 `StateTransfer.compute_target` 动态目标转移）、`Transform`（事件轨道）与 `ScopedSequence`（作用域内单调序号分配）。
4. **交互准入与事务控制器（`Interaction` & `Controller`）**：
   - `Interaction`：由 `Action`、`Payload` / `PayloadItem`、`Condition` / `Conditions` 准入守卫、`Data` 读取守卫及 `AdmissionSnapshot` 锁模式组成。
   - `Controller.dispatch`：单次交互在单一可重试数据库事务边界（`READ COMMITTED` / `SERIALIZABLE`）内完成准入校验、事实/事件写入与全部同步派生计算；支持幂等键防重放、事务内 `after_dispatch` 钩子、提交后 `post_commit` 与 `RecordMutationSideEffect` 副作用阶段隔离（副作用失败不影响已提交主事务，记录失败明细并支持 `rerun_post_commit` / `rerun_create_mutation_side_effects` 显式补偿）、`run_in_business_transaction`（基于 `SAVEPOINT` 的多步骤业务事务封装），并严格拦截嵌套 `dispatch`（`NestedDispatchError`）与跨事务句柄混用（`BusinessTransactionBoundaryError`）。
5. **四大高阶子系统**：
   - **`Activity` 多步工作流编排**：支持顺序、并发分组（`ActivityGroup`）、条件网关（`Gateway`）与转移边（`Transfer`），通过 `_Activity_` 状态实体与 `stateVersion` 乐观锁 CAS 驱动多角色长流程交互状态机。
   - **`FilteredEntity` / `FilteredRelation` 与 `MergedEntity` / `MergedRelation` 复合视图**：无状态双快照成员差分、多级级联重算及合并视图读写路径。
   - **跨事务异步计算任务队列（Async Computations）**：支持 `ComputationResult` 在 `Sync`、`Resolved`、`Async`、`Skip` 之间任意动态交错；基于任务表全局 `freshnessKey` 最大存活任务 ID 判定陈旧结果、按数据上下文物理作废未完成任务、宿主记录删除后的孤儿任务安全停放（`orphaned-record`），以及防陈旧复活的显式 `cleanup_async_tasks` 清理。
   - **在线 Schema 迁移与回填引擎（Schema Migration）**：包含 `_MigrationManifest_` 规范化签名与 `modelHash`、`setup` 期兼容性验收与声明式只读兼容（declared read compatibility）、两阶段 `generate_migration_diff` + `approved_diff` 校验、SQLite 与 PostgreSQL 双方言 DDL 演进与默认值回填、计算接管（computation takeover）与 `ScopedSequence` 种子初始化、级联感知的破坏性范围门禁（destructive scope）及故障注入断点续跑（kill-resume）。

### 2.2 明确的非目标与范围边界

- **不支持 MySQL 方言**：仅支持 SQLite 与 PostgreSQL；彻底剔除旧版中功能残缺的 MySQL 分支。
- **不依赖 `@delta` 或 `@facet`**：`axiom` 自身管理 SQL 关系映射与事务内派生拓扑，不引入前端细粒度内存信号库。
- **不维护全局可变静态注册表**：禁止实现 `Klass.instances`、`KlassByName` 全局单例池或 `clearAllInstances()`。
- **不内置网络传输层与鉴权网关**：HTTP 路由、WebSocket 推送、JWT 解析与前端 UI 绑定均位于 `axiom` 范围之外。

## 3. 技术目标

- **多目标编译与行为一致性**：
  - 全量包（`src/**`）必须在 `--target native` 与 `--target js` 下零警告通过 `moon check --deny-warn` 与 `moon test`。
  - 纯声明与 SQL AST 子包（如 `src/core` 及不含驱动 FFI 的 `src/sql`）必须同时通过 `--target wasm-gc` 编译与测试。
  - 同一业务模型在 SQLite 与真实 PostgreSQL 上、在 `native` 与 `js` 后端上必须产出一对一等价的查询结果、计算收敛值与错误分类（除方言明确声明的能力差异如 `SERIALIZABLE` 并发冲突 SQLSTATE 外）。
- **Perceus 原生引用计数零环约束**：
  - MoonBit `--target native` 采用 Perceus 确定性引用计数且无循环垃圾回收器。任何长生命周期图结构（包括 `Schema` 实体关系互相引用、`EntityToTableMap`、`ComputationSourceMap` 依赖图、`ActivityCall` 流程图）**严禁**构造 `struct` / `enum` / `Ref` / 闭包捕获之间的双向引用环；一律使用实体/关系名称键或 Arena 数组下标（如 `NodeId(Int)`）表达图边。
- **事务原子性与并发安全**：
  - PostgreSQL 驱动必须支持多独立连接并发事务测试，准确识别并映射可重试冲突（`40001` `serialization_failure`、`40P01` `deadlock_detected`、`55P03` `lock_not_available`）与唯一约束冲突（`23505` `unique_violation`），且仅在 `Entity.identity` 路径上生成精确限定目标唯一列集的 `ON CONFLICT (...) DO NOTHING`。
- **当前阶段兼容态度**：
  - 本项目处于 MoonBit 1.0 全新构建阶段，内部 API 以类型安全、代数数据类型（ADT）与清晰职责边界为第一优先，不为迁就旧版 TypeScript 动态反射写法而引入弱类型字符串拼接或隐式全局状态。

## 4. 代码职责

仓库源码位于 `src/`（模块名 `fluxionlab/axiom`），按**严格单向无环（DAG）分层**拆分子包，确保核心层稳定且后续并行 `worktree` 任务拥有互不重叠的目录写边界：

| 子包路径 | MoonBit 包导入路径 | 核心职责 | 允许依赖的本仓库子包 |
|---|---|---|---|
| `src/core/` | `fluxionlab/axiom/core` | 纯声明式不可变领域模型（`Entity`、`Property`、`Relation`、`RealDictionary`、`EventSource`、`BoolExp`、同步/异步 `ComputationSpec`、`Interaction`/`Payload`/`Condition`、`RecordMutationSideEffect`、`Schema` 及声明期合法性校验），零 FFI | 无 |
| `src/driver/` | `fluxionlab/axiom/driver` | 统一异步数据库驱动与连接事务 Trait（`DatabaseDriver`、`TransactionConn`）、参数与结果行类型、方言能力与 SQLSTATE 错误分类，以及 SQLite（`native` `-lsqlite3` + `js` `node:sqlite`）和 PostgreSQL（`native` `libpq` + `js` `pg`）具体驱动实现 | `core` |
| `src/storage/` | `fluxionlab/axiom/storage` | `ERStorage` 关系映射与 SQL 编译器：`EntityToTableMap`、`SchemaDialect`、`DBSetup`、`ManagedConstraints`、`MatchExp`、`AttributeQuery`、`Modifier`、`SQLBuilder`、增删改查执行器、`storage.atomic`、`FilteredEntity` / `MergedEntity` 管理器及 `RecordMutationEvent` 产出 | `core`, `driver` |
| `src/runtime/` | `fluxionlab/axiom/runtime` | `System`、`Controller`、`ComputationHandle` 插件注册协议、`ComputationSourceMap` 与拓扑 `Scheduler`、`dispatch` 可重试事务与幂等协议、`AdmissionSnapshot`、`run_in_business_transaction`、`post_commit` / 副作用补偿协议、可注入 `Clock` 及生命周期扩展钩子 | `core`, `driver`, `storage` |
| `src/computations/` | `fluxionlab/axiom/computations` | 全部内置同步数据计算与事件计算句柄实现（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`、`Transform`、`StateMachine`、`RealTime`、`RealDictionary`、`ScopedSequence`、`Custom`）及其生成式模糊测试 | `core`, `driver`, `storage`, `runtime` |
| `src/activity/` | `fluxionlab/axiom/activity` | `Activity`、`ActivityGroup`、`Gateway`、`Transfer` 声明、Arena 无环流程图 `ActivityCall`、`ActivityManager`（生成 `_Activity_` 状态实体、关系与作用域包装 `EventSource`）及其生成式模糊测试 | `core`, `driver`, `storage`, `runtime` |
| `src/async_computations/` | `fluxionlab/axiom/async_computations` | 跨事务异步计算任务表建模、任务派发与 `handle_async_return` 投递协调、`freshnessKey` 最新性判定与上下文作废、孤儿记录停放、`cleanup_async_tasks` 保留清理及其生成式模糊测试 | `core`, `driver`, `storage`, `runtime` |
| `src/migration/` | `fluxionlab/axiom/migration` | `_MigrationManifest_` 与规范化 `modelHash`、`setup` 兼容验收与声明式只读兼容、`generate_migration_diff` 与 `approved_diff` 两阶段审批、SQLite/PostgreSQL DDL 与数据回填/计算重算执行器、破坏性范围门禁、断点续跑及其生成式模糊测试 | `core`, `driver`, `storage`, `runtime`, `computations`, `async_computations` |
| `src/`（根包） | `fluxionlab/axiom` | 面向外部用户的统一门面（Facade）类型别名、构造函数重导出、跨子系统端到端集成测试与 `README.mbt.md` 可执行示例 | 上述全部子包 |

**严禁违反的依赖与放置规则**：
- 严禁反向依赖（如 `core` 依赖 `storage`/`runtime`，或 `storage` 依赖 `runtime`/`computations`）。
- 严禁把 C-FFI 或 JS `extern` 代码散落到 `src/driver/` 以外的子包（虚拟时钟与测试辅助若需系统时间戳，统一由 `src/driver/` 或 `src/runtime/` 窄接口注入）。
- 并行 `worktree` 任务执行期间，必须严格遵守各自队列项规定的**独占写目录边界**，不得顺手修改根包 `src/` 或相邻子包的 `.mbt` / `moon.pkg` / `pkg.generated.mbti` 文件，避免合入 `main` 时发生接口清单冲突。

## 5. 编码与修改原则

1. **根因修复原则**：遇到 SQL 生成歧义、三值 `NULL` 偏差、增量重算漏触发或并发事务死锁时，必须在编译器 AST、依赖图拓扑或事务锁协议层定位并修复根因，严禁用吞异常、盲目全表重刷掩盖增量分支缺陷，或硬编码测试特例绕过。
2. **生成接口文件（`.mbti`）与格式化规范**：
   - `src/**/pkg.generated.mbti` 由 `moon info ./src` 自动生成，禁止手工编辑。
   - 每次修改公开类型、错误或函数签名后，必须执行 `moon info ./src && moon fmt ./src`，并审阅 `.mbti` diff 确认只暴露了预期的公共契约。
3. **MoonBit 1.0 语言与多后端 FFI 规范**：
   - 仅使用 MoonBit 1.0 `moon.mod` 与 `moon.pkg` 新语法；代码块之间以 `///|` 分隔。
   - 黑盒测试放在 `*_test.mbt`（通过 `@pkg.fn_name` 访问公开接口），包内白盒测试放在 `*_wbtest.mbt`。测试文件中定义的辅助 `struct` / `enum` 一律加 `priv`，避免触发 `implicit_impl_as_method` 编译警告。
   - 错误建模统一使用具名 `suberror`（如 `pub suberror StorageError { ... }`、`pub suberror TransactionError { ... }`），关键不变式冲突显式携带结构化上下文，禁止用无分类裸字符串吞掉 SQLSTATE。
   - JSON 转换优先使用标准库 `Json` 构造器与模式匹配（不要为自定义集合类型提升过时的 `.to_json()` 方法）。
   - `src/driver/moon.pkg` 的双后端条件编译与原生 C 链接已在本机验证通过，标准写法如下：
     ```text
     options(
       "native-stub": [ "driver_stub.c" ],
       targets: {
         "sqlite_native.mbt": [ "native" ],
         "sqlite_js.mbt": [ "js" ],
         "pg_native.mbt": [ "native" ],
         "pg_js.mbt": [ "js" ],
       },
       link: {
         "native": {
           "stub-cc-flags": "-I/opt/homebrew/opt/libpq/include",
           "cc-link-flags": "-lsqlite3 -L/opt/homebrew/opt/libpq/lib -lpq",
         },
       },
     )
     ```
   - 在 `--target js` 下，SQLite 直接调用 Node 26 内置 `require("node:sqlite").DatabaseSync`；PostgreSQL 调用 `require("pg")` 并通过 `moonbitlang/core/async/js_async` 的 `@js_async.Promise::wait` 桥接为 MoonBit `async fn`，使上层 `storage` 与 `runtime` 在 `native` 与 `js` 共享同一套 `async fn` 签名与 `async test` 测试套件。
4. **数据模型、时间单位与确定性随机规则**：
   - 主键与内部关联 ID 统一遵循 `ERStorage` 分配策略（显式文本/整数 ID 或确定性序列），严禁在 SQL 字符串中拼接未绑定参数的用户输入，标识符必须经过方言 `quote_identifier` 转义。
   - 时间戳统一采用 `Int64` 毫秒（Unix Epoch Milliseconds）；所有依赖当前时间的逻辑（如 `RealTime` 计算、`Entity.retention` 过期扫描、事务重试退避）必须通过可注入的 `Clock` 接口读取，禁止在算子内部硬编码不可控的系统时钟。
   - 所有生成式模糊测试（Generative / Differential Fuzz）必须使用确定性伪随机数发生器（如 `mulberry32(seed)`），断言失败时在错误消息中打印精确 `seed` 与步骤编号以便一键复现。
5. **术语规范**：
   - 代码注释、错误信息、测试名称与设计文档必须使用自解释的专业技术术语（如“stale async task overwrite guard”“reliance cascade delete”），禁止搬运外部历史仓库中的内部轮次代号或缩写黑话（如 `r30-B`、`C1`、`P1-3`）。

## 6. 调研入口

- **本仓库入口**：
  - `AGENTS.md`：环境变量、数据库安全红线与日常命令速查。
  - `moon.mod`、`src/moon.pkg`、`scripts/ci.sh`、`scripts/ensure-deps.sh`、`scripts/ensure-pg.sh`：模块配置、多目标门禁与本地隔离 PostgreSQL 启动逻辑。
- **TypeScript 权威语义参考（`/Users/camus/Work/interqat/interaqt`，严格只读）**：
  - 全局语义总纲：`/Users/camus/Work/interqat/interaqt/AGENTS.md`（核心契约、不变量分类、增量计算协议、事务与副作用边界、迁移与重算守则）。
  - 概念声明与约束校验：`/Users/camus/Work/interqat/interaqt/src/core/`（`Entity.ts`、`Property.ts`、`Relation.ts`、`BoolExp.ts`、`Constraint.ts`、`ScopedSequence.ts`、`StateMachine.ts`）及 `tests/runtime/declarationTabooFuzz.spec.ts`。
  - `ERStorage` 编译与视图：`/Users/camus/Work/interqat/interaqt/src/storage/IMPLEMENTATION_DETAILS.md`、`src/storage/erstorage/`（`EntityToTableMap.ts`、`Setup.ts`、`SchemaDialect.ts`、`ManagedConstraints.ts`、`MatchExp.ts`、`AttributeQuery.ts`、`SQLBuilder.ts`、`CreationExecutor.ts`、`UpdateExecutor.ts`、`DeletionExecutor.ts`、`QueryExecutor.ts`、`FilteredEntityManager.ts`、`MergedItemProcessor.ts`）及 `tests/storage/`（`matchSemanticsFuzz.spec.ts`、`writePathStructuralFuzz.spec.ts`、`driverDifferentialFuzz.spec.ts`）。
  - 事务控制器与调度器：`/Users/camus/Work/interqat/interaqt/src/runtime/`（`Controller.ts`、`Scheduler.ts`、`ComputationSourceMap.ts`、`MonoSystem.ts`、`transaction.ts`、`frameworkTransaction.ts`）及 `tests/runtime/`（`transactionAcceptance.spec.ts`、`transactionRetry.spec.ts`、`postgresqlBusinessTransaction.spec.ts`、`postgresqlApplicationIdentity.spec.ts`、`postgresqlEntityRetention.spec.ts`）。
  - 同步与异步计算套件：`/Users/camus/Work/interqat/interaqt/src/runtime/computations/`（`README.md` 及各算子实现）与 `tests/runtime/`（`computationGenerativeFuzz.spec.ts`、`eventComputationGenerativeFuzz.spec.ts`、`asyncComputed.spec.ts`、`asyncTaskRetention.spec.ts`、`asyncComputationGenerativeFuzz.spec.ts`）。
  - `Activity` 工作流编排：`/Users/camus/Work/interqat/interaqt/src/builtins/interaction/`（`Interaction.ts`、`Condition.ts`、`Payload.ts`、`Activity.ts`、`Gateway.ts`、`activity/ActivityCall.ts`、`activity/ActivityManager.ts`）及 `tests/runtime/activity.spec.ts`、`tests/runtime/activityGenerativeFuzz.spec.ts`。
  - 在线 Schema 迁移：`/Users/camus/Work/interqat/interaqt/src/runtime/migration.ts`、`src/runtime/setupAcceptance.ts` 及 `tests/runtime/`（`migration.spec.ts`、`postgresqlMigration.spec.ts`、`migrationDeclaredCompatibility.spec.ts`、`migrationGenerativeFuzz.spec.ts`、`migrationDestructiveFuzz.spec.ts`）。

## 7. 测试与运行环境

- **标准完整门禁命令（A 类可执行外部判定器）**：
  ```bash
  bash scripts/ci.sh
  ```
  该脚本按序执行：
  0. `bash scripts/ensure-deps.sh`（链接只读 Node `pg` 依赖至本地 gitignored 的 `node_modules/`，并确保隔离测试容器 `axiom-pg-test` 在 `127.0.0.1:55439` 就绪）；
  1. `moon fmt --check ./src`（代码格式校验）；
  2. `moon info ./src` + `git diff --exit-code -- 'src/*.mbti' 'src/**/*.mbti'`（公共接口 `.mbti` 零漂移校验）；
  3. `moon check --deny-warn --target native ./src` 与 `moon check --deny-warn --target js ./src`（双目标零警告静态检查）；
  4. 对纯无 FFI 子包（如 `src/core`、`src/sql`）执行 `moon check --deny-warn --target wasm-gc` 与 `moon test --target wasm-gc`；
  5. `moon test --target native ./src`（原生 C-FFI SQLite + 真实 PostgreSQL 全量测试）；
  6. `NODE_PATH="$PWD/node_modules" moon test --target js ./src`（Node 26 `node:sqlite` + `pg` 真实 PostgreSQL 全量测试）。
- **测试分层与使用范围**：
  - **单包快速迭代**：在开发子包时可定向执行 `moon test --target native ./src/<subpkg>` 与 `NODE_PATH="$PWD/node_modules" moon test --target js ./src/<subpkg>`，里程碑提交与验收前必须跑通全量 `bash scripts/ci.sh`。
  - **双数据库对账要求**：凡涉及 SQL 生成、约束行为、事务隔离、`MatchExp` 三值逻辑、迁移 DDL 的测试，不得只在内存 SQLite 上验证，必须在同一测试套件或差分套件中覆盖真实 PostgreSQL。
  - **生成式模糊测试默认抽样策略**：仓库内常驻 CI 的每个生成式/差分模糊套件默认运行固定种子池（例如 `seeds = 1..40`，每种子 `30..60` 步随机操作与全量不变量对账，单套件耗时控制在数秒内），并支持通过环境变量扩大种子数做深度压力回归。
- **PostgreSQL 隔离环境与多 worktree 并发准入规则（严禁越界）**：
  - 本机宿主机的默认 `127.0.0.1:5432` 以及其它项目正在运行的 `iris-wt-*` / Kubernetes 容器属于外部活跃环境，**严禁连接、修改或清理**。
  - `axiom` 专用唯一测试实例为 OrbStack Docker 容器 `axiom-pg-test`，固定绑定 `127.0.0.1:55439`（连接串 `AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`，`max_connections=200`），由 `scripts/ensure-pg.sh` 通过 `/tmp/axiom-pg-test.lock` 原子目录锁并发安全拉起。
  - 由于队列最大支持 3 个隔离 `worktree` 同时并发运行测试，任何创建或销毁 PostgreSQL schema/database 的测试夹具**严禁**直接污染共享的 `axiom_default` 库或执行全局无前缀清理：每个测试实例必须基于当前工作目录哈希与递增序号创建独立测试库（或独立 schema），命名固定带前缀 `axiom_test_<wt_hash>_<seq>`，测试结束时仅 `DROP DATABASE` / `DROP SCHEMA` 自己创建的同名资源。
- **既有失败的处理方式**：
  - 每个任务在开始修改代码前必须先运行一次 `bash scripts/ci.sh` 记录干净基线；若发现主干已有失败，必须如实记录其错误输出与复现命令并分析是否与本任务改动面交叉，严禁通过删除断言、跳过测试或篡改门禁脚本掩盖失败。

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

- 设计文档：`docs/axiom-pg-and-transactions/axiom-pg-and-transactions.md`，开头是状态头。
- 评审账本：`docs/axiom-pg-and-transactions/axiom-pg-and-transactions-review.md`，跨轮追加，不覆盖。
- 验收记录：`docs/axiom-pg-and-transactions/axiom-pg-and-transactions-acceptance.md`，每圈覆盖，保留四个常设段落（见「验收者」）。
- 运行记录：`docs/axiom-pg-and-transactions/retro.md`，每轮追加一条（见「运行记录」）。
- 证据目录：`docs/axiom-pg-and-transactions/evidence/`。runner 写的快照在 `evidence/snapshots/<标签>/`（立项 `design-d<d>`，再入 `design-r<n>`，复评 `review-c<c>`，工作者修订决定 `work-c<c>`）；立项与再设计的实验输出放 `evidence/d<d>/`，每圈的运行输出放 `evidence/cycle-<c>/`。
- 可执行参考：`docs/axiom-pg-and-transactions/reference/`。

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
node prompt/skill/cycle.mjs docs/axiom-pg-and-transactions state set <key> <value>      # 改一个状态头字段
node prompt/skill/cycle.mjs docs/axiom-pg-and-transactions snapshot design-d<d>         # 改写设计前存快照
node prompt/skill/cycle.mjs docs/axiom-pg-and-transactions diff design-d<d-1>           # 上一快照与当前设计的差异
node prompt/skill/cycle.mjs docs/axiom-pg-and-transactions ledger add <id> <blocking|note|out-of-scope> <攻击对象> <后果或内容>
node prompt/skill/cycle.mjs docs/axiom-pg-and-transactions ledger set <id> <open|closed|rebutted|note> [说明]
node prompt/skill/cycle.mjs docs/axiom-pg-and-transactions progress append <value>      # 记录本圈实测值
node prompt/skill/cycle.mjs docs/axiom-pg-and-transactions progress redefine "<量名>(<down|up>)" <value>  # 换量，旧序列保留在 || 之前
node prompt/skill/cycle.mjs docs/axiom-pg-and-transactions cycle advance                # c 加一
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

## 任务：PostgreSQL 双后端驱动、事务协议与并发约束原语

### 背景

`Q-01`（`axiom-vertical-spine`）已在 `main`（基线提交 `013b03b`）打通 SQLite 双后端（`native` + `js`）与 6 包最小端到端核心竖切主干（`src/core`、`src/driver`、`src/storage`、`src/runtime`、`src/computations`、根包 `src/`），`bash scripts/ci.sh` 基线全绿（`wasm-gc` 7/7、`native` 43/43、`js` 43/43）。但当前仍存在以下尚未实现的 `Q-02` 最高跨层并发与方言风险：

1. `src/driver/` 仅有 `SqliteDriver` 实现，`open_postgres_placeholder` 仅返回 `DriverError::Unsupported`；尚未提供真实 PostgreSQL 双后端驱动（`native` `libpq` + `js` `pg`）、多独立连接事务池、精确 SQLSTATE 分类与方言能力检查。
2. `src/storage/` 尚未支持 PostgreSQL `SchemaDialect` 与 `ManagedConstraints`（唯一索引、部分唯一索引、非空约束）、`UniqueConstraint` 与 `Entity.identity`（`ON CONFLICT (<identity_cols>) DO NOTHING` + 同事务回查）的严格二分、多连接安全的数据库级 ID 分配、`Entity.retention`（`Ttl` / `Cap`）自动淘汰及 `storage.atomic`（`compare_and_set` / `increment`）。
3. `src/runtime/` 当前 `Controller.dispatch` 仅执行单次固定隔离级别事务，尚缺可重试事务边界（`ReadCommitted` / `Serializable` 与冲突自动重试零泄露）、`AdmissionSnapshot` 行锁/快照读取策略、派发幂等键协议（`IdempotencyError`）、基于 `SAVEPOINT` 的 `run_in_business_transaction`（含嵌套 `dispatch` 拦截 `NestedDispatchError` 与越界拦截 `BusinessTransactionBoundaryError`）、以及事务内 `after_dispatch` 与提交后 `post_commit` / `RecordMutationSideEffect` 严格阶段分离和显式幂等补偿（`rerun_post_commit` / `rerun_create_mutation_side_effects` / `PostCommitRerunError`）。

本任务参考只读语义基线 `/Users/camus/Work/interqat/interaqt`（v4.13.0）：`src/runtime/Controller.ts`、`transaction.ts`、`frameworkTransaction.ts`、`src/runtime/MonoSystem.ts`（`atomic`）、`src/storage/erstorage/SchemaDialect.ts`、`ManagedConstraints.ts` 及 `tests/runtime/{transactionAcceptance,transactionRetry,postgresqlBusinessTransaction,postgresqlApplicationIdentity,postgresqlEntityRetention}.spec.ts`。

### 核心目标

1. **真实 PostgreSQL 双后端异步驱动与多连接并发隔离契约**：在 `src/driver/` 完整实现 `PostgresDriver`（`--target native` 经 C stub 动态加载 Homebrew `libpq` 支持非阻塞并发查询与独立事务连接；`--target js` 经 `require("pg")` + `@js_async.Promise::wait` 实现同语义多连接事务池），精确映射关键 SQLSTATE（`40001`、`40P01`、`55P03`、`23505`、`23502`、`23503`）与能力校验（`TransactionCapability`）。验收：在专用隔离容器 `axiom-pg-test`（`127.0.0.1:55439`，动态创建并清理 `axiom_test_<wt_hash>_<seq>` 独立库）上于 `--target native` 与 `--target js` 双后端全绿通过多连接并发驱动契约、SQLSTATE 分类与隔离库零残留检查。
2. **存储层 PostgreSQL 方言、约束二分、`Entity.retention` 与 `storage.atomic` 契约**：在 `src/storage/` 完整落地 PostgreSQL `SchemaDialect` 与 `ManagedConstraints`、`UniqueConstraint`（冲突报结构化错误并回滚）与 `Entity.identity`（精确限定目标唯一列集的 `INSERT ... ON CONFLICT (<identity_cols>) DO NOTHING` + 同事务回查，双连接并发 observe 零错收敛且派生 `Count` 不重计）、`Entity.retention`（`Ttl` / `Cap` 淘汰并驱动下游派生计算收敛）与 `storage.atomic`（`compare_and_set` 与原子数值 `increment`，含并发防丢更新）。验收：SQLite 与真实 PostgreSQL 在 `native` 与 `js` 双后端上全部共享测试及真实多连接并发测试全绿且结果一致，坏真值控制（如移除 `ON CONFLICT`）在双后端均立即变红。
3. **`Controller` 完整事务协议、业务子事务、幂等与提交后副作用补偿契约**：在 `src/runtime/` 完整落地 `Controller.dispatch` 可配置隔离级别（`ReadCommitted` / `Serializable`）与可重试冲突自动重试零泄露、`AdmissionSnapshot` 锁/快照读取策略、派发幂等协议（重放短路与 `IdempotencyError`）、`run_in_business_transaction`（`SAVEPOINT` 组合事务、`NestedDispatchError`、`BusinessTransactionBoundaryError`）、以及事务内 `after_dispatch` 与提交后 `post_commit` / `RecordMutationSideEffect` 严格阶段分离与显式重跑补偿（`rerun_post_commit` / `rerun_create_mutation_side_effects` / `PostCommitRerunError`）。验收：在 SQLite 与真实 PostgreSQL（`native` 与 `js` 双后端）通过全量事务/并发/副作用协议与端到端集成测试，通过架构与隔离库洁净度判定器，且 `bash scripts/ci.sh` 退出码为 `0`。

### 编号要求

- **REQ-01（承重：核心目标 1）**：`src/driver/` 实现真实 PostgreSQL 双后端驱动（`PostgresDriver`，`native` 通过 `dlopen` 加载 `libpq` 且查询路径非阻塞支持同进程多任务并发等待 PostgreSQL 锁而不死锁，`js` 通过 `require("pg")` + `@js_async.Promise::wait`），维护连接池与事务级独立连接绑定，精准提取并映射 SQLSTATE：`40001`（`serialization_failure`）、`40P01`（`deadlock_detected`）、`55P03`（`lock_not_available`）→ `RetryableConflict`，`23505` → `UniqueViolation`（含约束名），`23502` → `NotNullViolation`（含列名），`23503` → `ForeignKeyViolation`；不支持所需事务能力/隔离级别时抛出 `TransactionCapability` 错误。保留 `open_postgres_placeholder` 或升级为显式真实入口而不静默破坏兼容性（新入口 `PostgresDriver::open`）。
- **REQ-02（承重：核心目标 1）**：提供面向测试与运行时的安全 PostgreSQL 隔离库测试夹具机制：默认仅连接 `AXIOM_PG_URL`（`postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`），按工作目录哈希与递增序号动态创建 `axiom_test_<wt_hash>_<seq>` 独立数据库并在结束时仅 `DROP DATABASE` 自己创建的同前缀数据库；严禁连接宿主机 `127.0.0.1:5432` 或触碰任何非自身创建的库；测试全部结束后 `axiom-pg-test` 上无本任务遗留的 `axiom_test_<wt_hash>_*` 孤儿库。
- **REQ-03（承重：核心目标 2）**：`src/storage/` 实现 PostgreSQL `SchemaDialect` 与 `ManagedConstraints`（唯一索引、含 `where_clause` 的部分唯一索引、非空约束 `CHECK` / `NOT NULL`），修复 PostgreSQL 建表外键拓扑排序与并发多连接安全的 ID 分配（避免双连接/双副本碰撞 `PRIMARY KEY`），并在 SQLite 与 PostgreSQL 双方言均通过建表与约束校验。
- **REQ-04（承重：核心目标 2）**：`src/storage/` 严格二分 `UniqueConstraint` 与 `Entity.identity`：`UniqueConstraint` 冲突抛出类型化 `UniqueConstraintViolation` / `Driver(UniqueViolation)` 错误并回滚整笔事务；`Entity.identity` 编译为显式指定目标唯一列集的 `INSERT ... ON CONFLICT (<identity_cols>) DO NOTHING` + 同事务回查已存在记录（命中既有行时不发出新的 `Create` 变更事件），确保真实 PostgreSQL 双连接（含单 `Controller` 并发池与双独立 `Controller` 副本）并发 observe 同一自然键时零报错收敛到同一记录，且下游 `Count` 计数精确为 `1`（无重复计数）。
- **REQ-05（承重：核心目标 2）**：`src/storage/` 与 `src/runtime/` 实现 `Entity.retention`（支持 `Forever`、`Ttl` 与 `Cap` 保留策略，基于注入式 `Clock` 与分批清理，删除记录触发下游同步派生计算收敛，支持显式 `Controller::maintain_entity_retention` 与可选成功派发后自动钩子）及 `storage.atomic`（`compare_and_set` 与原子数值 `increment`，覆盖记录字段与全局键值状态，支持 PostgreSQL `FOR UPDATE` / 条件 `UPDATE ... RETURNING` 并发安全，供后续 `ScopedSequence` 与 `Activity` 乐观锁直接使用）。
- **REQ-06（承重：核心目标 3）**：`src/runtime/` 实现 `Controller.dispatch` 可配置隔离级别（`ReadCommitted` / `Serializable`）与可重试冲突自动重试（命中 `40001` / `40P01` / `55P03` / `RetryableWriteConflict` / `RequireSerializableRetry` 升级为 `Serializable` 时完整回滚前次写入与内存暂存事件后再重试，超过上限抛出类型化 `TransactionRetryExhausted` 错误，绝不泄露半截写入或重复事件）、`AdmissionSnapshot` 锁/快照读取策略（PostgreSQL 下基于 `FOR UPDATE` 行锁 / 匹配锁在准入前定格读视图），以及派发幂等键协议（支持 `EventSourceScope` / `InteractionScope` / `CustomScope`；已完成键重放短路返回 `Replayed` 且不重跑动作/计算/提交后副作用；并发持有同键返回类型化 `IdempotencyError`（`InFlight` / `Conflict`），绝不泄露裸唯一索引错）。
- **REQ-07（承重：核心目标 3）**：`src/runtime/` 实现 `run_in_business_transaction`（持有最外层事务，内部每次 `dispatch` 尝试运行在独立 `SAVEPOINT` / `RELEASE SAVEPOINT` / `ROLLBACK TO SAVEPOINT` 内；仅允许同连接可重试冲突做 `SAVEPOINT` 级重试，连接致命错误或 `RequireSerializableRetry` 快速失败；支持 `Abort` / `Continue` 失败策略；`post_commit` 与 `RecordMutationSideEffect` 推迟至最外层 `COMMIT` 成功后统一执行，外层回滚时全部丢弃），并严格拦截嵌套 `dispatch`（`NestedDispatchError`）与跨事务/非业务事务句柄越界（`BusinessTransactionBoundaryError`：`NestedStorageTransaction`、`Reentrant`、`SavepointUnsupported`、`Aborted`、`TransactionsUnsupported`、`DispatchInNonBtTransaction`）。
- **REQ-08（承重：核心目标 3）**：`src/runtime/` 严格分离事务内 `after_dispatch`（运行于主事务内，失败则整笔主事务回滚）与提交后阶段 `post_commit` + `RecordMutationSideEffect`（仅在主事务成功 `COMMIT` 后执行；任一处理器失败绝不回滚已提交事实，结构化记录在 `DispatchResult.post_commit_phase` 与 `side_effect_results` 中），并提供显式幂等补偿入口 `rerun_post_commit` 与 `rerun_create_mutation_side_effects` 及完整前置校验（非法输入、未知记录名、记录不存在、非 `create` 变更类型、在活跃业务事务内调用均快速失败抛出 `PostCommitRerunError` 且不污染副作用失败列表）。
- **REQ-09（承重：核心目标 1、2、3）**：全仓库遵守单向架构 DAG、`src/driver/` 外零 FFI/C-link、零全局可变静态注册表、零 Perceus 可变结构体引用环、`src/core` 三目标（含 `wasm-gc`）通过、双后端 `.mbti` 零漂移零分歧及 `bash scripts/ci.sh` 全绿通过；所有核心不变量通过坏真值敏感性对照验证。

### 准入分类

- **核心目标 1**：**B 类（判定器优先）**。`bash scripts/ci.sh` 已在运行（覆盖格式、`.mbti` 零漂移/零分歧、零警告编译与测试执行），但「真实 PostgreSQL 双后端驱动在全部 SQLSTATE 映射、多连接并发无死锁、隔离测试库零残留及全仓库架构不变量上零违例」属于全称性质，需在 `M-01` 建成并资格化可执行判定器（架构 + PG 隔离库洁净度判定器 `reference/check_q02_gates.mjs` 与真实 PG 驱动双后端并发契约套件）。
- **核心目标 2**：**B 类（判定器优先）**。存储层约束二分、`Entity.identity` 并发收敛、`Entity.retention` 与 `storage.atomic` 需在 `SQLite × PostgreSQL` × `native × js` 四个矩阵单元达成语义一致与零残余，需通过统一双数据库双后端可执行契约矩阵与坏真值注入对照（剥离 `ON CONFLICT`、破坏 CAS 竞争防护等）确立。
- **核心目标 3**：**B 类（判定器优先）**。事务重试零泄露、`SAVEPOINT` 业务事务边界、幂等与提交后副作用补偿需覆盖全部协议状态与错误变体并在 `SQLite × PostgreSQL` × `native × js` 矩阵上全量验证，且同样经过坏真值敏感性校验。
- **任务整体分类**：**B 类（判定器优先）**。`M-01` 竖切真实 PostgreSQL 双后端驱动（`native` `libpq` + `js` `pg`）并端到端跑通可执行架构/隔离库判定器与多连接并发契约，消除最高 FFI 异步并发与方言风险。

### 价值判断

（直接采纳队列文档 `docs/axiom-roadmap/axiom-roadmap.md`「各项共同约定」第 1–4 条与 Q-02 正文约束）：

1. **残余容忍**：核心语义不变量（事务原子回滚与重试零泄露、SQLSTATE 精确分类、`UniqueConstraint` 与 `Entity.identity` 严格二分与双连接无错收敛、`Entity.retention` 与 `storage.atomic` 正确性、`SAVEPOINT` 局部回滚与越界拦截、`post_commit` / `RecordMutationSideEffect` 阶段隔离与补偿、全仓库架构 DAG/零环/零外部 FFI、隔离测试库零残留）残余缺陷容忍度为 **0**；`moon check --deny-warn` 编译警告与 `.mbti` 漂移/跨后端分歧容忍度为 **0**。
2. **抽样策略与坏真值验证**：真实 PostgreSQL 并发竞争契约（`Entity.identity` 双连接并发 observe、`SERIALIZABLE` 写偏序重试收敛、`storage.atomic` 并发 CAS/increment）均采用确定性多轮并发竞争（每项 `>= 5` 轮独立竞态循环，消除单次时序巧合）；每条核心目标的关键判定器与契约套件均在交付前执行**坏真值敏感性对照**（故意注入典型错误逻辑时判定器必须立即变红）。
3. **付费与外部资源硬预算**：**0 付费外部调用**。全部测试在本机 SQLite 与本机 OrbStack Docker 容器 `axiom-pg-test`（`127.0.0.1:55439`）离线完成。
4. **范围判定**：本任务仅修改 `src/driver/`、`src/storage/`、`src/runtime/`、必要适配的 `src/computations/` 与根包 `src/` 端到端测试，以及 `docs/axiom-pg-and-transactions/`；严禁修改 `/Users/camus/Work/interqat/interaqt` 与兄弟仓库 `/Users/camus/Work/fluxionlab/*`；不提前实现 `Q-03..Q-08` 专属功能（复杂合并表矩阵/`FilteredEntity`/`MergedEntity`、其余同步算子、`Activity`、异步计算队列、在线 Schema 迁移）。范围外发现按项目画像登记，不阻塞本任务。
5. **降级分支**：严禁以「跳过真实 PostgreSQL」「仅测 SQLite」「单连接冒充多连接并发」或「静默降级隔离级别/吞错」作为降级交付；SQLite 与 PostgreSQL 之间固有的数据库能力差异（如 SQLite 不支持真实多连接并发 `SERIALIZABLE` 写偏序或 `FOR UPDATE` 行锁）必须通过 `DriverCapability` 显式建模并在调用方请求不支持的能力时抛出类型化错误（`TransactionCapability` / `BusinessTransactionBoundaryError`）。

任务特定说明：

1. **队列接力条款（必须严格执行）**：
   本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。
2. **执行环境与工作目录**：
   - 本任务在主仓库根 `/Users/camus/Work/fluxionlab/axiom`（`main` 分支）上执行（队列 `隔离` 列为 `main`）。
   - 所有 shell 命令前置工具链路径：`export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"`。
   - 权威 CI 门禁：`bash scripts/ci.sh`（自动执行 `scripts/ensure-deps.sh` 与 `scripts/ensure-pg.sh`、格式化、`.mbti` 零漂移与跨后端零分歧检查、`native`/`js`/`wasm-gc` 零警告检查与全量测试）。
3. **PostgreSQL 测试资源安全准入红线**：
   - 唯一允许连接的 PostgreSQL 实例为 `scripts/ensure-pg.sh` 管理的本机 Docker 容器 `axiom-pg-test`（`127.0.0.1:55439`，`user=axiom`，`password=axiom`，默认库 `axiom_default`，`AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`）。
   - 严禁连接、查询或修改宿主机 `127.0.0.1:5432` 或任何 `iris-wt-*` 容器。
   - 每次 PostgreSQL 测试必须动态创建 `axiom_test_<wt_hash>_<seq>` 前缀的独立测试库并在结束后仅 `DROP DATABASE` 自己创建的同名库（必要时先 `pg_terminate_backend` 断开自身测试库会话），严禁污染共享 `axiom_default` 或无前缀删除其它库。
4. **MoonBit 1.0 原生 C 链接经验（继承自 Q-01 实证）**：
   - Q-01 实测证实 MoonBit 1.0 不向依赖下游包的测试二进制传递 `src/driver/moon.pkg` 中的 `cc-link-flags`，因此 `src/driver/pg_stub.c` 必须延续 `sqlite_stub.c` 的 `pthread_once` + `dlopen` 动态加载模式（按序尝试 `/opt/homebrew/opt/libpq/lib/libpq.5.dylib`、`/opt/homebrew/opt/libpq/lib/libpq.dylib`、`/usr/local/opt/libpq/lib/libpq.5.dylib`、`libpq.5.dylib`、`libpq.so.5`、`libpq.so`），同时在 `src/driver/moon.pkg` 中配置 `stub-cc-flags` 与 `cc-link-flags`，确保 `src/driver` 外零 FFI/C-link 配置且全部下游包在 `--target native` 零错误链接运行。
5. **验收者干净克隆环境说明**：
   - 独立验收者在临时目录建立 `git clone` 干净克隆复验时，`bash scripts/ci.sh` 会自动调用 `scripts/ensure-deps.sh` 软链本机 `node_modules/pg` 并确保 `axiom-pg-test` 就绪；临时干净克隆拥有与主工作树不同的路径哈希 `<wt_hash>`，天然与主仓库测试库完全隔离，验毕需删除临时克隆目录并确认无残留 `axiom_test_*` 测试库。

## 模型放置

| 角色 | 模型 | 强度 | 来源与理由 |
|---|---|---|---|
| 主 agent | Gemini 4 Neon | High | 用户指定（队列编排配置） |
| 独立评审 | Gemini 4 Neon | High | 用户指定（经 Antigravity 原生 `invoke_subagent TypeName="self" Model="inherit"` 派发） |
| 工作者 | Gemini 4 Neon | High | 用户指定（经 Antigravity 原生 `invoke_subagent TypeName="self" Model="inherit"` 派发） |
| 验收者 | Gemini 4 Neon | High | 用户指定（经 Antigravity 原生 `invoke_subagent TypeName="self" Model="inherit"` 派发） |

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
8. 覆盖写入 `docs/axiom-pg-and-transactions/axiom-pg-and-transactions-acceptance.md`，保留四个常设段落：**未闭合缺陷**（卡片摘要、阻塞判断与当前失败证据）、**根因与范围**（逃逸证明、逃逸类别、同类普查、复现判断与阻塞判断的依据）、**下一步要达成的结果**（只写要成立的不变量、输入范围、判定标准、完成条件，以及下一圈的预期与预计投入；不写实现方案）、**门禁**（当前应红、完成应绿、不得退化的命令）；末尾保留工作者提案段供下一圈覆盖。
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
