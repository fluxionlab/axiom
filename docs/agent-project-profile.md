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
